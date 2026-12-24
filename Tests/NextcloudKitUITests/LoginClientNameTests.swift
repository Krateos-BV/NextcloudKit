// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Krateos B.V.
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import NextcloudKitUI
import Testing

///
/// Tests for the name under which ``LoginFlowModel`` opens a login flow.
///
@MainActor
struct LoginClientNameTests {
    @Test func theLoginFlowRequestSendsTheClientName() {
        let model = LoginFlowModel(userAgent: "Mozilla/5.0 (iOS) Example/1.0", loginClientName: "Example (iOS)") { _, _, _ in }

        #expect(model.loginFlowOptions.customUserAgent == "Example (iOS)")
    }

    @Test func withoutAClientNameTheUserAgentIsSent() {
        let model = LoginFlowModel(userAgent: "Mozilla/5.0 (iOS) Example/1.0") { _, _, _ in }

        #expect(model.loginFlowOptions.customUserAgent == "Mozilla/5.0 (iOS) Example/1.0")
    }
}
