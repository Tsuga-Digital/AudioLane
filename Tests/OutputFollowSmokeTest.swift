import Foundation

// Compile with the real routing engine and isolated device and persistence implementations.
final class ProfileStore {
    let warning: String? = nil
    let fileURL = URL(fileURLWithPath: "/dev/null")
    static var saved = AppConfig.default
    func load() -> AppConfig { Self.saved }
    func save(_ config: AppConfig) throws { Self.saved = config }
}

final class RouteShortcuts {
    var action: ((AudioRole) -> Void)?
}

final class CoreAudioManager: OutputVolumeControl {
    var onTopologyChanged: (() -> Void)?
    var onDefaultDeviceChanged: (Bool) -> Void = { _ in }
    var onInputRunningChanged: (() -> Void)?
    var onWillSleep: (() -> Void)?
    var onDidWake: (() -> Void)?
    var onListenerWarning: ((String) -> Void)?

    var devices = [
        LiveAudioDevice(deviceID: 1, uid: "speakers", name: "Speakers", inputChannels: 0, outputChannels: 2,
                        isAlive: true, canDefaultInput: false, canDefaultOutput: true, transport: .builtIn, isInputRunning: false),
        LiveAudioDevice(deviceID: 2, uid: "headphones", name: "Headphones", inputChannels: 0, outputChannels: 2,
                        isAlive: true, canDefaultInput: false, canDefaultOutput: true, transport: .bluetooth, isInputRunning: false)
    ]
    var output = "headphones"
    var input: String?
    var writes = 0

    func allDevices() throws -> [LiveAudioDevice] { devices }
    func currentDefaultUID(for role: AudioRole) throws -> String? { role == .output ? output : input }
    func setDefaultDevice(_ id: UInt32, for role: AudioRole) throws {
        if role == .input {
            input = devices.first { $0.deviceID == id }!.uid
            onDefaultDeviceChanged(false)
            return
        }
        writes += 1
        output = devices.first { $0.deviceID == id }!.uid
        onDefaultDeviceChanged(true)
    }
    func currentSystemOutputUID() -> String? { output }
    func setDefaultSystemOutputDevice(_ id: UInt32) -> Bool { true }
    func installDeviceListeners(for devices: [LiveAudioDevice]) {}
    func installSystemListeners() {}
    func removeDeviceListeners() {}
    func volumeTarget() -> VolumeTarget? { nil }
    func volume(for target: VolumeTarget) -> Float? { nil }
    func setVolume(_ volume: Float, for target: VolumeTarget) -> Bool { false }
}

