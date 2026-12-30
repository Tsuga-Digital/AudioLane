import Foundation

@main
struct StoreMediaSmokeTest {
    static func main() throws {
        precondition(MediaAction.allCases == [.none, .duck])
        let decoder = JSONDecoder()
        for (value, expected) in [("pause", MediaAction.none), ("none", .none), ("duck", .duck)] {
            let decoded = try decoder.decode(MediaAction.self, from: JSONEncoder().encode(value))
            precondition(decoded == expected)
        }

        let unknown = try JSONEncoder().encode("unknown")
        precondition((try? decoder.decode(MediaAction.self, from: unknown)) == nil)
        print("PASS: Store media options and old playback preferences")
    }
}
