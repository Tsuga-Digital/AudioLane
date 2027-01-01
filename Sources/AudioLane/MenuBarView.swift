import SwiftUI
import AppKit

struct MenuBarView: View {
    @ObservedObject var engine: RoutingEngine
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let connected = engine.deviceGroups.filter(\.connected)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                WaveLockImage().frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("AudioLane").font(.headline)
                        Text(AppVersion.compact)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help(AppVersion.current)
                    }
                    HStack(spacing: 6) {
                        Text(switchingStatus)
                            .foregroundStyle(.secondary)
                        if engine.isAnyMicRunning {
                            Label("Mic in use", systemImage: "mic.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption)
                }
                Spacer(minLength: 0)
                Toggle("Automatic Switching", isOn: Binding(
                    get: { engine.config.autoGuardEnabled },
                    set: { engine.setAutoGuard($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(.blue)
                .controlSize(.regular)
                .accessibilityLabel("Automatically manage input and output")
                .help("Turn automatic input and output switching on or off")
            }
            .padding(.horizontal, 10)

            if let warning = engine.storageWarning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }

            separator
            RouteSection(engine: engine, shortcuts: engine.shortcuts, groups: connected, role: .output)
            separator
            RouteSection(engine: engine, shortcuts: engine.shortcuts, groups: connected, role: .input)
            separator

            quickSettings
            deviceRules(connected)
            separator

            VStack(spacing: 0) {
                Button {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                } label: {
                    HStack {
                        Text("Settings…")
                        Spacer()
                        Text("⌘,").foregroundStyle(.secondary)
                    }
                }
                .keyboardShortcut(",", modifiers: .command)

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    HStack {
                        Text("Quit AudioLane")
                        Spacer()
                        Text("⌘Q").foregroundStyle(.secondary)
                    }
                }
                .keyboardShortcut("q", modifiers: .command)
            }
            .buttonStyle(MenuRowStyle())
        }
        .font(.body)
        .padding(.vertical, 10)
        .padding(.horizontal, 5)
        .frame(width: 362)
    }

    private var switchingStatus: String {
        switch (engine.config.manageInput, engine.config.manageOutput) {
        case (true, true): return "Automatic switching"
        case (true, false): return "Automatic input only"
        case (false, true): return "Automatic output only"
        case (false, false): return "Manual switching"
        }
    }

    private var separator: some View {
        Divider().padding(.horizontal, 7)
    }

    private var quickSettings: some View {
        VStack(spacing: 4) {
            HStack {
                Text("Follow macOS Output")
                Spacer()
                Toggle("Follow macOS Output", isOn: Binding(
                    get: { engine.config.followMacOutputChanges == true },
                    set: { engine.setFollowMacOutputChanges($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(.blue)
            }
            .foregroundStyle(engine.config.manageOutput ? Color.primary : Color.secondary)
            .disabled(!engine.config.manageOutput)
            .help(engine.config.manageOutput
                  ? "Keep the output you choose in Control Center or Sound settings"
                  : "macOS already controls output when automatic output switching is off")

            HStack {
                Text("When Mic Is in Use")
                Spacer()
                Picker("When Mic Is in Use", selection: Binding(
                    get: { engine.config.mediaAction },
                    set: { engine.setMediaAction($0) }
                )) {
                    ForEach(MediaAction.allCases) { action in
                        Text(action.label).tag(action)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .help("Choose what happens to playback when an app uses a microphone")
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
    }

    private func deviceRules(_ connected: [DeviceGroup]) -> some View {
        Menu {
            ForEach(connected) { device in
                let duplicate = connected.filter { $0.name == device.name }.count > 1
                Menu(duplicate ? "\(device.name) (\(device.id.suffix(8)))" : device.name) {
                    DeviceActions(engine: engine, group: device)
                }
            }
            Divider()
            Toggle("Automatic Input", isOn: Binding(
                get: { engine.config.manageInput },
                set: { engine.setManaged(.input, $0) }
            ))
            Toggle("Automatic Output", isOn: Binding(
                get: { engine.config.manageOutput },
                set: { engine.setManaged(.output, $0) }
            ))
            Toggle("Use Output for System Sounds", isOn: Binding(
                get: { engine.config.lockSystemOutput },
                set: { engine.setLockSystemOutput($0) }
            ))
            Divider()
            Button("Refresh Devices") { engine.retry() }
        } label: {
            Text("Device Rules")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .trailing) {
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .allowsHitTesting(false)
        }
        .padding(.leading, 9)
        .padding(.trailing, 12)
        .frame(height: 21)
    }
}

private struct DeviceActions: View {
    @ObservedObject var engine: RoutingEngine
    let group: DeviceGroup

    var body: some View {
        if group.roles.contains(.both) {
            if let input = group.endpoint(for: .input), input.uid != engine.currentInputUID {
                Button("Use Microphone Now") { engine.useEndpoint(.input, in: group) }
            }
            if let output = group.endpoint(for: .output), output.uid != engine.currentOutputUID {
                Button("Use Output Now") { engine.useEndpoint(.output, in: group) }
            }
        }

        Section("Use Device For") {
            ForEach(group.roles) { role in
                Button {
                    engine.updateRole(for: group, role: role)
                } label: {
                    if group.role == role {
                        Label(group.label(for: role), systemImage: "checkmark")
                    } else {
                        Text(group.label(for: role))
                    }
                }
            }
        }

        if group.role != .ignore {
            Divider()
            ForEach([AudioRole.output, .input]) { role in
                if group.role.allows(role), let device = group.endpoint(for: role) {
                    Toggle("Include in \(role.title) Cycle", isOn: Binding(
                        get: { engine.config.profiles[device.uid]?.cycles(role) == true },
                        set: { engine.setCycleInclusion(device.uid, for: role, enabled: $0) }
                    ))
                }
            }
        }
    }
}

private struct RouteSection: View {
    @ObservedObject var engine: RoutingEngine
    @ObservedObject var shortcuts: RouteShortcuts
    let groups: [DeviceGroup]
    let role: AudioRole
    @State private var hoveringCycle = false

    var body: some View {
        let current = engine.currentUID(for: role)
        let items = RouteMenuItem.make(for: role, groups: groups)
        let next = engine.nextDevice(for: role, current: current)
        let names = Dictionary(grouping: items, by: \.device.name)
        let direction = role.title.lowercased()
        let hint = cycleHint(next: next, items: items)

        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 8) {
                Text(role.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                    .help(engine.status(for: role))
                Spacer(minLength: 0)

                if engine.config.isManaged(role), engine.temporaryUID(for: role) != nil {
                    Button("Resume Auto") { engine.resumeAutomatic(role) }
                        .buttonStyle(.link)
                        .font(.caption)
                        .help("Use the highest-priority \(direction) again")
                }
                if let error = shortcuts.errors[role] {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .accessibilityLabel(error)
                        .help("\(error) Open Settings → Shortcuts.")
                } else if next != nil, let key = shortcuts.keys[role] {
                    Text(key.label).foregroundStyle(.secondary)
                }
                Button {
                    engine.cycle(role)
                } label: {
                    Label("Cycle", systemImage: "arrow.triangle.2.circlepath")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .controlSize(.small)
                .disabled(next == nil)
                .onHover { hoveringCycle = $0 }
                .accessibilityLabel("Cycle \(direction)")
                .accessibilityHint(hint)
                .help(hint)
            }
            .padding(.leading, 13)
            .padding(.trailing, 10)
            .padding(.bottom, 2)

            if let current, !current.isEmpty, !items.contains(where: { $0.id == current }) {
                Label(engine.displayName(for: current), systemImage: "checkmark")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .help("Current macOS \(direction). Check Device Rules to include this device.")
            }

            let rows = VStack(spacing: 1) {
                ForEach(items) { item in
                    let device = item.device
                    let selected = device.uid == current
                    let preview = hoveringCycle && device.uid == next?.uid
                    let duplicate = (names[device.name]?.count ?? 0) > 1
                    let name = duplicate ? "\(device.name) (\(item.group.id.suffix(8)))" : device.name

                    if item.excluded {
                        excludedRow(item, name: name, selected: selected)
                    } else {
                        selectableRow(item, name: name, selected: selected, preview: preview)
                    }
                }
            }

            if items.count > 5 {
                ScrollViewReader { proxy in
                    ScrollView { rows }.frame(height: 134)
                        .onChange(of: hoveringCycle ? next?.uid : current, initial: true) { _, uid in
                            if let uid { proxy.scrollTo(uid) }
                        }
                }
            } else {
                rows
            }

            if let notice = engine.routeNotices[role] {
                HStack {
                    Text(notice).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Retry") { engine.retry(role) }.buttonStyle(.link)
                }
                .padding(.horizontal, 12)
                .font(.caption)
            } else if items.isEmpty && (current ?? "").isEmpty {
                HStack {
                    Text("No \(direction) devices connected").foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh") { engine.retry(role) }.buttonStyle(.link)
                }
                .padding(.horizontal, 12)
            }
        }
    }

    private func excludedRow(_ item: RouteMenuItem, name: String, selected: Bool) -> some View {
        let action = item.action(selected: selected)
        let direction = role.title.lowercased()
        let hint = selected
            ? "Already in use by macOS. Include this \(direction) in AudioLane."
            : "Enable this \(direction) and switch to it."

        return HStack(spacing: 2) {
            Button {
                engine.useEndpoint(role, in: item.group)
            } label: {
                HStack(spacing: 4) {
                    deviceLabel(name, symbol: symbol(for: item.device), selected: selected)
                    Text(action).font(.caption.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                        .fixedSize()
                }
            }
            .buttonStyle(MenuRowStyle())
            .accessibilityLabel("\(action) for \(name), \(direction)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint(hint)
            .help(hint)

            if item.group.role == .ignore {
                roleMenu(item.group, name: name)
            }
        }
    }

    private func deviceLabel(_ name: String, symbol: String, selected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .semibold))
                .opacity(selected ? 1 : 0)
                .frame(width: 13)
            Image(systemName: symbol).frame(width: 17)
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }

    private func selectableRow(_ item: RouteMenuItem, name: String, selected: Bool, preview: Bool) -> some View {
        let direction = role.title.lowercased()

        return HStack(spacing: 2) {
            Button {
                if !selected || engine.temporaryUID(for: role) != nil {
                    engine.selectDevice(role, device: item.device)
                }
            } label: {
                HStack(spacing: 8) {
                    deviceLabel(name, symbol: symbol(for: item.device), selected: selected)
                    if preview { Text("Next").font(.caption) }
                }
            }
            .buttonStyle(MenuRowStyle(preview: preview))
            .accessibilityLabel(name)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(selected ? "Current \(direction) · \(name)" : "Use \(name) for \(direction)")

            // Fixed-direction devices already communicate their role through the heading.
            if !preview, item.group.roles.contains(.both) {
                roleMenu(item.group, name: name)
            }
        }
    }

    private func roleMenu(_ group: DeviceGroup, name: String) -> some View {
        let title = group.role == .ignore ? group.role.shortLabel : group.role.label

        return Menu(title) {
            DeviceActions(engine: engine, group: group)
        }
        .menuStyle(.borderlessButton)
        .controlSize(.small)
        .fixedSize()
        .padding(.trailing, 10)
        .accessibilityLabel("Device rules for \(name)")
        .accessibilityValue(title)
        .help("Change how AudioLane uses \(name)")
    }

    private func cycleHint(next: LiveAudioDevice?, items: [RouteMenuItem]) -> String {
        if let next { return "Switch to \(next.name)" }
        if let item = items.first(where: \.excluded) {
            let action = item.action(selected: item.id == engine.currentUID(for: role))
            return "Click \(action) beside \(item.device.name)"
        }
        if items.count < 2 {
            return "Connect another \(role.title.lowercased()) device or check Device Rules"
        }
        return "Include more devices in Settings → Shortcuts"
    }

    private func symbol(for device: LiveAudioDevice) -> String {
        if role == .input { return "mic" }
        return device.transport == .builtIn ? "speaker.wave.2" : device.transport.symbolName
    }
}

private struct MenuRowStyle: ButtonStyle {
    var preview = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(MenuRowHighlight(active: preview || configuration.isPressed))
    }
}

private struct MenuRowHighlight: ViewModifier {
    let active: Bool
    @State private var hovering = false

    func body(content: Content) -> some View {
        let highlighted = hovering || active
        content
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
            .foregroundStyle(highlighted ? Color.white : Color.primary)
            .background(highlighted ? Color(nsColor: .selectedContentBackgroundColor) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}
