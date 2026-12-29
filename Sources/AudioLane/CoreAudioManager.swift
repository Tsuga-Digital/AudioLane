import Foundation
import AppKit
import CoreAudio
import AudioToolbox

struct AudioHALError: LocalizedError {
    let operation: String
    let status: OSStatus

    var errorDescription: String? {
        "\(operation) (CoreAudio error \(status))"
    }
}

private final class ListenerRegistry {
    private struct Entry {
        let objectID: AudioObjectID
        let address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }

    private var entries: [Entry] = []

    @discardableResult
    func add(
        objectID: AudioObjectID,
        address: AudioObjectPropertyAddress,
        queue: DispatchQueue = .main,
        handler: @escaping () -> Void
    ) -> OSStatus? {
        var addr = address
        guard AudioObjectHasProperty(objectID, &addr) else { return nil }
        let block: AudioObjectPropertyListenerBlock = { _, _ in handler() }
        let status = AudioObjectAddPropertyListenerBlock(objectID, &addr, queue, block)
        if status == noErr {
            entries.append(Entry(objectID: objectID, address: addr, block: block))
        }
        return status
    }

    func removeAll() {
        for entry in entries {
            var addr = entry.address
            AudioObjectRemovePropertyListenerBlock(entry.objectID, &addr, .main, entry.block)
        }
        entries.removeAll()
    }

    deinit {
        removeAll()
    }
}

final class CoreAudioManager: OutputVolumeControl {
    var onTopologyChanged: (() -> Void)?
    var onDefaultDeviceChanged: (_ outputChanged: Bool) -> Void = { _ in }
    var onInputRunningChanged: (() -> Void)?
    var onWillSleep: (() -> Void)?
    var onDidWake: (() -> Void)?
    var onListenerWarning: ((String) -> Void)?

    private let systemListeners = ListenerRegistry()
    private let deviceListeners = ListenerRegistry()
    private var workspaceTokens: [NSObjectProtocol] = []

    init() {
        installSystemListeners()
        installWorkspaceObservers()
    }

    deinit {
        systemListeners.removeAll()
        deviceListeners.removeAll()
        for token in workspaceTokens {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }

    // MARK: - Device Enumeration

    func allDevices() throws -> [LiveAudioDevice] {
        var address = makeAddress(kAudioHardwarePropertyDevices)
        var dataSize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize)
        guard status == noErr else {
            throw AudioHALError(operation: "Could not enumerate audio devices", status: status)
        }
        guard dataSize > 0 else { return [] }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &deviceIDs)
        guard status == noErr else {
            throw AudioHALError(operation: "Could not read audio device list", status: status)
        }

