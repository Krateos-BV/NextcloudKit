// SPDX-FileCopyrightText: 2026 Krateos B.V.
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

///
/// The pages of one login flow, to notice when the login web view has ended up somewhere else.
///
/// A login which lost its flow (a sign-in without the redirect back to the grant page) shows the signed-in web interface
/// of the server, and the app password is never granted. Only pages of the server which issued the flow are judged:
/// other hosts, such as an identity provider, are left to the ``WebNavigationPolicy``.
///
public struct LoginFlowPages: Sendable, Equatable {
    private let host: String

    /// The path of the server installation, without a trailing slash. Empty for a server at the root of its host.
    private let basePath: String

    private let pathPrefixes: [String]

    ///
    /// - Parameters:
    ///     - loginURL: The address of the login flow page, as returned by the server.
    ///     - pathPrefixes: Paths on the server which belong to signing in, such as `/login`. Each also covers everything below it.
    ///       Written relative to the server installation and without `index.php`.
    ///
    /// Returns `nil` if `loginURL` is not a Login Flow v2 address or `pathPrefixes` is empty, so that nothing is judged.
    ///
    public init?(loginURL: URL, pathPrefixes: [String]) {
        guard pathPrefixes.isEmpty == false,
              let host = loginURL.host?.lowercased(),
              let flow = loginURL.path.range(of: "/login/v2/flow") else {
            return nil
        }

        var basePath = String(loginURL.path[..<flow.lowerBound])

        if basePath.hasSuffix("/index.php") {
            basePath.removeLast("/index.php".count)
        }

        self.host = host
        self.basePath = basePath
        self.pathPrefixes = pathPrefixes
    }

    ///
    /// Whether showing `url` is still part of signing in.
    ///
    public func contains(_ url: URL) -> Bool {
        guard url.host?.lowercased() == host else {
            return true
        }

        var path = url.path

        guard path.hasPrefix(basePath) else {
            return false
        }

        path.removeFirst(basePath.count)

        if path.hasPrefix("/index.php") {
            path.removeFirst("/index.php".count)
        }

        return pathPrefixes.contains { path == $0 || path.hasPrefix($0 + "/") }
    }
}
