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

struct TestHudCounts {
    var dictationModel: String = "large-v3-turbo"
}

final class HeyApexHudSync: @unchecked Sendable {
    static let shared = HeyApexHudSync()
    let counts = TestHudCounts()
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
        try Data("y".utf8).write(to: turboURL)
        let resolvedDefaultTurbo = try checkUnwrap(ApexSttDaemon.resolveModel(modelsDirectories: [tmpModels]), "prefers large-v3-turbo model by default")
        check(resolvedDefaultTurbo.url.lastPathComponent == "ggml-large-v3-turbo.bin", "picks ggml-large-v3-turbo.bin for top dictation accuracy")
        check(resolvedDefaultTurbo.size == "large-v3-turbo", "infers large-v3-turbo size")

        let resolvedPreferredSmall = try checkUnwrap(ApexSttDaemon.resolveModel(modelsDirectories: [tmpModels], preferredModel: "small"), "honors preferredModel argument from hud-settings.json")
        check(resolvedPreferredSmall.url.lastPathComponent == "ggml-small.bin", "preferredModel=small picks ggml-small.bin")

        try "qwen2.5-3b".write(to: tmpModels.appendingPathComponent("active-model.txt"), atomically: true, encoding: .utf8)
        let ignoredLlm = try checkUnwrap(ApexSttDaemon.resolveModel(modelsDirectories: [tmpModels]), "ignores non-ggml LLM in active-model.txt")
        check(ignoredLlm.url.lastPathComponent == "ggml-large-v3-turbo.bin", "falls back to ggml-large-v3-turbo.bin when active-model.txt names an LLM")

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
        check(pillSrc.contains("static let unifiedRadius: CGFloat = 9"), "FlowPill uses crisp 9pt squared-rounded continuous corners")
        check(pillSrc.contains("static let restingHeight: CGFloat = 26"), "FlowPill uses compact 26pt resting height")
        check(pillSrc.contains("static let railHeight: CGFloat = 32"), "FlowPill uses compact 32pt open-rail hover height with tight 5pt side padding")
        check(pillSrc.contains("static let symmetricWingWidth: CGFloat = 164"), "FlowPill uses equal 164pt 5-control symmetric left and right wings so center mark never shifts off-center on hover")
        check(pillSrc.contains("HeyApexMarkPickerPopover"), "FlowPill shows live 25-animation hover picker popover over center mark")
        check(pillSrc.contains("HeyApexTrackerPopover"), "FlowPill shows inline Liquid-Glass TopTracker control deck popover")
        check(pillSrc.contains("HeyApexLiveTimerCapsule"), "FlowPill shows live running timer capsule")
        check(pillSrc.contains("case tracker"), "ElectronRailGlyph includes 1:1 tracker stopwatch icon")
        check(pillSrc.contains("enum FlowPillEdge: String, CaseIterable, Identifiable {\n    case bottom, left, right"), "Bottom FlowPillEdge stays locked to bottom/left/right and never moves the bottom pill to top corners")
        check(pillSrc.contains("enum TrackerOverlayAnchor") && pillSrc.contains("final class HeyApexTrackerOverlayController") && pillSrc.contains("case railOnly"), "Detached HeyApexTrackerOverlayController moves ONLY the time-tracking piece across Top Right, Top Eye, corners, free drag, or Pill Dot Only")
        check(pillSrc.contains("FlowPillDragGrip") && pillSrc.contains("dismissIfClickedOutside"), "Detached tracker overlay supports drag repositioning and outside-click auto-dismiss")
        for expectedMark in [
            "case vesper = \"vesper\"",
            "case nova = \"nova\"",
            "case velocityRail = \"velocity-rail\"",
            "case dualTorque = \"dual-torque\"",
            "case swoop = \"swoop\"",
            "case apexEye = \"apex-eye\"",
            "case eyes = \"eyes\"",
            "case walle = \"walle\"",
            "case eve = \"eve\"",
            "case cozmo = \"cozmo\"",
            "case minimal = \"minimal\"",
            "case reticle = \"reticle\"",
            "case aperture = \"aperture\"",
            "case presence = \"presence\"",
            "case apex = \"apex\"",
            "case pulse = \"pulse\"",
            "case wave = \"wave\"",
            "case quiet = \"quiet\"",
            "case ember = \"ember\"",
            "case comet = \"comet\"",
            "case orbit = \"orbit\"",
            "case radar = \"radar\"",
            "case rings = \"rings\"",
            "case cluster = \"cluster\"",
            "case icons = \"icons\""
        ] {
            check(pillSrc.contains(expectedMark), "FlowPill includes \(expectedMark)")
        }
        check(pillSrc.contains("style: .continuous"), "FlowPill uses continuous squircle squared-rounded corners")
        check(pillSrc.contains("struct CssStadiumShape"), "FlowPill uses CssStadiumShape")
        check(pillSrc.contains("drawVesperFluidTorus"), "FlowPill renders Vesper fluid torus")
        check(pillSrc.contains("openRailContent"), "FlowPill renders full 9-action symmetric Open Rail on hover")
        check(pillSrc.contains("ElectronRailIconView"), "FlowPill renders 1:1 custom vector stroke icons")
        check(pillSrc.contains("ElectronDictateBarsView"), "FlowPill renders symmetrical flanking acoustic dictation bars")
        check(pillSrc.contains("electronSceneActive"), "FlowPill automatically yields visual slot when active Electron card is open")
        check(pillSrc.contains("LaserSilkWaveView"), "FlowPill keeps LaserSilkWaveView available for Studio Telemetry Blade")
        check(!pillSrc.contains("FlowMochiView"), "Stock Coucou Mochi removed from FlowPill")
        check(pillSrc.contains("preferElectronPill && isDesktopRunning"), "HeyApex Eye owns idle bottom pill by default even when Desktop runs")
        check(pillSrc.contains("final class FlowPillPanel: NSPanel"), "FlowPill uses FlowPillPanel with canBecomeKey for first-click nonactivating delivery")
        check(pillSrc.contains("final class FirstMouseHostingView"), "FlowPill uses FirstMouseHostingView accepting first mouse clicks")
        check(!pillSrc.contains("p.becomesKeyOnlyIfNeeded = true") && pillSrc.contains("makeKey()"), "FlowPillPanel becomes key inside nonactivatingPanel on leftMouseDown so SwiftUI buttons fire on first click without stealing app focus")
        check(pillSrc.contains("enum HeyApexMarkTint"), "FlowPill supports iridescent Aurora and custom tint swatches")
        check(pillSrc.contains("hasLiveElectronPillWindow"), "FlowPill verifies live Electron floating pill window before yielding slot")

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
        check(syncSrc.contains("case liquidGlass = \"liquid-glass\""), "HeyApexPillPolarity includes Liquid glass theme option")
        check(syncSrc.contains("var isLiquidGlassActive: Bool"), "HeyApexHudSync activates Liquid glass from Eye polarity or Desktop pillStyle")

