import Foundation

enum TVKey: String, Codable, CaseIterable, Sendable {
    case powerOff
    case powerOn
    case powerToggle
    case volumeDown
    case volumeUp
    case mute
    case input
    case down
    case left
    case ok
    case right
    case up
    case back
    case home
    case menu
    case exit
    case fastForward
    case rewind
    case pause
    case play

    var isPower: Bool {
        self == .powerOff || self == .powerOn || self == .powerToggle
    }
}

enum TVAction: Codable, Equatable, Sendable {
    case key(TVKey, count: Int)
    case setVolume(Int)
    case launchApp(String)
    case wait(milliseconds: Int)
}

enum RemoteDiscoverySource: String, Codable, Sendable {
    case mdns
    case cached
    case manual
}

enum RemoteSceneActivity: Sendable {
    case active
    case inactive
    case background
}

enum RemoteDiscoveryProgress: Equatable, Sendable {
    case idle
    case waitingForPermission
    case scanning
    case denied
}

struct RemoteDeviceEndpoint: Codable, Equatable, Hashable, Sendable {
    var host: String
    var resolvedAddresses: [String]
    var interfaceIndex: UInt32?

    init(host: String, resolvedAddresses: [String] = [], interfaceIndex: UInt32? = nil) {
        self.host = host
        self.resolvedAddresses = Array(Set(resolvedAddresses)).sorted()
        self.interfaceIndex = interfaceIndex
    }
}

struct RemoteDeviceCandidate: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var endpoint: RemoteDeviceEndpoint
    var model: String?
    var serial: String?
    var fingerprint: String?
    var macAddress: String?
    var source: RemoteDiscoverySource

    init(
        id: String,
        name: String,
        endpoint: RemoteDeviceEndpoint,
        model: String? = nil,
        serial: String? = nil,
        fingerprint: String? = nil,
        macAddress: String? = nil,
        source: RemoteDiscoverySource
    ) {
        self.id = id
        self.name = name
        self.endpoint = endpoint
        self.model = model
        self.serial = serial
        self.fingerprint = fingerprint
        self.macAddress = macAddress
        self.source = source
    }
}

struct RemotePairedDevice: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var endpoint: RemoteDeviceEndpoint
    var model: String?
    var serial: String?
    var fingerprint: String?
    var macAddress: String?
    var deviceID: String
    var pairedAt: Date

    init(
        id: String,
        name: String,
        endpoint: RemoteDeviceEndpoint,
        model: String? = nil,
        serial: String? = nil,
        fingerprint: String? = nil,
        macAddress: String? = nil,
        deviceID: String,
        pairedAt: Date
    ) {
        self.id = id
        self.name = name
        self.endpoint = endpoint
        self.model = model
        self.serial = serial
        self.fingerprint = fingerprint
        self.macAddress = macAddress
        self.deviceID = deviceID
        self.pairedAt = pairedAt
    }
}

struct TVState: Codable, Equatable, Sendable {
    var connected: Bool
    var power: Bool?
    var volume: Int?
    var muted: Bool?
    var currentApp: String?
    var endpoint: RemoteDeviceEndpoint?
    var error: String?

    init(
        connected: Bool = false,
        power: Bool? = nil,
        volume: Int? = nil,
        muted: Bool? = nil,
        currentApp: String? = nil,
        endpoint: RemoteDeviceEndpoint? = nil,
        error: String? = nil
    ) {
        self.connected = connected
        self.power = power
        self.volume = volume
        self.muted = muted
        self.currentApp = currentApp
        self.endpoint = endpoint
        self.error = error
    }
}

struct RemoteSettings: Codable, Equatable, Sendable {
    var manualAddress: String
    var manualMACAddress: String

    init(manualAddress: String = "", manualMACAddress: String = "") {
        self.manualAddress = manualAddress
        self.manualMACAddress = manualMACAddress
    }
}

struct SavedMacro: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var order: Int
    var usageCount: Int
    var createdAt: Date
    var updatedAt: Date
    var actions: [TVAction]

    init(
        id: UUID = UUID(),
        name: String,
        order: Int,
        usageCount: Int,
        createdAt: Date,
        updatedAt: Date,
        actions: [TVAction]
    ) {
        self.id = id
        self.name = name
        self.order = order
        self.usageCount = usageCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.actions = actions
    }
}

struct RemotePairingStart: Equatable, Sendable {
    var requestToken: Int
    var deviceID: String
    var candidate: RemoteDeviceCandidate

    init(requestToken: Int, deviceID: String, candidate: RemoteDeviceCandidate) {
        self.requestToken = requestToken
        self.deviceID = deviceID
        self.candidate = candidate
    }
}

enum VizioControlError: Error, LocalizedError, Equatable, Sendable {
    case message(String)
    case localNetworkDenied
    case fingerprintChanged
    case missingPairingToken
    case missingWakeAddress
    case offline(String?)
    case invalidManualEndpoint
    case invalidMACAddress
    case pairingCredentialsUnavailable

    var errorDescription: String? {
        switch self {
        case let .message(message):
            message
        case .localNetworkDenied:
            "Local Network access is off. Allow shlumapp in Settings to find and control your TV."
        case .fingerprintChanged:
            "TV’s security fingerprint changed. Forget and pair the TV again before sending controls."
        case .missingPairingToken:
            "Pair TV before sending controls."
        case .missingWakeAddress:
            "TV is offline and its wake address is not saved. Enter the TV’s MAC address in Settings, then try Wake again."
        case let .offline(detail):
            if let detail, !detail.isEmpty {
                "TV is offline. Use Power to wake it, or turn it on once and press Refresh. \(detail)"
            } else {
                "TV is offline. Use Power to wake it, or turn it on once and press Refresh."
            }
        case .invalidManualEndpoint:
            "Enter a private LAN hostname or IP address."
        case .invalidMACAddress:
            "Enter a valid unicast TV MAC address."
        case .pairingCredentialsUnavailable:
            "Pairing credentials are unavailable. Pair the TV again."
        }
    }
}
