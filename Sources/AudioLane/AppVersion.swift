import Foundation

enum AppVersion {
    static let current = label(for: Bundle.main.infoDictionary ?? [:])

    static var compact: String {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String,
              let build = info?["CFBundleVersion"] as? String else { return current }
        return "\(version) (\(build))"
    }

    static func label(for info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String
        let build = info["CFBundleVersion"] as? String

        guard let version, !version.isEmpty else {
            return "Development build"
        }
        guard let build, !build.isEmpty else {
            return "Version \(version)"
        }
        return "Version \(version) (build \(build))"
    }
}
