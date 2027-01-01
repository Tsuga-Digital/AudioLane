import Foundation
import CoreAudio

enum AudioRole: String, Codable, CaseIterable, Identifiable {
    case input
    case output

    var id: String { rawValue }

    var title: String {
        switch self {
        case .input: return "Input"
        case .output: return "Output"
        }
    }
}

enum DeviceRole: String, Codable, CaseIterable, Identifiable {
    case both = "both"
    case outputOnly = "output_only"
    case inputOnly = "input_only"
    case ignore = "ignore"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .both: return "Input & Output"
        case .outputOnly: return "Output Only"
        case .inputOnly: return "Input Only"
        case .ignore: return "Ignore"
        }
    }

    var shortLabel: String {
        switch self {
        case .both: return "Both"
        case .outputOnly: return "Out Only"
        case .inputOnly: return "In Only"
        case .ignore: return "Ignored"
        }
    }

    init(input: Bool, output: Bool) {
        switch (input, output) {
        case (true, true): self = .both
        case (true, false): self = .inputOnly
        case (false, true): self = .outputOnly
        case (false, false): self = .ignore
        }
    }

    func restricted(to capability: DeviceRole) -> DeviceRole {
        DeviceRole(input: allows(.input) && capability.allows(.input),
                   output: allows(.output) && capability.allows(.output))
    }

    func allows(_ role: AudioRole) -> Bool {
        switch role {
        case .input: return self == .both || self == .inputOnly
        case .output: return self == .both || self == .outputOnly
        }
    }
}

enum MediaAction: String, Codable, CaseIterable, Identifiable {
    case none = "none"
    case duck = "duck"
    #if APP_STORE
    // Preserve other preferences if a direct-download configuration is imported.
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        let raw = try value.decode(String.self)
        if raw == "pause" { self = .none; return }
        guard let action = Self(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unknown media action")
        }
        self = action
    }
    #else
    case pause = "pause"
    #endif

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Do Nothing"
        case .duck: return "Lower Volume"
        #if !APP_STORE
        case .pause: return "Pause Music and Spotify"
        #endif
        }
    }
}

enum TransportKind: String, Codable {
    case builtIn = "Built-In"
    case bluetooth = "Bluetooth"
    case usb = "USB"
    case virtual = "Virtual"
    case aggregate = "Aggregate"
    case thunderbolt = "Thunderbolt"
    case other = "Other"

    static func from(raw: UInt32) -> TransportKind {
        switch raw {
        case kAudioDeviceTransportTypeBuiltIn: return .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return .bluetooth
        case kAudioDeviceTransportTypeUSB: return .usb
        case kAudioDeviceTransportTypeVirtual: return .virtual
        case kAudioDeviceTransportTypeAggregate: return .aggregate
        case kAudioDeviceTransportTypeThunderbolt: return .thunderbolt
        default: return .other
        }
    }

    var symbolName: String {
        switch self {
        case .builtIn: return "laptopcomputer"
        case .bluetooth: return "headphones"
        case .usb: return "cable.connector"
        case .virtual: return "waveform"
        case .aggregate: return "square.stack.3d.up"
        case .thunderbolt: return "bolt.horizontal"
        case .other: return "speaker.wave.2"
        }
    }
}

struct LiveAudioDevice: Identifiable, Equatable {
    let deviceID: AudioDeviceID
    let uid: String
    let name: String
    let inputChannels: Int
    let outputChannels: Int
    let isAlive: Bool
    let canDefaultInput: Bool
    let canDefaultOutput: Bool
    let transport: TransportKind
    let isInputRunning: Bool

    var id: String { uid }
    var hasInput: Bool { inputChannels > 0 }
    var hasOutput: Bool { outputChannels > 0 }

    var capability: DeviceRole {
        DeviceRole(input: hasInput && canDefaultInput, output: hasOutput && canDefaultOutput)
    }

    func usable(for role: AudioRole) -> Bool {
        guard isAlive, deviceID != 0 else { return false }
        switch role {
        case .input: return hasInput && canDefaultInput
        case .output: return hasOutput && canDefaultOutput
        }
    }
}

struct DeviceProfile: Codable, Identifiable, Equatable {
    let uid: String
    var displayName: String
    var transport: TransportKind
    var role: DeviceRole
    var inputPriority: Int
    var outputPriority: Int
    var lastSeen: Date

    var includeInCycle: Bool? = nil

    var includeInInputCycle: Bool? = nil

    func precedes(_ other: DeviceProfile, for direction: AudioRole) -> Bool {
        let left = direction == .input ? inputPriority : outputPriority
        let right = direction == .input ? other.inputPriority : other.outputPriority
        if left != right { return left > right }

        let order = displayName.localizedStandardCompare(other.displayName)
        return order == .orderedSame ? uid < other.uid : order == .orderedAscending
    }

    func cycles(_ role: AudioRole) -> Bool {
        (role == .input ? includeInInputCycle : includeInCycle) ?? (transport != .virtual && transport != .aggregate)
    }

    // Older saved profiles learn their hardware limits on the next connection.
    var capability: DeviceRole? = nil

    var id: String { uid }
}

struct AppConfig: Codable, Equatable {
    var manageInput: Bool = true
    var manageOutput: Bool = true
    var lockSystemOutput: Bool = true
    // Missing in profiles from before 0.5.0. Preserve automatic routing on upgrade.
    var followMacOutputChanges: Bool? = nil
    // Manual choices are independent of device priorities.
    var selectedOutputUID: String?
    var selectedInputUID: String?
    var mediaAction: MediaAction = .none
    var duckLevelPercent: Double = 25.0
    var resumeDelaySeconds: Double = 1.5
    var profiles: [String: DeviceProfile] = [:]

