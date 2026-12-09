#if DEBUG
import Foundation

/// With `--ui-testing` the Remote opens already paired to a synthetic TV: fake transport, fake
/// Keychain, throwaway storage, and no discovery, so no Local Network prompt ever appears.
/// Storage persists across relaunches for the same `VIZIO_UI_TEST_ID`; `--ui-testing-reset`
/// starts it over.
@MainActor
enum RemoteUITestSupport {
    private static let resetArgument = "--ui-testing-reset"
    private static let identifierKey = "VIZIO_UI_TEST_ID"

    static func makeControllerIfRequested() -> RemoteController? {
        guard ShlumLaunch.isUITesting else { return nil }
        let process = ProcessInfo.processInfo

        do {
            let identifier = process.environment[identifierKey] ?? "default"
            let safeIdentifier = identifier.filter { $0.isLetter || $0.isNumber || $0 == "-" }
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("shlumapp-remote-uitests", isDirectory: true)
                .appendingPathComponent(
                    safeIdentifier.isEmpty ? "default" : safeIdentifier,
                    isDirectory: true
                )

            if process.arguments.contains(resetArgument),
               FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            try seedStoreIfNeeded(in: directory)

            return RemoteController(
                store: RemoteStore(directory: directory),
                keychain: UITestTokenStore(),
                clientFactory: { endpoint, _, _, _ in
                    UITestSmartCastClient(endpoint: endpoint)
                }
            )
        } catch {
            preconditionFailure("Could not prepare UI test state: \(error)")
        }
    }

    private static func seedStoreIfNeeded(in directory: URL) throws {
        let stateURL = directory.appendingPathComponent("viziocontrol.json", isDirectory: false)
        guard !FileManager.default.fileExists(atPath: stateURL.path) else { return }

        let endpoint = RemoteDeviceEndpoint(
            host: "192.0.2.42",
            resolvedAddresses: ["192.0.2.42"],
            interfaceIndex: 4
        )
        let device = RemotePairedDevice(
            id: "ui-test-tv",
            name: "Living Room TV",
            endpoint: endpoint,
            model: "V655-J09",
            serial: "UI-TEST-SERIAL",
            fingerprint: String(repeating: "AB", count: 32),
            macAddress: "02:00:00:12:34:56",
            deviceID: "ui-test-device",
            pairedAt: Date(timeIntervalSince1970: 1_790_000_000)
        )
        let created = Date(timeIntervalSince1970: 1_790_100_000)
        let macros = [
            SavedMacro(
                id: UUID(uuidString: "6A1F0C2E-4B7D-4E8A-9C3F-1D2E3F4A5B60")!,
                name: "Movie night",
                order: 0,
                usageCount: 12,
                createdAt: created,
                updatedAt: created,
                actions: [
                    .key(.powerOn, count: 1),
                    .wait(milliseconds: 2_000),
                    .launchApp("Netflix"),
                    .setVolume(18),
                ]
            ),
            SavedMacro(
                id: UUID(uuidString: "0B9E8D7C-6A5B-4C3D-8E2F-1A0B9C8D7E6F")!,
                name: "Quiet pause",
                order: 1,
                usageCount: 4,
                createdAt: created.addingTimeInterval(60),
                updatedAt: created.addingTimeInterval(60),
                actions: [
                    .key(.pause, count: 1),
                    .key(.mute, count: 1),
                ]
            ),
        ]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(RemoteStoreFile(device: device, macros: macros))
        try data.write(to: stateURL, options: .atomic)
    }
}

private actor UITestTokenStore: RemoteTokenStoring {
    func save(_ token: String, account: String) async throws { }
    func read(account: String) async throws -> String? { "ui-test-token" }
    func delete(account: String) async throws { }
    func deleteAll() async throws { }
}

private actor UITestSmartCastClient: SmartCastControlling {
    let endpoint: RemoteDeviceEndpoint

    init(endpoint: RemoteDeviceEndpoint) {
        self.endpoint = endpoint
    }

    func setToken(_ token: String?) { }
    func setExpectedSerial(_ serial: String?) { }

    func getDeviceInfo(timeout: Duration) async throws -> SCPLResponse {
        SCPLResponse(statusCode: 200, body: .object([:]))
    }

    func getState() async -> TVState {
        TVState(
            connected: true,
            power: true,
            volume: 20,
            muted: false,
            currentApp: "YouTube",
            endpoint: endpoint
        )
    }

    func startPairing(deviceID: String) async throws -> Int { 1 }
    func finishPairing(deviceID: String, requestToken: Int, pin: String) async throws -> String {
        "ui-test-token"
    }
    func pressKey(_ key: TVKey, count: Int, timeout: Duration) async throws { }
    func setVolume(_ value: Double) async throws -> Int { Int(value.rounded()) }
    func typeText(_ value: String) async throws { }
    func ensureQuickStartPowerMode() async throws -> QuickStartResult {
        QuickStartResult(changed: false, value: "Quick Start")
    }
    func launchApp(_ configuration: RemoteAppLaunchConfiguration) async throws { }
}
#endif