@main
struct OutputFollowSmokeTest {
    @MainActor static func main() async throws {
        let engine = RoutingEngine()
        let audio = engine.audio
        #if APP_STORE
        precondition(!engine.config.autoGuardEnabled && !engine.config.lockSystemOutput)
        precondition(engine.config.followMacOutputChanges == true)
        audio.output = "speakers"
        audio.onDefaultDeviceChanged(true)
        try await Task.sleep(for: .milliseconds(400))
        precondition(audio.output == "speakers" && audio.writes == 0)
        audio.output = "headphones"
        engine.setAutoGuard(true)
        #endif

        engine.setFollowMacOutputChanges(true)
        audio.output = "speakers"
        audio.onDefaultDeviceChanged(true)
        audio.onDefaultDeviceChanged(false)
        try await Task.sleep(for: .milliseconds(400))
        assert(engine.currentOutputUID == "speakers" && engine.temporaryOutputUID == "speakers")
        assert(audio.writes == 0 && ProfileStore.saved.selectedOutputUID == nil)

        engine.resumeAutomatic(.output)
        try await Task.sleep(for: .milliseconds(550))
        assert(audio.output == "headphones" && engine.temporaryOutputUID == nil)

        audio.output = "speakers"
        audio.onDefaultDeviceChanged(true)
        try await Task.sleep(for: .milliseconds(400))
        engine.setFollowMacOutputChanges(false)
        try await Task.sleep(for: .milliseconds(550))
        assert(audio.output == "headphones" && engine.temporaryOutputUID == nil)

        engine.setFollowMacOutputChanges(true)
        let headset = audio.devices.removeLast()
        audio.output = "speakers"
        audio.onDefaultDeviceChanged(true)
        audio.onTopologyChanged?()
        try await Task.sleep(for: .milliseconds(400))
        assert(engine.currentOutputUID == "speakers" && engine.temporaryOutputUID == nil)
        audio.devices.append(headset)
        audio.onTopologyChanged?()
        try await Task.sleep(for: .milliseconds(650))
        assert(audio.output == "headphones" && engine.temporaryOutputUID == nil)
        audio.devices += [
            LiveAudioDevice(deviceID: 3, uid: "builtin", name: "Mic", inputChannels: 1, outputChannels: 0,
                            isAlive: true, canDefaultInput: true, canDefaultOutput: false, transport: .builtIn, isInputRunning: false),
            LiveAudioDevice(deviceID: 4, uid: "usb", name: "USB", inputChannels: 1, outputChannels: 0,
                            isAlive: true, canDefaultInput: true, canDefaultOutput: false, transport: .usb, isInputRunning: false)
        ]
        audio.input = "usb"
        engine.retry()
        engine.shortcuts.action?(.input)
        assert(audio.input == "builtin" && audio.output == "headphones")
        engine.shortcuts.action?(.output)
        assert(audio.input == "builtin" && audio.output == "speakers")
        assert(ProfileStore.saved.selectedOutputUID == nil) // Still awaiting read-back.
        engine.shortcuts.action?(.input)
        assert(audio.input == "usb" && audio.output == "speakers")
        try await Task.sleep(for: .milliseconds(550))
        assert(engine.currentInputUID == "usb" && engine.currentOutputUID == "speakers")
        engine.setCycleInclusion("builtin", for: .input, enabled: false)
        engine.shortcuts.action?(.input)
        assert(audio.input == "usb")
        // Direct clicks may select a device excluded from the cycle.
        let builtin = engine.options(for: .input).first { $0.uid == "builtin" }!
        engine.selectDevice(.input, device: builtin)
        try await Task.sleep(for: .milliseconds(550))
        assert(audio.input == "builtin" && audio.output == "speakers")
        assert(ProfileStore.saved.selectedInputUID == "builtin")
        assert(ProfileStore.saved.selectedOutputUID == "speakers")
        assert(engine.routeNotices.isEmpty)

        // A device from the wrong section must never replace the output.
        engine.selectDevice(.output, device: builtin)
        assert(audio.output == "speakers" && engine.routeNotices[.output] != nil)
        let restored = RoutingEngine()
        try await Task.sleep(for: .milliseconds(550))
        assert(restored.audio.output == "speakers")
        assert(restored.config.selectedOutputUID == "speakers")
        assert(restored.config.selectedInputUID == nil) // Absent on relaunch.
        restored.resumeAutomatic(.output)
        try await Task.sleep(for: .milliseconds(550))
        assert(restored.audio.output == "headphones" && ProfileStore.saved.selectedOutputUID == nil)

        // The single header switch controls both roles, including after restart.
        restored.setAutoGuard(false)
        assert(!restored.config.autoGuardEnabled)
        assert(!ProfileStore.saved.manageInput && !ProfileStore.saved.manageOutput)
        restored.selectDevice(.output, device: restored.audio.devices[0])
        try await Task.sleep(for: .milliseconds(550))
        assert(restored.audio.output == "speakers" && ProfileStore.saved.selectedOutputUID == nil)
        assert(restored.temporaryOutputUID == nil && restored.routeNotices.isEmpty)
        restored.setAutoGuard(true)
        assert(restored.config.autoGuardEnabled)
        assert(ProfileStore.saved.manageInput && ProfileStore.saved.manageOutput)
        assert(restored.audio.output == "headphones")
        try await checkHeadsetControls()
        print("PASS: Automatic switching toggle controls both roles and restores priorities")
        print("PASS: Direct selection, eligible roles, relaunch, disconnect and manual switching")
        print("PASS: Independent cycling, rapid changes, exclusions and read-back")
        print("PASS: Follow macOS, coalesced notifications, Resume Auto, disabling, disconnect and reconnect")
    }

