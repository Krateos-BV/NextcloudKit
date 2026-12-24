// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS)
import CodeScanner
#endif
import NextcloudKit
import SwiftUI

///
/// Drives the Login Flow v2 for ``ServerAddressView``.
///
/// The flow is identical across all consuming apps, so it lives in the package: check the server
/// status, request the login flow, present its web page, and poll until the server grants an app
/// password. The consumer only provides ``AddAccountHandler`` to persist the resulting credentials.
///
@MainActor
@Observable
final class LoginFlowModel: QRCodeParsing, URLSanitizing {
    private let userAgent: String?
    private let loginClientName: String?
    private let addAccount: AddAccountHandler

    private let loginFlowPathPrefixes: [String]

    /// Set when the app only allows signing in to one server.
    private let serverLock: ServerLock?

    init(userAgent: String?, loginClientName: String? = nil, defaultServerAddress: String? = nil, lockServerAddress: Bool = false, loginFlowPathPrefixes: [String] = [], addAccount: @escaping AddAccountHandler) {
        self.userAgent = userAgent
        self.loginClientName = loginClientName
        self.loginFlowPathPrefixes = loginFlowPathPrefixes
        self.addAccount = addAccount
        if lockServerAddress, let defaultServerAddress {
            self.serverLock = ServerLock(defaultServerAddress)
        } else {
            self.serverLock = nil
        }
        if let defaultServerAddress {
            self.enteredServerAddress = defaultServerAddress
        }
    }

    // MARK: - State observed by the view

    /// The unsanitized user input.
    var enteredServerAddress = ""

    /// Message to display in case of error.
    var errorMessage: String?

    /// Whether an activity currently requires disabling the user interface.
    var isActive = false

    /// State toggle for presenting the error alert.
    var isPresentingAlert = false

    /// State toggle for presenting the web view.
    var isPresentingWebView = false

    /// The login address acquired from the server through the login flow API.
    var loginAddress: URL?

    private var pollingTask: Task<Void, Never>?

    /// The server of the current login flow, to request a new one from it.
    private var flowServer: URL?

    /// How often the current login flow was started again because the web view left it.
    private var restartCount = 0

    /// Whether a new flow is being requested.
    private var isRestarting = false

    /// A server which never leads back to the flow must not restart it forever.
    static let maximumRestarts = 2

    /// The pages of the current login flow, or `nil` if leaving it is not watched.
    var flowPages: LoginFlowPages? {
        loginAddress.flatMap { LoginFlowPages(loginURL: $0, pathPrefixes: loginFlowPathPrefixes) }
    }

    // MARK: - Login flow

    ///
    /// Options of the request which opens a login flow, and of no other request. The server keeps its
    /// `User-Agent` as the name of the client, shown on the grant page and in the security settings.
    ///
    var loginFlowOptions: NKRequestOptions {
        NKRequestOptions(customUserAgent: loginClientName ?? userAgent)
    }

    ///
    /// Sanitize the entered server address and start the login flow.
    ///
    func logIn() {
        guard enteredServerAddress.trimmingCharacters(in: .whitespaces).isEmpty == false else {
            return
        }

        guard let sanitizedServerAddress = sanitize(enteredServerAddress) else {
            present(error: String(localized: "The entered server address is invalid.", comment: "This is an error message."))
            return
        }

        start(serverURL: sanitizedServerAddress)
    }

    ///
    /// Check the server, request the login flow, present its web page and begin polling.
    ///
    func start(serverURL: URL) {
        guard let serverURL = permittedServer(serverURL) else {
            return
        }

        isActive = true
        flowServer = serverURL
        restartCount = 0
        isRestarting = false

        Task {
            do {
                let options = NKRequestOptions(customUserAgent: userAgent)

                let (_, statusResult) = await NextcloudKit.shared.getServerStatusAsync(serverUrl: serverURL.absoluteString, options: options)

                if case .failure(let error) = statusResult {
                    throw error
                }

                let (endpoint, login, token) = try await NextcloudKit.shared.getLoginFlowV2(serverUrl: serverURL.absoluteString, options: loginFlowOptions)

                startPolling(token: token, endpoint: endpoint)

                loginAddress = login
                isPresentingWebView = true
            } catch {
                endLogin(error)
            }
        }
    }

