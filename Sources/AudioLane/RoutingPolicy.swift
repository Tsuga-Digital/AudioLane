import Foundation

/// Caps CoreAudio default-device writes to avoid infinite feedback loops if another app fights us.
struct DefaultWriteBudget: Equatable {
    private(set) var writes: [Date] = []
    private(set) var contended = false
    let maxWrites: Int
    let windowSeconds: TimeInterval

    init(maxWrites: Int = 3, windowSeconds: TimeInterval = 10) {
        self.maxWrites = maxWrites
        self.windowSeconds = windowSeconds
    }

    mutating func reserve(at now: Date) -> Bool {
        guard !contended else { return false }
        writes.removeAll { now.timeIntervalSince($0) > windowSeconds }
        guard writes.count < maxWrites else {
            contended = true
            return false
        }
        writes.append(now)
        return true
    }

    var remainingWrites: Int {
        max(0, maxWrites - writes.count)
    }
}

/// Invalidates stale asynchronous confirmation/retry tasks when topology or user settings change.
struct WorkGeneration: Equatable {
    private(set) var value = 0
    mutating func invalidate() { value += 1 }
    func contains(_ snapshot: Int) -> Bool { value == snapshot }
}

/// Pure, hardware-independent decision state machine for reconciling a single audio role.
struct SwitchDecision: Equatable {
    enum Action: Equatable {
        case unmanaged
        case waiting
        case contended
        case noCandidate
        case confirmed(String)
        case switchTo(String)
    }

    let action: Action
    let clearTemporary: Bool

    static func expired(temporary: String?, usable: Bool) -> Bool {
        temporary != nil && !usable
    }

    static func clearForManagementChange(wasManaged: Bool, isManaged: Bool) -> Bool {
        wasManaged != isManaged
    }

    static func clearForSleep(managed: Bool) -> Bool {
        !managed
    }

    static func decide(
        managed: Bool,
        temporary: String?,
        temporaryUsable: Bool,
        automatic: String?,
        current: String?,
        pending: Bool,
        contended: Bool
    ) -> SwitchDecision {
        let effective = temporaryUsable ? temporary : nil
        let expired = expired(temporary: temporary, usable: temporaryUsable)

        guard managed || effective != nil else {
            return SwitchDecision(action: .unmanaged, clearTemporary: expired)
        }
        if pending {
            return SwitchDecision(action: .waiting, clearTemporary: expired)
        }
        if contended {
            return SwitchDecision(action: .contended, clearTemporary: expired)
        }
        guard let target = effective ?? (managed ? automatic : nil) else {
            return SwitchDecision(action: .noCandidate, clearTemporary: expired)
        }
        if current == target {
            return SwitchDecision(
                action: .confirmed(target),
                clearTemporary: expired || (!managed && effective != nil)
            )
        }
        return SwitchDecision(action: .switchTo(target), clearTemporary: expired)
    }
}

/// Pure candidate selector using DeviceProfile roles and priorities.
enum SelectionPolicy {
    // CoreAudio identifies the changed property, but not the process that wrote it.
    static func followedOutput(previous: String?, current: String?, expected: String?,
                               devices: [LiveAudioDevice], config: AppConfig) -> LiveAudioDevice? {
        guard config.manageOutput, config.followMacOutputChanges == true,
              let current, current != (expected ?? previous),
              previous != nil else { return nil }

        return options(for: .output, devices: devices, profiles: config.profiles).first { $0.uid == current }
    }

    static func options(for role: AudioRole, devices: [LiveAudioDevice], profiles: [String: DeviceProfile]) -> [LiveAudioDevice] {
        func profile(_ device: LiveAudioDevice) -> DeviceProfile {
            profiles[device.uid] ?? defaultProfile(for: device)
        }

        func priority(_ device: LiveAudioDevice) -> Int {
            role == .input ? profile(device).inputPriority : profile(device).outputPriority
        }

        return devices.filter { device in
            device.usable(for: role) && profile(device).role.allows(role)
        }.sorted { lhs, rhs in
            let left = priority(lhs)
            let right = priority(rhs)
            if left != right { return left > right }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.uid < rhs.uid : order == .orderedAscending
        }
    }

    static func nextDevice(for role: AudioRole, current: String?, options: [LiveAudioDevice],
                           profiles: [String: DeviceProfile]) -> LiveAudioDevice? {
        let cycle = options.filter { device in
            (profiles[device.uid] ?? defaultProfile(for: device)).cycles(role)
        }

        guard let index = cycle.firstIndex(where: { $0.uid == current }) else { return cycle.first }
        guard cycle.count > 1 else { return nil }
        return cycle[(index + 1) % cycle.count]
    }

    static func bestCandidate(
        for role: AudioRole,
        devices: [LiveAudioDevice],
        profiles: [String: DeviceProfile],
        temporaryUID: String? = nil
    ) -> LiveAudioDevice? {
        if let temporaryUID,
           let temp = devices.first(where: { $0.uid == temporaryUID && $0.usable(for: role) }) {
            return temp
        }

        let eligible = devices.filter { device in
            guard device.usable(for: role) else { return false }
            let profile = profiles[device.uid] ?? defaultProfile(for: device)
            return profile.role.allows(role)
        }

        return eligible.max { lhs, rhs in
            let lp = profiles[lhs.uid] ?? defaultProfile(for: lhs)
            let rp = profiles[rhs.uid] ?? defaultProfile(for: rhs)
            let lScore = role == .input ? lp.inputPriority : lp.outputPriority
            let rScore = role == .input ? rp.inputPriority : rp.outputPriority
            if lScore != rScore { return lScore < rScore }

            if role == .input {
                if lhs.transport == .builtIn && rhs.transport != .builtIn { return false }
                if rhs.transport == .builtIn && lhs.transport != .builtIn { return true }
            }
            return lhs.name > rhs.name
        }
    }

    static func defaultProfile(for device: LiveAudioDevice) -> DeviceProfile {
        let role: DeviceRole
        let inPriority: Int
        let outPriority: Int

        // CoreAudio can publish the microphone before its matching playback endpoint.
        // Keep new split Bluetooth microphones opt-in regardless of arrival order.
        if device.uid.hasSuffix(":input"), !device.hasOutput,
           bluetoothAddress(uid: device.uid, transport: device.transport) != nil {
            role = .ignore
            inPriority = 0
            outPriority = 0
        } else if device.transport == .bluetooth && device.capability.allows(.output) {
            // Core AudioLane rule: default Bluetooth headphones to Output Only to prevent HFP quality/ANC drop.
            role = .outputOnly
            inPriority = 0
            outPriority = 80
        } else if device.transport == .builtIn {
            role = .both
            inPriority = 60
            outPriority = 50
        } else if device.hasInput && !device.hasOutput {
            role = .inputOnly
            inPriority = 70
            outPriority = 0
        } else if device.hasOutput && !device.hasInput {
            role = .outputOnly
            inPriority = 0
            outPriority = 60
        } else {
            role = .both
            inPriority = 50
            outPriority = 50
        }

        return DeviceProfile(
            uid: device.uid,
            displayName: device.name,
            transport: device.transport,
            role: role.restricted(to: device.capability),
            inputPriority: inPriority,
            outputPriority: outPriority,
            lastSeen: Date(),
            capability: device.capability
        )
    }
}
