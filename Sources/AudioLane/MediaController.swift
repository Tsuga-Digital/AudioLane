import Foundation

struct VolumeTarget: Equatable {
    let id: UInt32
    let uid: String
}

protocol OutputVolumeControl {
    func volumeTarget() -> VolumeTarget?
    func volume(for target: VolumeTarget) -> Float?
    func setVolume(_ volume: Float, for target: VolumeTarget) -> Bool
}

final class MediaController {
    private let audio: OutputVolumeControl
    private var ducked: (device: VolumeTarget, original: Float, applied: Float)?
    #if !APP_STORE
    private var pausedSpotify = false
    private var pausedMusic = false
    #endif
    private var isActive = false
    private var releaseWorkItem: DispatchWorkItem?

    init(audio: OutputVolumeControl) {
        self.audio = audio
    }

    func handleMicrophoneActivity(isRunning: Bool, action: MediaAction, duckPercent: Double, resumeDelay: Double, onLog: @escaping (String) -> Void) {
        guard action != .none else {
            restoreIfNeeded(onLog: onLog)
            return
        }

        if isRunning {
            releaseWorkItem?.cancel()
            releaseWorkItem = nil
            if action == .duck {
                let device = audio.volumeTarget()
                if ducked?.device == device, isActive { return }
                restoreVolume(onLog: onLog)
                isActive = true
                guard let device, let original = audio.volume(for: device) else { return }

                let target = max(0, min(1, Float(duckPercent / 100) * original))
                if audio.setVolume(target, for: device) {
                    ducked = (device, original, target)
                    onLog("Lowered volume to \(Int((target * 100).rounded()))%")
                }
                return
            }

    #if !APP_STORE
            restoreVolume(onLog: onLog)
            guard !isActive else { return }
            isActive = true

            pauseMediaApps(onLog: onLog)
    #endif
        } else {
            guard isActive, releaseWorkItem == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                self?.releaseWorkItem = nil
                self?.restoreIfNeeded(onLog: onLog)
            }
            releaseWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.2, resumeDelay), execute: work)
        }
    }

    func restoreIfNeeded(onLog: @escaping (String) -> Void) {
        releaseWorkItem?.cancel()
        releaseWorkItem = nil
        guard isActive else { return }
        isActive = false

        restoreVolume(onLog: onLog)

    #if !APP_STORE
        if pausedSpotify || pausedMusic {
            resumeMediaApps(onLog: onLog)
        }
    #endif
    }

    func restoreVolume(onLog: (String) -> Void) {
        guard let saved = ducked else { return }
        ducked = nil

        // Leave manual adjustments alone, and never apply one device's level to another.
        guard let current = audio.volume(for: saved.device),
              abs(current - saved.applied) < 0.01 else { return }
        if audio.setVolume(saved.original, for: saved.device) {
            onLog("Restored volume to \(Int((saved.original * 100).rounded()))%")
        }
    }

    #if !APP_STORE
    // MARK: - Apple Events (osascript)

    private func pauseMediaApps(onLog: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let spotifyState = self.runAppleScript("""
                if application "Spotify" is running then
                    tell application "Spotify" to return player state as string
                end if
                return "stopped"
            """)
            if spotifyState == "playing" {
                _ = self.runAppleScript("tell application \"Spotify\" to pause")
                DispatchQueue.main.async {
                    self.pausedSpotify = true
                    onLog("Paused Spotify while mic is active")
                }
            }

            let musicState = self.runAppleScript("""
                if application "Music" is running then
                    tell application "Music" to return player state as string
                end if
                return "stopped"
            """)
            if musicState == "playing" {
                _ = self.runAppleScript("tell application \"Music\" to pause")
                DispatchQueue.main.async {
                    self.pausedMusic = true
                    onLog("Paused Apple Music while mic is active")
                }
            }
        }
    }

    private func resumeMediaApps(onLog: @escaping (String) -> Void) {
        let shouldResumeSpotify = pausedSpotify
        let shouldResumeMusic = pausedMusic
        pausedSpotify = false
        pausedMusic = false

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            if shouldResumeSpotify {
                _ = self.runAppleScript("""
                    if application "Spotify" is running then
                        tell application "Spotify" to play
                    end if
                """)
                DispatchQueue.main.async {
                    onLog("Resumed Spotify")
                }
            }
            if shouldResumeMusic {
                _ = self.runAppleScript("""
                    if application "Music" is running then
                        tell application "Music" to play
                    end if
                """)
                DispatchQueue.main.async {
                    onLog("Resumed Apple Music")
                }
            }
        }
    }

    private func runAppleScript(_ source: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
    #endif
}
