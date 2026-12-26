// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Krateos B.V.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

///
/// The only server a branded app lets its users sign in to.
///
/// A login code, a shared account or any other input may name a server of its own. It is only accepted
/// when it points at the same place as the locked address, and even then the locked address is the one used.
///
struct ServerLock: URLSanitizing {
    ///
    /// The locked server address, or `nil` if the configured address is not a usable one.
    /// In that case nothing is permitted.
    ///
    let serverURL: URL?

    init(_ address: String) {
        let components = URLComponents(string: address)
        serverURL = components?.scheme?.lowercased() == "https" && components?.host?.isEmpty == false ? components?.url : nil
    }

    ///
    /// Whether `url` names the locked server: HTTPS, same host, port and path, without user info.
    ///
    func permits(_ url: URL) -> Bool {
        guard let serverURL, let expected = parts(of: serverURL), let actual = parts(of: url) else {
            return false
        }

        return expected == actual
    }

    private func parts(of url: URL) -> [String]? {
        guard let sanitized = sanitize(url.absoluteString),
              let components = URLComponents(url: sanitized, resolvingAgainstBaseURL: true),
              components.scheme?.lowercased() == "https",
              components.user == nil,
              components.password == nil,
              let host = components.host?.lowercased() else {
            return nil
        }

        let path = components.path.split(separator: "/").joined(separator: "/")

        return [host, String(components.port ?? 443), path]
    }
}
