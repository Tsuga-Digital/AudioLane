import Carbon.HIToolbox
import SwiftUI

struct RouteKey: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    let label: String

    init(cycle role: AudioRole) {
        code = UInt32(role == .output ? kVK_ANSI_O : kVK_ANSI_I)
        modifiers = UInt32(controlKey | optionKey)
        label = role == .output ? "⌃⌥O" : "⌃⌥I"
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.intersection([.control, .option, .command]).isEmpty else { return nil }

        var mask: UInt32 = 0
        var prefix = ""
        for (flag, bit, symbol) in [(NSEvent.ModifierFlags.control, controlKey, "⌃"),
                                    (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")] {
            if flags.contains(flag) {
                mask |= UInt32(bit)
                prefix += symbol
            }
        }

        let special: [Int: String] = [kVK_Space: "Space", kVK_LeftArrow: "←", kVK_RightArrow: "→",
                                     kVK_DownArrow: "↓", kVK_UpArrow: "↑", kVK_Return: "Return"]
        let key: String
        if let name = special[Int(event.keyCode)] {
            key = name
        } else if let text = event.characters(byApplyingModifiers: []), let scalar = text.unicodeScalars.first,
                  (0xF704...0xF717).contains(scalar.value) {
            key = "F" + String(scalar.value - 0xF704 + 1)
        } else if let text = event.characters(byApplyingModifiers: []), text.count == 1,
                  text.rangeOfCharacter(from: .controlCharacters) == nil {
            key = text.uppercased()
        } else {
            return nil
        }

        code = UInt32(event.keyCode)
        modifiers = mask
        label = prefix + key
    }
}

@MainActor
final class RouteShortcuts: ObservableObject {
    static func preference(_ role: AudioRole) -> String {
        "audioLane.cycle\(role.title).v1"
    }

    private let defaults: UserDefaults
    private var handler: EventHandlerRef?
    private var registrations: [AudioRole: EventHotKeyRef] = [:]
    private var held = Set<AudioRole>()
    private var monitor: Any?
    var action: ((AudioRole) -> Void)?

    @Published private(set) var keys: [AudioRole: RouteKey] = [:]
    @Published private(set) var recording: AudioRole?
    @Published private(set) var errors: [AudioRole: String] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x414C4E45, (id.id == 1 || id.id == 2) else { return OSStatus(eventNotHandledErr) }

            let shortcut = Unmanaged<RouteShortcuts>.fromOpaque(context).takeUnretainedValue()
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let role: AudioRole = id.id == 1 ? .output : .input
            MainActor.assumeIsolated { shortcut.handle(role, pressed: pressed) }
            return noErr
        }, events.count, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)

        guard status == noErr else {
            for role in AudioRole.allCases {
                errors[role] = "Could not start keyboard shortcuts (\(status))."
            }
            return
        }

        for role in [AudioRole.output, .input] {
            if let data = defaults.data(forKey: Self.preference(role)),
               let saved = try? JSONDecoder().decode(RouteKey.self, from: data) {
                keys[role] = saved
                register(saved, for: role)
            }
        }

        // Restore custom bindings first so a suggested key never displaces one.
        for role in AudioRole.allCases where keys[role] == nil {
            let preference = Self.preference(role)
            if defaults.object(forKey: preference) == nil && !defaults.bool(forKey: preference + ".cleared") {
                register(RouteKey(cycle: role), for: role)
            }
        }
    }

    deinit {
        for registration in registrations.values { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    private func handle(_ role: AudioRole, pressed: Bool) {
        guard pressed else {
            held.remove(role)
            return
        }
        guard registrations[role] != nil, held.insert(role).inserted else { return }

        if let recording {
            cancel()
            if recording != role {
                errors[recording] = "Already assigned to \(role.title.lowercased()). Choose another shortcut."
            }
            return
        }
        action?(role)
    }

    func register(_ candidate: RouteKey, for role: AudioRole) {
        guard handler != nil else { return }
        if let key = keys[role], registrations[role] != nil,
           key.code == candidate.code, key.modifiers == candidate.modifiers {
            errors[role] = nil
            return
        }

        var registration: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x414C4E45, id: role == .output ? 1 : 2)
        let status = RegisterEventHotKey(candidate.code, candidate.modifiers, id,
                                         GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &registration)
        guard status == noErr, let registration else {
            errors[role] = "\(candidate.label) is unavailable. Try another shortcut."
            return
        }

        if let old = registrations[role] { UnregisterEventHotKey(old) }
        registrations[role] = registration
        held.remove(role)
        keys[role] = candidate
        defaults.set(try? JSONEncoder().encode(candidate), forKey: Self.preference(role))
        errors[role] = nil
    }

    func clear(_ role: AudioRole) {
        cancel()
        if let registration = registrations.removeValue(forKey: role) { UnregisterEventHotKey(registration) }
        keys[role] = nil
        held.remove(role)
        errors[role] = nil
        defaults.set(true, forKey: Self.preference(role) + ".cleared")
        defaults.removeObject(forKey: Self.preference(role))
    }

    func record(_ role: AudioRole) {
        guard handler != nil else { return }
        cancel()
        recording = role
        errors[role] = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.isARepeat { return nil }
            if event.keyCode == kVK_Escape {
                self.cancel()
            } else if let candidate = RouteKey(event: event) {
                self.cancel()
                self.register(candidate, for: role)
            } else {
                self.errors[role] = "Include Control, Option or Command with a key."
            }
            return nil
        }
    }

    func cancel() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let recording { errors[recording] = nil }
        recording = nil
    }
}
