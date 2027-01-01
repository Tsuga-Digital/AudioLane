import Foundation

@main
struct PolicySmokeTest {
    static func main() {
        let now = Date()

        // 1. DefaultWriteBudget caps at 3 writes in 10s, then enters contended
        var budget = DefaultWriteBudget(maxWrites: 3, windowSeconds: 10)
        assert(budget.reserve(at: now) == true)
        assert(budget.reserve(at: now.addingTimeInterval(1)) == true)
        assert(budget.reserve(at: now.addingTimeInterval(2)) == true)
        assert(budget.reserve(at: now.addingTimeInterval(3)) == false)
        assert(budget.contended == true)

        // 2. SwitchDecision backs off on contended and confirms on match
        let contendedDecision = SwitchDecision.decide(
            managed: true, temporary: nil, temporaryUsable: false,
            automatic: "mic-1", current: "bt-1", pending: false, contended: true
        )
        assert(contendedDecision.action == .contended)

        let switchDecision = SwitchDecision.decide(
            managed: true, temporary: nil, temporaryUsable: false,
            automatic: "mac-mic", current: "airpods", pending: false, contended: false
        )
        assert(switchDecision.action == .switchTo("mac-mic"))

        let expiredTemp = SwitchDecision.decide(
            managed: true, temporary: "usb-mic", temporaryUsable: false,
            automatic: "mac-mic", current: "airpods", pending: false, contended: false
        )
        assert(expiredTemp.clearTemporary == true)
        assert(expiredTemp.action == .switchTo("mac-mic"))

        // 3. Bluetooth headphones default to Output Only (never hijack input)
        let airpods = LiveAudioDevice(
            deviceID: 10, uid: "bt-airpods", name: "AirPods Pro",
            inputChannels: 1, outputChannels: 2, isAlive: true,
            canDefaultInput: true, canDefaultOutput: true,
            transport: .bluetooth, isInputRunning: false
        )
        let macMic = LiveAudioDevice(
            deviceID: 11, uid: "builtin-mic", name: "MacBook Pro Microphone",
            inputChannels: 1, outputChannels: 0, isAlive: true,
            canDefaultInput: true, canDefaultOutput: false,
            transport: .builtIn, isInputRunning: false
        )
        let macSpeakers = LiveAudioDevice(
            deviceID: 12, uid: "builtin-spk", name: "MacBook Pro Speakers",
            inputChannels: 0, outputChannels: 2, isAlive: true,
            canDefaultInput: false, canDefaultOutput: true,
            transport: .builtIn, isInputRunning: false
        )
        let sonyWired = LiveAudioDevice(
            deviceID: 13, uid: "wired-sony", name: "External Headphones",
            inputChannels: 1, outputChannels: 2, isAlive: true,
            canDefaultInput: true, canDefaultOutput: true,
            transport: .other, isInputRunning: false
        )

        let profiles: [String: DeviceProfile] = [
            airpods.uid: SelectionPolicy.defaultProfile(for: airpods),
            macMic.uid: SelectionPolicy.defaultProfile(for: macMic),
            macSpeakers.uid: SelectionPolicy.defaultProfile(for: macSpeakers),
            sonyWired.uid: DeviceProfile(
                uid: sonyWired.uid, displayName: sonyWired.name,
                transport: .other, role: .inputOnly,
                inputPriority: 90, outputPriority: 0, lastSeen: now
            )
        ]

        assert(profiles[airpods.uid]?.role == .outputOnly)

        let devices = [airpods, macMic, macSpeakers, sonyWired]

        // Output picks AirPods (priority 80) and ignores Sony wired earbuds (inputOnly)
        let bestOut = SelectionPolicy.bestCandidate(for: .output, devices: devices, profiles: profiles)
        assert(bestOut?.uid == airpods.uid)

        // Input picks Sony wired earbuds (inputOnly, priority 90) over MacBook mic (60) and ignores AirPods (outputOnly)
        let bestIn = SelectionPolicy.bestCandidate(for: .input, devices: devices, profiles: profiles)
        assert(bestIn?.uid == sonyWired.uid)

        // When Sony wired earbuds disconnect, input falls back to MacBook mic (never AirPods)
        let withoutSony = [airpods, macMic, macSpeakers]
        let fallbackIn = SelectionPolicy.bestCandidate(for: .input, devices: withoutSony, profiles: profiles)
        assert(fallbackIn?.uid == macMic.uid)

        // Temporary override wins without mutating profiles
        let tempIn = SelectionPolicy.bestCandidate(for: .input, devices: withoutSony, profiles: profiles, temporaryUID: airpods.uid)
        assert(tempIn?.uid == airpods.uid)

        assert(profiles[macMic.uid]?.role == .inputOnly)
        assert(profiles[macSpeakers.uid]?.role == .outputOnly)

        var legacy = profiles[macSpeakers.uid]!
        legacy.role = .both
        legacy.capability = nil
        let speakers = DeviceGroup.make(profiles: [legacy], devices: [macSpeakers])[0]
        assert(speakers.role == .outputOnly && speakers.roles == [.outputOnly, .ignore])
        assert(speakers.profile(for: .input) == nil)
        assert(speakers.applying(.inputOnly) == [legacy])

        let mic = DeviceGroup.make(profiles: [profiles[macMic.uid]!], devices: [])[0]
        assert(mic.roles == [.inputOnly, .ignore] && mic.profile(for: .output) == nil)

        let virtual = LiveAudioDevice(
            deviceID: 14, uid: "virtual", name: "Meeting Audio",
            inputChannels: 0, outputChannels: 2, isAlive: true,
            canDefaultInput: false, canDefaultOutput: true,
            transport: .virtual, isInputRunning: false
        )
        var cycleProfiles = profiles
        cycleProfiles[virtual.uid] = SelectionPolicy.defaultProfile(for: virtual)
        let options = SelectionPolicy.options(for: .output, devices: devices + [virtual], profiles: cycleProfiles)
        assert(options == [airpods, virtual, macSpeakers])

        func next(_ current: String?) -> LiveAudioDevice? {
            SelectionPolicy.nextDevice(for: .output, current: current, options: options, profiles: cycleProfiles)
        }

        assert(next(macSpeakers.uid) == airpods)
        assert(next(airpods.uid) == macSpeakers)
        assert(next("disconnected") == airpods)
        cycleProfiles[virtual.uid]?.includeInCycle = true
        assert(next(airpods.uid) == virtual && next(virtual.uid) == macSpeakers)
        cycleProfiles[virtual.uid]?.includeInCycle = false
        cycleProfiles[airpods.uid]?.includeInCycle = false
        assert(next(macSpeakers.uid) == nil && next(airpods.uid) == macSpeakers)
        cycleProfiles[macSpeakers.uid]?.includeInCycle = false
        assert(next(nil) == nil)
        cycleProfiles[virtual.uid]?.role = .ignore
        assert(SelectionPolicy.options(for: .output, devices: [virtual], profiles: cycleProfiles).isEmpty)
        let encoded = try! JSONEncoder().encode(cycleProfiles)
        assert((try! JSONDecoder().decode([String: DeviceProfile].self, from: encoded)) == cycleProfiles)

        let inputs = SelectionPolicy.options(for: .input, devices: devices, profiles: profiles)
        assert(inputs == [sonyWired, macMic])

        // A single Bluetooth endpoint can provide both audio directions.
        // Output Only offers its mic separately, while Ignore keeps both rows visible.
        let groups = DeviceGroup.make(profiles: Array(profiles.values), devices: devices)
        let inputMenu = RouteMenuItem.make(for: .input, groups: groups)
        assert(inputMenu.filter(\.excluded).map(\.device) == [airpods])
        assert(inputMenu.filter { !$0.excluded }.map(\.device) == inputs)

        var ignored = profiles[airpods.uid]!
        ignored.role = .ignore
        let ignoredGroups = DeviceGroup.make(profiles: [ignored], devices: [airpods])
        for role in [AudioRole.input, .output] {
            let rows = RouteMenuItem.make(for: role, groups: ignoredGroups)
            assert(rows.map(\.device) == [airpods] && rows.first?.group.role == .ignore)
        }

        var duplex = profiles[sonyWired.uid]!
        duplex.role = .both
        duplex.includeInInputCycle = false
        assert(duplex.cycles(.output) && !duplex.cycles(.input))
        duplex.includeInCycle = false
        duplex.includeInInputCycle = true
        assert(!duplex.cycles(.output) && duplex.cycles(.input))
        let savedDuplex = try! JSONEncoder().encode(duplex)
        assert((try! JSONDecoder().decode(DeviceProfile.self, from: savedDuplex)) == duplex)

        var config = AppConfig()
        config.profiles = profiles
        func follow(_ device: LiveAudioDevice, expected: String? = nil) -> LiveAudioDevice? {
            SelectionPolicy.followedOutput(previous: airpods.uid, current: device.uid, expected: expected,
                                           devices: devices, config: config)
        }

        assert(follow(macSpeakers) == nil)
        config.followMacOutputChanges = true
        assert(follow(macSpeakers) == macSpeakers)
        assert(follow(airpods) == nil)
        assert(follow(macSpeakers, expected: macSpeakers.uid) == nil)
        assert(follow(airpods, expected: macSpeakers.uid) == airpods)
        assert(follow(sonyWired) == nil && follow(macMic) == nil)
        config.profiles[macSpeakers.uid]?.role = .ignore
        assert(follow(macSpeakers) == nil)
        config.profiles = profiles
        config.manageOutput = false
        assert(follow(macSpeakers) == nil)

        let fallback = SelectionPolicy.bestCandidate(for: .output, devices: [macMic, macSpeakers], profiles: profiles)
        let disconnected = SwitchDecision.decide(managed: true, temporary: airpods.uid, temporaryUsable: false,
                                                  automatic: fallback?.uid, current: airpods.uid,
                                                  pending: false, contended: false)
        assert(disconnected.clearTemporary && disconnected.action == .switchTo(macSpeakers.uid))

        testSplitHeadset()
        print("PASS: Routing policy, device grouping and output cycling")
    }

