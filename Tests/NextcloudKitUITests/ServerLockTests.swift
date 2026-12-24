// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Krateos B.V.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
@testable import NextcloudKitUI
import SwiftUI
import Testing

///
/// Tests for ``ServerLock`` and the way ``LoginFlowModel`` applies it.
///
struct ServerLockTests {
    let lock = ServerLock("https://portal.example.com")

    @Test(arguments: [
        "https://portal.example.com",
        "https://portal.example.com/",
        "https://PORTAL.example.com:443",
        "https://portal.example.com/index.php"
    ])
    func permitsTheLockedServer(address: String) throws {
        #expect(lock.permits(try #require(URL(string: address))))
    }

    @Test(arguments: [
        "http://portal.example.com",
        "https://other.example.com",
        "https://portal.example.com.evil.test",
        "https://portal.example.com@evil.test",
        "https://someone@portal.example.com",
        "https://portal.example.com:8443",
        "https://portal.example.com/nextcloud",
        "ftp://portal.example.com"
    ])
    func refusesEverythingElse(address: String) throws {
        #expect(lock.permits(try #require(URL(string: address))) == false)
    }

    @Test func anUnusableLockedAddressPermitsNothing() throws {
        let url = try #require(URL(string: "https://portal.example.com"))

        #expect(ServerLock("").permits(url) == false)
        #expect(ServerLock("http://portal.example.com").permits(url) == false)
    }

    @MainActor
    @Test(arguments: ["login", "onetime-login"])
    func loginCodeForAnotherServerIsRefused(kind: String) {
        var added = [URL]()
        let model = LoginFlowModel(userAgent: nil, defaultServerAddress: "https://portal.example.com", lockServerAddress: true) { host, _, _ in added.append(host) }

        model.handleLoginCode("nc://\(kind)/user:jane&password:secret&server:https://evil.test")

        #expect(added.isEmpty)
        #expect(model.isActive == false)
        #expect(model.isPresentingAlert)
    }

    @MainActor
    @Test func loginCodeForTheLockedServerUsesTheLockedAddress() {
        var added = [URL]()
        let model = LoginFlowModel(userAgent: nil, defaultServerAddress: "https://portal.example.com", lockServerAddress: true) { host, _, _ in added.append(host) }

        model.handleLoginCode("nc://login/user:jane&password:secret&server:https://PORTAL.example.com/")

        #expect(added.map(\.absoluteString) == ["https://portal.example.com"])
        #expect(model.isPresentingAlert == false)
    }

    @MainActor
    @Test func sharedAccountOnAnotherServerLeavesTheAddressAlone() throws {
        let model = LoginFlowModel(userAgent: nil, defaultServerAddress: "https://portal.example.com", lockServerAddress: true) { _, _, _ in }
        let account = SharedAccount("jane", on: try #require(URL(string: "https://evil.test")), with: Image(systemName: "person"))

        model.selectSharedAccount(account)

        #expect(model.enteredServerAddress == "https://portal.example.com")
        #expect(model.isActive == false)
        #expect(model.isPresentingAlert)
    }

    @MainActor
    @Test func withoutALockAnyServerIsAccepted() {
        var added = [URL]()
        let model = LoginFlowModel(userAgent: nil) { host, _, _ in added.append(host) }

        model.handleLoginCode("nc://login/user:jane&password:secret&server:https://evil.test")

        #expect(added.map(\.absoluteString) == ["https://evil.test"])
    }
}