        let actualCount = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        return deviceIDs.prefix(actualCount).compactMap { buildDevice(id: $0) }
    }

    func buildDevice(id: AudioDeviceID) -> LiveAudioDevice? {
        guard let uid = stringProperty(id: id, selector: kAudioDevicePropertyDeviceUID),
              let name = stringProperty(id: id, selector: kAudioObjectPropertyName)
                ?? stringProperty(id: id, selector: kAudioDevicePropertyDeviceNameCFString) else {
            return nil
        }

        let inChannels = channelCount(id: id, scope: kAudioDevicePropertyScopeInput)
        let outChannels = channelCount(id: id, scope: kAudioDevicePropertyScopeOutput)
        guard inChannels > 0 || outChannels > 0 else { return nil }

        let isAlive = (uint32Property(id: id, selector: kAudioDevicePropertyDeviceIsAlive, scope: kAudioObjectPropertyScopeGlobal) ?? 1) != 0
        let canDefaultIn = inChannels > 0 && (uint32Property(id: id, selector: kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioDevicePropertyScopeInput) ?? 0) != 0
        let canDefaultOut = outChannels > 0 && (uint32Property(id: id, selector: kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioDevicePropertyScopeOutput) ?? 0) != 0
        let rawTransport = uint32Property(id: id, selector: kAudioDevicePropertyTransportType, scope: kAudioObjectPropertyScopeGlobal) ?? 0
        let running = inChannels > 0 && (uint32Property(id: id, selector: kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioDevicePropertyScopeInput) ?? 0) != 0

        return LiveAudioDevice(
            deviceID: id,
            uid: uid,
            name: name,
            inputChannels: inChannels,
            outputChannels: outChannels,
            isAlive: isAlive,
            canDefaultInput: canDefaultIn,
            canDefaultOutput: canDefaultOut,
            transport: TransportKind.from(raw: rawTransport),
            isInputRunning: running
        )
    }

    // MARK: - Default Devices

    func currentDefaultUID(for role: AudioRole) throws -> String? {
        let selector: AudioObjectPropertySelector = role == .input
            ? kAudioHardwarePropertyDefaultInputDevice
            : kAudioHardwarePropertyDefaultOutputDevice
        guard let deviceID = try readDefaultDeviceID(selector: selector) else { return nil }
        return stringProperty(id: deviceID, selector: kAudioDevicePropertyDeviceUID)
    }

    func currentSystemOutputUID() -> String? {
        guard let deviceID = try? readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultSystemOutputDevice) else {
            return nil
        }
        return stringProperty(id: deviceID, selector: kAudioDevicePropertyDeviceUID)
    }

    func setDefaultDevice(_ deviceID: AudioDeviceID, for role: AudioRole) throws {
        let selector: AudioObjectPropertySelector = role == .input
            ? kAudioHardwarePropertyDefaultInputDevice
            : kAudioHardwarePropertyDefaultOutputDevice
        try writeDefaultDeviceID(deviceID, selector: selector, label: role.title.lowercased())
    }

    @discardableResult
    func setDefaultSystemOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        (try? writeDefaultDeviceID(deviceID, selector: kAudioHardwarePropertyDefaultSystemOutputDevice, label: "system output")) != nil
    }

    // MARK: - Output Volume (Ducking)

    func volumeTarget() -> VolumeTarget? {
        guard let id = try? readDefaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice),
              let uid = stringProperty(id: id, selector: kAudioDevicePropertyDeviceUID) else { return nil }
        return VolumeTarget(id: id, uid: uid)
    }

    func volume(for target: VolumeTarget) -> Float? {
        let deviceID = target.id
        guard stringProperty(id: deviceID, selector: kAudioDevicePropertyDeviceUID) == target.uid else { return nil }
        var address = makeAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(deviceID, &address),
              AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume) == noErr else {
            return nil
        }
        return volume
    }

    @discardableResult
    func setVolume(_ volume: Float, for target: VolumeTarget) -> Bool {
        let deviceID = target.id
        guard stringProperty(id: deviceID, selector: kAudioDevicePropertyDeviceUID) == target.uid else { return false }
        var address = makeAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        var clamped = max(0.0, min(1.0, volume))
        let size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &clamped) == noErr
    }

    // MARK: - Listener Lifecycle

    func installSystemListeners() {
        systemListeners.removeAll()
        let systemID = AudioObjectID(kAudioObjectSystemObject)

        let topologyStatus = systemListeners.add(objectID: systemID, address: makeAddress(kAudioHardwarePropertyDevices)) { [weak self] in
            self?.onTopologyChanged?()
        }
        if let topologyStatus, topologyStatus != noErr {
            onListenerWarning?("Audio device notifications unavailable (\(topologyStatus)).")
        }

        let defaultSelectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultSystemOutputDevice
        ]
        for selector in defaultSelectors {
            let status = systemListeners.add(objectID: systemID, address: makeAddress(selector)) { [weak self] in
                self?.onDefaultDeviceChanged(selector == kAudioHardwarePropertyDefaultOutputDevice)
            }
            if let status, status != noErr {
                onListenerWarning?("Default route notifications unavailable (\(status)).")
            }
        }
    }

    func installDeviceListeners(for devices: [LiveAudioDevice]) {
        deviceListeners.removeAll()

        for device in devices {
            let id = device.deviceID
            var topologyAddresses: [AudioObjectPropertyAddress] = [
                makeAddress(kAudioObjectPropertyName),
                makeAddress(kAudioDevicePropertyDeviceUID),
                makeAddress(kAudioDevicePropertyDeviceIsAlive)
            ]

            for scope in [kAudioDevicePropertyScopeInput, kAudioDevicePropertyScopeOutput] {
                topologyAddresses.append(makeAddress(kAudioDevicePropertyStreams, scope: scope))
                topologyAddresses.append(makeAddress(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: scope))
                topologyAddresses.append(makeAddress(kAudioDevicePropertyDataSource, scope: scope))
                topologyAddresses.append(makeAddress(kAudioDevicePropertyDataSources, scope: scope))
                topologyAddresses.append(makeAddress(kAudioDevicePropertyJackIsConnected, scope: scope))
            }

            for address in topologyAddresses {
                _ = deviceListeners.add(objectID: id, address: address) { [weak self] in
                    self?.onTopologyChanged?()
                }
            }

            if device.hasInput {
                let micRunningAddr = makeAddress(
                    kAudioDevicePropertyDeviceIsRunningSomewhere,
                    scope: kAudioDevicePropertyScopeInput
                )
                _ = deviceListeners.add(objectID: id, address: micRunningAddr) { [weak self] in
                    self?.onInputRunningChanged?()
                }
            }
        }
    }

    func removeDeviceListeners() {
        deviceListeners.removeAll()
    }

    private func installWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        workspaceTokens.append(
            nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.onWillSleep?()
            }
        )
        workspaceTokens.append(
            nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.onDidWake?()
            }
        )
    }

    // MARK: - Low-level Safe CoreAudio Helpers

    private func makeAddress(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private func readDefaultDeviceID(selector: AudioObjectPropertySelector) throws -> AudioDeviceID? {
        var address = makeAddress(selector)
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)
        guard status == noErr else {
            throw AudioHALError(operation: "Could not read default device", status: status)
        }
        return deviceID == kAudioObjectUnknown ? nil : deviceID
    }

    private func writeDefaultDeviceID(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector, label: String) throws {
        var address = makeAddress(selector)
        var id = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, size, &id)
        guard status == noErr else {
            throw AudioHALError(operation: "Could not set default \(label)", status: status)
        }
    }

    /// Properly balances CoreAudio's +1 retained CFStringRef using Unmanaged<CFString>.
    private func stringProperty(id: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = makeAddress(selector)
        guard AudioObjectHasProperty(id, &address) else { return nil }
        var result: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &result) { ptr in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, ptr)
        }
        guard status == noErr else { return nil }
        return result?.takeRetainedValue() as String?
    }

    private func uint32Property(id: AudioDeviceID, selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> UInt32? {
        var address = makeAddress(selector, scope: scope)
        guard AudioObjectHasProperty(id, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value
    }

    private func channelCount(id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = makeAddress(kAudioDevicePropertyStreamConfiguration, scope: scope)
        var dataSize: UInt32 = 0
        guard AudioObjectHasProperty(id, &address),
              AudioObjectGetPropertyDataSize(id, &address, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return 0
        }

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(dataSize), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { buffer.deallocate() }

        guard AudioObjectGetPropertyData(id, &address, 0, nil, &dataSize, buffer) == noErr else {
            return 0
        }

        let audioBufferList = buffer.assumingMemoryBound(to: AudioBufferList.self)
        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}
