import AppKit
import Carbon.HIToolbox

@main
struct ShortcutSmokeTest {
    @MainActor static func main() {
        let suite = "AudioLane.ShortcutTest." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        func key(_ flags: NSEvent.ModifierFlags) -> RouteKey? {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                        timestamp: 0, windowNumber: 0, context: nil, characters: "o",
                                        charactersIgnoringModifiers: "o", isARepeat: false, keyCode: UInt16(kVK_ANSI_O))!
            return RouteKey(event: event)
        }

        precondition(key([]) == nil && key(.shift) == nil)
        let first = key([.control, .option, .shift, .command])!
        let second = key([.control, .shift, .command])!
        precondition(first.modifiers == UInt32(controlKey | optionKey | shiftKey | cmdKey))

        // Dispatch only to this test process, without generating system keystrokes.
        func send(_ kind: Int, id number: UInt32 = 1) {
            var event: EventRef?
            precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), 0, 0, &event) == noErr)
            defer { ReleaseEvent(event) }
            var id = EventHotKeyID(signature: 0x414C4E45, id: number)
            precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), MemoryLayout.size(ofValue: id), &id) == noErr)
            precondition(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr)
        }

        var presses: [AudioRole] = []
        var shortcut: RouteShortcuts? = RouteShortcuts(defaults: defaults)
        precondition(shortcut!.keys[.output] == RouteKey(cycle: .output) || shortcut!.errors[.output] != nil)
        precondition(shortcut!.keys[.input] == RouteKey(cycle: .input) || shortcut!.errors[.input] != nil)
        shortcut!.clear(.input)
        shortcut!.clear(.output)
        shortcut!.action = { presses.append($0) }
        shortcut!.register(first, for: .output)
        precondition(shortcut!.keys[.output] == first && shortcut!.errors[.output] == nil)
        send(kEventHotKeyPressed)
        send(kEventHotKeyPressed)
        send(kEventHotKeyReleased)
        send(kEventHotKeyPressed)
        send(kEventHotKeyReleased)
        precondition(presses == [.output, .output])

        var conflict: EventHotKeyRef?
        precondition(RegisterEventHotKey(second.code, second.modifiers, EventHotKeyID(signature: 1, id: 2),
                                         GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &conflict) == noErr)
        shortcut!.register(second, for: .output)
        precondition(shortcut!.errors[.output] != nil && shortcut!.keys[.output] == first)
        UnregisterEventHotKey(conflict)
        shortcut!.register(second, for: .output)
        precondition(shortcut!.errors[.output] == nil && shortcut!.keys[.output] == second)
        shortcut!.register(second, for: .input)
        precondition(shortcut!.errors[.input] != nil && shortcut!.keys[.input] == nil)
        shortcut!.register(first, for: .input)
        precondition(shortcut!.keys[.input] == first && shortcut!.errors[.input] == nil)
        send(kEventHotKeyPressed, id: 2)
        send(kEventHotKeyPressed)
        send(kEventHotKeyReleased, id: 2)
        send(kEventHotKeyReleased)
        precondition(presses == [.output, .output, .input, .output])
        shortcut = nil

        let restored = RouteShortcuts(defaults: defaults)
        precondition(RouteShortcuts.preference(.output) == "audioLane.cycleOutput.v1")
        precondition(restored.keys[.output] == second && restored.keys[.input] == first && restored.errors.isEmpty)
        restored.clear(.input)
        precondition(restored.keys[.output] == second && defaults.data(forKey: RouteShortcuts.preference(.input)) == nil)
        restored.clear(.output)
        precondition(restored.keys.isEmpty && defaults.data(forKey: RouteShortcuts.preference(.output)) == nil)
        let cleared = RouteShortcuts(defaults: defaults)
        precondition(cleared.keys.isEmpty)
        print("PASS: Independent input and output shortcuts, repeats, conflicts, rebind, restore and clear")
    }
}
