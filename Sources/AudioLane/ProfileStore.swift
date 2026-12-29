import Foundation

final class ProfileStore {
    let fileURL: URL
    private(set) var warning: String?
    private var blocked = false

    init(directory: URL? = nil) {
        let base = directory ?? URL.applicationSupportDirectory.appendingPathComponent("AudioLane", isDirectory: true)
        fileURL = base.appendingPathComponent("config.json")
    }

    func load() -> AppConfig {
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(AppConfig.self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            return .default
        } catch is DecodingError {
            let backup = fileURL.deletingLastPathComponent()
                .appendingPathComponent("config-recovery-\(UUID().uuidString).json")
            do {
                try FileManager.default.moveItem(at: fileURL, to: backup)
                warning = "Settings could not be decoded. The original is saved beside config.json as \(backup.lastPathComponent). Review roles before enabling the guard."
            } catch {
                blockWrites()
            }
        } catch {
            blockWrites()
        }

        var safe = AppConfig.default
        safe.autoGuardEnabled = false
        return safe
    }

    private func blockWrites() {
        blocked = true
        warning = "Settings could not be read. Saving is disabled to protect the original. Check file permissions and restart AudioLane."
    }

    func save(_ config: AppConfig) throws {
        guard !blocked else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(config).write(to: fileURL, options: .atomic)
    }
}
