import SwiftUI
import AppKit

struct MenuBarView: View {
    @ObservedObject var engine: RoutingEngine
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                WaveLockImage()
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("AudioLane")
                        .font(.headline)
                    Text(engine.isAnyMicRunning ? "Mic active" : (engine.config.autoGuardEnabled ? "Guarding routes" : "Guard paused"))
                        .font(.caption)
                        .foregroundStyle(engine.isAnyMicRunning ? .orange : .secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { engine.config.autoGuardEnabled },
                    set: { engine.setAutoGuard($0) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }

            Divider()

            if let warning = engine.storageWarning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            // Active Routes + Live State Machine Status
            VStack(alignment: .leading, spacing: 8) {
                routeStatusBlock(role: .output, icon: "speaker.wave.2.fill")
                routeStatusBlock(role: .input, icon: "mic.fill")
            }

            Divider()

            // Connected Devices Quick Role Switcher
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Connected Devices")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reconcile") {
                        engine.retry()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }

                let connected = engine.deviceGroups.filter { $0.connected }
                ForEach(connected) { device in
                    let duplicateName = connected.filter { $0.name == device.name }.count > 1
                    HStack(spacing: 8) {
                        Image(systemName: device.transport.symbolName)
                            .frame(width: 16)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(duplicateName ? "\(device.name) (\(device.id.suffix(8)))" : device.name)
                                .font(.callout)
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                if device.contains(engine.currentOutputUID) {
                                    badge("OUT", color: .accentColor)
                                }
                                if device.contains(engine.currentInputUID) {
                                    badge("IN", color: .orange)
                                }
                                if device.contains(engine.temporaryOutputUID) || device.contains(engine.temporaryInputUID) {
                                    badge("TEMP", color: .purple)
                                }
                                Text(device.transport.rawValue)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Menu {
                            ForEach(device.roles) { role in
                                Button {
                                    engine.updateRole(for: device, role: role)
                                } label: {
                                    if device.role == role {
                                        Label(device.label(for: role), systemImage: "checkmark")
                                    } else {
                                        Text(device.label(for: role))
                                    }
                                }
                            }
                            if device.roles.count > 1 {
                                Divider()
                            }
                            if let endpoint = device.endpoint(for: .output) {
                                Button("Use as Output Temporarily") {
                                    engine.useTemporarily(.output, device: endpoint)
                                }
                            }
                            if let endpoint = device.endpoint(for: .input) {
                                Button("Use as Input Temporarily") {
                                    engine.useTemporarily(.input, device: endpoint)
                                }
                            }
                        } label: {
                            Text(device.role.shortLabel)
                                .font(.caption)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }
            }

            Divider()

            // Media Rule Quick Picker
            HStack {
                Text("When mic is active:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: Binding(
                    get: { engine.config.mediaAction },
                    set: { engine.setMediaAction($0) }
                )) {
                    ForEach(MediaAction.allCases) { action in
                        Text(action.label).tag(action)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
            }

            Divider()

            // Footer
            HStack {
                Button("Settings…") {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
                Spacer()
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q", modifiers: .command)
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(14)
        .frame(width: 360)
    }

    private func routeStatusBlock(role: AudioRole, icon: String) -> some View {
        let current = engine.currentUID(for: role)
        let options = engine.options(for: role)
        let next = engine.nextDevice(for: role, current: current)
        let name = engine.displayName(for: current)

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .frame(width: 16)
                    .foregroundStyle(Color.accentColor)
                Text(role.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .leading)

                Menu {
                    ForEach(options) { device in
                        Button {
                            if device.uid != current {
                                engine.useTemporarily(role, device: device)
                            }
                        } label: {
                            if device.uid == current {
                                Label(device.name, systemImage: "checkmark")
                            } else {
                                Text(device.name)
                            }
                        }
                    }
                } label: {
                    Text(name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .menuStyle(.borderlessButton)
                .disabled(options.isEmpty)
                .help("Choose \(role.title.lowercased()) • \(name)")
                .accessibilityLabel("\(role.title): \(name)")

                Button {
                    engine.cycle(role)
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .frame(width: 20, height: 18)
                }
                .disabled(next == nil)
                .accessibilityLabel("Cycle \(role.title.lowercased())")
                .help(next.map { "Switch to \($0.name)" } ?? "No other \(role.title.lowercased()) selected in Shortcuts")
            }

            HStack {
                Text(engine.status(for: role))
                    .font(.caption2)
                    .foregroundStyle(engine.isContended(for: role) ? .orange : .secondary)
                    .lineLimit(1)
                Spacer()
                if engine.temporaryUID(for: role) != nil {
                    Button("Resume Auto") {
                        engine.resumeAutomatic(role)
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                } else if engine.isContended(for: role) {
                    Button("Retry") {
                        engine.retry(role)
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                }
            }
            .padding(.leading, 24)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 4)
            .background(color.opacity(0.2))
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}
