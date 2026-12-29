import Foundation

// Compile with the real routing engine and isolated device and persistence implementations.
final class ProfileStore {
    let warning: String? = nil
    let fileURL = URL(fileURLWithPath: "/dev/null")
    func load() -> AppConfig { .default }
    func save(_ config: AppConfig) throws {}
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
        engine.setFollowMacOutputChanges(true)
        audio.output = "speakers"
        audio.onDefaultDeviceChanged(true)
        audio.onDefaultDeviceChanged(false)
        try await Task.sleep(for: .milliseconds(400))
        assert(engine.currentOutputUID == "speakers" && engine.temporaryOutputUID == "speakers")
        assert(audio.writes == 0)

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
        engine.shortcuts.action?(.input)
        assert(audio.input == "usb" && audio.output == "speakers")
        try await Task.sleep(for: .milliseconds(550))
        assert(engine.currentInputUID == "usb" && engine.currentOutputUID == "speakers")
        engine.setCycleInclusion("builtin", for: .input, enabled: false)
        engine.shortcuts.action?(.input)
        assert(audio.input == "usb")
        print("PASS: Independent cycling, rapid changes, exclusions and read-back")
        print("PASS: Follow macOS, coalesced notifications, Resume Auto, disabling, disconnect and reconnect")
    }
}
