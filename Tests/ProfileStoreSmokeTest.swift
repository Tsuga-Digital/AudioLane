import Foundation

@main
struct ProfileStoreSmokeTest {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProfileStore(directory: directory)
        assert(store.load() == .default && store.warning == nil)
        var config = AppConfig.default
        config.followMacOutputChanges = true
        try store.save(config)
        assert(store.load().selectedOutputUID == nil && store.load().selectedInputUID == nil)
        config.selectedOutputUID = "speakers"
        config.selectedInputUID = "mic"
        try store.save(config)
        assert(store.load() == config)

        let broken = Data("{invalid".utf8)
        try broken.write(to: store.fileURL)
        let recovered = store.load()
        assert(!recovered.autoGuardEnabled && store.warning != nil)
        try store.save(recovered)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let backup = files.first { $0.lastPathComponent.hasPrefix("config-recovery-") }!
        let original = try Data(contentsOf: backup)
        assert(original == broken)
        assert(ProfileStore(directory: directory).load() == recovered)

        let blocked = ProfileStore(directory: store.fileURL)
        do {
            try blocked.save(config)
            fatalError("Expected a write error")
        } catch {}
        print("PASS: Settings round trip, recovery backup, paused guard and failed write")
    }
}