    ///
    /// Request a new login flow and show it in the web view which left the previous one.
    /// The web view keeps its session, so a user who already signed in only has to grant access.
    ///
    func restartLoginFlow() {
        guard isPresentingWebView, isRestarting == false, let flowServer else {
            return
        }

        guard restartCount < Self.maximumRestarts else {
            cancel()
            present(error: String(localized: "Sign-in could not be completed. Please try again.", comment: "This is an error message."))
            return
        }

        restartCount += 1
        isRestarting = true

        Task {
            do {
                let (endpoint, login, token) = try await NextcloudKit.shared.getLoginFlowV2(serverUrl: flowServer.absoluteString, options: loginFlowOptions)

                isRestarting = false

                // The web view may have been dismissed meanwhile.
                guard isPresentingWebView else {
                    return
                }

                startPolling(token: token, endpoint: endpoint)
                loginAddress = login
            } catch {
                isRestarting = false
                endLogin(error)
            }
        }
    }

    private func startPolling(token: String, endpoint: URL) {
        pollingTask?.cancel()

        pollingTask = Task { [weak self] in
            guard let self else { return }

            let options = NKRequestOptions(customUserAgent: self.userAgent)

            while Task.isCancelled == false {
                let poll = await NextcloudKit.shared.getLoginFlowV2PollAsync(token: token, endpoint: endpoint.absoluteString, options: options)

                // A flow which was replaced or dismissed must not end its successor.
                if Task.isCancelled {
                    return
                }

                if poll.error == .success,
                   let server = poll.server, let host = URL(string: server),
                   let loginName = poll.loginName,
                   let appPassword = poll.appPassword {
                    self.complete(host: host, name: loginName, password: appPassword)
                    return
                }

                // HTTP 404 means the flow is still pending; any other failure is terminal.
                if poll.error != .success, poll.responseData?.response?.statusCode != 404 {
                    self.endLogin(poll.error)
                    return
                }

                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func complete(host: URL, name: String, password: String) {
        pollingTask = nil
        isActive = false
        isPresentingWebView = false
        addAccount(host, name, password)
    }

    ///
    /// Stop polling. Called when the web view is dismissed, regardless of the reason.
    ///
    func cancel() {
        pollingTask?.cancel()
        pollingTask = nil
        isActive = false
        isPresentingWebView = false
    }

    private func endLogin(_ error: Error?) {
        cancel()

        if let error {
            let message = (error as? NKError)?.errorDescription ?? error.localizedDescription
            present(error: message)
        }
    }

    private func present(error: String?) {
        errorMessage = error
        isPresentingAlert = true
    }

    // MARK: - Server lock

    ///
    /// Whether `url` may be signed in to. Without a lock, every server may.
    ///
    func permits(_ url: URL) -> Bool {
        serverLock?.permits(url) ?? true
    }

    ///
    /// The address to sign in to when `url` was asked for. With a lock this is the locked address itself.
    /// Returns `nil` and tells the user if `url` is a different server.
    ///
    private func permittedServer(_ url: URL) -> URL? {
        guard let serverLock else {
            return url
        }

        guard serverLock.permits(url), let lockedURL = serverLock.serverURL else {
            let server = serverLock.serverURL?.host ?? "?"
            present(error: String(localized: "This app can only sign in to \(server).", comment: "Error message when a QR code or account names another server. The placeholder is a host name."))
            return nil
        }

        return lockedURL
    }

    // MARK: - QR code

    #if os(iOS)
    func handleQRCodeScan(_ result: Result<ScanResult, ScanError>) {
        switch result {
        case .success(let result):
            handleLoginCode(result.string)
        case .failure(let error):
            present(error: error.localizedDescription)
        }
    }
    #endif

    func handleLoginCode(_ code: String) {
        do {
            let credentials = try parseLogin(code)

            // Checked before anything is sent: a onetime token must not reach another server.
            guard let host = permittedServer(credentials.host) else {
                return
            }

            switch credentials.kind {
            case .login:
                addAccount(host, credentials.user, credentials.password)
            case .onetimeLogin:
                exchangeOnetimeToken(credentials, on: host)
            }
        } catch {
            present(error: error.localizedDescription)
        }
    }

    private func exchangeOnetimeToken(_ credentials: ParsedLoginCredentials, on host: URL) {
        isActive = true

        Task {
            let result = await NextcloudKit.shared.getAppPasswordOnetimeAsync(url: host.absoluteString, user: credentials.user, onetimeToken: credentials.password, userAgent: userAgent)

            isActive = false

            if result.error == .success, let token = result.token {
                addAccount(host, credentials.user, token)
            } else {
                present(error: result.error.errorDescription)
            }
        }
    }

    // MARK: - Shared accounts

    func selectSharedAccount(_ account: SharedAccount) {
        // Refused before the address field changes, as a locked field could not be corrected by the user.
        guard permittedServer(account.host) != nil else {
            return
        }

        enteredServerAddress = account.host.absoluteString
        // Username prefill on the login URL is disabled until https://github.com/nextcloud/server/issues/59874 is resolved.
        logIn()
    }
}
