import Foundation
import CoreAudio
import Combine
import AppKit

@MainActor
final class RoutingEngine: ObservableObject {
    @Published private(set) var storageWarning: String?
    @Published var config: AppConfig
    @Published private(set) var liveDevices: [LiveAudioDevice] = []
    @Published private(set) var currentInputUID: String?
    @Published private(set) var currentOutputUID: String?
    @Published private(set) var currentSystemOutputUID: String?
    @Published private(set) var temporaryInputUID: String?
    @Published private(set) var temporaryOutputUID: String?
    @Published private(set) var routeNotices: [AudioRole: String] = [:]
    @Published private(set) var inputStatus: String = "Starting…"
    @Published private(set) var outputStatus: String = "Starting…"
    @Published private(set) var isAnyMicRunning: Bool = false
    @Published private(set) var logs: [RouteLogEntry] = []

    let shortcuts = RouteShortcuts()
    func options(for role: AudioRole) -> [LiveAudioDevice] {
        SelectionPolicy.options(for: role, devices: liveDevices, profiles: config.profiles)
    }

    let audio = CoreAudioManager()
    private let store = ProfileStore()
    private var terminationObserver: AnyCancellable?
    private lazy var media = MediaController(audio: audio)

    private struct RoleState {
        var generation = WorkGeneration()
        var task: Task<Void, Never>?
        var budget = DefaultWriteBudget()
    }

    private var inputState = RoleState()
    private var outputState = RoleState()
    private var refreshTask: Task<Void, Never>?
    private var topologyPending = false
    private var outputChangePending = false
    private var expectedOutputUID: String?
    private var followingMacOutput = false
    private var refreshFailures = 0
    private var sleeping = false
    private var listenerWarning: String?
    private var lastKnownConnectedUIDs: Set<String> = []

    var configFilePath: String { store.fileURL.path }

    var currentInputDevice: LiveAudioDevice? {
        liveDevices.first { $0.uid == currentInputUID }
    }

    var currentOutputDevice: LiveAudioDevice? {
        liveDevices.first { $0.uid == currentOutputUID }
    }

    var deviceGroups: [DeviceGroup] {
        DeviceGroup.make(profiles: Array(config.profiles.values), devices: liveDevices)
    }

    init() {
        self.config = store.load()
        storageWarning = store.warning
        if config.manageInput { temporaryInputUID = config.selectedInputUID }
        if config.manageOutput { temporaryOutputUID = config.selectedOutputUID }

        terminationObserver = NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.media.restoreVolume { _ in } }

        shortcuts.action = { [weak self] role in self?.cycle(role) }

        audio.onTopologyChanged = { [weak self] in
            Task { @MainActor in
                self?.scheduleRefresh(topologyChanged: true)
            }
        }
        audio.onDefaultDeviceChanged = { [weak self] outputChanged in
            Task { @MainActor in
                guard let self, !self.sleeping else { return }
                if outputChanged { self.outputChangePending = true }
                self.scheduleRefresh(topologyChanged: false)
            }
        }
        audio.onInputRunningChanged = { [weak self] in
            Task { @MainActor in
                self?.refreshMicActivity()
            }
        }
        audio.onWillSleep = { [weak self] in
            Task { @MainActor in
                self?.handleSleep()
            }
        }
        audio.onDidWake = { [weak self] in
            Task { @MainActor in
                self?.handleWake()
            }
        }
        audio.onListenerWarning = { [weak self] warning in
            Task { @MainActor in
                self?.listenerWarning = warning
                self?.appendLog("Warning: \(warning)")
            }
        }

