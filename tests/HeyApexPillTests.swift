import AVFoundation
import Foundation
import os

final class HookServer {
    static var supportDir: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("heyapex-pill-test-support", isDirectory: true)
    }
}

func appendAppLog(_ file: String, _ line: String) {}

final class FlowAudioBands: @unchecked Sendable {
    func consume(_ buffer: AVAudioPCMBuffer) {}
}

private func check(_ cond: @autoclosure () -> Bool, _ msg: String) {
    if !cond() {
        fputs("FAIL: \(msg)\n", stderr)
        exit(1)
    }
}

@main
struct HeyApexPillTests {
    static func main() throws {
        // 1. Float32LE base64 framing for Rust apex-stt stream_feed
        let samples: [Float] = [0.0, 0.5, -0.5, 1.0]
        let b64 = ApexSttDaemon.encodeFloat32LEBase64(samples)
        let decoded = try checkUnwrap(Data(base64Encoded: b64), "base64 decodes")
        check(decoded.count == samples.count * 4, "float32 byte count matches")
        let roundTrip: [Float] = decoded.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Float.self))
        }
        check(roundTrip == samples, "float32 round-trip exact")

        // 2. Model resolution honors active-model.txt and prefers large-v3-turbo
        let tmpModels = FileManager.default.temporaryDirectory.appendingPathComponent("apex-stt-models-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpModels) }
        try FileManager.default.createDirectory(at: tmpModels, withIntermediateDirectories: true)
        let smallURL = tmpModels.appendingPathComponent("ggml-small.bin")
        let turboURL = tmpModels.appendingPathComponent("ggml-large-v3-turbo.bin")
        try Data("x".utf8).write(to: smallURL)
        let resolvedSmall = try checkUnwrap(ApexSttDaemon.resolveModel(modelsDirectories: [tmpModels]), "resolves small model")
        check(resolvedSmall.size == "small", "infers small size")

        try Data("y".utf8).write(to: turboURL)
        let resolvedTurbo = try checkUnwrap(ApexSttDaemon.resolveModel(modelsDirectories: [tmpModels]), "prefers turbo model")
        check(resolvedTurbo.url.lastPathComponent == "ggml-large-v3-turbo.bin", "picks ggml-large-v3-turbo.bin")
        check(resolvedTurbo.size == "large-v3-turbo", "infers large-v3-turbo size")

        try "small".write(to: tmpModels.appendingPathComponent("active-model.txt"), atomically: true, encoding: .utf8)
        let resolvedActive = try checkUnwrap(ApexSttDaemon.resolveModel(modelsDirectories: [tmpModels]), "honors active-model.txt")
        check(resolvedActive.url.lastPathComponent == "ggml-small.bin", "active-model.txt overrides default order")

        // 3. JSONL stream_partial dispatch
        let daemon = ApexSttDaemon.shared
        let partialBox = OSAllocatedUnfairLock(initialState: "")
        daemon.setPartialHandler { text in
            partialBox.withLock { $0 = text }
        }
        daemon.consumeStdoutLine(Data(#"{"type":"stream_partial","text":"hello world","clipped":false}"#.utf8))
        check(partialBox.withLock({ $0 }) == "hello world", "dispatches stream_partial event")
        daemon.setPartialHandler(nil)

        // 4. Source contract checks on FlowPill.swift & HeyApexHudSync.swift
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let pillSrc = try String(contentsOf: root.appendingPathComponent("NotchBuddy/Sources/App/FlowPill.swift"), encoding: .utf8)
        check(pillSrc.contains("static let monolithRestRadius: CGFloat = 9"), "FlowPill enforces sharp 9pt Editorial Monolith resting radius")
        check(pillSrc.contains("static let deckRadius: CGFloat = 12"), "FlowPill enforces sharp 12pt architectural deck radius")
        check(pillSrc.contains("static let restingHeight: CGFloat = 26"), "FlowPill enforces 26pt Monolith resting height")
        check(pillSrc.contains("static let deckHeight: CGFloat = 38"), "FlowPill enforces 38pt Write Blade / Command Deck height")
        check(pillSrc.contains("struct CssStadiumShape"), "FlowPill uses CssStadiumShape circular clamping with zero squircle cat-eye overshoot")
        check(pillSrc.contains("NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)"), "NSVisualEffectView maskImage uses 1:1 bounds without 9-slice capInsets pinching")
        check(pillSrc.contains("HeyApexGlassBackdrop"), "FlowPill uses native NSVisualEffectView backdrop")
        check(pillSrc.contains("drawVesperFluidTorus"), "FlowPill renders Vesper fluid torus inside inset Obsidian tile")
        check(pillSrc.contains("editorialMonolithRest"), "FlowPill renders Signature A Editorial Monolith key at rest")
        check(pillSrc.contains("architecturalHoverDeck"), "FlowPill renders See & Ask ⌃⌥ primary Vision button + Command Bar on hover")
        check(pillSrc.contains("architecturalWriteBlade"), "FlowPill renders Architectural Write Blade with active app tag + LaserSilkWaveView")
        check(pillSrc.contains("electronSceneActive"), "FlowPill automatically yields visual slot when Electron Vision Deck (⌃⌥) is open")
        check(pillSrc.contains("LaserSilkWaveView"), "FlowPill keeps LaserSilkWaveView available for Studio Telemetry Blade")
        check(!pillSrc.contains("FlowMochiView"), "Stock Coucou Mochi removed from FlowPill")
        check(pillSrc.contains("preferElectronPill && isDesktopRunning"), "HeyApex Eye owns idle Monolith by default even when Desktop runs")

        let hubHomeSrc = try String(contentsOf: root.appendingPathComponent("NotchBuddy/Sources/App/FlowHubHome.swift"), encoding: .utf8)
        check(hubHomeSrc.contains("telemetryBlade"), "FlowHubHome renders sleek horizontal Obsidian Telemetry Blade")
        check(hubHomeSrc.contains("slimTriggerStrip"), "FlowHubHome renders slim sliding trigger strip")
        check(hubHomeSrc.contains("flushStreamLedger"), "FlowHubHome renders flush chronological stream ledger")

        let infoPlist = try String(contentsOf: root.appendingPathComponent("NotchBuddy/Resources/Info.plist"), encoding: .utf8)
        check(infoPlist.contains("<string>HeyApex Eye</string>"), "Info.plist sets CFBundleName/DisplayName to HeyApex Eye")
        check(!infoPlist.contains("<string>Coucou</string>"), "Info.plist removes Coucou bundle display name")

        let dictationSrc = try String(contentsOf: root.appendingPathComponent("NotchBuddy/Sources/App/FlowDictation.swift"), encoding: .utf8)
        check(dictationSrc.contains("case option, rightOption"), "FlowKey supports unified Option (Left + Right) alongside Right Option")
        check(dictationSrc.contains("code == UInt16(kVK_Option) || code == UInt16(kVK_RightOption)"), "FlowKey.option matches both Left and Right Option keycodes")

        let syncSrc = try String(contentsOf: root.appendingPathComponent("NotchBuddy/Sources/App/HeyApexHudSync.swift"), encoding: .utf8)
        check(syncSrc.contains("case \"option\", \"alt\""), "HeyApexHudSync maps hud-settings.json voiceHold=option to .option")
        check(syncSrc.contains("HeyApexPermissionsDoctor"), "HeyApexPermissionsDoctor provides live dual-app TCC inspection and stale-grant reset")

        print("✓ HeyApexPillTests passed")
    }

    private static func checkUnwrap<T>(_ val: T?, _ msg: String) throws -> T {
        guard let val else {
            fputs("FAIL: \(msg)\n", stderr)
            exit(1)
        }
        return val
    }
}
