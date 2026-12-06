#if !APPSTORE
import AppKit
import AudioToolbox
import CoreAudio
import Foundation

@MainActor
final class FlowAudioDucking {
    static let shared = FlowAudioDucking()

    static let enabledDefaultsKey = "heyApexDuckBackgroundAudio"
    static let duckRatio: Float32 = 0.25

    struct SavedOutputState {
        let deviceID: AudioObjectID?
        let volume: Float32?
        let wasMuted: Bool
        let usedAppleScriptFallback: Bool
        let scriptVolume: Int?
    }

    private var savedState: SavedOutputState?
    private var terminationObserver: NSObjectProtocol?

    private init() {
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.restoreNow()
            }
        }
    }

    var isEnabled: Bool {
        get {
            if let explicit = UserDefaults.standard.object(forKey: Self.enabledDefaultsKey) as? Bool {
                return explicit
            }
            return HeyApexHudSync.shared.counts.dictationMuteBackground
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.enabledDefaultsKey)
        }
    }

    func duckForDictation() {
        guard isEnabled, savedState == nil else { return }
        let muteCompletely = HeyApexHudSync.shared.counts.dictationAudioMode == "mute"

        if let dev = Self.defaultOutputDevice(),
           let currentVol = Self.readVirtualVolume(device: dev) {
            let wasMuted = Self.readMute(device: dev) ?? false
            if wasMuted || currentVol <= 0.01 {
                savedState = SavedOutputState(
                    deviceID: dev,
                    volume: currentVol,
                    wasMuted: wasMuted,
                    usedAppleScriptFallback: false,
                    scriptVolume: nil
                )
                return
            }
            savedState = SavedOutputState(
                deviceID: dev,
                volume: currentVol,
                wasMuted: wasMuted,
                usedAppleScriptFallback: false,
                scriptVolume: nil
            )
            if muteCompletely {
                _ = Self.writeMute(device: dev, muted: true)
            } else {
                let target = max(0.04, min(currentVol, currentVol * Self.duckRatio))
                _ = Self.writeVirtualVolume(device: dev, volume: target)
            }
            return
        }

        Task.detached(priority: .userInitiated) {
            guard let snap = Self.readAppleScriptVolume() else { return }
            await MainActor.run {
                guard FlowAudioDucking.shared.savedState == nil else { return }
                FlowAudioDucking.shared.savedState = SavedOutputState(
                    deviceID: nil,
                    volume: nil,
                    wasMuted: snap.muted,
                    usedAppleScriptFallback: true,
                    scriptVolume: snap.volume
                )
                guard !snap.muted, snap.volume > 0 else { return }
                let nextVol = muteCompletely ? 0 : max(4, Int((Double(snap.volume) * Double(Self.duckRatio)).rounded()))
                Task.detached(priority: .userInitiated) {
                    if muteCompletely {
                        Self.runOsascript("set volume output muted true")
                    } else {
                        Self.runOsascript("set volume output volume \(nextVol)")
                    }
                }
            }
        }
    }

    func restoreNow() {
        guard let restore = savedState else { return }
        savedState = nil

        if !restore.usedAppleScriptFallback, let dev = restore.deviceID {
            if !restore.wasMuted {
                if HeyApexHudSync.shared.counts.dictationAudioMode == "mute" {
                    _ = Self.writeMute(device: dev, muted: false)
                }
                if let vol = restore.volume {
                    _ = Self.writeVirtualVolume(device: dev, volume: vol)
                }
            }
            return
        }

        if restore.usedAppleScriptFallback, !restore.wasMuted {
            let vol = restore.scriptVolume
            let unmute = HeyApexHudSync.shared.counts.dictationAudioMode == "mute"
            Task.detached(priority: .userInitiated) {
                if unmute {
                    Self.runOsascript("set volume output muted false")
                }
                if let vol {
                    Self.runOsascript("set volume output volume \(vol)")
                }
            }
        }
    }

    nonisolated private static func defaultOutputDevice() -> AudioObjectID? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    nonisolated private static func readVirtualVolume(device: AudioObjectID) -> Float32? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &volume)
        guard status == noErr else { return nil }
        return max(0, min(1, volume))
    }

    nonisolated private static func writeVirtualVolume(device: AudioObjectID, volume: Float32) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &addr) else { return false }
        var clamped = max(0, min(1, volume))
        let size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(device, &addr, 0, nil, size, &clamped) == noErr
    }

    nonisolated private static func readMute(device: AudioObjectID) -> Bool? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &muted) == noErr else { return nil }
        return muted != 0
    }

    nonisolated private static func writeMute(device: AudioObjectID, muted: Bool) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &addr) else { return false }
        var flag: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectSetPropertyData(device, &addr, 0, nil, size, &flag) == noErr
    }

    nonisolated private static func readAppleScriptVolume() -> (muted: Bool, volume: Int)? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = [
            "-e", "set s to (get volume settings)",
            "-e", "return ((output muted of s) as text) & \",\" & ((output volume of s) as text)"
        ]
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let parts = str.split(separator: ",")
            guard parts.count == 2, let vol = Int(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
            let muted = parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "true"
            return (muted, max(0, min(100, vol)))
        } catch {
            return nil
        }
    }

    nonisolated private static func runOsascript(_ script: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }
}
#endif