        appendLog("Launched AudioLane")
        refresh(topologyChanged: true)
    }

    // MARK: - Accessors

    func currentUID(for role: AudioRole) -> String? {
        role == .input ? currentInputUID : currentOutputUID
    }

    func temporaryUID(for role: AudioRole) -> String? {
        role == .input ? temporaryInputUID : temporaryOutputUID
    }

    func status(for role: AudioRole) -> String {
        role == .input ? inputStatus : outputStatus
    }

    func isContended(for role: AudioRole) -> Bool {
        roleState(role).budget.contended
    }

    func displayName(for uid: String?) -> String {
        guard let uid else { return "None" }
        return liveDevices.first { $0.uid == uid }?.name
            ?? config.profiles[uid]?.displayName
            ?? uid
    }

    // MARK: - User Actions

    func setAutoGuard(_ enabled: Bool) {
        setManaged(.input, enabled)
        setManaged(.output, enabled)
    }

    func setManaged(_ role: AudioRole, _ enabled: Bool) {
        let wasManaged = config.isManaged(role)
        guard wasManaged != enabled else { return }
        config.setManaged(role, enabled)
        if SwitchDecision.clearForManagementChange(wasManaged: wasManaged, isManaged: enabled) {
            setTemporary(role, nil)
        }
        persistConfig()
        appendLog("\(role.title) auto-guard \(enabled ? "enabled" : "paused")")
        reset(role)
        reconcile(role)
    }

    // The explicit shortcut enables one endpoint without disabling the other.
    // Apply the selection before reconciliation to avoid routing through a third device.
    func useEndpoint(_ direction: AudioRole, in group: DeviceGroup) {
        guard !sleeping, !topologyPending,
              let current = deviceGroups.first(where: { $0.id == group.id }),
              let endpoint = current.endpoint(for: direction) else { return }

        if current.role.allows(direction) {
            selectDevice(direction, device: endpoint)
            return
        }

        let role = DeviceRole(input: direction == .input || current.role.allows(.input),
                              output: direction == .output || current.role.allows(.output))
        updateRole(for: current, role: role, selecting: direction)
    }

    func updateRole(for group: DeviceGroup, role: DeviceRole, selecting direction: AudioRole? = nil) {
        guard let current = deviceGroups.first(where: { $0.id == group.id }),
              current.roles.contains(role) else { return }

        for profile in current.applying(role) {
            config.profiles[profile.uid] = profile
        }

        if current.contains(temporaryInputUID), !role.allows(.input) {
            setTemporary(.input, nil)
        }
        if current.contains(temporaryOutputUID), !role.allows(.output) {
            setTemporary(.output, nil)
        }

        if let direction, role.allows(direction), let endpoint = current.endpoint(for: direction) {
            setTemporary(direction, endpoint.uid)
        }

        persistConfig()
        appendLog("Set \(current.name) → \(current.label(for: role))")
        reset(.input)
        reset(.output)
        reconcileAll()
    }

    func updatePriority(for uid: String, inputPriority: Int? = nil, outputPriority: Int? = nil) {
        guard var profile = config.profiles[uid] else { return }
        if let inputPriority { profile.inputPriority = inputPriority }
        if let outputPriority { profile.outputPriority = outputPriority }
        config.profiles[uid] = profile
        persistConfig()
        if inputPriority != nil {
            reset(.input)
            reconcile(.input)
        }
        if outputPriority != nil {
            reset(.output)
            reconcile(.output)
        }
    }

    func removeSavedProfile(_ group: DeviceGroup) {
        guard let current = deviceGroups.first(where: { $0.id == group.id }),
              !current.connected else { return }

        for profile in current.profiles {
            config.profiles.removeValue(forKey: profile.uid)
        }
        if current.contains(temporaryInputUID) { setTemporary(.input, nil) }
        if current.contains(temporaryOutputUID) { setTemporary(.output, nil) }

        persistConfig()
        appendLog("Forgot profile for \(current.name)")
        reset(.input)
        reset(.output)
        reconcileAll()
    }

    func setCycleInclusion(_ uid: String, for role: AudioRole, enabled: Bool) {
        if role == .input {
            config.profiles[uid]?.includeInInputCycle = enabled
        } else {
            config.profiles[uid]?.includeInCycle = enabled
        }
        persistConfig()
    }

    func nextDevice(for role: AudioRole, current: String?) -> LiveAudioDevice? {
        let pending = roleState(role).task == nil ? nil : temporaryUID(for: role)
        return SelectionPolicy.nextDevice(for: role, current: pending ?? current,
                                          options: options(for: role), profiles: config.profiles)
    }

    func cycle(_ role: AudioRole) {
        guard !sleeping, !topologyPending else { return }

        do {
            let current = try audio.currentDefaultUID(for: role)
            guard let next = nextDevice(for: role, current: current) else { return }
            selectDevice(role, device: next)
        } catch {
            setStatus(role, "Could not read \(role.title.lowercased()): \(error.localizedDescription)", error: true)
        }
    }

    func selectDevice(_ role: AudioRole, device: LiveAudioDevice) {
        guard !sleeping, !topologyPending else {
            setStatus(role, "Waiting for audio devices to settle…")
            return
        }
        guard options(for: role).contains(where: { $0.uid == device.uid }) else {
            setStatus(role, "\(device.name) cannot be used as default \(role.title.lowercased()).", error: true)
            return
        }
        setTemporary(role, device.uid)
        appendLog("Selected \(role.title.lowercased()) → \(device.name)")
        reset(role)
        reconcile(role)
    }

    func resumeAutomatic(_ role: AudioRole) {
        guard temporaryUID(for: role) != nil else { return }
        setTemporary(role, nil)
        appendLog("Resumed automatic \(role.title.lowercased()) routing")
        reset(role)
        reconcile(role)
    }

    func retry(_ role: AudioRole? = nil) {
        listenerWarning = nil
        audio.installSystemListeners()
        refreshFailures = 0
        if let role {
            reset(role)
        } else {
            reset(.input)
            reset(.output)
        }
        refresh(topologyChanged: true)
    }

    func setFollowMacOutputChanges(_ enabled: Bool) {
        config.followMacOutputChanges = enabled
        persistConfig()
        if !enabled && followingMacOutput { resumeAutomatic(.output) }
    }

    func setLockSystemOutput(_ enabled: Bool) {
        config.lockSystemOutput = enabled
        persistConfig()
        if enabled {
            alignSystemOutputIfNeeded()
        }
    }

    func setMediaAction(_ action: MediaAction) {
        guard config.mediaAction != action else { return }
        media.restoreIfNeeded { [weak self] msg in self?.appendLog(msg) }
        config.mediaAction = action
        persistConfig()
        refreshMicActivity()
    }

    func setDuckLevel(_ percent: Double) {
        config.duckLevelPercent = percent
        persistConfig()
    }

    func setResumeDelay(_ seconds: Double) {
        config.resumeDelaySeconds = seconds
        persistConfig()
    }

    func clearLogs() {
        logs.removeAll()
    }

    // MARK: - Topology Refresh & Sleep/Wake

    private func scheduleRefresh(topologyChanged: Bool) {
        guard !sleeping else { return }
        if topologyChanged {
            invalidate(.input)
            invalidate(.output)
        }
        topologyPending = topologyPending || topologyChanged
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: 220_000_000) } catch { return }
            guard let self, !Task.isCancelled, !self.sleeping else { return }
            let topology = self.topologyPending
            self.refresh(topologyChanged: topology)
        }
    }

    private func refresh(topologyChanged: Bool) {
        guard !sleeping else { return }
        do {
            let devices = try audio.allDevices()
            refreshFailures = 0
            topologyPending = false

            let newUIDs = Set(devices.map(\.uid))
            if !lastKnownConnectedUIDs.isEmpty {
                let added = newUIDs.subtracting(lastKnownConnectedUIDs)
                for uid in added {
                    if let d = devices.first(where: { $0.uid == uid }) {
                        appendLog("Connected: \(d.name) (\(d.transport.rawValue))")
                    }
                }
                let removed = lastKnownConnectedUIDs.subtracting(newUIDs)
                for uid in removed {
                    let name = config.profiles[uid]?.displayName ?? uid
                    appendLog("Disconnected: \(name)")
                }
            }
            lastKnownConnectedUIDs = newUIDs

            var configChanged = false
            for device in devices {
                if var existing = config.profiles[device.uid] {
                    if existing.displayName != device.name || existing.transport != device.transport {
                        existing.displayName = device.name
                        existing.transport = device.transport
                        configChanged = true
                    }
                    if device.isAlive && existing.capability != device.capability {
                        existing.capability = device.capability
                        configChanged = true
                    }
                    existing.lastSeen = Date()
                    config.profiles[device.uid] = existing
                } else {
                    let created = SelectionPolicy.defaultProfile(for: device)
                    config.profiles[device.uid] = created
                    configChanged = true
                    appendLog("New device saved: \(device.name) → \(created.role.shortLabel)")
                }
            }
            if configChanged {
                persistConfig()
            }

            let previousOutputs = Set(liveDevices.filter { $0.usable(for: .output) }.map(\.uid))
            let newOutputs = Set(devices.filter { $0.usable(for: .output) }.map(\.uid))
            let observeOutput = outputChangePending && previousOutputs == newOutputs
            outputChangePending = false

            let devicesChanged = liveDevices != devices
            liveDevices = devices

            if topologyChanged {
                audio.installDeviceListeners(for: devices)
                if devicesChanged {
                    if temporaryInputUID == nil { reset(.input) }
                    if temporaryOutputUID == nil { reset(.output) }
                }
            }

            currentSystemOutputUID = audio.currentSystemOutputUID()
            refreshMicActivity()
            reconcile(.input)
            reconcile(.output, observeOutput: observeOutput)
        } catch {
            invalidate(.input)
            invalidate(.output)
            topologyPending = true
            setStatus(.input, "Refresh failed: \(error.localizedDescription)", error: true)
            setStatus(.output, "Refresh failed: \(error.localizedDescription)", error: true)
            refreshFailures += 1
            if refreshFailures <= 2 {
                scheduleRefresh(topologyChanged: true)
            }
        }
    }

    private func handleSleep() {
        sleeping = true
        outputChangePending = false
        expectedOutputUID = nil
        refreshTask?.cancel()
        topologyPending = false
        if SwitchDecision.clearForSleep(managed: config.manageInput) { temporaryInputUID = nil }
        if SwitchDecision.clearForSleep(managed: config.manageOutput) { temporaryOutputUID = nil }
        reset(.input)
        reset(.output)
        audio.removeDeviceListeners()
        media.restoreIfNeeded { [weak self] msg in
            self?.appendLog(msg)
        }
        setStatus(.input, "Paused while Mac sleeps.")
        setStatus(.output, "Paused while Mac sleeps.")
        appendLog("Mac entering sleep — paused listeners")
    }

    private func handleWake() {
        sleeping = false
        refreshFailures = 0
        appendLog("Mac woke — restoring listeners & routes")
        audio.installSystemListeners()
        scheduleRefresh(topologyChanged: true)
    }

    // MARK: - Reconciliation State Machine

    private func reconcileAll() {
        reconcile(.input)
        reconcile(.output)
    }

    private func reconcile(_ role: AudioRole, observeOutput: Bool = false) {
        guard !sleeping, !topologyPending else { return }

        var temporary = temporaryUID(for: role)
        let managed = config.isManaged(role)
        let temporaryUsable = temporary.map { uid in
            options(for: role).contains { $0.uid == uid }
        } ?? false

        if SwitchDecision.expired(temporary: temporary, usable: temporaryUsable) {
            setTemporary(role, nil)
            temporary = nil
            appendLog("Selected \(role.title.lowercased()) is unavailable")
            if managed { reset(role) } else { invalidate(role) }
        }

        let current: String?
        do {
            current = try audio.currentDefaultUID(for: role)
            if role == .output, observeOutput,
               let chosen = SelectionPolicy.followedOutput(previous: currentOutputUID, current: current,
                                                            expected: expectedOutputUID, devices: liveDevices, config: config) {
                reset(.output)
                temporary = chosen.uid
                // Native changes replace any saved in-app choice, but follow the Mac
                // only for this session, as controlled by Follow macOS output changes.
                setTemporary(.output, nil)
                temporaryOutputUID = chosen.uid
                followingMacOutput = true
                appendLog("Following macOS output → \(chosen.name)")
            }
            if role == .output && (observeOutput || outputState.task == nil) {
                expectedOutputUID = nil
            }
            setCurrent(role, current)
        } catch {
            setCurrent(role, nil)
            invalidate(role)
            if !managed { setTemporary(role, nil) }
            setStatus(role, "Could not read default: \(error.localizedDescription)", error: true)
            return
        }

        let automatic = managed
            ? SelectionPolicy.bestCandidate(for: role, devices: liveDevices, profiles: config.profiles)?.uid
            : nil

        let decision = SwitchDecision.decide(
            managed: managed,
            temporary: temporary,
            temporaryUsable: temporary != nil,
            automatic: automatic,
            current: current,
            pending: roleState(role).task != nil,
            contended: roleState(role).budget.contended
        )

        if decision.clearTemporary {
            setTemporary(role, nil)
        }

        let targetUID: String
        switch decision.action {
        case .unmanaged:
            setStatus(role, "Manual switching")
            return
        case .waiting:
            return
        case .contended:
            if !managed { setTemporary(role, nil) }
            setStatus(role, "Contended by another app — click Retry", error: true)
            return
        case .noCandidate:
            setStatus(role, "No eligible \(role.title.lowercased()) device")
            return
        case .confirmed(let uid):
            saveConfirmedSelection(role, uid: uid)
            let name = displayName(for: uid)
            setStatus(role, !managed ? "Manual: \(name)" : (temporary == nil ? "Guarded: \(name)" : "Selected: \(name)"))
            if role == .output {
                alignSystemOutputIfNeeded()
            }
            return
        case .switchTo(let uid):
            targetUID = uid
        }

        guard let targetDevice = liveDevices.first(where: { $0.uid == targetUID && $0.usable(for: role) }) else {
            if !managed { setTemporary(role, nil) }
            setStatus(role, "Target \(role.title.lowercased()) device unavailable", error: true)
            return
        }

        var state = roleState(role)
        guard state.budget.reserve(at: Date()) else {
            setRoleState(role, state)
            if !managed { setTemporary(role, nil) }
            setStatus(role, "Contended by another app — click Retry", error: true)
            appendLog("\(role.title) write budget reached (3/10s) — backing off")
            return
        }

        let generation = state.generation.value
        setRoleState(role, state)

        do {
            try audio.setDefaultDevice(targetDevice.deviceID, for: role)
            if role == .output { expectedOutputUID = targetUID }
        } catch {
            state = roleState(role)
            if state.budget.remainingWrites > 0 {
                setStatus(role, "Switch failed, retrying…")
                state.task = Task { @MainActor [weak self] in
                    do { try await Task.sleep(nanoseconds: 400_000_000) } catch { return }
                    guard let self, !Task.isCancelled, !self.sleeping,
                          self.roleState(role).generation.contains(generation) else { return }
                    var next = self.roleState(role)
                    next.task = nil
                    self.setRoleState(role, next)
                    self.reconcile(role)
                }
                setRoleState(role, state)
            } else {
                if !managed { setTemporary(role, nil) }
                setStatus(role, "Failed to switch: \(error.localizedDescription)", error: true)
            }
            return
        }

        let prevName = displayName(for: current)
        appendLog("\(role.title): \(prevName) → \(targetDevice.name)")
        setStatus(role, "Confirming \(targetDevice.name)…")

        state = roleState(role)
        state.task = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: 300_000_000) } catch { return }
            guard let self, !Task.isCancelled, !self.sleeping,
                  self.roleState(role).generation.contains(generation) else { return }
            var next = self.roleState(role)
            next.task = nil
            self.setRoleState(role, next)

            do {
                let actual = try self.audio.currentDefaultUID(for: role)
                if role == .output {
                    if self.outputChangePending && actual != targetUID {
                        // Let the coalesced refresh evaluate this change with the latest device list.
                        return
                    }
                    self.expectedOutputUID = nil
                }
                self.setCurrent(role, actual)
                if actual == targetUID {
                    self.saveConfirmedSelection(role, uid: targetUID)
                    if !managed && temporary != nil {
                        self.setTemporary(role, nil)
                        self.setStatus(role, "Manual: \(targetDevice.name)")
                    } else {
                        self.setStatus(role, temporary == nil ? "Guarded: \(targetDevice.name)" : "Selected: \(targetDevice.name)")
                    }
                    if role == .output {
                        self.alignSystemOutputIfNeeded()
                    }
                } else {
                    self.reconcile(role)
                }
            } catch {
                self.setCurrent(role, nil)
                if !managed { self.setTemporary(role, nil) }
                self.setStatus(role, "Could not confirm switch: \(error.localizedDescription)", error: true)
            }
        }
        setRoleState(role, state)
    }

    private func alignSystemOutputIfNeeded() {
        guard config.lockSystemOutput,
              let targetOut = liveDevices.first(where: { $0.uid == currentOutputUID && $0.isAlive }),
              currentSystemOutputUID != targetOut.uid else {
            return
        }
        if audio.setDefaultSystemOutputDevice(targetOut.deviceID) {
            currentSystemOutputUID = targetOut.uid
            appendLog("System sounds → \(targetOut.name)")
        }
    }

    // MARK: - Mic Activity & Smart Media

    private func refreshMicActivity() {
        let running = (try? audio.allDevices())?.contains { $0.hasInput && $0.isInputRunning } ?? false
        isAnyMicRunning = running
        media.handleMicrophoneActivity(
            isRunning: running,
            action: config.mediaAction,
            duckPercent: config.duckLevelPercent,
            resumeDelay: config.resumeDelaySeconds
        ) { [weak self] msg in
            Task { @MainActor in
                self?.appendLog(msg)
            }
        }
    }

    // MARK: - Internal State Helpers

    private func roleState(_ role: AudioRole) -> RoleState {
        role == .input ? inputState : outputState
    }

    private func setRoleState(_ role: AudioRole, _ state: RoleState) {
        if role == .input { inputState = state } else { outputState = state }
    }

    private func setCurrent(_ role: AudioRole, _ uid: String?) {
        if role == .input { currentInputUID = uid } else { currentOutputUID = uid }
    }

    private func setTemporary(_ role: AudioRole, _ uid: String?) {
        if role == .input {
            temporaryInputUID = uid
        } else {
            temporaryOutputUID = uid
            followingMacOutput = false
        }
        if uid == nil { saveSelection(role, uid: nil) }
    }

    // Only keep explicit choices that macOS accepted. Following Control Center
    // is session-only and must not create a saved choice on the next refresh.
    private func saveConfirmedSelection(_ role: AudioRole, uid: String) {
        guard config.isManaged(role), temporaryUID(for: role) == uid,
              role != .output || !followingMacOutput else { return }
        saveSelection(role, uid: uid)
    }

    private func saveSelection(_ role: AudioRole, uid: String?) {
        if role == .input {
            guard config.selectedInputUID != uid else { return }
            config.selectedInputUID = uid
        } else {
            guard config.selectedOutputUID != uid else { return }
            config.selectedOutputUID = uid
        }
        persistConfig()
    }

    private func setStatus(_ role: AudioRole, _ text: String, error: Bool = false) {
        let combined = listenerWarning.map { "\(text) (\($0))" } ?? text
        let notice = error ? combined : listenerWarning
        if routeNotices[role] != notice { routeNotices[role] = notice }
        if role == .input { inputStatus = combined } else { outputStatus = combined }
    }

    private func reset(_ role: AudioRole) {
        invalidate(role)
        var state = roleState(role)
        state.budget = DefaultWriteBudget()
        setRoleState(role, state)
    }

    private func invalidate(_ role: AudioRole) {
        var state = roleState(role)
        state.generation.invalidate()
        state.task?.cancel()
        state.task = nil
        setRoleState(role, state)
    }

    private func persistConfig() {
        do {
            try store.save(config)
            storageWarning = store.warning
        } catch {
            storageWarning = store.warning ?? "Settings were not saved. Check free space and folder permissions. " + error.localizedDescription
        }
    }

    private func appendLog(_ message: String) {
        logs.insert(RouteLogEntry(timestamp: Date(), message: message), at: 0)
        if logs.count > 120 {
            logs.removeLast(logs.count - 120)
        }
    }
}
