import SwiftUI
import AppKit
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var engine: RoutingEngine

    var body: some View {
        TabView {
            DevicesSettingsTab(engine: engine)
                .tabItem { Label("Devices", systemImage: "headphones") }

            MediaSettingsTab(engine: engine)
                .tabItem { Label("Media & Rules", systemImage: "slider.horizontal.3") }

            ShortcutsTab(engine: engine, shortcuts: engine.shortcuts)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }

            WaveLockPicker()
                .tabItem { Label("Appearance", systemImage: "paintpalette") }

            LogSettingsTab(engine: engine)
                .tabItem { Label("Activity", systemImage: "list.bullet.rectangle") }

            AboutTab()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 680, height: 480)
    }
}

private struct DevicesSettingsTab: View {
    @ObservedObject var engine: RoutingEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Device roles and priorities")
                .font(.title3.weight(.semibold))
            Text("Higher numbers win when AudioLane chooses between connected devices. Input and output are ranked separately from 0 to 100. These numbers don’t change volume.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Text("Device")
                Spacer()
                Text("Input priority").frame(width: 90)
                Text("Output priority").frame(width: 96)
                Text("Role").frame(width: 98)
                Color.clear.frame(width: 16, height: 1)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)

            List {
                let groups = engine.deviceGroups
                ForEach(groups) { group in
                    let connected = group.connected
                    let duplicateName = groups.filter { $0.name == group.name }.count > 1
                    HStack(spacing: 10) {
                        Circle()
                            .fill(connected ? Color.green : Color.secondary.opacity(0.35))
                            .frame(width: 8, height: 8)

                        Image(systemName: group.transport.symbolName)
                            .frame(width: 18)
                            .foregroundStyle(.secondary)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name)
                                .font(.body.weight(.medium))
                            if duplicateName {
                                Text(group.id.suffix(8))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            let active = AudioRole.allCases.filter { group.contains(engine.currentUID(for: $0)) }
                            let status = active.isEmpty ? (connected ? "Connected" : "Offline")
                                : "Current " + active.map { $0.title.lowercased() }.joined(separator: " & ")
                            Text("\(group.transport.rawValue) • \(status)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        priority(.input, for: group).frame(width: 90)
                        priority(.output, for: group).frame(width: 96)

                        Picker("Role for \(group.name)", selection: Binding(
                            get: { group.role },
                            set: { engine.updateRole(for: group, role: $0) }
                        )) {
                            ForEach(group.roles) { role in
                                Text(role.shortLabel).tag(role)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 98)

                        if connected {
                            Color.clear.frame(width: 16, height: 1)
                        } else {
                            Button(role: .destructive) {
                                engine.removeSavedProfile(group)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .frame(width: 16)
                            .help("Forget offline device profile")
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
            .listStyle(.inset)

            HStack {
                Text("Profiles file: \(engine.configFilePath)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Refresh Devices") {
                    engine.retry()
                }
            }
        }
        .padding(18)
    }

    @ViewBuilder
    private func priority(_ direction: AudioRole, for group: DeviceGroup) -> some View {
        if group.role.allows(direction), let profile = group.profile(for: direction) {
            let input = direction == .input
            let rank = input ? profile.inputPriority : profile.outputPriority
            Stepper(value: Binding(
                get: { rank },
                set: { value in
                    if input {
                        engine.updatePriority(for: profile.uid, inputPriority: value)
                    } else {
                        engine.updatePriority(for: profile.uid, outputPriority: value)
                    }
                }
            ), in: 0...100, step: 5) {
                Text("\(rank)").monospacedDigit().frame(width: 32, alignment: .trailing)
            }
            .fixedSize()
            .accessibilityLabel("\(group.name) \(direction.title.lowercased()) priority")
            .help("Higher numbers take priority for \(direction.title.lowercased()).")
        } else {
            Text("—").foregroundStyle(.tertiary)
        }
    }
}

private struct MediaSettingsTab: View {
    @ObservedObject var engine: RoutingEngine
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    private func refreshLoginStatus() {
        loginStatus = SMAppService.mainApp.status
    }

    var body: some View {
        Form {
            Section("Automatic Switching") {
                Toggle("Automatic Input", isOn: Binding(
                    get: { engine.config.manageInput },
                    set: { engine.setManaged(.input, $0) }
                ))
                Toggle("Automatic Output", isOn: Binding(
                    get: { engine.config.manageOutput },
                    set: { engine.setManaged(.output, $0) }
                ))
                Toggle("Follow macOS output changes", isOn: Binding(
                    get: { engine.config.followMacOutputChanges == true },
                    set: { engine.setFollowMacOutputChanges($0) }
                ))
                .disabled(!engine.config.manageOutput)
                Text(engine.config.manageOutput
                     ? "Keep the output chosen in macOS until it disconnects or you click Resume Auto. Only devices enabled for output are eligible."
                     : "macOS controls output while Automatic Output is off.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Use Output for System Sounds", isOn: Binding(
                    get: { engine.config.lockSystemOutput },
                    set: { engine.setLockSystemOutput($0) }
                ))
            }

            Section("Microphone") {
                Picker("When an app uses a microphone", selection: Binding(
                    get: { engine.config.mediaAction },
                    set: { engine.setMediaAction($0) }
                )) {
                    ForEach(MediaAction.allCases) { action in
                        Text(action.label).tag(action)
                    }
                }

                switch engine.config.mediaAction {
                case .none:
                    Text("AudioLane leaves volume and playback unchanged.")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                case .duck:
                    HStack {
                        Text("Lower volume to")
                        Slider(value: Binding(
                            get: { engine.config.duckLevelPercent },
                            set: { engine.setDuckLevel($0) }
                        ), in: 5...80, step: 5)
                        .accessibilityLabel("Percent of the current output volume")
                        Text("\(Int(engine.config.duckLevelPercent))%")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                    let example = Int((80 * engine.config.duckLevelPercent / 100).rounded())
                    Text("This reduces all output audio. For example, 80% drops to \(example)%. AudioLane restores the volume when the mic stops, unless you changed it.")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                #if !APP_STORE
                case .pause:
                    Text("AudioLane pauses playback in Music and Spotify. When the mic stops, it resumes only the players it paused.")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                #endif
                }

                if engine.config.mediaAction != .none {
                    HStack {
                        Text(engine.config.mediaAction == .duck ? "Restore volume after" : "Resume playback after")
                        Slider(value: Binding(
                            get: { engine.config.resumeDelaySeconds },
                            set: { engine.setResumeDelay($0) }
                        ), in: 0.5...5.0, step: 0.5)
                        .accessibilityLabel("Delay after the microphone stops")
                        Text(String(format: "%.1f s", engine.config.resumeDelaySeconds))
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            }

            Section("Startup") {
                Toggle("Launch AudioLane at login", isOn: Binding(
                    get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                    set: { newValue in
                        do {
                            if newValue {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                        }
                        refreshLoginStatus()
                    }
                ))
                if loginStatus == .requiresApproval {
                    HStack {
                        Text("Approval required in System Settings → General → Login Items.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items") {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    }
                } else if loginStatus == .notFound {
                    Text("Launch at login becomes available once AudioLane.app is installed in /Applications.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .padding(10)
        .onAppear(perform: refreshLoginStatus)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLoginStatus()
        }
    }
}

private struct LogSettingsTab: View {
    @ObservedObject var engine: RoutingEngine

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Routing Activity")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button("Clear") { engine.clearLogs() }.disabled(engine.logs.isEmpty)
            }

            if engine.logs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No routing events yet")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(engine.logs) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        Text(Self.formatter.string(from: entry.timestamp))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(entry.message)
                            .font(.callout)
                    }
                }
                .listStyle(.inset)
            }
        }
        .padding(18)
    }
}

private struct ShortcutsTab: View {
    @ObservedObject var engine: RoutingEngine
    @ObservedObject var shortcuts: RouteShortcuts
    @State private var direction = AudioRole.output

    var body: some View {
        let items = RouteMenuItem.make(for: direction, groups: engine.deviceGroups)
        Form {
            Section {
                shortcutRow(.output)
                shortcutRow(.input)
            } footer: {
                Text(shortcuts.recording == nil
                     ? "Works in any app while AudioLane is running. The defaults are ⌃⌥O for output and ⌃⌥I for input."
                     : "Use Control, Option or Command with a key. Press Escape to cancel.")
            }

            Section {
                Picker("Cycle devices", selection: $direction) {
                    Text("Output").tag(AudioRole.output)
                    Text("Input").tag(AudioRole.input)
                }
                .pickerStyle(.segmented)

                if items.isEmpty {
                    Text("No \(direction.title.lowercased()) devices connected.")
                        .foregroundStyle(.secondary)
                }

                ForEach(items) { item in
                    if item.excluded {
                        HStack {
                            Label(item.device.name, systemImage: item.device.transport.symbolName)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Picker("Role for \(item.device.name)", selection: Binding(
                                get: { item.group.role },
                                set: { engine.updateRole(for: item.group, role: $0) }
                            )) {
                                ForEach(item.group.roles) { role in
                                    Text(role == .ignore ? "Ignored" : role.label).tag(role)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    } else {
                        cycleToggle(item.device, role: direction)
                    }
                }
            } footer: {
                Text("Cycle follows priority order. Unchecked devices remain selectable by name. Change a device’s role to make it available for this direction.")
            }
        }
        .formStyle(.grouped)
        .onDisappear { shortcuts.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            shortcuts.cancel()
        }
    }

    @ViewBuilder
    private func shortcutRow(_ role: AudioRole) -> some View {
        HStack {
            Label("Cycle \(role.title.lowercased())", systemImage: role == .input ? "mic" : "speaker.wave.2")
            Spacer()
            if shortcuts.recording == role {
                Text("Press shortcut…").foregroundStyle(.secondary)
                Button("Cancel") { shortcuts.cancel() }
            } else {
                Button(shortcuts.keys[role]?.label ?? "Record Shortcut") { shortcuts.record(role) }
                    .help("Record a global \(role.title.lowercased()) shortcut")
                if shortcuts.keys[role] != nil {
                    Button("Clear") { shortcuts.clear(role) }
                }
            }
        }

        if let error = shortcuts.errors[role] {
            Text(error).foregroundStyle(.red)
        }
    }

    private func cycleToggle(_ device: LiveAudioDevice, role: AudioRole) -> some View {
        Toggle(isOn: Binding(
            get: { engine.config.profiles[device.uid]?.cycles(role) ?? false },
            set: { engine.setCycleInclusion(device.uid, for: role, enabled: $0) }
        )) {
            HStack {
                Image(systemName: device.transport.symbolName).frame(width: 22)
                Text(device.name)
                if device.uid == engine.currentUID(for: role) {
                    Text("Current \(role.title.lowercased())").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .toggleStyle(.checkbox)
    }
}

private struct AboutTab: View {
    #if !APP_STORE
    private var donationURL: URL? {
        guard let link = Bundle.main.object(forInfoDictionaryKey: "AudioLaneDonationURL") as? String,
              let url = URL(string: link), url.scheme == "https", url.host == "buy.stripe.com",
              !url.path.isEmpty, !url.path.hasPrefix("/test_") else { return nil }
        return url
    }
    #endif

    var body: some View {
        VStack(spacing: 14) {
            WaveLockImage().frame(width: 100, height: 100)
            VStack(spacing: 4) {
                Text("AudioLane").font(.largeTitle.bold())
                Text(AppVersion.current)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Text("AudioLane is a free menu bar app by Tsuga Digital. It remembers which speakers, headphones and microphones you prefer as you connect and disconnect devices.")
                .multilineTextAlignment(.center)
                .frame(maxWidth: 390)

            HStack(spacing: 18) {
                #if !APP_STORE
                if let donationURL {
                    Link(destination: donationURL) {
                        Label("Support AudioLane", systemImage: "heart")
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Support AudioLane with a one-time payment through Stripe")
                }

                #endif
                Link("Privacy policy", destination: URL(string: "https://tsuga.digital/tools/audiolane/privacy/")!)
                Link("Visit Tsuga Digital ↗", destination: URL(string: "https://tsuga.digital")!)
            }
            .padding(.top, 6)

            #if !APP_STORE
            if donationURL != nil {
                Text("Optional one-time payment via Stripe. Choose any amount from CA$0.50.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
