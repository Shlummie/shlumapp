import Foundation

protocol RemoteAppCataloging: Sendable {
    var configurations: [RemoteAppLaunchConfiguration] { get }
    func resolve(_ nameOrID: String) throws -> RemoteAppLaunchConfiguration
}

struct RemoteAppCatalog: RemoteAppCataloging, Sendable {
    let configurations: [RemoteAppLaunchConfiguration]

    init() {
        configurations = [
            RemoteAppLaunchConfiguration(appID: "3", namespace: 2, message: "", name: "Hulu"),
            RemoteAppLaunchConfiguration(appID: "1", namespace: 5, message: "", name: "YouTube"),
            RemoteAppLaunchConfiguration(appID: "1", namespace: 3, message: "", name: "Netflix"),
        ]
    }

    func resolve(_ nameOrID: String) throws -> RemoteAppLaunchConfiguration {
        let query = nameOrID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else {
            throw VizioControlError.message("Enter an app name.")
        }
        if let exact = configurations.first(where: { $0.name.lowercased() == query }) {
            return exact
        }
        if let partial = configurations.first(where: { $0.name.lowercased().contains(query) }) {
            return partial
        }
        throw VizioControlError.message(
            "The local quick launcher does not contain “\(nameOrID)”. Use SmartCast Home to open it manually."
        )
    }
}