    var autoGuardEnabled: Bool {
        get { manageInput || manageOutput }
        set {
            manageInput = newValue
            manageOutput = newValue
        }
    }

    func isManaged(_ role: AudioRole) -> Bool {
        role == .input ? manageInput : manageOutput
    }

    mutating func setManaged(_ role: AudioRole, _ enabled: Bool) {
        if role == .input { manageInput = enabled } else { manageOutput = enabled }
    }

    #if APP_STORE
    // Leave the Mac's current audio routes alone until the user opts in.
    static let `default` = AppConfig(manageInput: false, manageOutput: false,
                                     lockSystemOutput: false, followMacOutputChanges: true)
    #else
    static let `default` = AppConfig()
    #endif
}

struct RouteLogEntry: Identifiable, Equatable {
    let id = UUID()
    let timestamp: Date
    let message: String
}

/// Only pair CoreAudio Bluetooth UIDs with a complete, matching hardware address.
func bluetoothAddress(uid: String, transport: TransportKind) -> String? {
    guard transport == .bluetooth,
          uid.range(of: #"^(?:[0-9a-fA-F]{2}-){5}[0-9a-fA-F]{2}:(input|output)$"#,
                    options: .regularExpression) != nil else { return nil }

    return uid.prefix(17).uppercased()
}

/// A physical device in the UI. Routing and priorities still use the individual UIDs.
struct DeviceGroup: Identifiable {
    let id: String
    let profiles: [DeviceProfile]
    let live: [LiveAudioDevice]

    var connected: Bool { !live.isEmpty }
    var name: String { live.first?.name ?? profiles[0].displayName }
    var transport: TransportKind { profiles[0].transport }

    func contains(_ uid: String?) -> Bool {
        profiles.contains { $0.uid == uid }
    }

    func endpoint(for direction: AudioRole) -> LiveAudioDevice? {
        live.first { $0.usable(for: direction) }
    }

    func profile(for direction: AudioRole) -> DeviceProfile? {
        if connected {
            guard let device = endpoint(for: direction) else { return nil }
            return profiles.first { $0.uid == device.uid }
        }

        return profiles.first { profile in
            if let capability = profile.capability { return capability.allows(direction) }
            if bluetoothAddress(uid: profile.uid, transport: profile.transport) != nil {
                return profile.uid.hasSuffix(":" + direction.rawValue)
            }
            return true
        }
    }

    var roles: [DeviceRole] {
        let capability = DeviceRole(input: profile(for: .input) != nil, output: profile(for: .output) != nil)
        return DeviceRole.allCases.filter { $0.restricted(to: capability) == $0 }
    }

    var role: DeviceRole {
        DeviceRole(input: profile(for: .input)?.role.allows(.input) == true,
                   output: profile(for: .output)?.role.allows(.output) == true)
    }

    func label(for choice: DeviceRole) -> String {
        if choice == .outputOnly && transport == .bluetooth && roles.contains(.both) {
            return "Output Only (Lock Hi-Fi)"
        }
        return choice.label
    }

    func applying(_ choice: DeviceRole) -> [DeviceProfile] {
        guard roles.contains(choice) else { return profiles }

        return profiles.map { profile in
            var updated = profile
            let input = choice.allows(.input) && self.profile(for: .input)?.uid == profile.uid
            let output = choice.allows(.output) && self.profile(for: .output)?.uid == profile.uid
            updated.role = DeviceRole(input: input, output: output)
            return updated
        }
    }

    static func make(profiles: [DeviceProfile], devices: [LiveAudioDevice]) -> [DeviceGroup] {
        let grouped = Dictionary(grouping: profiles) { profile in
            if let address = bluetoothAddress(uid: profile.uid, transport: profile.transport) {
                return "bt:" + address
            }
            return "uid:" + profile.uid
        }

        let active = devices.filter { $0.isAlive && $0.deviceID != 0 }
        return grouped.map { id, members in
            let endpoints = active.filter { device in members.contains { $0.uid == device.uid } }
            return DeviceGroup(id: id, profiles: members.sorted { $0.uid < $1.uid }, live: endpoints)
        }.sorted { lhs, rhs in
            if lhs.connected != rhs.connected { return lhs.connected }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }
}

/// Connection determines visibility. A saved rule only changes the row's action.
struct RouteMenuItem: Identifiable {
    let device: LiveAudioDevice
    let group: DeviceGroup
    let direction: AudioRole

    var id: String { device.uid }
    var excluded: Bool { !group.role.allows(direction) }

    func action(selected: Bool) -> String {
        if group.role == .ignore { return selected ? "Include" : "Use" }
        let endpoint = direction == .input ? "Mic" : "Output"
        return selected ? "Include \(endpoint)" : "Use \(endpoint)"
    }

    static func make(for role: AudioRole, groups: [DeviceGroup]) -> [Self] {
        // Keep the row in place when its rule or the macOS default changes.
        return groups.compactMap { group -> Self? in
            guard let device = group.endpoint(for: role) else { return nil }
            return Self(device: device, group: group, direction: role)
        }.sorted { lhs, rhs in
            guard let left = lhs.group.profile(for: role),
                  let right = rhs.group.profile(for: role) else { return lhs.id < rhs.id }

            return left.precedes(right, for: role)
        }
    }
}