    static func testSplitHeadset() {
        func endpoint(_ id: UInt32, _ address: String, _ direction: AudioRole) -> LiveAudioDevice {
            LiveAudioDevice(
                deviceID: id, uid: address + ":" + direction.rawValue, name: "Headset",
                inputChannels: direction == .input ? 1 : 0, outputChannels: direction == .output ? 2 : 0,
                isAlive: true, canDefaultInput: direction == .input, canDefaultOutput: direction == .output,
                transport: .bluetooth, isInputRunning: false
            )
        }

        let input = endpoint(20, "00-11-22-33-44-55", .input)
        let output = endpoint(21, "00-11-22-33-44-55", .output)
        let other = endpoint(22, "00-11-22-33-44-66", .output)
        let firstMic = SelectionPolicy.defaultProfile(for: input)
        assert(firstMic.role == .ignore)
        assert(SelectionPolicy.bestCandidate(for: .input, devices: [input], profiles: [:]) == nil)
        let saved = [input.uid: firstMic]
        assert(SelectionPolicy.bestCandidate(for: .input, devices: [input, output], profiles: saved) == nil)
        var optedIn = firstMic
        optedIn.role = .inputOnly
        assert(SelectionPolicy.bestCandidate(for: .input, devices: [input, output], profiles: [input.uid: optedIn]) == input)

        let devices = [input, output, other]
        let profiles = devices.map { SelectionPolicy.defaultProfile(for: $0) }
        let groups = DeviceGroup.make(profiles: profiles, devices: devices)
        assert(groups.count == 2)

        let headset = groups.first { $0.contains(input.uid) }!
        assert(headset.contains(output.uid) && !headset.contains(other.uid))
        assert(headset.role == .outputOnly && headset.roles == DeviceRole.allCases)
        assert(headset.endpoint(for: .input) == input && headset.endpoint(for: .output) == output)
        assert(SelectionPolicy.bestCandidate(for: .input, devices: devices, profiles: [:]) == nil)

        for choice in headset.roles {
            let saved = headset.applying(choice)
            let offline = DeviceGroup.make(profiles: saved, devices: [])[0]
            assert(offline.role == choice)
            assert(offline.profile(for: .input)?.uid == input.uid)
            assert(offline.profile(for: .output)?.uid == output.uid)

            let byUID = Dictionary(uniqueKeysWithValues: saved.map { ($0.uid, $0) })
            for direction in AudioRole.allCases {
                assert(RouteMenuItem.make(for: direction, groups: [offline]).isEmpty)
                let connected = DeviceGroup.make(profiles: saved, devices: [input, output])
                let rows = RouteMenuItem.make(for: direction, groups: connected)
                assert(rows.count == 1 && rows[0].excluded == !choice.allows(direction))
                assert(rows[0].device == headset.endpoint(for: direction))

                let target = SelectionPolicy.bestCandidate(for: direction, devices: [input, output], profiles: byUID)
                assert(target == (choice.allows(direction) ? headset.endpoint(for: direction) : nil))
            }
        }

        let partial = DeviceGroup.make(profiles: headset.profiles, devices: [output])[0]
        assert(partial.roles == [.outputOnly, .ignore] && partial.endpoint(for: .input) == nil)
    }
}
