// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2025 Iva Horn
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import WebKit

///
/// A generic web view which makes `WKWebView` available in SwiftUI which otherwise is not.
///
/// This is the base block for presentation of web-based content.
/// Be it a live website in form of a login process or just a static HTML document about legal matters shipped with the app bundle.
///
/// The web view is inspectable by Safari on connected developer machines for eased debugging.
///
/// All of the web view session data is not persistent.
///
/// An optional ``WebNavigationPolicy`` restricts which pages can be reached from the initial URL.
///
public struct WebView: ViewRepresentable {
    ///
    /// This must be a binding to support presentation inside sheets.
    /// The way this view gets created and updated inside a sheet has a race condition with sheet presentation.
    /// A sheet might be displayed before a passed in state variable might have been set.
    ///
    @Binding var initialURL: URL?

    let userAgent: String?

    let navigationPolicy: WebNavigationPolicy

    let applicationName: String?

    let flowPages: LoginFlowPages?

    let onLeftFlow: (@MainActor () -> Void)?

    ///
    /// - Parameters:
    ///     - initialURL: The page to load.
    ///     - userAgent: Replaces the user agent of WebKit as a whole. Ignored when `applicationName` is set.
    ///     - navigationPolicy: Restricts which pages can be reached.
    ///     - applicationName: Keeps a browser user agent which servers recognise and appends this name to it.
    ///     - flowPages: The pages of the login flow shown, if any.
    ///     - onLeftFlow: Called instead of showing a page which is not one of `flowPages`.
    ///
    public init(initialURL: Binding<URL?>, userAgent: String? = nil, navigationPolicy: WebNavigationPolicy = .unrestricted, applicationName: String? = nil, flowPages: LoginFlowPages? = nil, onLeftFlow: (@MainActor () -> Void)? = nil) {
        self._initialURL = initialURL
        self.userAgent = userAgent
        self.navigationPolicy = navigationPolicy
        self.applicationName = applicationName
        self.flowPages = flowPages
        self.onLeftFlow = onLeftFlow
    }

    ///
    /// The part following the WebKit user agent. Its own default lacks the `Version` and `Safari` tokens by which
    /// servers recognise a browser, and on iPad nothing else in the user agent tells the system version.
    ///
    static func applicationNameForUserAgent(_ applicationName: String, version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> String {
        #if os(macOS)
        let browser = "Safari/605.1.15"
        #else
        let browser = "Mobile/15E148 Safari/604.1"
        #endif

        return "Version/\(version.majorVersion).\(version.minorVersion) \(browser) \(applicationName)"
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(navigationPolicy: navigationPolicy, flowPages: flowPages, onLeftFlow: onLeftFlow)
    }

    func makeView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()

        if let applicationName {
            configuration.applicationNameForUserAgent = Self.applicationNameForUserAgent(applicationName)
        }

        let webView = WKWebView(frame: CGRect.zero, configuration: configuration)
        webView.isInspectable = true

        if applicationName == nil, let userAgent {
            webView.customUserAgent = userAgent
        }

        webView.navigationDelegate = context.coordinator

        return webView
    }

    func updateView(_ webView: WKWebView, context: Context) {
        context.coordinator.navigationPolicy = navigationPolicy
        context.coordinator.flowPages = flowPages
        context.coordinator.onLeftFlow = onLeftFlow

        // SwiftUI updates the view for unrelated reasons too. Loading again would throw away what the user is doing.
        guard let initialURL = initialURL, initialURL != context.coordinator.loadedURL else {
            return
        }

        context.coordinator.loadedURL = initialURL

        let request = URLRequest(url: initialURL)
        webView.load(request)
    }

    // MARK: - macOS

    #if os(macOS)

    public func makeNSView(context: Context) -> WKWebView {
        makeView(context: context)
    }

    public func updateNSView(_ webView: WKWebView, context: Context) {
        updateView(webView, context: context)
    }

    // MARK: - iOS

    #else

    public func makeUIView(context: Context) -> WKWebView {
        makeView(context: context)
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {
        updateView(webView, context: context)
    }

    #endif

    // MARK: - Navigation policy

    ///
    /// Enforces the ``WebNavigationPolicy`` of the web view.
    ///
    @MainActor
    public final class Coordinator: NSObject, WKNavigationDelegate {
        var navigationPolicy: WebNavigationPolicy

        var flowPages: LoginFlowPages?

        /// The `initialURL` which was loaded last.
        var loadedURL: URL?

        var onLeftFlow: (@MainActor () -> Void)?

        init(navigationPolicy: WebNavigationPolicy, flowPages: LoginFlowPages? = nil, onLeftFlow: (@MainActor () -> Void)? = nil) {
            self.navigationPolicy = navigationPolicy
            self.flowPages = flowPages
            self.onLeftFlow = onLeftFlow
        }

        ///
        /// Whether a page the server is about to show ends the flow. Redirects do not count, only the page they end on.
        ///
        func hasLeftFlow(_ url: URL?, isMainFrame: Bool) -> Bool {
            guard isMainFrame, let url, let flowPages else {
                return false
            }

            return flowPages.contains(url) == false
        }

        ///
        /// The decision without WebKit types, so it can be tested.
        ///
        /// - Parameters:
        ///     - url: The navigation target.
        ///     - isMainFrame: `true` for the main frame, `false` for a subframe, `nil` when the target is a new window.
        ///
        func shouldAllow(_ url: URL?, isMainFrame: Bool?) -> Bool {
            guard navigationPolicy.isRestricted else {
                return true
            }

            switch isMainFrame {
            case .none:
                // New windows (target="_blank", window.open) would leave the policy behind.
                return false
            case .some(false):
                return true
            case .some(true):
                guard let url else {
                    return false
                }

                return navigationPolicy.allows(url)
            }
        }

        @objc(webView:decidePolicyForNavigationAction:decisionHandler:)
        public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            let allowed = shouldAllow(navigationAction.request.url, isMainFrame: navigationAction.targetFrame?.isMainFrame)
            decisionHandler(allowed ? .allow : .cancel)
        }

        @objc(webView:decidePolicyForNavigationResponse:decisionHandler:)
        public func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
            guard hasLeftFlow(navigationResponse.response.url, isMainFrame: navigationResponse.isForMainFrame) else {
                decisionHandler(.allow)
                return
            }

            decisionHandler(.cancel)
            onLeftFlow?()
        }
    }
}

#Preview {
    // swiftlint:disable force_unwrapping
    WebView(initialURL: .constant(URL(string: "http://localhost:8080")!), userAgent: nil)
}
