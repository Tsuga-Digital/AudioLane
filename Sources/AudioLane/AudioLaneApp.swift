import SwiftUI

private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        WaveLockStore.shared.apply()
    }
}

@main
struct AudioLaneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var icons = WaveLockStore.shared
    @StateObject private var engine = RoutingEngine()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(engine: engine)
        } label: {
            if let image = icons.selection.menuImage ?? WaveLockIcon.defaultIcon.menuImage {
                Image(nsImage: image)
                    .renderingMode(.original)
                    .accessibilityLabel(engine.isAnyMicRunning ? "AudioLane, mic active" :
                        (engine.config.autoGuardEnabled ? "AudioLane" : "AudioLane, guard paused"))
            } else {
                Image(systemName: "headphones.circle")
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(engine: engine)
        }
    }
}
