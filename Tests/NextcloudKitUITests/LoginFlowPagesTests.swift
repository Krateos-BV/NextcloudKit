// SPDX-FileCopyrightText: 2026 Krateos B.V.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
@testable import NextcloudKitUI
import Testing

@Suite("Login Flow Pages Tests")
struct LoginFlowPagesTests {
    private func url(_ string: String) throws -> URL {
        try #require(URL(string: string))
    }

    private func pages(_ loginURL: String = "https://cloud.example.com/index.php/login/v2/flow/token") throws -> LoginFlowPages {
        try #require(LoginFlowPages(loginURL: url(loginURL), pathPrefixes: ["/login", "/apps/user_oidc"]))
    }

    @Test(arguments: [
        "https://cloud.example.com/index.php/login/v2/flow",
        "https://cloud.example.com/login/v2/grant?stateToken=x",
        "https://cloud.example.com/index.php/login",
        "https://cloud.example.com/index.php/apps/user_oidc/code",
        "https://auth.example.com/if/flow/default-authentication-flow/"
    ]) func signInPagesBelong(_ string: String) throws {
        #expect(try pages().contains(url(string)))
    }

    @Test(arguments: [
        "https://cloud.example.com/",
        "https://cloud.example.com/index.php",
        "https://cloud.example.com/index.php/apps/dashboard/",
        "https://cloud.example.com/index.php/apps/files",
        "https://cloud.example.com/index.php/unsupported",
        "https://cloud.example.com/index.php/loginX"
    ]) func signedInPagesDoNotBelong(_ string: String) throws {
        #expect(try pages().contains(url(string)) == false)
    }

    @Test func serverInASubdirectory() throws {
        let pages = try pages("https://example.com/nextcloud/index.php/login/v2/flow/token")

        #expect(try pages.contains(url("https://example.com/nextcloud/login/v2/grant")))
        #expect(try pages.contains(url("https://example.com/nextcloud/index.php/apps/files")) == false)
        #expect(try pages.contains(url("https://example.com/login")) == false)
    }

    @Test func nothingIsWatchedWithoutPrefixesOrFlowAddress() throws {
        #expect(try LoginFlowPages(loginURL: url("https://cloud.example.com/login/v2/flow/token"), pathPrefixes: []) == nil)
        #expect(try LoginFlowPages(loginURL: url("https://cloud.example.com/index.php/login"), pathPrefixes: ["/login"]) == nil)
    }

    @Test @MainActor func onlyMainFramePagesEndTheFlow() throws {
        let coordinator = try WebView.Coordinator(navigationPolicy: .unrestricted, flowPages: pages())
        let dashboard = try url("https://cloud.example.com/index.php/apps/dashboard/")

        #expect(coordinator.hasLeftFlow(dashboard, isMainFrame: true))
        #expect(coordinator.hasLeftFlow(dashboard, isMainFrame: false) == false)
    }

    @Test @MainActor func applicationNameKeepsTheBrowserTokens() {
        let name = WebView.applicationNameForUserAgent("Example/1.0", version: OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0))

        #expect(name.hasPrefix("Version/27.2 "))
        #expect(name.contains(" Safari/"))
        #expect(name.hasSuffix(" Example/1.0"))
    }
}