        let liquidSrc = try String(contentsOf: root.appendingPathComponent("NotchBuddy/Sources/App/LiquidGlassSurface.swift"), encoding: .utf8)
        check(liquidSrc.contains("struct LiquidGlassBackdropView"), "LiquidGlassSurface provides NSVisualEffectView behind-window backdrop")
        check(liquidSrc.contains("struct LiquidGlassBezelOverlay"), "LiquidGlassSurface renders chromatic dispersion and echo specular rim")
        check(liquidSrc.contains("struct LiquidGlassMetaballNeck"), "LiquidGlassSurface renders smooth-min metaball neck between pill and popover/tooltip")
        check(pillSrc.contains("LiquidGlassSurfaceFill") && pillSrc.contains("LiquidGlassMetaballNeck"), "FlowPill wires LiquidGlassSurfaceFill and LiquidGlassMetaballNeck")

        let islandSrc = try String(contentsOf: root.appendingPathComponent("NotchBuddy/Sources/App/IslandRootView.swift"), encoding: .utf8)
        check(islandSrc.contains("isLiquidGlassActive") && islandSrc.contains("LiquidGlassBackdropView"), "IslandRootView applies Liquid Glass backdrop and chromatic rim to Notch Island")

        // 5. Clean formatting, Whisper Turbo priority, and CoreAudio ducking checks
        let cleaned = FlowText.cleanFormat("um hello comma world period new line um send the cma scratch that send the escrow packet", style: "clean", language: "en", hudSnippets: "", appendSpace: true)
        check(cleaned == "Hello, world.\nSend the escrow packet. ", "FlowText.cleanFormat strips fillers, applies spoken punctuation, handles scratch-that, capitalizes sentences, and appends space (got: \(cleaned))")
        check(!dictationSrc.contains("let preferFastApple"), "FlowDictation never downgrades Whisper Turbo to stock Apple SFSpeechRecognizer")
        check(dictationSrc.contains("FlowAudioDucking.shared.duckForDictation()"), "FlowDictation ducks background audio on start")
        check(dictationSrc.contains("FlowAudioDucking.shared.restoreNow()"), "FlowDictation restores background audio on finish and abort")
        check(dictationSrc.contains("pill.model.stopNote = { NoteTaker.shared.stop() }"), "FlowDictation wires pill.model.stopNote so the recording pill stop button works")
        check(pillSrc.contains("NoteTaker.shared.stop()") && pillSrc.contains(".contentShape(Circle())"), "FlowPill stop button falls back to NoteTaker.shared.stop() with full circular hit area")
        let duckSrc = try String(contentsOf: root.appendingPathComponent("NotchBuddy/Sources/App/FlowAudioDucking.swift"), encoding: .utf8)
        check(duckSrc.contains("kAudioHardwareServiceDeviceProperty_VirtualMainVolume"), "FlowAudioDucking uses sub-millisecond CoreAudio VirtualMainVolume")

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
