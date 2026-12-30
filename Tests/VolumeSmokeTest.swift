import Foundation

private final class FakeOutputs: OutputVolumeControl {
    var target = VolumeTarget(id: 1, uid: "speaker")
    var levels: [String: Float] = ["speaker": 0.9, "headset": 0.2]
    var writable = true

    func volumeTarget() -> VolumeTarget? { target }
    func volume(for target: VolumeTarget) -> Float? { levels[target.uid] }

    func setVolume(_ volume: Float, for target: VolumeTarget) -> Bool {
        guard writable else { return false }
        levels[target.uid] = volume
        return true
    }
}

@main
struct VolumeSmokeTest {
    static func main() {
        let audio = FakeOutputs()
        let controller = MediaController(audio: audio)
        func duck() {
            controller.handleMicrophoneActivity(isRunning: true, action: .duck, duckPercent: 25,
                                                resumeDelay: 1, onLog: { _ in })
        }
        controller.handleMicrophoneActivity(isRunning: true, action: .none, duckPercent: 25,
                                            resumeDelay: 1, onLog: { _ in })
        assert(audio.levels["speaker"] == 0.9)
        audio.levels["speaker"] = 0.8
        duck()
        assert(audio.levels["speaker"] == 0.2)
        controller.restoreIfNeeded { _ in }
        assert(audio.levels["speaker"] == 0.8)
        audio.levels["speaker"] = 0.9

        let speaker = audio.target
        let headset = VolumeTarget(id: 2, uid: "headset")
        duck()
        audio.target = headset
        controller.restoreIfNeeded { _ in }
        assert(audio.levels == ["speaker": 0.9, "headset": 0.2])

        duck()
        assert(audio.levels["headset"] == 0.05)
        audio.target = speaker
        duck()
        assert(audio.levels == ["speaker": 0.225, "headset": 0.2])
        audio.levels["speaker"] = 0.4
        controller.restoreIfNeeded { _ in }
        assert(audio.levels["speaker"] == 0.4)

        audio.writable = false
        duck()
        audio.writable = true
        audio.levels["speaker"] = 0.1
        controller.restoreIfNeeded { _ in }
        assert(audio.levels["speaker"] == 0.1)
        print("PASS: Device-specific ducking, manual adjustments and failed writes")
    }
}