    @MainActor private static func checkHeadsetControls() async throws {
        ProfileStore.saved = AppConfig()
        let engine = RoutingEngine()
        let audio = engine.audio
        let headsetMic = "00-11-22-33-44-55:input"
        let headsetOut = "00-11-22-33-44-55:output"
        let speakers = audio.devices[0]

        // One Bluetooth headset can have two Core Audio endpoints.
        audio.devices = [
            speakers,
            LiveAudioDevice(deviceID: 2, uid: headsetOut, name: "Headset", inputChannels: 0, outputChannels: 2,
                            isAlive: true, canDefaultInput: false, canDefaultOutput: true, transport: .bluetooth, isInputRunning: false),
            LiveAudioDevice(deviceID: 3, uid: headsetMic, name: "Headset", inputChannels: 1, outputChannels: 0,
                            isAlive: true, canDefaultInput: true, canDefaultOutput: false, transport: .bluetooth, isInputRunning: false),
            LiveAudioDevice(deviceID: 4, uid: "builtin", name: "Mic", inputChannels: 1, outputChannels: 0,
                            isAlive: true, canDefaultInput: true, canDefaultOutput: false, transport: .builtIn, isInputRunning: false)
        ]
        audio.input = "builtin"
        audio.output = headsetOut
        engine.retry()

        let headset = engine.deviceGroups.first { $0.contains(headsetOut) }!
        let builtIn = engine.deviceGroups.first { $0.contains(speakers.uid) }!

        func menu(_ role: AudioRole) -> [RouteMenuItem] {
            RouteMenuItem.make(for: role, groups: engine.deviceGroups)
        }

        assert(headset.contains(headsetMic) && headset.role == .outputOnly)
        assert(headset.roles.contains(.both) && !builtIn.roles.contains(.both))
        assert(engine.options(for: .input).map(\.uid) == ["builtin"])
        assert(menu(.input).map(\.id) == ["builtin", headsetMic])
        assert(menu(.input).filter(\.excluded).map(\.id) == [headsetMic])
        assert(menu(.output).map(\.id) == engine.options(for: .output).map(\.uid))
        assert(engine.nextDevice(for: .input, current: "builtin") == nil)

        // A change in macOS moves only the checkmark, even when the headset mic
        // is excluded from automatic switching and has a higher saved priority.
        engine.updatePriority(for: headsetMic, inputPriority: 70)
        assert(SelectionPolicy.bestCandidate(for: .input, devices: audio.devices,
                                             profiles: engine.config.profiles)?.uid == "builtin")
        engine.setManaged(.input, false)
        for uid in [headsetMic, "builtin"] {
            audio.input = uid
            audio.onDefaultDeviceChanged(false)
            try await Task.sleep(for: .milliseconds(400))
            assert(engine.currentInputUID == uid)
            assert(menu(.input).map(\.id) == [headsetMic, "builtin"])
            assert(menu(.input).first?.excluded == true)
            assert(engine.config.profiles[headsetMic]?.role == .ignore)
        }
        engine.setManaged(.input, true)

        engine.useEndpoint(.input, in: builtIn)
        assert(audio.input == "builtin")
        engine.useEndpoint(.input, in: headset)
        try await Task.sleep(for: .milliseconds(550))
        assert(engine.currentInputUID == headsetMic && engine.currentOutputUID == headsetOut)
        assert(engine.config.selectedInputUID == headsetMic && audio.writes == 0)
        assert(engine.deviceGroups.first { $0.contains(headsetOut) }?.role == .both)
        assert(menu(.input).map(\.id) == [headsetMic, "builtin"])
        assert(!menu(.input).contains(where: \.excluded))
        assert(engine.nextDevice(for: .input, current: headsetMic)?.uid == "builtin")

        engine.updateRole(for: headset, role: .outputOnly)
        try await Task.sleep(for: .milliseconds(550))
        assert(engine.currentInputUID == "builtin" && engine.currentOutputUID == headsetOut)
        assert(engine.config.selectedInputUID == nil && audio.writes == 0)
        assert(menu(.input).first?.excluded == true)

        // In manual mode macOS can keep using a headset that AudioLane ignores.
        // Restoring Output Only makes the mic available for explicit use again.
        engine.setAutoGuard(false)
        engine.updateRole(for: headset, role: .ignore)
        assert(engine.currentOutputUID == headsetOut && audio.writes == 0)
        assert(menu(.input).map(\.id) == [headsetMic, "builtin"])
        assert(menu(.output).filter { $0.id == headsetOut }.count == 1)
        assert(engine.options(for: .output).allSatisfy { $0.uid != headsetOut })

        audio.output = speakers.uid
        engine.retry()
        let ignoredRow = menu(.output).first { $0.id == headsetOut }!
        assert(ignoredRow.group.role == .ignore)
        assert(engine.nextDevice(for: .output, current: speakers.uid) == nil)

        engine.useEndpoint(.output, in: ignoredRow.group)
        try await Task.sleep(for: .milliseconds(550))
        assert(engine.currentOutputUID == headsetOut && engine.currentInputUID == "builtin")
        assert(engine.config.profiles[headsetMic]?.role == .ignore)

        let micRow = menu(.input).first { $0.excluded }!
        engine.useEndpoint(.input, in: micRow.group)
        try await Task.sleep(for: .milliseconds(550))
        assert(engine.currentInputUID == headsetMic && engine.currentOutputUID == headsetOut)
        assert(audio.writes == 1 && !engine.config.autoGuardEnabled)
        assert(engine.config.selectedInputUID == nil)
        assert(menu(.input).filter { $0.id == headsetMic }.count == 1)

        audio.input = "builtin"
        engine.updateRole(for: headset, role: .outputOnly)

        // An open menu must not re-enable a microphone that disconnected.
        audio.devices.removeAll { $0.uid == headsetMic }
        engine.retry()
        assert(menu(.input).map(\.id) == ["builtin"])
        engine.useEndpoint(.input, in: headset)
        assert(audio.input == "builtin" && engine.config.profiles[headsetMic]?.role == .ignore)
        print("PASS: Headset microphone visibility, activation, output preservation, fallback and stale menu safety")
    }
}
