import AppKit

@main
struct IconSmokeTest {
    @MainActor static func main() {
        let suite = "AudioLane.IconTest." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = WaveLockStore(defaults: defaults)
        precondition(store.selection == .titanium)
        precondition(WaveLockIcon.allCases.count == 9)

        for icon in WaveLockIcon.allCases {
            precondition(icon.image?.isValid == true)
            precondition(icon.menuImage?.size == NSSize(width: 22, height: 22))
            precondition(icon.menuImage?.isTemplate == false)
            store.select(icon)
            precondition(WaveLockStore(defaults: defaults).selection == icon)
        }

        store.select(.jade)
        store.select(.defaultIcon)
        precondition(WaveLockStore(defaults: defaults).selection == .titanium)

        defaults.set("unknown", forKey: WaveLockStore.key)
        precondition(WaveLockStore(defaults: defaults).selection == .titanium)
        print("PASS: Nine icons, menu images, saved selections, restore and fallback")
    }
}
