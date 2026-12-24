// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2025 Iva Horn
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

///
/// A new remote user account should be added locally in the persistence of the app.
///
/// This is called once the login flow (or a QR code scan) has produced credentials. The consumer
/// is responsible for persisting the account and any post-login bootstrap.
///
public typealias AddAccountHandler = (_ host: URL, _ name: String, _ password: String) -> Void

///
/// The full screen view in which a user enters the address of the server to log in on.
///
public struct ServerAddressView: View {
    let brandImage: Image
    var sharedAccounts: [SharedAccount]
    let userAgent: String?
    let lockServerAddress: Bool
    let loginNavigationPolicy: WebNavigationPolicy
    let webViewApplicationName: String?

    ///
    /// Create a new server address view.
    ///
    /// - Parameters:
    ///     - backgroundColor: The main theme color the view should use. Foreground color will be adapted automatically based on this.
    ///     - brandImage: The image to display on top of the server address view. Falls back to an SF Symbol placeholder in case of `nil`.
    ///     - sharedAccounts: Any shared accounts from the app group being available for selection and faster login.
    ///     - userAgent: An optional user agent string to override the one used by ``WKWebView``.
    ///     - loginClientName: An optional name for the server to show for this app when it asks to grant access. It is sent as the user agent of the login flow request only. Defaults to `nil`, which sends `userAgent`.
    ///     - defaultServerAddress: An optional address to pre-fill the server address field with, for branded apps that lock their users to a single server. Left empty (`nil`) by default, matching prior behavior.
    ///     - lockServerAddress: When `true`, the server address field is pre-filled and non-editable — only meaningful together with `defaultServerAddress`. The submit button, QR code scan and shared-account selection remain available, but only accept that same server over HTTPS: shared accounts on other servers are not offered and a QR code naming one is refused. Defaults to `false`, matching prior behavior.
    ///     - loginNavigationPolicy: Restricts which pages the login web view may navigate to, for branded apps that must keep users on their sign-in pages. Defaults to ``WebNavigationPolicy/unrestricted``, matching prior behavior.
    ///     - webViewApplicationName: An optional app name for the login web view to append to a browser user agent, instead of replacing the user agent with `userAgent`, which servers may reject as an unsupported browser. Defaults to `nil`, matching prior behavior.
    ///     - loginFlowPathPrefixes: The server paths which belong to signing in, such as `/login`. When the login web view ends up on another page of the server, a new login flow is started. See ``LoginFlowPages``. Empty by default, which does not watch the pages.
    ///     - addAccount: see ``AddAccountHandler``.
    ///
    public init(backgroundColor: Binding<Color>, brandImage: Image, sharedAccounts: [SharedAccount], userAgent: String? = nil, loginClientName: String? = nil, defaultServerAddress: String? = nil, lockServerAddress: Bool = false, loginNavigationPolicy: WebNavigationPolicy = .unrestricted, webViewApplicationName: String? = nil, loginFlowPathPrefixes: [String] = [], addAccount: @escaping AddAccountHandler) {
        self._backgroundColor = backgroundColor
        self.brandImage = brandImage
        self.sharedAccounts = sharedAccounts
        self.userAgent = userAgent
        self.lockServerAddress = lockServerAddress
        self.loginNavigationPolicy = loginNavigationPolicy
        self.webViewApplicationName = webViewApplicationName
        self._model = State(initialValue: LoginFlowModel(userAgent: userAgent, loginClientName: loginClientName, defaultServerAddress: defaultServerAddress, lockServerAddress: lockServerAddress, loginFlowPathPrefixes: loginFlowPathPrefixes, addAccount: addAccount))
    }

