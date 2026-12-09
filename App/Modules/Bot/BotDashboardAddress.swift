import Foundation

/// The web address of the bot dashboard. The dashboard is read-only; this tool only shows it.
struct BotDashboardAddress: Equatable, Sendable {
    let url: URL

    enum Problem: Error, Equatable {
        case empty
        case notAWebAddress
        case needsHTTPS

        var message: String {
            switch self {
            case .empty: "Enter the dashboard's web address."
            case .notAWebAddress: "That is not a web address. It should look like https://example.com/page."
            case .needsHTTPS: "Use https:// for addresses outside your home network."
            }
        }
    }

    /// Reads what the person typed. A missing scheme means https. Plain http is allowed only for
    /// hosts on the home network (localhost, *.local, private IPv4 ranges).
    static func parse(_ text: String) -> Result<BotDashboardAddress, Problem> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard
            let components = URLComponents(string: candidate),
            let scheme = components.scheme?.lowercased(),
            scheme == "https" || scheme == "http",
            let host = components.host, !host.isEmpty, !host.contains(" "),
            let url = components.url
        else {
            return .failure(.notAWebAddress)
        }
        if scheme == "http" && !isHomeNetwork(host: host.lowercased()) {
            return .failure(.needsHTTPS)
        }
        return .success(BotDashboardAddress(url: url))
    }

    /// Host shown under the folder icon, without "www.".
    var displayHost: String {
        let host = url.host ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static func isHomeNetwork(host: String) -> Bool {
        if host == "localhost" || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (127, _), (192, 168), (169, 254): return true
        case (172, 16...31): return true
        default: return false
        }
    }
}
