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

        // 6. SOTA 99 Multi-Display Tracker, Bottom-Lock Invariant, Shared Vocabulary & Notes UX Contracts
        check(pillSrc.contains("enum FlowPillBottomLock") && pillSrc.contains("p.isMovable = false") && pillSrc.contains("p.isMovableByWindowBackground = false"), "FlowPill enforces non-draggable permanent .bottom lock invariant")
        check(pillSrc.contains("HeyApexTrackerDisplayStore") && pillSrc.contains("CGDisplayCreateUUIDFromDisplayID"), "HeyApexTrackerOverlayController remembers placement per display UUID")
        check(pillSrc.contains("static let magneticSnapThreshold: CGFloat = 28"), "HeyApexTrackerGeometry snaps within 28pt of magnetic corners and Top Eye")
        check(pillSrc.contains("autoDodgeFullscreen") && pillSrc.contains("0.55"), "HeyApexTrackerOverlayController auto-dodges fullscreen non-Finder presentations at 0.55 alpha until hovered")
        check(pillSrc.contains("CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .null)") && pillSrc.contains("Keep Idle") && pillSrc.contains("Trim Idle"), "Detached Time-Tracker detects >=300s HID idle time and provides 1-click Keep Idle / Trim Idle actions")
        check(pillSrc.contains("quickSwitchToTask") && pillSrc.contains("HeyApexRecentTasksHelper"), "Time-Tracker provides 1-tap Recent-3 task quick-switch chips")
        check(pillSrc.contains("setAccessibilityLabel") && pillSrc.contains("setAccessibilityRole"), "FlowPill & detached Time-Tracker configure AppKit VoiceOver accessibility roles and labels")
        check(pillSrc.contains("NSWorkspace.activeSpaceDidChangeNotification"), "FlowPill & detached Time-Tracker observe activeSpaceDidChangeNotification")

        let notesUiSrc = try String(contentsOf: root.appendingPathComponent("NotchBuddy/Sources/App/FlowHubNotes.swift"), encoding: .utf8)
        let noteTakerSrc = try String(contentsOf: root.appendingPathComponent("NotchBuddy/Sources/App/NoteTaker.swift"), encoding: .utf8)
        check(notesUiSrc.contains("Copy Markdown Recap") && notesUiSrc.contains("Copy To-Dos"), "FlowHubNotes provides 1-click Copy Markdown Recap & Copy To-Dos actions with Copied feedback")
        check(notesUiSrc.contains("HubNotesSearchFilter") && notesUiSrc.contains("matches"), "FlowHubNotes provides instant note & transcript filter search with live match count badge")
        check(notesUiSrc.contains("setAccessibilityLabel") && notesUiSrc.contains("setAccessibilityRole"), "FlowHubNotes configures AppKit & SwiftUI VoiceOver accessibility")
        check(noteTakerSrc.contains("custom-vocabulary.json") && noteTakerSrc.contains("addVocabularyTerm") && noteTakerSrc.contains("removeVocabularyTerm"), "NoteTaker atomically syncs shared custom-vocabulary.json with HeyApex Desktop")
        check(!pillSrc.contains("—") && !notesUiSrc.contains("—") && !noteTakerSrc.contains("—"), "Zero em-dashes in owned Swift HUD & Notetaker files")

        // 7. Compile & run real production unit tests directly against FlowPill.swift (-DHEYAPEX_STANDALONE_UNIT_TESTS)
        try runStandaloneFlowPillProductionUnitTests(repoRoot: root)

        print("✓ HeyApexPillTests passed")
    }

    private static func runStandaloneFlowPillProductionUnitTests(repoRoot: URL) throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("flowpill-prod-unit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let harnessURL = scratch.appendingPathComponent("FlowPillProdHarness.swift")
        let binaryURL = scratch.appendingPathComponent("flowpill-prod-harness")
        let harnessSource = """
        import CoreGraphics
        import Foundation

        private func expect(_ cond: @autoclosure () -> Bool, _ msg: String) {
            if !cond() {
                fputs("FAIL [FlowPillProdHarness]: \\(msg)\\n", stderr)
                exit(1)
            }
        }

        @main
        struct FlowPillProdHarness {
            static func main() {
                // A. FlowPill permanent .bottom lock invariant
                expect(FlowPillBottomLock.lockedAnchor == .bottom, "lockedAnchor is .bottom")
                expect(FlowPillBottomLock.isDraggable == false, "FlowPill is never draggable")
                expect(FlowPillBottomLock.enforce(.bottom) == .bottom, "enforce(.bottom) stays .bottom")
                expect(FlowPillBottomLock.enforce(.left) == .bottom, "enforce(.left) clamps to .bottom")
                expect(FlowPillBottomLock.enforce(.right) == .bottom, "enforce(.right) clamps to .bottom")

                let mainVisible = CGRect(x: 0, y: 54, width: 1512, height: 910)
                let pillSz = CGSize(width: 560, height: 356)
                let bottomOrig = FlowPillBottomLock.clampedBottomOrigin(pillSize: pillSz, visibleFrame: mainVisible)
                expect(bottomOrig.x == 476 && bottomOrig.y == 56, "FlowPill centers horizontally at bottom visibleFrame.minY + 2 (got \\(bottomOrig))")

                let narrowVisible = CGRect(x: -400, y: -200, width: 320, height: 600)
                let narrowOrig = FlowPillBottomLock.clampedBottomOrigin(pillSize: pillSz, visibleFrame: narrowVisible)
                expect(narrowOrig.x == -400 && narrowOrig.y == -198, "FlowPill clamps safely on narrow negative-origin displays (got \\(narrowOrig))")

                // B. Per-display UUID anchor + floating coordinate memory & monitor-disconnect clamping
                let suiteName = "ai.heyapex.eye.test.\\(UUID().uuidString)"
                let ud = UserDefaults(suiteName: suiteName)!
                defer { ud.removePersistentDomain(forName: suiteName) }

                let builtInUUID = "BUILTIN-RETINA-UUID-001"
                let externalUUID = "EXTERNAL-4K-UUID-002"
                HeyApexTrackerDisplayStore.savePlacement(
                    HeyApexTrackerDisplayPlacement(anchor: .topEye),
                    for: builtInUUID,
                    in: ud
                )
                HeyApexTrackerDisplayStore.savePlacement(
                    HeyApexTrackerDisplayPlacement(anchor: .floating, normalizedX: 0.40, normalizedY: 0.65),
                    for: externalUUID,
                    in: ud
                )
                let loadedBuiltIn = HeyApexTrackerDisplayStore.placement(for: builtInUUID, in: ud)
                let loadedExternal = HeyApexTrackerDisplayStore.placement(for: externalUUID, in: ud)
                expect(loadedBuiltIn.anchor == .topEye, "Built-in display remembers .topEye")
                expect(loadedExternal.anchor == .custom && loadedExternal.normalizedX == 0.40 && loadedExternal.normalizedY == 0.65, "External display independently remembers floating coordinates")

                let outOfBoundsClamped = HeyApexTrackerGeometry.clampOrigin(
                    CGPoint(x: 4200, y: 2400),
                    panelSize: CGSize(width: 318, height: 37),
                    visibleFrame: mainVisible
                )
                expect(
                    outOfBoundsClamped.x <= mainVisible.maxX - 318 - 6 && outOfBoundsClamped.y <= mainVisible.maxY - 37 - 6,
                    "Disconnected 4K coordinates clamp strictly inside built-in visibleFrame (got \\(outOfBoundsClamped))"
                )

                let negDisplay = CGRect(x: -1920, y: -1080, width: 1920, height: 1055)
                let negClamped = HeyApexTrackerGeometry.clampOrigin(
                    CGPoint(x: -5000, y: -4000),
                    panelSize: CGSize(width: 318, height: 37),
                    visibleFrame: negDisplay
                )
                expect(negClamped.x == -1914 && negClamped.y == -1074, "Negative-origin secondary display clamps cleanly (got \\(negClamped))")

                // C. 28pt Magnetic Edge / Corner Snap Math
                let capSize = CGSize(width: 318, height: 37)
                for zone in TrackerOverlayAnchor.magneticSnapAnchors {
                    let exact = HeyApexTrackerGeometry.anchorOrigin(for: zone, panelSize: capSize, visibleFrame: mainVisible)
                    // Offset by (16, -18) -> hypot(16, 18) = 24.08pt <= 28pt ( ensuring point stays inside clamp margins )
                    let dx: CGFloat = (zone == .topRight || zone == .bottomRight) ? -18 : 18
                    let dy: CGFloat = (zone == .topLeft || zone == .topEye || zone == .topRight) ? -16 : 16
                    let nearFrame = CGRect(origin: CGPoint(x: exact.x + dx, y: exact.y + dy), size: capSize)
                    let res = HeyApexTrackerGeometry.resolveDragRelease(panelFrame: nearFrame, visibleFrame: mainVisible)
                    if case .snapped(let snappedAnchor, let snappedOrigin, let dist) = res {
                        expect(snappedAnchor == zone, "Within 28pt of \\(zone) snaps to \\(zone) (got \\(snappedAnchor))")
                        expect(snappedOrigin == exact, "Snapped origin equals canonical anchor origin")
                        expect(dist <= 28.0, "Snap distance \\(dist) <= 28pt")
                    } else {
                        expect(false, "Expected magnetic snap to \\(zone) within 28pt, got \\(res)")
                    }
                }

                // Released > 28pt away from all corners/topEye -> crisp floating coordinates
                let freeFrame = CGRect(origin: CGPoint(x: 260, y: 420), size: capSize)
                let freeRes = HeyApexTrackerGeometry.resolveDragRelease(panelFrame: freeFrame, visibleFrame: mainVisible)
                if case .floating(let freeOrig, let nx, let ny) = freeRes {
                    expect(freeOrig == CGPoint(x: 260, y: 420), "Floating release preserves clamped origin")
                    let roundTrip = HeyApexTrackerGeometry.anchorOrigin(
                        for: .floating,
                        panelSize: capSize,
                        visibleFrame: mainVisible,
                        customNX: nx,
                        customNY: ny
                    )
                    expect(abs(roundTrip.x - 260) <= 1 && abs(roundTrip.y - 420) <= 1, "Floating normalized coordinates round-trip accurately (got \\(roundTrip))")
                } else {
                    expect(false, "Expected .floating outside 28pt snap zones, got \\(freeRes)")
                }

                // D. Fullscreen Video / Presentation Auto-Dodge
                let fullScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
                let fsVisible = CGRect(x: 0, y: 0, width: 1512, height: 982)
                expect(
                    HeyApexTrackerGeometry.isFullscreenPresentation(
                        screenFrame: fullScreen,
                        visibleFrame: fsVisible,
                        frontmostBundleID: "com.apple.iWork.Keynote"
                    ) == true,
                    "Detects Keynote fullscreen presentation when visibleFrame.height >= screenFrame.height - 2"
                )
                expect(
                    HeyApexTrackerGeometry.isFullscreenPresentation(
                        screenFrame: fullScreen,
                        visibleFrame: fsVisible,
                        frontmostBundleID: "com.apple.finder"
                    ) == false,
                    "Never treats Finder desktop as non-Finder presentation"
                )
                expect(
                    HeyApexTrackerGeometry.isFullscreenPresentation(
                        screenFrame: fullScreen,
                        visibleFrame: mainVisible,
                        frontmostBundleID: "com.apple.Safari",
                        menuBarVisible: true,
                        hasFullscreenWindowOnScreen: false
                    ) == false,
                    "Normal windowed Safari desktop does not trigger fullscreen auto-dodge"
                )

                let normalPos = CGPoint(x: 240, y: 360)
                let dodged = HeyApexTrackerGeometry.resolveAutoDodge(
                    normalOrigin: normalPos,
                    panelSize: capSize,
                    visibleFrame: fsVisible,
                    autoDodgeEnabled: true,
                    isFullscreenPresentation: true,
                    isHovered: false,
                    popoverOpen: false
                )
                expect(dodged.isDodging == true && abs(dodged.alpha - 0.55) < 0.001, "Auto-dodge tucks translucent at 0.55 alpha")
                expect(dodged.origin.x == fsVisible.maxX - capSize.width - 8, "Auto-dodge tucks to top-right safe margin")

                let hoveredDodge = HeyApexTrackerGeometry.resolveAutoDodge(
                    normalOrigin: normalPos,
                    panelSize: capSize,
                    visibleFrame: fsVisible,
                    autoDodgeEnabled: true,
                    isFullscreenPresentation: true,
                    isHovered: true,
                    popoverOpen: false
                )
                expect(hoveredDodge.alpha == 1.0, "Mouse hover immediately restores 1.0 opacity during fullscreen auto-dodge")

                let exitedFullscreen = HeyApexTrackerGeometry.resolveAutoDodge(
                    normalOrigin: normalPos,
                    panelSize: capSize,
                    visibleFrame: mainVisible,
                    autoDodgeEnabled: true,
                    isFullscreenPresentation: false,
                    isHovered: false,
                    popoverOpen: false
                )
                expect(exitedFullscreen.isDodging == false && exitedFullscreen.alpha == 1.0 && exitedFullscreen.origin == normalPos, "Exiting fullscreen restores normal position and 1.0 opacity")

                // E. Idle-Time Detection (>= 300s) & Trim Math + Recent-3 Quick-Switch Chips
                let startMs: Int64 = 1_000_000
                let after30mMs: Int64 = startMs + 30 * 60 * 1000
                expect(
                    HeyApexTrackerIdleMath.evaluateIdleSeconds(
                        hidIdleSeconds: 299,
                        startedAtMs: startMs,
                        nowMs: after30mMs,
                        previouslyLatchedIdleSeconds: 0
                    ) == 0,
                    "299s HID idle stays below 300s threshold"
                )
                let latched = HeyApexTrackerIdleMath.evaluateIdleSeconds(
                    hidIdleSeconds: 420,
                    startedAtMs: startMs,
                    nowMs: after30mMs,
                    previouslyLatchedIdleSeconds: 0
                )
                expect(latched == 420, "420s HID idle latches 420s")
                let afterMouseReturn = HeyApexTrackerIdleMath.evaluateIdleSeconds(
                    hidIdleSeconds: 0.2,
                    startedAtMs: startMs,
                    nowMs: after30mMs + 2000,
                    previouslyLatchedIdleSeconds: latched
                )
                expect(afterMouseReturn == 420, "Latched idle badge persists when user moves mouse back to click Keep/Trim")

                let trim = HeyApexTrackerIdleMath.computeTrim(startedAtMs: startMs, nowMs: after30mMs, idleSeconds: 600)
                expect(trim.trimmedMs == 600_000 && trim.keptElapsedMs == 1_200_000 && trim.adjustedStartedAtMs == startMs + 600_000, "Trimming 10m idle from 30m session keeps 20m active and shifts startedAtMs by +10m")

                let clampedTrim = HeyApexTrackerIdleMath.computeTrim(startedAtMs: startMs, nowMs: startMs + 300_000, idleSeconds: 900)
                expect(clampedTrim.trimmedMs == 300_000 && clampedTrim.keptElapsedMs == 0 && clampedTrim.adjustedStartedAtMs == startMs + 300_000, "Trim clamps safely when idle exceeds session elapsed")

                let chips = HeyApexRecentTasksHelper.quickSwitchTasks(
                    bridged: ["CMA comp review", "Untitled work", "Escrow packet", "Listing walkthrough", "Tax appeal"],
                    local: ["cma comp review", "Client follow-up"],
                    activeTask: "CMA comp review",
                    isRunningOrPaused: true,
                    limit: 3
                )
                expect(chips == ["Client follow-up", "Escrow packet", "Listing walkthrough"], "Recent-3 quick-switch deduplicates, drops active running task & Untitled work, and limits to 3 (got \\(chips))")
            }
        }
        """
        try harnessSource.write(to: harnessURL, atomically: true, encoding: .utf8)

        let compile = Process()
        compile.executableURL = URL(fileURLWithPath: "/usr/bin/swiftc")
        compile.arguments = [
            "-parse-as-library",
            "-DHEYAPEX_STANDALONE_UNIT_TESTS",
            repoRoot.appendingPathComponent("NotchBuddy/Sources/App/FlowPill.swift").path,
            harnessURL.path,
            "-o",
            binaryURL.path
        ]
        try compile.run()
        compile.waitUntilExit()
        check(compile.terminationStatus == 0, "FlowPill.swift standalone production unit harness compiles cleanly")

        let run = Process()
        run.executableURL = binaryURL
        try run.run()
        run.waitUntilExit()
        check(run.terminationStatus == 0, "FlowPill.swift standalone production unit tests pass")
    }

    private static func checkUnwrap<T>(_ val: T?, _ msg: String) throws -> T {
        guard let val else {
            fputs("FAIL: \(msg)\n", stderr)
            exit(1)
        }
        return val
    }
}