    // MARK: - Environment

    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.verticalSizeClass) var verticalSizeClass

    // MARK: - Bindings

    @Binding var backgroundColor: Color

    // MARK: - State

    ///
    /// The login flow engine. Owns the server address input, polling and web view state.
    ///
    @State private var model: LoginFlowModel

    // MARK: - Implementation

    public var body: some View {
        @Bindable var model = model

        return ZStack {
            backgroundColor

            VStack {
                Spacer(minLength: 40)

                // Brand image binding or fallback symbol.
                brandImage
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(backgroundColor.readable)
                    .frame(minHeight: 100)
                    .padding(.vertical, 40)

                // Some space between brand logo and server address field.
                if verticalSizeClass == .regular {
                    Spacer()
                        .frame(height: 50)
                }

                // Container to add horizontal spacers for regular size classes.
                HStack {
                    if horizontalSizeClass == .regular {
                        Spacer(minLength: 100)
                    }

                    // Container for the server address input and button.
                    HStack {
                        TextField(
                            text: $model.enteredServerAddress,
                            prompt: Text(verbatim: "https://example.org/").foregroundColor(backgroundColor.readable.opacity(0.5))
                        ) {
                            Text("Server Address", comment: "Label for text field.")
                        }
                        .textContentType(.URL)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .foregroundStyle(backgroundColor.readable)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.done)
                        #endif
                        .onSubmit {
                            model.logIn()
                        }
                        .disabled(lockServerAddress)

                        if model.isActive {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .tint(backgroundColor.readable)
                        } else {
                            Button {
                                model.logIn()
                            } label: {
                                #if !os(macOS)
                                Image(systemName: "arrow.right")
                                #else
                                Image(systemName: "arrow.right.circle")
                                    .font(.title)
                                    .foregroundStyle(.white)
                                #endif
                            }
                            #if os(macOS)
                            .buttonStyle(.plain)
                            #endif
                        }
                    }
                    #if !os(macOS)
                    .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(backgroundColor.readable, lineWidth: 1)
                    )
                    #endif

                    if horizontalSizeClass == .regular {
                        Spacer(minLength: 100)
                    }
                }

                Text("The address of your Nextcloud web interface when you open it in your browser.", comment: "Label below the server address field in the login view.")
                    .foregroundStyle(backgroundColor.readable)
                    .font(.footnote)
                    .padding(4)

                Spacer()

                // Buttons for QR code and shared accounts.
                let offeredAccounts = sharedAccounts.filter { model.permits($0.host) }
                #if os(iOS)
                AlternativeLoginMethodsView(sharedAccounts: offeredAccounts, scanHandler: { model.handleQRCodeScan($0) }, selectionHandler: { model.selectSharedAccount($0) })
                #else
                AlternativeLoginMethodsView(sharedAccounts: offeredAccounts, selectionHandler: { model.selectSharedAccount($0) })
                #endif

                Spacer()
            }
            .disabled(model.isActive)
            .tint(backgroundColor.readable)
            .padding()
            .safeAreaPadding(.all)
        }
        .ignoresSafeArea()
        .webSheet(initialURL: $model.loginAddress, isPresented: $model.isPresentingWebView, userAgent: userAgent, navigationPolicy: loginNavigationPolicy, applicationName: webViewApplicationName, flowPages: model.flowPages, onLeftFlow: { model.restartLoginFlow() }, onDismiss: { model.cancel() })
        .alert(String(localized: "Login Failed", comment: "Alert title"), isPresented: $model.isPresentingAlert) {
            Button(role: .cancel) {
                model.errorMessage = nil
            } label: {
                Text("OK", comment: "Button label for error alert dismissal.")
            }
        } message: {
            Text(model.errorMessage ?? "?")
        }
    }
}

#if DEBUG

// swiftlint:disable force_unwrapping

#Preview("Without Shared Accounts") {
    let backgroundColor: Binding<Color> = .constant(.accentColor)
    let brandImage = Image(systemName: "questionmark.square.dashed")
    let sharedAccounts = [SharedAccount]()

    ServerAddressView(backgroundColor: backgroundColor, brandImage: brandImage, sharedAccounts: sharedAccounts) { _, _, _ in
        print("Add account!")
    }
}

#Preview("With Shared Accounts") {
    let backgroundColor: Binding<Color> = .constant(.accentColor)
    let brandImage = Image(systemName: "questionmark.square.dashed")
    let sharedAccounts = [
        SharedAccount("Jane Doe", on: URL(string: "http://localhost:8080")!, with: Image(systemName: "person.circle.fill"))
    ]

    ServerAddressView(backgroundColor: backgroundColor, brandImage: brandImage, sharedAccounts: sharedAccounts) { _, _, _ in
        print("Add account!")
    }
}

#endif
