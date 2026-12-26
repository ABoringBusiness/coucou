#if !APPSTORE
import CoreGraphics
import Foundation

enum FlowPillEdge: String, CaseIterable, Identifiable {
    case bottom, left, right
    var id: String { rawValue }

    var label: String {
        switch self {
        case .bottom: return String(localized: "flow.edge.bottom")
        case .left:   return String(localized: "flow.edge.left")
        case .right:  return String(localized: "flow.edge.right")
        }
    }
}

/// Hard invariant guard: the main `FlowPill` stays permanently locked at `.bottom`
/// (`anchor == .bottom`), clamped horizontally inside `visibleFrame`, and never draggable.
enum FlowPillBottomLock {
    static let lockedAnchor: FlowPillEdge = .bottom
    static let isDraggable: Bool = false

    static func enforce(_ requested: FlowPillEdge) -> FlowPillEdge {
        .bottom
    }

    static func clampedBottomOrigin(
        pillSize: CGSize,
        visibleFrame: CGRect,
        bottomPadding: CGFloat = 2
    ) -> CGPoint {
        guard visibleFrame.width > 0, visibleFrame.height > 0 else {
            return .zero
        }
        let idealX = visibleFrame.midX - pillSize.width * 0.5
        let minX = visibleFrame.minX
        let maxX = max(minX, visibleFrame.maxX - pillSize.width)
        let clampedX = idealX.isFinite ? min(max(minX, idealX), maxX) : minX
        let rawY = visibleFrame.minY + bottomPadding
        let maxY = max(visibleFrame.minY, visibleFrame.maxY - pillSize.height)
        let clampedY = rawY.isFinite ? min(max(visibleFrame.minY, rawY), maxY) : visibleFrame.minY
        return CGPoint(x: round(clampedX), y: round(clampedY))
    }
}

enum TrackerOverlayAnchor: String, CaseIterable, Identifiable, Codable, Sendable {
    case topRight
    case topEye
    case topLeft
    case bottomRight
    case bottomLeft
    case abovePill
    case railOnly
    case custom

    static var floating: TrackerOverlayAnchor { .custom }

    var id: String { rawValue }

    static var presetCases: [TrackerOverlayAnchor] {
        [.topRight, .topEye, .topLeft, .bottomRight, .bottomLeft, .abovePill, .railOnly]
    }

    static var magneticSnapAnchors: [TrackerOverlayAnchor] {
        [.topLeft, .topEye, .topRight, .bottomLeft, .bottomRight]
    }

    var label: String {
        switch self {
        case .topRight:    return "Top Right Corner"
        case .topEye:      return "Top · HeyApex Eye"
        case .topLeft:     return "Top Left Corner"
        case .bottomRight: return "Bottom Right Corner"
        case .bottomLeft:  return "Bottom Left Corner"
        case .abovePill:   return "Above Bottom Pill"
        case .railOnly:    return "Pill Dot Only (No Overlay)"
        case .custom:      return "Free Position (Dragged)"
        }
    }

    var shortLabel: String {
        switch self {
        case .topRight:    return "Top R"
        case .topEye:      return "Top Eye"
        case .topLeft:     return "Top L"
        case .bottomRight: return "Bot R"
        case .bottomLeft:  return "Bot L"
        case .abovePill:   return "Above Pill"
        case .railOnly:    return "Pill Only"
        case .custom:      return "Free"
        }
    }

    var iconName: String {
        switch self {
        case .topRight:    return "arrow.up.right.square"
        case .topEye:      return "menubar.dock.rectangle"
        case .topLeft:     return "arrow.up.left.square"
        case .bottomRight: return "arrow.down.right.square"
        case .bottomLeft:  return "arrow.down.left.square"
        case .abovePill:   return "dock.rectangle"
        case .railOnly:    return "eye.slash"
        case .custom:      return "arrow.up.and.down.and.arrow.left.and.right"
        }
    }
}

typealias HeyApexTrackerLocation = TrackerOverlayAnchor

struct HeyApexTrackerDisplayPlacement: Codable, Equatable, Sendable {
    var anchorRaw: String
    var normalizedX: Double?
    var normalizedY: Double?
    var updatedAtMs: Int64

    var anchor: TrackerOverlayAnchor {
        TrackerOverlayAnchor(rawValue: anchorRaw) ?? .topRight
    }

    init(
        anchor: TrackerOverlayAnchor,
        normalizedX: Double? = nil,
        normalizedY: Double? = nil,
        updatedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.anchorRaw = anchor.rawValue
        self.normalizedX = normalizedX.map { $0.isFinite ? min(max(0, $0), 1) : 0.5 }
        self.normalizedY = normalizedY.map { $0.isFinite ? min(max(0, $0), 1) : 0.5 }
        self.updatedAtMs = updatedAtMs
    }
}

enum HeyApexTrackerDisplayStore {
    static let perDisplayKey = "heyApexTrackerPerDisplayPlacementsV1"
    static let preferredDisplayUUIDKey = "heyApexTrackerPreferredDisplayUUID"

    static func loadMap(from defaults: UserDefaults) -> [String: HeyApexTrackerDisplayPlacement] {
        guard let data = defaults.data(forKey: perDisplayKey),
              let decoded = try? JSONDecoder().decode([String: HeyApexTrackerDisplayPlacement].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func saveMap(_ map: [String: HeyApexTrackerDisplayPlacement], to defaults: UserDefaults) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(map) else { return }
        defaults.set(data, forKey: perDisplayKey)
    }

    static func placement(
        for displayUUID: String,
        in defaults: UserDefaults,
        fallbackAnchor: TrackerOverlayAnchor = .topRight,
        fallbackNX: Double? = nil,
        fallbackNY: Double? = nil
    ) -> HeyApexTrackerDisplayPlacement {
        let map = loadMap(from: defaults)
        if !displayUUID.isEmpty, let saved = map[displayUUID] {
            return saved
        }
        return HeyApexTrackerDisplayPlacement(
            anchor: fallbackAnchor,
            normalizedX: fallbackNX,
            normalizedY: fallbackNY
        )
    }

    static func savePlacement(
        _ placement: HeyApexTrackerDisplayPlacement,
        for displayUUID: String,
        in defaults: UserDefaults
    ) {
        guard !displayUUID.isEmpty else { return }
        var map = loadMap(from: defaults)
        map[displayUUID] = placement
        saveMap(map, to: defaults)
        defaults.set(displayUUID, forKey: preferredDisplayUUIDKey)
    }
}

enum HeyApexTrackerGeometry {
    static let magneticSnapThreshold: CGFloat = 28
    static let safeMargin: CGFloat = 6

    enum DragSnapResolution: Equatable, Sendable {
        case snapped(anchor: TrackerOverlayAnchor, origin: CGPoint, distance: CGFloat)
        case floating(origin: CGPoint, normalizedX: Double, normalizedY: Double)
    }

    static func clampOrigin(
        _ raw: CGPoint,
        panelSize: CGSize,
        visibleFrame: CGRect,
        margin: CGFloat = safeMargin
    ) -> CGPoint {
        guard visibleFrame.width > 0, visibleFrame.height > 0 else {
            return .zero
        }
        let safeW = max(0, panelSize.width.isFinite ? panelSize.width : 0)
        let safeH = max(0, panelSize.height.isFinite ? panelSize.height : 0)

        let lowX = visibleFrame.minX + margin
        let highX = visibleFrame.maxX - safeW - margin
        let clampedX: CGFloat
        if lowX <= highX {
            let candidateX = raw.x.isFinite ? raw.x : highX
            clampedX = min(max(lowX, candidateX), highX)
        } else {
            let fallbackLowX = visibleFrame.minX
            let fallbackHighX = max(fallbackLowX, visibleFrame.maxX - safeW)
            let candidateX = raw.x.isFinite ? raw.x : visibleFrame.midX - safeW * 0.5
            clampedX = min(max(fallbackLowX, candidateX), fallbackHighX)
        }

        let lowY = visibleFrame.minY + margin
        let highY = visibleFrame.maxY - safeH - margin
        let clampedY: CGFloat
        if lowY <= highY {
            let candidateY = raw.y.isFinite ? raw.y : highY
            clampedY = min(max(lowY, candidateY), highY)
        } else {
            let fallbackLowY = visibleFrame.minY
            let fallbackHighY = max(fallbackLowY, visibleFrame.maxY - safeH)
            let candidateY = raw.y.isFinite ? raw.y : visibleFrame.midY - safeH * 0.5
            clampedY = min(max(fallbackLowY, candidateY), fallbackHighY)
        }

        return CGPoint(x: round(clampedX), y: round(clampedY))
    }

    static func anchorOrigin(
        for anchor: TrackerOverlayAnchor,
        panelSize: CGSize,
        visibleFrame: CGRect,
        customNX: Double? = nil,
        customNY: Double? = nil,
        popoverOpen: Bool = false
    ) -> CGPoint {
        let effective = (anchor == .railOnly && popoverOpen) ? .abovePill : anchor
        let raw: CGPoint
        switch effective {
        case .topRight:
            raw = CGPoint(x: visibleFrame.maxX - panelSize.width - 10, y: visibleFrame.maxY - panelSize.height - 6)
        case .topEye:
            raw = CGPoint(x: visibleFrame.midX - panelSize.width * 0.5, y: visibleFrame.maxY - panelSize.height - 4)
        case .topLeft:
            raw = CGPoint(x: visibleFrame.minX + 10, y: visibleFrame.maxY - panelSize.height - 6)
        case .bottomRight:
            raw = CGPoint(x: visibleFrame.maxX - panelSize.width - 10, y: visibleFrame.minY + 8)
        case .bottomLeft:
            raw = CGPoint(x: visibleFrame.minX + 10, y: visibleFrame.minY + 8)
        case .abovePill, .railOnly:
            raw = CGPoint(x: visibleFrame.midX - panelSize.width * 0.5, y: visibleFrame.minY + 42)
        case .custom:
            if let nx = customNX, let ny = customNY, nx.isFinite, ny.isFinite {
                let clampedNX = CGFloat(min(max(0, nx), 1))
                let clampedNY = CGFloat(min(max(0, ny), 1))
                let spanX = max(1, visibleFrame.width - panelSize.width)
                let spanY = max(1, visibleFrame.height - panelSize.height)
                raw = CGPoint(
                    x: visibleFrame.minX + clampedNX * spanX,
                    y: visibleFrame.minY + clampedNY * spanY
                )
            } else {
                raw = CGPoint(x: visibleFrame.maxX - panelSize.width - 10, y: visibleFrame.maxY - panelSize.height - 6)
            }
        }
        let margin: CGFloat = (effective == .topEye) ? 4 : safeMargin
        return clampOrigin(raw, panelSize: panelSize, visibleFrame: visibleFrame, margin: margin)
    }

    static func normalizedCoordinates(
        for origin: CGPoint,
        panelSize: CGSize,
        visibleFrame: CGRect
    ) -> (nx: Double, ny: Double) {
        let clamped = clampOrigin(origin, panelSize: panelSize, visibleFrame: visibleFrame)
        let spanX = max(1, visibleFrame.width - panelSize.width)
        let spanY = max(1, visibleFrame.height - panelSize.height)
        let rawNX = Double((clamped.x - visibleFrame.minX) / spanX)
        let rawNY = Double((clamped.y - visibleFrame.minY) / spanY)
        let nx = rawNX.isFinite ? min(max(0, rawNX), 1) : 1
        let ny = rawNY.isFinite ? min(max(0, rawNY), 1) : 1
        return (nx, ny)
    }

    static func resolveDragRelease(
        panelFrame: CGRect,
        visibleFrame: CGRect,
        snapThreshold: CGFloat = magneticSnapThreshold
    ) -> DragSnapResolution {
        let clamped = clampOrigin(panelFrame.origin, panelSize: panelFrame.size, visibleFrame: visibleFrame)
        var bestMatch: (anchor: TrackerOverlayAnchor, origin: CGPoint, distance: CGFloat)?

        for candidate in TrackerOverlayAnchor.magneticSnapAnchors {
            let target = anchorOrigin(for: candidate, panelSize: panelFrame.size, visibleFrame: visibleFrame)
            let dist = hypot(clamped.x - target.x, clamped.y - target.y)
            if dist <= snapThreshold {
                if let currentBest = bestMatch {
                    if dist < currentBest.distance {
                        bestMatch = (candidate, target, dist)
                    }
                } else {
                    bestMatch = (candidate, target, dist)
                }
            }
        }

        if let bestMatch {
            return .snapped(anchor: bestMatch.anchor, origin: bestMatch.origin, distance: bestMatch.distance)
        }

        let norm = normalizedCoordinates(for: clamped, panelSize: panelFrame.size, visibleFrame: visibleFrame)
        return .floating(origin: clamped, normalizedX: norm.nx, normalizedY: norm.ny)
    }

    static func isFullscreenPresentation(
        screenFrame: CGRect,
        visibleFrame: CGRect,
        frontmostBundleID: String?,
        menuBarVisible: Bool = true,
        hasFullscreenWindowOnScreen: Bool = false
    ) -> Bool {
        guard screenFrame.width > 0, screenFrame.height > 0 else { return false }
        if frontmostBundleID == "com.apple.finder" {
            return false
        }
        if visibleFrame.height >= screenFrame.height - 2.0 {
            return true
        }
        if !menuBarVisible {
            return true
        }
        if hasFullscreenWindowOnScreen {
            return true
        }
        return false
    }

    static func resolveAutoDodge(
        normalOrigin: CGPoint,
        panelSize: CGSize,
        visibleFrame: CGRect,
        autoDodgeEnabled: Bool,
        isFullscreenPresentation: Bool,
        isHovered: Bool,
        popoverOpen: Bool
    ) -> (origin: CGPoint, alpha: CGFloat, isDodging: Bool) {
        let clampedNormal = clampOrigin(normalOrigin, panelSize: panelSize, visibleFrame: visibleFrame)
        guard autoDodgeEnabled, isFullscreenPresentation, !popoverOpen else {
            return (clampedNormal, 1.0, false)
        }
        let tuckedRaw = CGPoint(
            x: visibleFrame.maxX - panelSize.width - 8,
            y: visibleFrame.maxY - panelSize.height - 6
        )
        let tucked = clampOrigin(tuckedRaw, panelSize: panelSize, visibleFrame: visibleFrame, margin: 4)
        let alpha: CGFloat = isHovered ? 1.0 : 0.55
        return (tucked, alpha, true)
    }
}

enum HeyApexTrackerIdleMath {
    static let idleThresholdSeconds: TimeInterval = 300

    struct TrimResult: Equatable, Sendable {
        var trimmedMs: Int64
        var keptElapsedMs: Int64
        var adjustedStartedAtMs: Int64
    }

    static func evaluateIdleSeconds(
        hidIdleSeconds: TimeInterval,
        startedAtMs: Int64,
        nowMs: Int64,
        previouslyLatchedIdleSeconds: Int,
        thresholdSeconds: TimeInterval = idleThresholdSeconds
    ) -> Int {
        guard startedAtMs > 0, nowMs > startedAtMs else { return 0 }
        let sessionElapsedSec = max(0, Double(nowMs - startedAtMs) / 1000.0)
        let safeHid = hidIdleSeconds.isFinite ? max(0, hidIdleSeconds) : 0
        let effectiveIdle = min(safeHid, sessionElapsedSec)
        if effectiveIdle >= thresholdSeconds {
            return max(previouslyLatchedIdleSeconds, Int(effectiveIdle.rounded(.down)))
        }
        return max(0, previouslyLatchedIdleSeconds)
    }

    static func computeTrim(
        startedAtMs: Int64,
        nowMs: Int64,
        idleSeconds: Int
    ) -> TrimResult {
        guard startedAtMs > 0, nowMs > startedAtMs else {
            return TrimResult(trimmedMs: 0, keptElapsedMs: 0, adjustedStartedAtMs: max(0, startedAtMs))
        }
        let elapsedMs = max(0, nowMs - startedAtMs)
        guard idleSeconds > 0 else {
            return TrimResult(trimmedMs: 0, keptElapsedMs: elapsedMs, adjustedStartedAtMs: startedAtMs)
        }
        let requestedTrimMs = Int64(idleSeconds) * 1000
        let trimmedMs = min(elapsedMs, requestedTrimMs)
        let keptElapsedMs = max(0, elapsedMs - trimmedMs)
        let adjustedStartedAtMs = nowMs - keptElapsedMs
        return TrimResult(
            trimmedMs: trimmedMs,
            keptElapsedMs: keptElapsedMs,
            adjustedStartedAtMs: adjustedStartedAtMs
        )
    }

    static func formatIdleDuration(seconds: Int) -> String {
        let totalMinutes = max(1, seconds / 60)
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        return hours > 0 ? "\(hours)h \(mins)m" : "\(mins)m"
    }
}

enum HeyApexRecentTasksHelper {
    static func quickSwitchTasks(
        bridged: [String],
        local: [String],
        activeTask: String,
        isRunningOrPaused: Bool,
        limit: Int = 3
    ) -> [String] {
        guard limit > 0 else { return [] }
        let activeKey = activeTask.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var seen = Set<String>()
        var out: [String] = []
        for candidate in local + bridged {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  trimmed.caseInsensitiveCompare("Untitled work") != .orderedSame else {
                continue
            }
            let key = trimmed.lowercased()
            if isRunningOrPaused && !activeKey.isEmpty && key == activeKey {
                continue
            }
            if seen.insert(key).inserted {
                out.append(trimmed)
                if out.count >= limit { break }
            }
        }
        return out
    }
}

#if !HEYAPEX_STANDALONE_UNIT_TESTS
import AppKit
import Combine
import SwiftUI

/// Coordinates HeyApex Eye (`ai.heyapex.eye`) with HeyApex Desktop (`com.aboringbusiness.heyapex`).
@MainActor
enum HeyApexHost {
    nonisolated static let desktopBundleID = "com.aboringbusiness.heyapex"
    nonisolated static let forceStandaloneKey = "coucouForceStandaloneFlow"
    nonisolated static let preferElectronPillKey = "heyApexPreferElectronPill"

    static var forceStandalone: Bool {
        UserDefaults.standard.bool(forKey: forceStandaloneKey)
    }

    static var preferElectronPill: Bool {
        UserDefaults.standard.bool(forKey: preferElectronPillKey)
    }

    static var isDesktopRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: desktopBundleID).isEmpty
    }

    static var hasLiveElectronPillWindow: Bool {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: desktopBundleID)
        guard !apps.isEmpty else { return false }
        let pids = Set(apps.map { $0.processIdentifier })
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for info in list {
            guard let ownerPid = info[kCGWindowOwnerPID as String] as? pid_t,
                  pids.contains(ownerPid),
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer >= 20,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let w = bounds["Width"],
                  let h = bounds["Height"] else {
                continue
            }
            if abs(w - 560) <= 12 && h >= 40 && h <= 640 {
                return true
            }
        }
        return false
    }

    static var managesBottomPill: Bool {
        !forceStandalone && preferElectronPill && isDesktopRunning
    }

    static var isDesktopInstalled: Bool {
        if isDesktopRunning { return true }
        let fm = FileManager.default
        if fm.fileExists(atPath: "/Applications/HeyApex.app") { return true }
        let userApp = (NSHomeDirectory() as NSString).appendingPathComponent("Applications/HeyApex.app")
        if fm.fileExists(atPath: userApp) { return true }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: desktopBundleID) != nil
    }

    static func observeLifecycle(onChange: @escaping @MainActor () -> Void) -> [NSObjectProtocol] {
        let nc = NSWorkspace.shared.notificationCenter
        let handler: @Sendable (Notification) -> Void = { note in
            let bundleID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            guard bundleID == desktopBundleID else { return }
            MainActor.assumeIsolated { onChange() }
        }
        return [
            nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main, using: handler),
            nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main, using: handler)
        ]
    }

    static func openDesktop(deepLink: String = "heyapex://home") {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: desktopBundleID).first {
            app.activate(options: [.activateAllWindows])
            if deepLink != "heyapex://home", let url = URL(string: deepLink) {
                NSWorkspace.shared.open(url)
            }
        } else if FileManager.default.fileExists(atPath: "/Applications/HeyApex.app") {
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: "/Applications/HeyApex.app"),
                configuration: NSWorkspace.OpenConfiguration()
            )
        } else if let url = URL(string: deepLink) {
            NSWorkspace.shared.open(url)
        }
    }
}

struct FlowAnnouncement: Equatable, Identifiable {
    let id = UUID()
    var symbol: String
    var tint: String = "#FFB020"
    var text: String
    var action: String?
}

enum HeyApexMarkCategory: String, CaseIterable, Identifiable {
    case all
    case rails
    case eyes
    case marks

    var id: String { rawValue }

    var pillTitle: String {
        switch self {
        case .all:   return "All"
        case .rails: return "Rails"
        case .eyes:  return "Eyes"
        case .marks: return "Marks"
        }
    }
}

enum HeyApexMarkTint: String, CaseIterable, Identifiable {
    case iridescent
    case white
    case mint
    case cyan
    case violet
    case amber

    var id: String { rawValue }

    var label: String {
        switch self {
        case .iridescent: return "Aurora"
        case .white:      return "Pure White"
        case .mint:       return "Emerald Mint"
        case .cyan:       return "Electric Cyan"
        case .violet:     return "Violet"
        case .amber:      return "Solar Amber"
        }
    }

    var primaryColor: Color {
        switch self {
        case .iridescent: return Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)
        case .white:      return .white
        case .mint:       return Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
        case .cyan:       return Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)
        case .violet:     return Color(red: 167 / 255, green: 139 / 255, blue: 250 / 255)
        case .amber:      return Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255)
        }
    }

    var secondaryColor: Color {
        switch self {
        case .iridescent: return Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
        case .white:      return Color.white.opacity(0.74)
        case .mint:       return Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255).opacity(0.84)
        case .cyan:       return Color(red: 14 / 255, green: 165 / 255, blue: 233 / 255).opacity(0.84)
        case .violet:     return Color(red: 139 / 255, green: 92 / 255, blue: 246 / 255).opacity(0.84)
        case .amber:      return Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255).opacity(0.84)
        }
    }

    var tertiaryColor: Color {
        switch self {
        case .iridescent: return Color(red: 167 / 255, green: 139 / 255, blue: 250 / 255)
        case .white:      return Color(red: 226 / 255, green: 232 / 255, blue: 240 / 255)
        case .mint:       return Color(red: 167 / 255, green: 243 / 255, blue: 208 / 255)
        case .cyan:       return Color(red: 186 / 255, green: 230 / 255, blue: 253 / 255)
        case .violet:     return Color(red: 221 / 255, green: 214 / 255, blue: 254 / 255)
        case .amber:      return Color(red: 253 / 255, green: 230 / 255, blue: 138 / 255)
        }
    }
}

enum HeyApexPillMarkKind: String, CaseIterable, Identifiable {
    case vesper = "vesper"
    case nova = "nova"
    case velocityRail = "velocity-rail"
    case dualTorque = "dual-torque"
    case swoop = "swoop"

    case apexEye = "apex-eye"
    case eyes = "eyes"
    case walle = "walle"
    case eve = "eve"
    case cozmo = "cozmo"
    case minimal = "minimal"
    case reticle = "reticle"
    case aperture = "aperture"
    case presence = "presence"

    case apex = "apex"
    case pulse = "pulse"
    case wave = "wave"
    case quiet = "quiet"
    case ember = "ember"
    case comet = "comet"
    case orbit = "orbit"
    case radar = "radar"
    case rings = "rings"
    case cluster = "cluster"
    case icons = "icons"

    var id: String { rawValue }

    var category: HeyApexMarkCategory {
        switch self {
        case .vesper, .nova, .velocityRail, .dualTorque, .swoop:
            return .rails
        case .apexEye, .eyes, .walle, .eve, .cozmo, .minimal, .reticle, .aperture, .presence:
            return .eyes
        case .apex, .pulse, .wave, .quiet, .ember, .comet, .orbit, .radar, .rings, .cluster, .icons:
            return .marks
        }
    }

    var label: String {
        switch self {
        case .vesper:       return "HeyApex · Vesper"
        case .nova:         return "HeyApex · Nova"
        case .velocityRail: return "HeyApex · Velocity Rail"
        case .dualTorque:   return "HeyApex · Dual Torque"
        case .swoop:        return "HeyApex · Swoop"
        case .apexEye:      return "Optics · Apex Eye"
        case .eyes:         return "Optics · Eyes"
        case .walle:        return "Optics · Walle"
        case .eve:          return "Optics · Eve"
        case .cozmo:        return "Optics · Cozmo"
        case .minimal:      return "Optics · Minimal"
        case .reticle:      return "Optics · Reticle"
        case .aperture:     return "Optics · Aperture"
        case .presence:     return "Optics · Presence"
        case .apex:         return "Apex"
        case .pulse:        return "Pulse"
        case .wave:         return "Wave"
        case .quiet:        return "Quiet"
        case .ember:        return "Ember"
        case .comet:        return "Comet"
        case .orbit:        return "Orbit"
        case .radar:        return "Radar"
        case .rings:        return "Rings"
        case .cluster:      return "Cluster"
        case .icons:        return "Rail · Icons"
        }
    }

    var shortLabel: String {
        switch self {
        case .vesper:       return "Vesper"
        case .nova:         return "Nova"
        case .velocityRail: return "Velocity"
        case .dualTorque:   return "Torque"
        case .swoop:        return "Swoop"
        case .apexEye:      return "Apex Eye"
        case .eyes:         return "Eyes"
        case .walle:        return "Walle"
        case .eve:          return "Eve"
        case .cozmo:        return "Cozmo"
        case .minimal:      return "Minimal"
        case .reticle:      return "Reticle"
        case .aperture:     return "Aperture"
        case .presence:     return "Presence"
        case .icons:        return "Icons"
        default:            return label
        }
    }

    static func fromBridge(_ raw: String?) -> HeyApexPillMarkKind? {
        guard let v = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !v.isEmpty else { return nil }
        if let direct = HeyApexPillMarkKind(rawValue: v) { return direct }
        switch v {
        case "fibonacci": return .nova
        case "launch-arc": return .swoop
        case "velocity", "rail": return .velocityRail
        case "torque": return .dualTorque
        case "eye", "heyapex-eye": return .apexEye
        case "constellation": return .cluster
        default: return nil
        }
    }

    var next: HeyApexPillMarkKind {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .vesper }
        return all[(idx + 1) % all.count]
    }
}

@MainActor
final class FlowPillModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case listening
        case locked
        case thinking
        case copied
        case failed
        case pastedAgain
    }

    static let markDefaultsKey = "heyApexPillMarkKind"
    static let markTintDefaultsKey = "heyApexPillMarkTint"
    static let pinnedOpenDefaultsKey = "heyApexPillPinnedOpen"

    @Published var phase: Phase = .idle
    @Published var noteStartedAt: Date?
    @Published var hovered = false
    @Published var pinnedOpen: Bool = UserDefaults.standard.bool(forKey: FlowPillModel.pinnedOpenDefaultsKey) {
        didSet {
            UserDefaults.standard.set(pinnedOpen, forKey: Self.pinnedOpenDefaultsKey)
        }
    }
    @Published var markPickerOpen = false
    @Published var trackerPopoverOpen = false
    @Published var tooltip: String?
    @Published var announcement: FlowAnnouncement?
    @Published var keyLabel = "Option ⌥"
    @Published var keySymbol = "⌥"
    @Published var keyRaw = "option"
    @Published var tapKeyRaw = "option"
    @Published var liveTranscript = ""
    @Published var targetAppName: String? = nil
    var anchor: FlowPillEdge { FlowPillBottomLock.lockedAnchor }
    @Published var edge: FlowPillEdge = FlowPillBottomLock.lockedAnchor {
        didSet {
            if edge != FlowPillBottomLock.lockedAnchor {
                edge = FlowPillBottomLock.lockedAnchor
            }
        }
    }
    @Published var noteHours = false
    @Published var markKind: HeyApexPillMarkKind = {
        if let raw = UserDefaults.standard.string(forKey: FlowPillModel.markDefaultsKey),
           let parsed = HeyApexPillMarkKind(rawValue: raw) {
            return parsed
        }
        return .vesper
    }() {
        didSet {
            UserDefaults.standard.set(markKind.rawValue, forKey: Self.markDefaultsKey)
        }
    }

    @Published var markTint: HeyApexMarkTint = {
        if let raw = UserDefaults.standard.string(forKey: FlowPillModel.markTintDefaultsKey),
           let parsed = HeyApexMarkTint(rawValue: raw) {
            return parsed
        }
        return .iridescent
    }() {
        didSet {
            UserDefaults.standard.set(markTint.rawValue, forKey: Self.markTintDefaultsKey)
        }
    }

    var stopNote: (@MainActor () -> Void)?
    var toggleNote: (@MainActor () -> Void)?
    var dictate: (@MainActor () -> Void)?
    var finishDictation: (@MainActor () -> Void)?
    var cancelDictation: (@MainActor () -> Void)?
    var openHub: (@MainActor () -> Void)?
    var announcementAction: (@MainActor () -> Void)?
    var dismissAnnouncement: (@MainActor () -> Void)?

    func cycleMark() {
        selectMark(markKind.next)
    }

    func selectMark(_ next: HeyApexPillMarkKind) {
        markKind = next
        HeyApexHudSync.shared.overrideLocalMark(next.rawValue)
        _ = HeyApexHudSync.sendRailAction("mark:set:\(next.rawValue)")
    }
}

final class FlowLevelSmoother {
    private var values = [Double](repeating: 0, count: FlowBands.count)
    private var last: Date?

    func frame(at date: Date, target: [Float]?, thinking: Bool) -> [Double] {
        let dt = min(0.1, last.map { date.timeIntervalSince($0) } ?? 1.0 / 60)
        last = date
        let t = date.timeIntervalSinceReferenceDate
        for i in values.indices {
            let goal: Double
            if thinking {
                goal = 0.14 + 0.26 * max(0, sin(t * 7.2 - Double(i) * 0.72))
            } else {
                let level = Double(target?[safe: i] ?? 0)
                goal = level * (0.86 + 0.14 * sin(t * 11 + Double(i) * 1.7))
            }
            let rate = goal > values[i] ? 30.0 : 11.0
            values[i] += (goal - values[i]) * min(1, rate * dt)
        }
        return values
    }

    func reset() {
        values = [Double](repeating: 0, count: FlowBands.count)
        last = nil
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: - True Circular Stadium Shape & Zero-Artifact Vibrancy Backdrop

struct CssStadiumShape: InsettableShape {
    var maxRadius: CGFloat
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard insetRect.width > 0, insetRect.height > 0 else { return Path() }
        let r = max(0, min(maxRadius - insetAmount, min(insetRect.width, insetRect.height) * 0.5))
        return Path(roundedRect: insetRect, cornerRadius: r, style: .continuous)
    }

    func inset(by amount: CGFloat) -> some InsettableShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

struct HeyApexGlassBackdrop: NSViewRepresentable {
    let isLight: Bool
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> MaskedVisualEffectView {
        let v = MaskedVisualEffectView()
        v.cornerRadius = cornerRadius
        v.blendingMode = .behindWindow
        v.state = .active
        v.wantsLayer = true
        updateView(v)
        return v
    }

    func updateNSView(_ nsView: MaskedVisualEffectView, context: Context) {
        nsView.cornerRadius = cornerRadius
        updateView(nsView)
    }

    private func updateView(_ v: NSVisualEffectView) {
        v.material = isLight ? .popover : .hudWindow
        v.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        let r = min(cornerRadius, max(1, min(v.bounds.width, v.bounds.height) * 0.5))
        v.layer?.cornerRadius = r
        v.layer?.cornerCurve = .circular
        v.layer?.masksToBounds = true
        if v.bounds.width > 2, v.bounds.height > 2 {
            v.maskImage = Self.capsuleMaskImage(size: v.bounds.size, radius: r)
        }
    }

    static func capsuleMaskImage(size: NSSize, radius: CGFloat) -> NSImage {
        let clampedR = min(radius, min(size.width, size.height) * 0.5)
        let img = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: clampedR, yRadius: clampedR).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        img.resizingMode = .stretch
        return img
    }
}

final class MaskedVisualEffectView: NSVisualEffectView {
    var cornerRadius: CGFloat = 22 {
        didSet {
            if oldValue != cornerRadius { needsLayout = true }
        }
    }

    override func layout() {
        super.layout()
        guard bounds.width > 2, bounds.height > 2 else { return }
        let r = min(cornerRadius, min(bounds.width, bounds.height) * 0.5)
        layer?.cornerRadius = r
        layer?.cornerCurve = .circular
        maskImage = HeyApexGlassBackdrop.capsuleMaskImage(size: bounds, radius: r)
    }

    private static func capsuleMaskImage(size: NSRect, radius: CGFloat) -> NSImage {
        HeyApexGlassBackdrop.capsuleMaskImage(size: size.size, radius: radius)
    }
}

extension HeyApexGlassBackdrop {
    static func capsuleMaskImage(size: NSRect, radius: CGFloat) -> NSImage {
        capsuleMaskImage(size: size.size, radius: radius)
    }
}

// MARK: - 25 Live Signature Marks (HeyApex Rails + Full Optics/Eyes Suite + Core Marks)

struct HeyApexVesperMarkView: View {
    var kind: HeyApexPillMarkKind = .vesper
    var tint: HeyApexMarkTint = .iridescent
    var animated: Bool
    var size: CGFloat = 20
    var approvalTone: Bool = false
    var isLight: Bool = false
    var fps: Double = 60.0

    private struct SphereDot {
        let x: Double
        let y: Double
        let z: Double
    }

    private static let novaDots: [SphereDot] = {
        var pts: [SphereDot] = []
        let count = 132
        pts.reserveCapacity(count)
        let golden = Double.pi * (3.0 - sqrt(5.0))
        for i in 0..<count {
            let y = 1.0 - (Double(i) / Double(count - 1)) * 2.0
            let r = sqrt(max(0.0, 1.0 - y * y))
            let theta = golden * Double(i)
            pts.append(SphereDot(x: cos(theta) * r, y: y, z: sin(theta) * r))
        }
        return pts
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / max(15.0, fps), paused: !animated)) { timeline in
            Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
                let t = animated ? timeline.date.timeIntervalSinceReferenceDate : 2.4
                let fg: Color
                let fgSoft: Color
                let fgAlt: Color
                let coreHighlight: Color
                if approvalTone {
                    fg = Color(red: 255 / 255, green: 190 / 255, blue: 52 / 255)
                    fgSoft = Color(red: 255 / 255, green: 158 / 255, blue: 44 / 255).opacity(0.76)
                    fgAlt = Color(red: 255 / 255, green: 122 / 255, blue: 69 / 255)
                    coreHighlight = Color.white
                } else if isLight && tint == .white {
                    fg = Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255)
                    fgSoft = Color(red: 63 / 255, green: 63 / 255, blue: 70 / 255).opacity(0.74)
                    fgAlt = Color(red: 39 / 255, green: 39 / 255, blue: 42 / 255)
                    coreHighlight = Color.white
                } else if tint == .iridescent {
                    fg = isLight
                        ? Color(red: 14 / 255, green: 116 / 255, blue: 144 / 255)
                        : Color(red: 236 / 255, green: 252 / 255, blue: 255 / 255)
                    fgSoft = Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)
                    fgAlt = Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
                    coreHighlight = Color.white
                } else {
                    fg = tint.primaryColor
                    fgSoft = tint.secondaryColor
                    fgAlt = tint.tertiaryColor
                    coreHighlight = Color.white
                }
                Self.dispatchDraw(
                    kind: kind,
                    tint: tint,
                    context: &context,
                    size: canvasSize,
                    t: t,
                    approval: approvalTone,
                    isLight: isLight,
                    fg: fg,
                    fgSoft: fgSoft,
                    fgAlt: fgAlt,
                    coreHighlight: coreHighlight
                )
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func dispatchDraw(
        kind: HeyApexPillMarkKind,
        tint: HeyApexMarkTint,
        context: inout GraphicsContext,
        size: CGSize,
        t: Double,
        approval: Bool,
        isLight: Bool,
        fg: Color,
        fgSoft: Color,
        fgAlt: Color,
        coreHighlight: Color
    ) {
        switch kind {
        case .vesper:
            drawVesperFluidTorus(context: &context, size: size, t: t, approval: approval, isLight: isLight, tint: tint)
        case .nova:
            drawNovaSphere(context: &context, size: size, t: t, approval: approval, isLight: isLight, tint: tint, fg: fg, fgSoft: fgSoft)
        case .velocityRail:
            drawVelocityRail(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgAlt : fg, fgSoft: fgSoft, highlight: coreHighlight)
        case .dualTorque:
            drawDualTorque(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgAlt : fg, fgSoft: fgSoft, highlight: coreHighlight)
        case .swoop:
            drawSwoop(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgSoft : fg, fgSoft: fgAlt, highlight: coreHighlight)
        case .apexEye:
            drawApexEye(context: &context, size: size, t: t, fg: fg, irisColor: fgSoft, isLight: isLight)
        case .eyes:
            drawEyes(context: &context, size: size, t: t, fg: fg, fgSoft: fgSoft)
        case .walle:
            drawWalle(context: &context, size: size, t: t, fg: fg, fgSoft: fgSoft, highlight: coreHighlight)
        case .eve:
            drawEve(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgSoft : fg, highlight: coreHighlight, isLight: isLight)
        case .cozmo:
            drawCozmo(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgAlt : fg)
        case .minimal:
            drawMinimal(context: &context, size: size, t: t, fg: fg)
        case .reticle:
            drawReticle(context: &context, size: size, t: t, fg: fg, fgSoft: fgSoft)
        case .aperture:
            drawAperture(context: &context, size: size, t: t, fg: fg, fgSoft: fgSoft)
        case .presence:
            drawPresence(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgSoft : fg, highlight: coreHighlight, isLight: isLight)
        case .apex:
            drawApex(context: &context, size: size, t: t, fg: fg)
        case .pulse:
            drawPulse(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgAlt : fg)
        case .wave:
            drawWave(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgSoft : fg)
        case .quiet:
            drawQuiet(context: &context, size: size, t: t, fg: fg)
        case .ember:
            drawEmber(context: &context, size: size, t: t, fg: fg, isLight: isLight)
        case .comet:
            drawComet(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgSoft : fg)
        case .orbit:
            drawOrbit(context: &context, size: size, t: t, fg: fg, fgSoft: fgSoft)
        case .radar:
            drawRadar(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgAlt : fg)
        case .rings:
            drawRings(context: &context, size: size, t: t, fg: fg, fgSoft: fgSoft)
        case .cluster:
            drawCluster(context: &context, size: size, t: t, fg: tint == .iridescent && !approval ? fgSoft : fg)
        case .icons:
            drawIcons(context: &context, size: size, t: t, fg: fg)
        }
    }

    static func drawVesperFluidTorus(context: inout GraphicsContext, size: CGSize, t: Double, approval: Bool = false, isLight: Bool = false, tint: HeyApexMarkTint = .iridescent) {
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        let maxR = min(size.width, size.height) * 0.45
        guard maxR > 1 else { return }

        let stops: [Gradient.Stop]
        if approval {
            stops = [
                Gradient.Stop(color: Color(red: 255 / 255, green: 190 / 255, blue: 52 / 255).opacity(0.96), location: 0.0),
                Gradient.Stop(color: Color(red: 255 / 255, green: 122 / 255, blue: 69 / 255).opacity(0.92), location: 0.55),
                Gradient.Stop(color: Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255).opacity(0.96), location: 1.0)
            ]
        } else if tint == .iridescent {
            stops = [
                Gradient.Stop(color: Color.white.opacity(0.98), location: 0.0),
                Gradient.Stop(color: Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255).opacity(0.92), location: 0.48),
                Gradient.Stop(color: Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255).opacity(0.94), location: 0.78),
                Gradient.Stop(color: Color(red: 167 / 255, green: 139 / 255, blue: 250 / 255).opacity(0.92), location: 1.0)
            ]
        } else if tint == .white {
            if isLight {
                stops = [
                    Gradient.Stop(color: Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255).opacity(0.96), location: 0.0),
                    Gradient.Stop(color: Color(red: 63 / 255, green: 63 / 255, blue: 70 / 255).opacity(0.84), location: 0.52),
                    Gradient.Stop(color: Color(red: 24 / 255, green: 24 / 255, blue: 27 / 255).opacity(0.94), location: 1.0)
                ]
            } else {
                stops = [
                    Gradient.Stop(color: Color.white.opacity(0.98), location: 0.0),
                    Gradient.Stop(color: Color(red: 226 / 255, green: 232 / 255, blue: 244 / 255).opacity(0.84), location: 0.52),
                    Gradient.Stop(color: Color.white.opacity(0.95), location: 1.0)
                ]
            }
        } else {
            stops = [
                Gradient.Stop(color: tint.tertiaryColor.opacity(0.98), location: 0.0),
                Gradient.Stop(color: tint.primaryColor.opacity(0.92), location: 0.52),
                Gradient.Stop(color: tint.secondaryColor.opacity(0.94), location: 1.0)
            ]
        }

        let angle = t * 0.55
        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(stops: stops),
            startPoint: CGPoint(x: cx + CGFloat(cos(angle)) * maxR, y: cy + CGFloat(sin(angle)) * maxR),
            endPoint: CGPoint(x: cx - CGFloat(cos(angle)) * maxR, y: cy - CGFloat(sin(angle)) * maxR)
        )

        let rings = 5
        let lw = max(1.15, maxR * 0.15)
        for b in 0..<rings {
            let frac = Double(b) / Double(rings - 1)
            let baseFrac = 0.46 + frac * 0.38
            let phase = Double(b) * 0.78
            var path = Path()
            for s in 0...48 {
                let ang = (Double(s) / 48.0) * Double.pi * 2.0
                let w1 = sin(ang * 3.0 + t * 1.35 + phase) * 0.52
                let w2 = cos(ang * 5.0 - t * 0.98 - phase * 0.7) * 0.32
                let r = Double(maxR) * baseFrac * (1.0 + (w1 + w2) * 0.125)
                let pt = CGPoint(x: cx + CGFloat(cos(ang) * r), y: cy + CGFloat(sin(ang) * r))
                if s == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            var sub = context
            sub.opacity = 0.38 + sin(frac * Double.pi) * 0.56
            sub.stroke(path, with: shading, style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
        }
    }

    private static func drawNovaSphere(
        context: inout GraphicsContext,
        size: CGSize,
        t: Double,
        approval: Bool,
        isLight: Bool,
        tint: HeyApexMarkTint,
        fg: Color,
        fgSoft: Color
    ) {
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        let maxR = Double(min(size.width, size.height)) * 0.45
        guard maxR > 1 else { return }

        let yaw = t * 0.72
        let pitch = sin(t * 0.46) * 0.38
        let cyaw = cos(yaw), syaw = sin(yaw)
        let cpitch = cos(pitch), spitch = sin(pitch)

        if tint == .iridescent && !approval {
            let glowR = CGFloat(maxR * 0.95)
            var glowCtx = context
            glowCtx.opacity = isLight ? 0.16 : 0.22
            glowCtx.fill(
                Path(ellipseIn: CGRect(x: cx - glowR, y: cy - glowR, width: glowR * 2, height: glowR * 2)),
                with: .radialGradient(
                    Gradient(colors: [
                        Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255),
                        Color(red: 167 / 255, green: 139 / 255, blue: 250 / 255).opacity(0.4),
                        Color.clear
                    ]),
                    center: CGPoint(x: cx, y: cy),
                    startRadius: 0,
                    endRadius: glowR
                )
            )

            var mintBack = Path(), cyanBack = Path(), violetBack = Path()
            var mintFront = Path(), cyanFront = Path(), violetFront = Path(), sparkFront = Path()

            for p in novaDots {
                let ripple = 1.0 + 0.09 * sin(p.x * 3.1 + p.y * 2.7 - t * 2.3)
                let sx = p.x * ripple
                let sy = p.y * ripple
                let sz = p.z * ripple

                let rx = sx * cyaw + sz * syaw
                let rz0 = -sx * syaw + sz * cyaw
                let ry = sy * cpitch - rz0 * spitch
                let rz = sy * spitch + rz0 * cpitch

                let radial = hypot(rx, ry)
                if radial < 0.24 { continue }

                let px = Double(cx) + rx * maxR
                let py = Double(cy) - ry * maxR
                let depth = (rz + 1.0) * 0.5
                let dotR = max(0.55, maxR * (0.052 + depth * 0.062))
                let rect = CGRect(x: px - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)

                let bandPhase = (p.y + 1.0) * 0.5 + 0.22 * sin(t * 1.2 + p.x * 2.0)
                if depth > 0.84 {
                    sparkFront.addEllipse(in: rect)
                } else if depth >= 0.45 {
                    if bandPhase < 0.36 {
                        mintFront.addEllipse(in: rect)
                    } else if bandPhase < 0.70 {
                        cyanFront.addEllipse(in: rect)
                    } else {
                        violetFront.addEllipse(in: rect)
                    }
                } else {
                    if bandPhase < 0.36 {
                        mintBack.addEllipse(in: rect)
                    } else if bandPhase < 0.70 {
                        cyanBack.addEllipse(in: rect)
                    } else {
                        violetBack.addEllipse(in: rect)
                    }
                }
            }

            let cMint = Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
            let cCyan = Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)
            let cViolet = Color(red: 167 / 255, green: 139 / 255, blue: 250 / 255)

            var backCtx = context
            backCtx.opacity = 0.34
            backCtx.fill(mintBack, with: .color(cMint))
            backCtx.fill(cyanBack, with: .color(cCyan))
            backCtx.fill(violetBack, with: .color(cViolet))

            var frontCtx = context
            frontCtx.opacity = 0.92
            frontCtx.fill(mintFront, with: .color(cMint))
            frontCtx.fill(cyanFront, with: .color(cCyan))
            frontCtx.fill(violetFront, with: .color(cViolet))

            context.fill(sparkFront, with: .color(.white))
            return
        }

        var backPath = Path()
        var midPath = Path()
        var frontPath = Path()

        for p in novaDots {
            let ripple = 1.0 + 0.08 * sin(p.x * 3.1 + p.y * 2.7 - t * 2.1)
            let sx = p.x * ripple
            let sy = p.y * ripple
            let sz = p.z * ripple

            let rx = sx * cyaw + sz * syaw
            let rz0 = -sx * syaw + sz * cyaw
            let ry = sy * cpitch - rz0 * spitch
            let rz = sy * spitch + rz0 * cpitch

            let radial = hypot(rx, ry)
            if radial < 0.26 { continue }

            let px = Double(cx) + rx * maxR
            let py = Double(cy) - ry * maxR
            let depth = (rz + 1.0) * 0.5
            let dotR = max(0.55, maxR * (0.055 + depth * 0.055))
            let rect = CGRect(x: px - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)
            if depth < 0.36 {
                backPath.addEllipse(in: rect)
            } else if depth < 0.72 {
                midPath.addEllipse(in: rect)
            } else {
                frontPath.addEllipse(in: rect)
            }
        }

        var cBack = context
        cBack.opacity = 0.28
        cBack.fill(backPath, with: .color(fgSoft))

        var cMid = context
        cMid.opacity = 0.62
        cMid.fill(midPath, with: .color(fg))

        var cFront = context
        cFront.opacity = 0.98
        cFront.fill(frontPath, with: .color(tint == .white ? fg : .white))
    }

    private static func drawVelocityRail(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color, highlight: Color = .white) {
        let s = size.width / 32.0
        let left = 3.2 * s
        let span = 25.6 * s
        for row in 0..<5 {
            let isCenter = (row == 2)
            let v = CGFloat(row - 2) / 2.0
            let baseY = 16.0 * s + v * 8.2 * s
            let arch = -v * 1.4 * s

            var track = Path()
            for step in 0...16 {
                let u = CGFloat(step) / 16.0
                let y = baseY + sin(u * .pi) * arch
                let pt = CGPoint(x: left + u * span, y: y)
                if step == 0 { track.move(to: pt) } else { track.addLine(to: pt) }
            }
            var cTrack = context
            cTrack.opacity = isCenter ? 0.28 : 0.14
            cTrack.stroke(track, with: .color(fg), style: StrokeStyle(lineWidth: (isCenter ? 1.5 : 1.0) * s, lineCap: .round))

            let rate = 0.52 + Double(row % 3) * 0.14 + (isCenter ? 0.18 : 0.0)
            let head = (t * rate + Double(row) * 0.23).truncatingRemainder(dividingBy: 1.28)
            let len = 0.30
            let tail = head - len

            var packet = Path()
            var headPt: CGPoint? = nil
            var count = 0
            for step in 0...12 {
                let u = tail + (Double(step) / 12.0) * len
                if u < 0.0 || u > 1.0 { continue }
                let cu = CGFloat(u)
                let pt = CGPoint(x: left + cu * span, y: baseY + sin(cu * .pi) * arch)
                if count == 0 { packet.move(to: pt) } else { packet.addLine(to: pt) }
                headPt = pt
                count += 1
            }
            if count > 1, let last = headPt {
                var cPkt = context
                cPkt.opacity = isCenter ? 0.98 : 0.78
                cPkt.stroke(packet, with: .color(isCenter ? fg : fgSoft), style: StrokeStyle(lineWidth: (isCenter ? 2.1 : 1.45) * s, lineCap: .round))
                let hr = (isCenter ? 2.1 : 1.45) * s
                context.fill(Path(ellipseIn: CGRect(x: last.x - hr, y: last.y - hr, width: hr * 2, height: hr * 2)), with: .color(highlight))
            }
        }
    }

    private static func drawDualTorque(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color, highlight: Color = .white) {
        let s = size.width / 32.0
        let left = 3.0 * s
        let span = 26.0 * s
        let cy = 16.0 * s
        let amp = 6.8 * s
        let spin = t * 2.4

        var axis = Path()
        axis.move(to: CGPoint(x: left, y: cy))
        axis.addLine(to: CGPoint(x: left + span, y: cy))
        var cAxis = context
        cAxis.opacity = 0.14
        cAxis.stroke(axis, with: .color(fg), style: StrokeStyle(lineWidth: 1.0 * s))

        var strandA = Path()
        var strandB = Path()
        var rungs = Path()
        let steps = 32
        for i in 0...steps {
            let u = Double(i) / Double(steps)
            let env = pow(sin(u * .pi), 0.78)
            let theta = u * .pi * 2.8 - spin
            let x = left + CGFloat(u) * span
            let yOff = CGFloat(sin(theta) * env) * amp
            let ptA = CGPoint(x: x, y: cy + yOff)
            let ptB = CGPoint(x: x, y: cy - yOff)
            if i == 0 {
                strandA.move(to: ptA)
                strandB.move(to: ptB)
            } else {
                strandA.addLine(to: ptA)
                strandB.addLine(to: ptB)
            }
            if i > 0 && i < steps && i % 5 == 0 {
                rungs.move(to: ptA)
                rungs.addLine(to: ptB)
            }
        }

        var cRungs = context
        cRungs.opacity = 0.22
        cRungs.stroke(rungs, with: .color(fgSoft), style: StrokeStyle(lineWidth: 1.0 * s, lineCap: .round))

        var cB = context
        cB.opacity = 0.72
        cB.stroke(strandB, with: .color(fgSoft), style: StrokeStyle(lineWidth: 1.7 * s, lineCap: .round, lineJoin: .round))

        context.stroke(strandA, with: .color(fg), style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round, lineJoin: .round))

        for k in [8, 16, 24] {
            let u = Double(k) / Double(steps)
            let env = pow(sin(u * .pi), 0.78)
            let theta = u * .pi * 2.8 - spin
            let x = left + CGFloat(u) * span
            let y = cy + CGFloat(sin(theta) * env) * amp
            let front = (cos(theta) + 1.0) * 0.5
            let r = (1.3 + CGFloat(front) * 1.1) * s
            var cNode = context
            cNode.opacity = 0.50 + front * 0.50
            cNode.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(highlight))
        }
    }

    private static func swoopPoint(_ u: CGFloat, s: CGFloat) -> CGPoint {
        if u <= 0.65 {
            let t = u / 0.65
            let inv = 1.0 - t
            let p0 = CGPoint(x: 4 * s, y: 26 * s)
            let p1 = CGPoint(x: 12 * s, y: 25 * s)
            let p2 = CGPoint(x: 17 * s, y: 19 * s)
            let p3 = CGPoint(x: 21 * s, y: 13 * s)
            let x = inv * inv * inv * p0.x + 3 * inv * inv * t * p1.x + 3 * inv * t * t * p2.x + t * t * t * p3.x
            let y = inv * inv * inv * p0.y + 3 * inv * inv * t * p1.y + 3 * inv * t * t * p2.y + t * t * t * p3.y
            return CGPoint(x: x, y: y)
        } else {
            let t = (u - 0.65) / 0.35
            let inv = 1.0 - t
            let p0 = CGPoint(x: 21 * s, y: 13 * s)
            let p1 = CGPoint(x: 23 * s, y: 10 * s)
            let p2 = CGPoint(x: 25 * s, y: 8 * s)
            let p3 = CGPoint(x: 27 * s, y: 7 * s)
            let x = inv * inv * inv * p0.x + 3 * inv * inv * t * p1.x + 3 * inv * t * t * p2.x + t * t * t * p3.x
            let y = inv * inv * inv * p0.y + 3 * inv * inv * t * p1.y + 3 * inv * t * t * p2.y + t * t * t * p3.y
            return CGPoint(x: x, y: y)
        }
    }

    private static func drawSwoop(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color, highlight: Color) {
        let s = size.width / 32.0
        var fullArc = Path()
        for step in 0...28 {
            let pt = swoopPoint(CGFloat(step) / 28.0, s: s)
            if step == 0 { fullArc.move(to: pt) } else { fullArc.addLine(to: pt) }
        }
        var cHair = context
        cHair.opacity = 0.22
        cHair.stroke(fullArc, with: .color(fg), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))

        let phase = (t.truncatingRemainder(dividingBy: 4.4)) / 4.4
        let traceEnd: CGFloat = phase < 0.38 ? CGFloat(phase / 0.38) : 1.0
        let traceAlpha: Double = phase > 0.84 ? max(0.25, 1.0 - (phase - 0.84) / 0.16 * 0.75) : 1.0

        var activeArc = Path()
        let segs = max(2, Int(traceEnd * 28.0))
        for step in 0...segs {
            let u = min(traceEnd, CGFloat(step) / 28.0)
            let pt = swoopPoint(u, s: s)
            if step == 0 { activeArc.move(to: pt) } else { activeArc.addLine(to: pt) }
        }
        var cArc = context
        cArc.opacity = traceAlpha
        cArc.stroke(activeArc, with: .color(fg), style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round))

        let nodeCenter = CGPoint(x: 22.5 * s, y: 11.0 * s)
        if phase > 0.30 && phase < 0.78 {
            let hp = (phase - 0.30) / 0.48
            let haloR = (2.0 + CGFloat(hp) * 4.6) * s
            var cHalo = context
            cHalo.opacity = (1.0 - hp) * 0.34
            cHalo.fill(Path(ellipseIn: CGRect(x: nodeCenter.x - haloR, y: nodeCenter.y - haloR, width: haloR * 2, height: haloR * 2)), with: .color(fg))
        }

        if phase > 0.32 {
            let nodeScale: CGFloat = phase < 0.44 ? min(1.18, CGFloat((phase - 0.32) / 0.10) * 1.18) : 1.0
            let nr = 2.65 * s * nodeScale
            context.fill(Path(ellipseIn: CGRect(x: nodeCenter.x - nr, y: nodeCenter.y - nr, width: nr * 2, height: nr * 2)), with: .color(fg))
            let sr = 1.0 * s
            context.fill(Path(ellipseIn: CGRect(x: nodeCenter.x - sr, y: nodeCenter.y - sr, width: sr * 2, height: sr * 2)), with: .color(highlight))
        }

        if phase > 0.50 {
            let sp = (phase - 0.50) / 0.50
            let satR = (2.4 + CGFloat(sin(sp * .pi)) * 0.85) * s
            let satC = CGPoint(x: 27.5 * s, y: 6.5 * s)
            var cSat = context
            cSat.opacity = 0.55 + 0.45 * sin(sp * .pi)
            cSat.stroke(Path(ellipseIn: CGRect(x: satC.x - satR, y: satC.y - satR, width: satR * 2, height: satR * 2)), with: .color(fgSoft), style: StrokeStyle(lineWidth: 1.6 * s))
        }
    }

    private static func saccadeOffset(_ t: Double, s: CGFloat) -> CGPoint {
        let p = (t.truncatingRemainder(dividingBy: 6.2)) / 6.2
        if p < 0.22 { return .zero }
        if p < 0.44 { return CGPoint(x: 2.1 * s, y: -0.55 * s) }
        if p < 0.62 { return CGPoint(x: -1.75 * s, y: 0.45 * s) }
        return .zero
    }

    private static func blinkScale(_ t: Double, period: Double) -> CGFloat {
        let p = (t.truncatingRemainder(dividingBy: period)) / period
        return (p > 0.945 && p < 0.985) ? 0.08 : 1.0
    }

    private static func drawApexEye(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, irisColor: Color, isLight: Bool) {
        let s = size.width / 32.0
        let cx = 16.0 * s
        let cy = 16.0 * s
        let openAmt = blinkScale(t, period: 5.1)

        let housing = CGRect(x: 3.2 * s, y: 5.2 * s, width: 25.6 * s, height: 21.6 * s)
        var cHouse = context
        cHouse.opacity = 0.28
        cHouse.stroke(Path(roundedRect: housing, cornerRadius: 7.2 * s, style: .continuous), with: .color(fg), style: StrokeStyle(lineWidth: 1.45 * s))

        let aw = 18.8 * s
        let ah = max(0.8 * s, 6.2 * s * openAmt)
        var almond = Path()
        almond.move(to: CGPoint(x: cx - aw * 0.5, y: cy))
        almond.addCurve(
            to: CGPoint(x: cx + aw * 0.5, y: cy),
            control1: CGPoint(x: cx - aw * 0.25, y: cy - ah * 1.32),
            control2: CGPoint(x: cx + aw * 0.25, y: cy - ah * 1.32)
        )
        almond.addCurve(
            to: CGPoint(x: cx - aw * 0.5, y: cy),
            control1: CGPoint(x: cx + aw * 0.25, y: cy + ah * 1.32),
            control2: CGPoint(x: cx - aw * 0.25, y: cy + ah * 1.32)
        )
        almond.closeSubpath()
        context.stroke(almond, with: .color(fg), style: StrokeStyle(lineWidth: 1.75 * s, lineJoin: .round))

        if openAmt > 0.25 {
            var clipped = context
            clipped.clip(to: almond)
            let gaze = saccadeOffset(t, s: s)
            let ic = CGPoint(x: cx + gaze.x * 1.15, y: cy + gaze.y)
            let irisR = (4.2 + CGFloat(sin(t * 1.4)) * 0.35) * s
            var cIris = clipped
            cIris.opacity = 0.52
            cIris.fill(Path(ellipseIn: CGRect(x: ic.x - irisR, y: ic.y - irisR, width: irisR * 2, height: irisR * 2)), with: .color(irisColor))
            clipped.stroke(Path(ellipseIn: CGRect(x: ic.x - irisR, y: ic.y - irisR, width: irisR * 2, height: irisR * 2)), with: .color(irisColor), style: StrokeStyle(lineWidth: 1.35 * s))

            let pr = 1.85 * s
            let pupilColor = isLight ? Color.white : Color(red: 12 / 255, green: 12 / 255, blue: 15 / 255)
            clipped.fill(Path(ellipseIn: CGRect(x: ic.x - pr, y: ic.y - pr, width: pr * 2, height: pr * 2)), with: .color(pupilColor))

            let gr = 0.95 * s
            let gc = CGPoint(x: ic.x - 1.35 * s, y: ic.y - 1.35 * s)
            clipped.fill(Path(ellipseIn: CGRect(x: gc.x - gr, y: gc.y - gr, width: gr * 2, height: gr * 2)), with: .color(.white))
        }
    }

    private static func drawEyes(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color) {
        let s = size.width / 32.0
        let dilate = 1.0 + 0.14 * CGFloat(sin(t * 1.02))
        let specs: [(cx: CGFloat, period: Double, delay: Double)] = [
            (10.0, 4.3, 0.0),
            (22.0, 7.1, -0.15)
        ]
        for eye in specs {
            let sy = blinkScale(t, period: eye.period)
            let cx = eye.cx * s
            let cy = 16.0 * s
            let outerW = 11.0 * s
            let outerH = max(1.1 * s, 11.0 * s * sy)
            let outerRect = CGRect(x: cx - outerW * 0.5, y: cy - outerH * 0.5, width: outerW, height: outerH)
            context.stroke(Path(ellipseIn: outerRect), with: .color(fg), style: StrokeStyle(lineWidth: 1.8 * s))

            if sy > 0.25 {
                var inner = context
                inner.clip(to: Path(ellipseIn: outerRect))
                let shift = saccadeOffset(t + eye.delay, s: s)
                let pc = CGPoint(x: cx + shift.x, y: cy + shift.y)
                let irisR = 3.2 * s * dilate
                var cIris = inner
                cIris.opacity = 0.42
                cIris.stroke(Path(ellipseIn: CGRect(x: pc.x - irisR, y: pc.y - irisR, width: irisR * 2, height: irisR * 2)), with: .color(fgSoft), style: StrokeStyle(lineWidth: 1.5 * s))
                let pr = 1.85 * s
                inner.fill(Path(ellipseIn: CGRect(x: pc.x - pr, y: pc.y - pr, width: pr * 2, height: pr * 2)), with: .color(fg))
            }
        }
    }

    private static func drawWalle(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color, highlight: Color) {
        let s = size.width / 32.0
        let dilate = 1.0 + 0.13 * CGFloat(sin(t * 1.02))
        let specs: [(x: CGFloat, cx: CGFloat, period: Double, delay: Double)] = [
            (2.5, 8.5, 4.3, 0.0),
            (17.5, 23.5, 7.1, -0.15)
        ]
        for eye in specs {
            let sy = blinkScale(t, period: eye.period)
            let h = max(1.6 * s, 13.0 * s * sy)
            let cy = 15.5 * s
            let housing = CGRect(x: eye.x * s, y: cy - h * 0.5, width: 12.0 * s, height: h)
            var cHouse = context
            cHouse.opacity = 0.34
            cHouse.stroke(Path(roundedRect: housing, cornerRadius: min(6.0 * s, h * 0.5), style: .continuous), with: .color(fg), style: StrokeStyle(lineWidth: 1.75 * s))

            if sy > 0.25 {
                let shift = saccadeOffset(t + eye.delay, s: s)
                let ic = CGPoint(x: eye.cx * s + shift.x * 0.65, y: cy + shift.y * 0.65)
                let irisR = 3.4 * s * dilate
                context.stroke(Path(ellipseIn: CGRect(x: ic.x - irisR, y: ic.y - irisR, width: irisR * 2, height: irisR * 2)), with: .color(fgSoft), style: StrokeStyle(lineWidth: 1.65 * s))
                let pr = 1.55 * s
                context.fill(Path(ellipseIn: CGRect(x: ic.x - pr, y: ic.y - pr, width: pr * 2, height: pr * 2)), with: .color(fg))
                let gr = 0.8 * s
                let gc = CGPoint(x: ic.x - 1.3 * s, y: ic.y - 1.3 * s)
                var cGlint = context
                cGlint.opacity = 0.90
                cGlint.fill(Path(ellipseIn: CGRect(x: gc.x - gr, y: gc.y - gr, width: gr * 2, height: gr * 2)), with: .color(highlight))
            }
        }
    }

    private static func drawEve(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, highlight: Color, isLight: Bool) {
        let s = size.width / 32.0
        let breathe = 0.84 + 0.16 * sin(t * 1.9)
        let specs: [(x: CGFloat, period: Double)] = [
            (2.5, 4.3),
            (17.5, 7.1)
        ]
        for visor in specs {
            let sy = blinkScale(t, period: visor.period)
            let h = max(1.1 * s, 6.2 * s * sy)
            let cy = 15.5 * s
            let outer = CGRect(x: visor.x * s, y: cy - h * 0.5, width: 12.0 * s, height: h)
            var cOuter = context
            cOuter.opacity = breathe
            cOuter.fill(Path(roundedRect: outer, cornerRadius: h * 0.5, style: .continuous), with: .color(fg))

            if sy > 0.35 {
                let slitH = 1.8 * s
                let slit = CGRect(x: (visor.x + 2.0) * s, y: cy - slitH * 0.5, width: 8.0 * s, height: slitH)
                let slitColor = isLight ? Color.white : Color(red: 12 / 255, green: 12 / 255, blue: 15 / 255).opacity(0.65)
                context.fill(Path(roundedRect: slit, cornerRadius: slitH * 0.5, style: .continuous), with: .color(slitColor))
            }
        }
    }

    private static func drawCozmo(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let bars: [(x: CGFloat, baseH: CGFloat, delay: Double)] = [
            (3.0, 6.2, 0.0),
            (7.0, 12.0, 0.22),
            (11.0, 6.2, 0.44),
            (18.4, 6.2, 0.11),
            (22.4, 12.0, 0.33),
            (26.4, 6.2, 0.55)
        ]
        let blink = blinkScale(t, period: 5.4)
        for bar in bars {
            let wave = 0.82 + 0.18 * CGFloat(0.5 + 0.5 * sin((t + bar.delay) * 3.3))
            let h = max(1.5 * s, bar.baseH * s * wave * blink)
            let w = 2.6 * s
            let rect = CGRect(x: bar.x * s, y: 16.0 * s - h * 0.5, width: w, height: h)
            context.fill(Path(roundedRect: rect, cornerRadius: 1.0 * s, style: .continuous), with: .color(fg))
        }
    }

    private static func drawMinimal(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let centers: [(cx: CGFloat, delay: Double)] = [(9.0, 0.0), (23.0, -0.4)]
        for item in centers {
            let p = ((t + item.delay).truncatingRemainder(dividingBy: 5.5)) / 5.5
            let sy: CGFloat = (p > 0.94 && p < 0.98) ? 0.14 : 1.0
            let r = 5.5 * s
            let cx = item.cx * s
            let baseY = 18.8 * s
            var brow = Path()
            for step in 0...16 {
                let ang = Double.pi + (Double(step) / 16.0) * Double.pi
                let px = cx + CGFloat(cos(ang)) * r
                let py = baseY + CGFloat(sin(ang)) * r * sy
                if step == 0 { brow.move(to: CGPoint(x: px, y: py)) } else { brow.addLine(to: CGPoint(x: px, y: py)) }
            }
            context.stroke(brow, with: .color(fg), style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round))
        }
    }

    private static func drawReticle(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)

        var cross = Path()
        cross.move(to: CGPoint(x: 3 * s, y: 16 * s))
        cross.addLine(to: CGPoint(x: 29 * s, y: 16 * s))
        cross.move(to: CGPoint(x: 16 * s, y: 3 * s))
        cross.addLine(to: CGPoint(x: 16 * s, y: 29 * s))
        var cCross = context
        cCross.opacity = 0.24
        cCross.stroke(cross, with: .color(fg), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))

        let r = 10.8 * s
        var cDial = context
        cDial.translateBy(x: c.x, y: c.y)
        cDial.rotate(by: .radians(t * 0.56))
        cDial.stroke(
            Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
            with: .color(fg),
            style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round, dash: [4.2 * s, 3.1 * s])
        )

        let dotR = (2.4 + CGFloat(sin(t * 2.6)) * 0.38) * s
        context.fill(Path(ellipseIn: CGRect(x: c.x - dotR, y: c.y - dotR, width: dotR * 2, height: dotR * 2)), with: .color(fgSoft))
    }

    private static func drawAperture(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        let outerR = 11.0 * s

        var cOuter = context
        cOuter.opacity = 0.24
        cOuter.stroke(Path(ellipseIn: CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)), with: .color(fg), style: StrokeStyle(lineWidth: 1.6 * s))

        let holeScale = 0.82 + 0.22 * CGFloat(0.5 + 0.5 * sin(t * 1.25))
        let innerR = 3.6 * s * holeScale
        for i in 0..<6 {
            let base = Double(i) * (Double.pi / 3.0) - t * 0.45
            let p1 = CGPoint(x: c.x + CGFloat(cos(base)) * innerR, y: c.y + CGFloat(sin(base)) * innerR)
            let p2 = CGPoint(x: c.x + CGFloat(cos(base + 0.72)) * outerR, y: c.y + CGFloat(sin(base + 0.72)) * outerR)
            var blade = Path()
            blade.move(to: p1)
            blade.addLine(to: p2)
            context.stroke(blade, with: .color(i % 2 == 0 ? fg : fgSoft), style: StrokeStyle(lineWidth: 1.75 * s, lineCap: .round))
        }

        let coreR = 2.6 * s * holeScale
        context.fill(Path(ellipseIn: CGRect(x: c.x - coreR, y: c.y - coreR, width: coreR * 2, height: coreR * 2)), with: .color(fg))
    }

    private static func drawPresence(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, highlight: Color, isLight: Bool) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)

        let auraScale = 0.88 + 0.26 * CGFloat(0.5 + 0.5 * sin(t * 1.65))
        let auraR = 10.2 * s * auraScale
        var cAura = context
        cAura.opacity = 0.16 + 0.22 * (0.5 + 0.5 * sin(t * 1.65))
        cAura.fill(Path(ellipseIn: CGRect(x: c.x - auraR, y: c.y - auraR, width: auraR * 2, height: auraR * 2)), with: .color(fg))

        let midScale = 0.92 + 0.16 * CGFloat(0.5 + 0.5 * cos(t * 1.65))
        let midR = 5.5 * s * midScale
        var cMid = context
        cMid.opacity = 0.78
        cMid.fill(Path(ellipseIn: CGRect(x: c.x - midR, y: c.y - midR, width: midR * 2, height: midR * 2)), with: .color(fg))

        let pipR = 2.1 * s
        let pipColor = isLight ? Color.white : Color(red: 12 / 255, green: 12 / 255, blue: 15 / 255)
        context.fill(Path(ellipseIn: CGRect(x: c.x - pipR, y: c.y - pipR, width: pipR * 2, height: pipR * 2)), with: .color(pipColor))
    }

    private static func drawComet(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let center = CGPoint(x: 16 * s, y: 16 * s)
        let r = 11.5 * s
        var track = Path()
        track.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        var cTrack = context
        cTrack.opacity = 0.22
        cTrack.stroke(track, with: .color(fg), style: StrokeStyle(lineWidth: 1.8 * s))

        let u = (t.truncatingRemainder(dividingBy: 4.2)) / 4.2
        let eased = u + 0.11 * sin(u * .pi * 2.0)
        let baseAng = eased * .pi * 2.0 - .pi * 0.5
        for i in (0...4).reversed() {
            let ang = baseAng - Double(i) * 0.22
            let dotR = (2.4 - CGFloat(i) * 0.22) * s
            let pt = CGPoint(x: center.x + CGFloat(cos(ang)) * r, y: center.y + CGFloat(sin(ang)) * r)
            var sub = context
            sub.opacity = i == 0 ? 1.0 : max(0.12, 0.68 - Double(i) * 0.14)
            sub.fill(Path(ellipseIn: CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)), with: .color(fg))
        }
    }

    private static func drawApex(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        var frame = Path()
        frame.move(to: CGPoint(x: 6 * s, y: 26 * s))
        frame.addLine(to: CGPoint(x: 16 * s, y: 6 * s))
        frame.addLine(to: CGPoint(x: 26 * s, y: 26 * s))
        var bar = Path()
        bar.move(to: CGPoint(x: 10.6 * s, y: 20.8 * s))
        bar.addLine(to: CGPoint(x: 21.4 * s, y: 20.8 * s))

        var cHair = context
        cHair.opacity = 0.22
        cHair.stroke(frame, with: .color(fg), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round, lineJoin: .round))
        cHair.stroke(bar, with: .color(fg), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))

        let p = (t.truncatingRemainder(dividingBy: 4.2)) / 4.2
        let liftY: CGFloat = p > 0.78 ? -CGFloat((p - 0.78) / 0.22) * 2.4 * s : 0
        let alpha: Double = p > 0.80 ? max(0.15, 1.0 - (p - 0.80) / 0.20) : 1.0
        let trimEnd = min(1.0, CGFloat(p / 0.42))

        var cTrace = context
        cTrace.translateBy(x: 0, y: liftY)
        cTrace.opacity = alpha
        cTrace.stroke(
            frame.trimmedPath(from: 0, to: trimEnd),
            with: .color(fg),
            style: StrokeStyle(lineWidth: 2.1 * s, lineCap: .round, lineJoin: .round)
        )
        if p > 0.18 {
            let barEnd = min(1.0, CGFloat((p - 0.18) / 0.30))
            cTrace.stroke(
                bar.trimmedPath(from: 0, to: barEnd),
                with: .color(fg),
                style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round)
            )
        }
    }

    private static func drawOrbit(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)

        let rx1 = 12.5 * s, ry1 = 4.6 * s
        var e1 = context
        e1.translateBy(x: c.x, y: c.y)
        e1.rotate(by: .radians(0.45))
        var e1Ring = e1
        e1Ring.opacity = 0.26
        e1Ring.stroke(Path(ellipseIn: CGRect(x: -rx1, y: -ry1, width: rx1 * 2, height: ry1 * 2)), with: .color(fg), style: StrokeStyle(lineWidth: 1.5 * s))
        let a1 = t * 1.45
        let p1 = CGPoint(x: CGFloat(cos(a1)) * rx1, y: CGFloat(sin(a1)) * ry1)
        let r1 = (1.75 + 0.55 * CGFloat(0.5 + 0.5 * sin(a1))) * s
        e1.fill(Path(ellipseIn: CGRect(x: p1.x - r1, y: p1.y - r1, width: r1 * 2, height: r1 * 2)), with: .color(fg))

        let rx2 = 4.6 * s, ry2 = 12.5 * s
        var e2 = context
        e2.translateBy(x: c.x, y: c.y)
        e2.rotate(by: .radians(0.45))
        var e2Ring = e2
        e2Ring.opacity = 0.24
        e2Ring.stroke(Path(ellipseIn: CGRect(x: -rx2, y: -ry2, width: rx2 * 2, height: ry2 * 2)), with: .color(fg), style: StrokeStyle(lineWidth: 1.5 * s))
        let a2 = -t * 2.1
        let p2 = CGPoint(x: CGFloat(cos(a2)) * rx2, y: CGFloat(sin(a2)) * ry2)
        let r2 = (1.65 + 0.5 * CGFloat(0.5 + 0.5 * cos(a2))) * s
        e2.fill(Path(ellipseIn: CGRect(x: p2.x - r2, y: p2.y - r2, width: r2 * 2, height: r2 * 2)), with: .color(fgSoft))

        let coreR = (2.3 + 0.45 * CGFloat(0.5 + 0.5 * sin(t * 2.0))) * s
        context.fill(Path(ellipseIn: CGRect(x: c.x - coreR, y: c.y - coreR, width: coreR * 2, height: coreR * 2)), with: .color(fg))
    }

    private static func drawPulse(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)

        var ecg = Path()
        ecg.move(to: CGPoint(x: 3 * s, y: 16 * s))
        ecg.addLine(to: CGPoint(x: 9.5 * s, y: 16 * s))
        ecg.addLine(to: CGPoint(x: 12.5 * s, y: 8.5 * s))
        ecg.addLine(to: CGPoint(x: 16.5 * s, y: 23.5 * s))
        ecg.addLine(to: CGPoint(x: 19.5 * s, y: 16 * s))
        ecg.addLine(to: CGPoint(x: 29 * s, y: 16 * s))

        var cHair = context
        cHair.opacity = 0.22
        cHair.stroke(ecg, with: .color(fg), style: StrokeStyle(lineWidth: 1.75 * s, lineCap: .round, lineJoin: .round))

        let p = (t.truncatingRemainder(dividingBy: 2.4)) / 2.4
        let head = CGFloat(p) * 1.28
        let tail = max(0, head - 0.28)
        if tail < 1.0 {
            context.stroke(
                ecg.trimmedPath(from: tail, to: min(1.0, head)),
                with: .color(fg),
                style: StrokeStyle(lineWidth: 2.1 * s, lineCap: .round, lineJoin: .round)
            )
        }

        if p > 0.34 && p < 0.78 {
            let bp = (p - 0.34) / 0.44
            let ringR = (8.5 + CGFloat(bp) * 4.5) * s
            var cFlash = context
            cFlash.opacity = (1.0 - bp) * 0.46
            cFlash.stroke(Path(ellipseIn: CGRect(x: c.x - ringR, y: c.y - ringR, width: ringR * 2, height: ringR * 2)), with: .color(fg), style: StrokeStyle(lineWidth: 1.5 * s))
        }
    }

    private static func drawRings(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        for idx in 0..<3 {
            let phase = ((t + Double(idx) * 0.78).truncatingRemainder(dividingBy: 2.34)) / 2.34
            let r = (2.4 + CGFloat(phase) * 10.8) * s
            var sub = context
            sub.opacity = (1.0 - phase) * 0.85
            sub.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(idx == 1 ? fgSoft : fg), style: StrokeStyle(lineWidth: 1.65 * s))
        }
        let fire = (t.truncatingRemainder(dividingBy: 2.34)) / 2.34
        let coreScale: CGFloat = fire < 0.14 ? (1.0 + CGFloat(sin(fire / 0.14 * .pi)) * 0.45) : 1.0
        let coreR = 2.2 * s * coreScale
        context.fill(Path(ellipseIn: CGRect(x: c.x - coreR, y: c.y - coreR, width: coreR * 2, height: coreR * 2)), with: .color(fg))
    }

    private static func drawEmber(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, isLight: Bool) {
        let s = size.width / 32.0
        let grad = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [
                Color(red: 1.0, green: 224 / 255, blue: 92 / 255),
                Color(red: 1.0, green: 132 / 255, blue: 24 / 255),
                Color(red: 1.0, green: 56 / 255, blue: 88 / 255)
            ]),
            startPoint: CGPoint(x: 16 * s, y: 6 * s),
            endPoint: CGPoint(x: 16 * s, y: 28 * s)
        )

        let scales: [(w: CGFloat, h: CGFloat, alpha: Double, speed: Double)] = [
            (7.5, 19.0, 0.96, 4.1),
            (4.4, 12.2, 0.62, 5.4),
            (2.2, 7.0, 0.82, 7.1)
        ]
        let baseY = 27.5 * s
        for (idx, fl) in scales.enumerated() {
            let sway = CGFloat(sin(t * fl.speed + Double(idx))) * 1.15 * s
            let stretch = 1.0 + 0.12 * CGFloat(cos(t * (fl.speed * 0.85) + Double(idx)))
            let hw = fl.w * s
            let fh = fl.h * s * stretch
            var tongue = Path()
            tongue.move(to: CGPoint(x: 16 * s, y: baseY))
            tongue.addCurve(
                to: CGPoint(x: 16 * s + sway, y: baseY - fh),
                control1: CGPoint(x: 16 * s - hw * 1.25, y: baseY - fh * 0.18),
                control2: CGPoint(x: 16 * s - hw * 0.45 + sway * 0.5, y: baseY - fh * 0.76)
            )
            tongue.addCurve(
                to: CGPoint(x: 16 * s, y: baseY),
                control1: CGPoint(x: 16 * s + hw * 0.45 + sway * 0.5, y: baseY - fh * 0.76),
                control2: CGPoint(x: 16 * s + hw * 1.25, y: baseY - fh * 0.18)
            )
            var sub = context
            sub.opacity = fl.alpha
            sub.stroke(tongue, with: grad, style: StrokeStyle(lineWidth: (idx == 0 ? 1.9 : 1.45) * s, lineCap: .round, lineJoin: .round))
        }

        let sp = (t.truncatingRemainder(dividingBy: 2.1)) / 2.1
        let sparkX = 16 * s + CGFloat(sin(sp * .pi * 1.6)) * 2.4 * s
        let sparkY = 18 * s - CGFloat(sp) * 12.5 * s
        let sr = 1.15 * s
        var cSpark = context
        cSpark.opacity = sin(sp * .pi)
        cSpark.fill(Path(ellipseIn: CGRect(x: sparkX - sr, y: sparkY - sr, width: sr * 2, height: sr * 2)), with: .color(fg))
    }

    private static func drawWave(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let bars: [(x: CGFloat, period: Double, minS: CGFloat, maxS: CGFloat)] = [
            (6, 1.13, 0.22, 0.86),
            (11, 0.79, 0.40, 1.00),
            (16, 1.47, 0.20, 0.68),
            (21, 0.97, 0.48, 0.95),
            (26, 1.29, 0.28, 0.76)
        ]
        for b in bars {
            let osc = CGFloat(0.5 + 0.5 * sin((t / b.period) * .pi * 2.0))
            let scale = b.minS + (b.maxS - b.minS) * osc
            let halfH = 7.4 * s * scale
            var line = Path()
            line.move(to: CGPoint(x: b.x * s, y: 16 * s - halfH))
            line.addLine(to: CGPoint(x: b.x * s, y: 16 * s + halfH))
            context.stroke(line, with: .color(fg), style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round))
        }
    }

    private static func drawQuiet(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        var wave = Path()
        let steps = 40
        for i in 0...steps {
            let u = Double(i) / Double(steps)
            let env = sin(u * .pi)
            let y = 16.0 * s + CGFloat(sin(u * .pi * 4.0) * env) * 5.6 * s
            let pt = CGPoint(x: (3.0 + u * 26.0) * s, y: y)
            if i == 0 { wave.move(to: pt) } else { wave.addLine(to: pt) }
        }
        var cHair = context
        cHair.opacity = 0.18
        cHair.stroke(wave, with: .color(fg), style: StrokeStyle(lineWidth: 1.6 * s, lineCap: .round))

        let p = (t.truncatingRemainder(dividingBy: 4.0)) / 4.0
        let from: CGFloat
        let to: CGFloat
        if p < 0.45 {
            from = 0
            to = CGFloat(p / 0.45)
        } else if p < 0.58 {
            from = 0
            to = 1.0
        } else {
            from = CGFloat((p - 0.58) / 0.42)
            to = 1.0
        }
        context.stroke(wave.trimmedPath(from: from, to: to), with: .color(fg), style: StrokeStyle(lineWidth: 1.95 * s, lineCap: .round))
    }

    private static func drawRadar(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        let rOuter = 11.8 * s
        let rInner = 6.2 * s

        var rings = context
        rings.opacity = 0.24
        rings.stroke(Path(ellipseIn: CGRect(x: c.x - rOuter, y: c.y - rOuter, width: rOuter * 2, height: rOuter * 2)), with: .color(fg), style: StrokeStyle(lineWidth: 1.5 * s))
        rings.stroke(Path(ellipseIn: CGRect(x: c.x - rInner, y: c.y - rInner, width: rInner * 2, height: rInner * 2)), with: .color(fg), style: StrokeStyle(lineWidth: 1.3 * s))

        let ang = (t.truncatingRemainder(dividingBy: 3.4) / 3.4) * .pi * 2.0 - .pi * 0.5
        var wedge = Path()
        wedge.move(to: c)
        wedge.addArc(center: c, radius: rOuter, startAngle: .radians(ang - 0.68), endAngle: .radians(ang), clockwise: false)
        wedge.closeSubpath()
        var cWedge = context
        cWedge.opacity = 0.18
        cWedge.fill(wedge, with: .color(fg))

        var needle = Path()
        needle.move(to: c)
        needle.addLine(to: CGPoint(x: c.x + CGFloat(cos(ang)) * rOuter, y: c.y + CGFloat(sin(ang)) * rOuter))
        context.stroke(needle, with: .color(fg), style: StrokeStyle(lineWidth: 1.85 * s, lineCap: .round))

        let blips: [(x: CGFloat, y: CGFloat, r: CGFloat, delay: Double)] = [
            (22.2, 10.6, 1.75, 0.14),
            (10.2, 20.8, 1.50, 0.58)
        ]
        for b in blips {
            let p = ((t / 3.4 - b.delay).truncatingRemainder(dividingBy: 1.0) + 1.0).truncatingRemainder(dividingBy: 1.0)
            if p < 0.42 {
                var cb = context
                cb.opacity = (1.0 - p / 0.42) * 0.95
                let br = b.r * s
                cb.fill(Path(ellipseIn: CGRect(x: b.x * s - br, y: b.y * s - br, width: br * 2, height: br * 2)), with: .color(fg))
            }
        }
    }

    private static func drawCluster(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let baseNodes: [(x: CGFloat, y: CGFloat, phase: Double)] = [
            (7.0, 23.0, 0.0),
            (14.0, 8.0, 1.6),
            (25.0, 13.0, 3.2),
            (18.0, 25.0, 4.8)
        ]
        let pts: [CGPoint] = baseNodes.map { n in
            let dx = CGFloat(sin(t * 0.95 + n.phase)) * 1.35 * s
            let dy = CGFloat(cos(t * 0.82 + n.phase)) * 1.25 * s
            return CGPoint(x: n.x * s + dx, y: n.y * s + dy)
        }

        var poly = Path()
        if let first = pts.first {
            poly.move(to: first)
            for pt in pts.dropFirst() { poly.addLine(to: pt) }
            poly.closeSubpath()
        }
        var cLink = context
        cLink.opacity = 0.34
        cLink.stroke(
            poly,
            with: .color(fg),
            style: StrokeStyle(lineWidth: 1.45 * s, lineCap: .round, lineJoin: .round, dash: [2.2 * s, 3.2 * s], dashPhase: -CGFloat(t * 6.0) * s)
        )

        for (i, pt) in pts.enumerated() {
            let nr = 2.0 * s
            var cn = context
            cn.opacity = 0.58 + 0.42 * (0.5 + 0.5 * sin(t * 1.3 + Double(i) * 1.4))
            cn.fill(Path(ellipseIn: CGRect(x: pt.x - nr, y: pt.y - nr, width: nr * 2, height: nr * 2)), with: .color(fg))
        }
    }

    private static func drawIcons(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let stroke = StrokeStyle(lineWidth: 1.55 * s, lineCap: .round, lineJoin: .round)

        func lift(_ delay: Double) -> (dy: CGFloat, alpha: Double) {
            let p = ((t + delay).truncatingRemainder(dividingBy: 3.2)) / 3.2
            let wave = max(0.0, sin(p * .pi * 1.6))
            return (-CGFloat(wave) * 1.35 * s, 0.55 + 0.45 * wave)
        }

        let l0 = lift(0.0)
        var c0 = context
        c0.translateBy(x: 0, y: l0.dy)
        c0.opacity = l0.alpha
        c0.stroke(Path(roundedRect: CGRect(x: 3.0 * s, y: 8.5 * s, width: 7.5 * s, height: 5.8 * s), cornerRadius: 1.5 * s), with: .color(fg), style: stroke)
        var camLens = Path()
        camLens.move(to: CGPoint(x: 10.5 * s, y: 10.6 * s))
        camLens.addLine(to: CGPoint(x: 13.2 * s, y: 9.2 * s))
        camLens.addLine(to: CGPoint(x: 13.2 * s, y: 13.6 * s))
        camLens.addLine(to: CGPoint(x: 10.5 * s, y: 12.2 * s))
        c0.stroke(camLens, with: .color(fg), style: stroke)

        let l1 = lift(0.25)
        var c1 = context
        c1.translateBy(x: 0, y: l1.dy)
        c1.opacity = l1.alpha
        c1.stroke(Path(roundedRect: CGRect(x: 18.5 * s, y: 8.0 * s, width: 7.2 * s, height: 8.0 * s), cornerRadius: 1.5 * s), with: .color(fg), style: stroke)
        var clipTop = Path()
        clipTop.move(to: CGPoint(x: 20.6 * s, y: 8.0 * s))
        clipTop.addLine(to: CGPoint(x: 23.6 * s, y: 8.0 * s))
        c1.stroke(clipTop, with: .color(fg), style: StrokeStyle(lineWidth: 2.2 * s, lineCap: .round))

        let l2 = lift(0.50)
        var c2 = context
        c2.translateBy(x: 0, y: l2.dy)
        c2.opacity = l2.alpha
        var star = Path()
        let sc = CGPoint(x: 8.0 * s, y: 22.8 * s)
        let rOut = 4.0 * s, rIn = 1.45 * s
        for i in 0..<8 {
            let ang = Double(i) * (.pi / 4.0) - .pi * 0.5
            let rad = (i % 2 == 0) ? rOut : rIn
            let pt = CGPoint(x: sc.x + CGFloat(cos(ang)) * rad, y: sc.y + CGFloat(sin(ang)) * rad)
            if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
        }
        star.closeSubpath()
        c2.stroke(star, with: .color(fg), style: stroke)

        let l3 = lift(0.75)
        var c3 = context
        c3.translateBy(x: 0, y: l3.dy)
        c3.opacity = l3.alpha
        let tc = CGPoint(x: 22.1 * s, y: 22.8 * s)
        c3.stroke(Path(ellipseIn: CGRect(x: tc.x - 3.6 * s, y: tc.y - 3.6 * s, width: 7.2 * s, height: 7.2 * s)), with: .color(fg), style: stroke)
        c3.fill(Path(ellipseIn: CGRect(x: tc.x - 1.3 * s, y: tc.y - 1.3 * s, width: 2.6 * s, height: 2.6 * s)), with: .color(fg))
    }
}

// MARK: - 1:1 Vector Icons from electron/hud/pill/open-rail.js (24x24 viewBox, 1.7px stroke)

enum ElectronRailGlyph: CaseIterable {
    case sessions
    case board
    case approvals
    case dispatch
    case tracker
    case dictate
    case ask
    case meeting
    case screen
    case settings
}

struct ElectronRailIconView: View {
    let glyph: ElectronRailGlyph
    let color: Color
    var size: CGFloat = 14.5

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 24.0
            let stroke = StrokeStyle(lineWidth: 1.75 * s, lineCap: .round, lineJoin: .round)

            switch glyph {
            case .sessions:
                let rect = CGRect(x: 3 * s, y: 4 * s, width: 18 * s, height: 16 * s)
                context.stroke(Path(roundedRect: rect, cornerRadius: 3 * s), with: .color(color), style: stroke)
                var lines = Path()
                lines.move(to: CGPoint(x: 7 * s, y: 9 * s))
                lines.addLine(to: CGPoint(x: 13 * s, y: 9 * s))
                lines.move(to: CGPoint(x: 7 * s, y: 13 * s))
                lines.addLine(to: CGPoint(x: 11 * s, y: 13 * s))
                context.stroke(lines, with: .color(color), style: stroke)

            case .board:
                let c1 = CGRect(x: 3 * s, y: 4 * s, width: 5 * s, height: 16 * s)
                let c2 = CGRect(x: 10 * s, y: 4 * s, width: 5 * s, height: 11 * s)
                let c3 = CGRect(x: 17 * s, y: 4 * s, width: 4 * s, height: 7 * s)
                context.stroke(Path(roundedRect: c1, cornerRadius: 1.6 * s), with: .color(color), style: stroke)
                context.stroke(Path(roundedRect: c2, cornerRadius: 1.6 * s), with: .color(color), style: stroke)
                context.stroke(Path(roundedRect: c3, cornerRadius: 1.6 * s), with: .color(color), style: stroke)

            case .approvals:
                var shield = Path()
                shield.move(to: CGPoint(x: 12 * s, y: 3 * s))
                shield.addLine(to: CGPoint(x: 20 * s, y: 7 * s))
                shield.addLine(to: CGPoint(x: 20 * s, y: 12 * s))
                shield.addCurve(
                    to: CGPoint(x: 12 * s, y: 21 * s),
                    control1: CGPoint(x: 20 * s, y: 16.4 * s),
                    control2: CGPoint(x: 16.8 * s, y: 19.6 * s)
                )
                shield.addCurve(
                    to: CGPoint(x: 4 * s, y: 12 * s),
                    control1: CGPoint(x: 7.2 * s, y: 19.6 * s),
                    control2: CGPoint(x: 4 * s, y: 16.4 * s)
                )
                shield.addLine(to: CGPoint(x: 4 * s, y: 7 * s))
                shield.closeSubpath()
                context.stroke(shield, with: .color(color), style: stroke)

                var check = Path()
                check.move(to: CGPoint(x: 9 * s, y: 12 * s))
                check.addLine(to: CGPoint(x: 11 * s, y: 14 * s))
                check.addLine(to: CGPoint(x: 15 * s, y: 10 * s))
                context.stroke(check, with: .color(color), style: stroke)

            case .dispatch:
                var arrow = Path()
                arrow.move(to: CGPoint(x: 4 * s, y: 12 * s))
                arrow.addLine(to: CGPoint(x: 14 * s, y: 12 * s))
                arrow.move(to: CGPoint(x: 11 * s, y: 8 * s))
                arrow.addLine(to: CGPoint(x: 15 * s, y: 12 * s))
                arrow.addLine(to: CGPoint(x: 11 * s, y: 16 * s))
                context.stroke(arrow, with: .color(color), style: stroke)
                let node = CGRect(x: 17 * s, y: 10 * s, width: 4 * s, height: 4 * s)
                context.stroke(Path(ellipseIn: node), with: .color(color), style: stroke)

            case .tracker:
                let dial = CGRect(x: 4.6 * s, y: 5.6 * s, width: 14.8 * s, height: 14.8 * s)
                context.stroke(Path(ellipseIn: dial), with: .color(color), style: stroke)
                var hands = Path()
                hands.move(to: CGPoint(x: 12 * s, y: 9.2 * s))
                hands.addLine(to: CGPoint(x: 12 * s, y: 13 * s))
                hands.addLine(to: CGPoint(x: 14.4 * s, y: 14.6 * s))
                hands.move(to: CGPoint(x: 9.5 * s, y: 3 * s))
                hands.addLine(to: CGPoint(x: 14.5 * s, y: 3 * s))
                context.stroke(hands, with: .color(color), style: stroke)

            case .dictate:
                let mic = CGRect(x: 9 * s, y: 3 * s, width: 6 * s, height: 11 * s)
                context.stroke(Path(roundedRect: mic, cornerRadius: 3 * s), with: .color(color), style: stroke)
                var stand = Path()
                stand.addArc(
                    center: CGPoint(x: 12 * s, y: 11 * s),
                    radius: 7 * s,
                    startAngle: .degrees(0),
                    endAngle: .degrees(180),
                    clockwise: false
                )
                stand.move(to: CGPoint(x: 12 * s, y: 18 * s))
                stand.addLine(to: CGPoint(x: 12 * s, y: 21 * s))
                context.stroke(stand, with: .color(color), style: stroke)

            case .ask:
                var star = Path()
                star.move(to: CGPoint(x: 12 * s, y: 4 * s))
                star.addLine(to: CGPoint(x: 13.8 * s, y: 9.4 * s))
                star.addLine(to: CGPoint(x: 19 * s, y: 11 * s))
                star.addLine(to: CGPoint(x: 13.8 * s, y: 12.6 * s))
                star.addLine(to: CGPoint(x: 12 * s, y: 18 * s))
                star.addLine(to: CGPoint(x: 10.2 * s, y: 12.6 * s))
                star.addLine(to: CGPoint(x: 5 * s, y: 11 * s))
                star.addLine(to: CGPoint(x: 10.2 * s, y: 9.4 * s))
                star.closeSubpath()
                context.stroke(star, with: .color(color), style: stroke)

            case .meeting:
                let outer = CGRect(x: 4 * s, y: 4 * s, width: 16 * s, height: 16 * s)
                context.stroke(Path(ellipseIn: outer), with: .color(color), style: stroke)
                let inner = CGRect(x: 8.8 * s, y: 8.8 * s, width: 6.4 * s, height: 6.4 * s)
                context.fill(Path(ellipseIn: inner), with: .color(color))

            case .screen:
                let mon = CGRect(x: 3 * s, y: 5 * s, width: 18 * s, height: 13 * s)
                context.stroke(Path(roundedRect: mon, cornerRadius: 2.5 * s), with: .color(color), style: stroke)
                var base = Path()
                base.move(to: CGPoint(x: 8 * s, y: 21 * s))
                base.addLine(to: CGPoint(x: 16 * s, y: 21 * s))
                context.stroke(base, with: .color(color), style: stroke)

            case .settings:
                let center = CGRect(x: 9 * s, y: 9 * s, width: 6 * s, height: 6 * s)
                context.stroke(Path(ellipseIn: center), with: .color(color), style: stroke)
                var rays = Path()
                let segments: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                    (12, 3, 12, 5.5), (12, 18.5, 12, 21),
                    (3, 12, 5.5, 12), (18.5, 12, 21, 12),
                    (5.6, 5.6, 7.4, 7.4), (16.6, 16.6, 18.4, 18.4),
                    (18.4, 5.6, 16.6, 7.4), (7.4, 16.6, 5.6, 18.4)
                ]
                for (x1, y1, x2, y2) in segments {
                    rays.move(to: CGPoint(x: x1 * s, y: y1 * s))
                    rays.addLine(to: CGPoint(x: x2 * s, y: y2 * s))
                }
                context.stroke(rays, with: .color(color), style: stroke)
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

// MARK: - Sub-Pixel Laser-Silk Wave & Acoustic Dictation Bars

struct LaserSilkWaveView: View {
    var bands: FlowAudioBands? = nil
    var active: Bool = true
    var thinking: Bool = false
    var isLight: Bool = false
    var width: CGFloat = 48
    var height: CGFloat = 16

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !active)) { timeline in
            Canvas(opaque: false, rendersAsynchronously: false) { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let rawLevels = bands?.levels ?? []
                let meanEnergy: Double = {
                    if thinking {
                        return 0.34 + 0.16 * sin(t * 5.2)
                    }
                    if rawLevels.isEmpty {
                        return 0.24 + 0.18 * max(0, sin(t * 2.4) * cos(t * 1.1))
                    }
                    let sum = rawLevels.reduce(Float(0), +)
                    return min(1.0, max(0.14, Double(sum) / Double(max(1, rawLevels.count)) * 1.35))
                }()

                let mid = size.height * 0.5
                let baseWave = isLight
                    ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255)
                    : Color.white
                let threads: [(freq: Double, speed: Double, amp: Double, alpha: Double, color: Color, lw: CGFloat)] = [
                    (2.2, 4.4, 0.38, 0.32, baseWave, 1.15),
                    (3.1, -3.6, 0.42, 0.58, baseWave, 1.25),
                    (1.8, 5.8, 0.46, 0.96, baseWave, 1.35)
                ]

                let steps = max(24, Int(size.width / 2))
                for th in threads {
                    var path = Path()
                    for i in 0...steps {
                        let u = Double(i) / Double(steps)
                        let env = pow(sin(u * Double.pi), 1.6)
                        let y = mid + CGFloat(sin(u * Double.pi * 2.0 * th.freq + t * th.speed) * Double(size.height) * th.amp * env * meanEnergy)
                        let pt = CGPoint(x: CGFloat(u) * size.width, y: y)
                        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                    }
                    var sub = context
                    sub.opacity = th.alpha
                    sub.stroke(path, with: .color(th.color), style: StrokeStyle(lineWidth: th.lw, lineCap: .round))
                }
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }
}

struct ElectronDictateBarsView: View {
    let bands: FlowAudioBands
    let smoother: FlowLevelSmoother
    let thinking: Bool
    let isLight: Bool
    var width: CGFloat = 52
    var height: CGFloat = 18

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            Canvas(opaque: false, rendersAsynchronously: false) { context, size in
                let levels = smoother.frame(at: timeline.date, target: bands.levels, thinking: thinking)
                let pitch: CGFloat = 5.0
                let maxPairs = max(2, min(6, Int(floor((size.width - 6) / (pitch * 2)))))
                let cx = size.width * 0.5
                let mid = size.height * 0.5
                let t = timeline.date.timeIntervalSinceReferenceDate

                let shading = GraphicsContext.Shading.linearGradient(
                    Gradient(stops: isLight ? [
                        .init(color: Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255), location: 0.0),
                        .init(color: Color(red: 63 / 255, green: 63 / 255, blue: 70 / 255), location: 1.0)
                    ] : [
                        .init(color: Color.white, location: 0.0),
                        .init(color: Color.white.opacity(0.86), location: 0.55),
                        .init(color: Color.white, location: 1.0)
                    ]),
                    startPoint: CGPoint(x: 0, y: mid),
                    endPoint: CGPoint(x: size.width, y: mid)
                )

                for p in 0..<maxPairs {
                    let levelIdx = min(levels.count - 1, p)
                    let base = levels[safe: levelIdx] ?? 0
                    let breathe = 0.14 + 0.08 * sin(t * 4.8 + Double(p) * 0.65)
                    let energy = min(1.0, max(breathe, base))
                    let falloff = 1.0 - (Double(p) / Double(max(1, maxPairs))) * 0.34
                    let barH = max(3.2, size.height * 0.86 * CGFloat(energy * falloff))
                    let barW: CGFloat = 2.2
                    let offset = (CGFloat(p) + 0.5) * pitch

                    for sign in [-1.0, 1.0] {
                        let x = cx + CGFloat(sign) * offset - barW * 0.5
                        let rect = CGRect(x: x, y: mid - barH * 0.5, width: barW, height: barH)
                        context.fill(Path(roundedRect: rect, cornerRadius: barW * 0.5), with: shading)
                    }
                }
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }
}

// MARK: - Sleek Native Swift Bottom Pill (Zero Clipping, Full 9-Control Open Rail & Live Settings Sync)

struct FlowPillView: View {
    @ObservedObject var model: FlowPillModel
    @ObservedObject private var themeObserver = PaceThemeObserver.shared
    @ObservedObject private var hudSync = HeyApexHudSync.shared
    @State private var hoveredControlID: String? = nil
    @State private var markHovered: Bool = false
    @State private var pickerCardHovered: Bool = false
    @State private var trackerCardHovered: Bool = false
    @State private var pickerCloseTask: Task<Void, Never>? = nil
    let bands: FlowAudioBands
    let smoother: FlowLevelSmoother

    static let unifiedRadius: CGFloat = 9
    static let restingRadius: CGFloat = 7.5
    static let restingWidth: CGFloat = 36
    static let restingHeight: CGFloat = 26
    static let railHeight: CGFloat = 32
    static let liveHeight: CGFloat = 32
    static let symmetricWingWidth: CGFloat = 164

    enum Look: Equatable {
        case resting, toolbar, note, live, handsFree, message
    }

    var look: Look {
        switch model.phase {
        case .locked: return .handsFree
        case .listening, .thinking: return .live
        case .copied, .failed, .pastedAgain: return .message
        case .idle:
            if model.noteStartedAt != nil { return .note }
            let keepExpanded = model.pinnedOpen || hudSync.counts.pillPinnedOpen
            return (model.hovered || keepExpanded) ? .toolbar : .resting
        }
    }

    private var open: Bool { look != .resting }
    private var vertical: Bool { model.edge != .bottom }

    private var activeMark: HeyApexPillMarkKind {
        if let bridged = HeyApexPillMarkKind.fromBridge(hudSync.counts.markName) {
            return bridged
        }
        return model.markKind
    }

    private var activeSkin: String {
        hudSync.counts.pillStyle.lowercased()
    }

    private var hasExplicitChromaticSkin: Bool {
        switch activeSkin {
        case "white", "clean", "black", "midnight", "apex", "ember", "dusk", "outline", "slate":
            return true
        default:
            return false
        }
    }

    private var isLiquidGlass: Bool {
        hudSync.isLiquidGlassActive
    }

    private var isFrostedGlassFill: Bool {
        hudSync.counts.pillFill == "glass"
    }

    private var isLightGlass: Bool {
        if activeSkin == "clean" || activeSkin == "white" { return true }
        if activeSkin == "midnight" || activeSkin == "black" || activeSkin == "apex" || activeSkin == "ember" || activeSkin == "dusk" || activeSkin == "outline" || activeSkin == "slate" {
            return false
        }
        if isLiquidGlass { return false }
        return hudSync.polarity.resolvesLight(paletteIsLight: Pace.isLight)
    }

    private var isHoverOnlyHousing: Bool {
        hudSync.counts.pillFill == "hover" && look == .resting
    }

    private var primaryInk: Color {
        if activeSkin == "ember" || activeSkin == "apex" { return .white }
        return isLightGlass
            ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255)
            : Color(red: 244 / 255, green: 245 / 255, blue: 247 / 255)
    }

    private var secondaryInk: Color {
        if activeSkin == "ember" || activeSkin == "apex" { return Color.white.opacity(0.88) }
        return isLightGlass
            ? Color(red: 63 / 255, green: 63 / 255, blue: 70 / 255)
            : Color(red: 196 / 255, green: 200 / 255, blue: 208 / 255)
    }

    private var chipHoverFill: Color {
        if activeSkin == "ember" { return Color.black.opacity(0.24) }
        if activeSkin == "apex" { return Color.white.opacity(0.16) }
        return isLightGlass
            ? Color.black.opacity(0.065)
            : Color.white.opacity(0.10)
    }

    private var borderLine: Color {
        if isHoverOnlyHousing { return .clear }
        if activeSkin == "ember" || activeSkin == "dusk" || activeSkin == "outline" { return .clear }
        if activeSkin == "apex" { return Color(red: 92 / 255, green: 242 / 255, blue: 166 / 255).opacity(0.45) }
        if activeSkin == "slate" { return Color(red: 148 / 255, green: 163 / 255, blue: 184 / 255).opacity(0.28) }
        if isFrostedGlassFill {
            return isLightGlass ? Color.white.opacity(0.65) : Color.white.opacity(0.24)
        }
        return isLightGlass
            ? Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(0.12)
            : Color.white.opacity(0.14)
    }

    private var hairlineColor: Color {
        isLightGlass
            ? Color.black.opacity(0.11)
            : Color.white.opacity(0.13)
    }

    private var specularTopColor: Color {
        if isHoverOnlyHousing { return .clear }
        return isLightGlass ? Color.white.opacity(0.88) : Color.white.opacity(isFrostedGlassFill ? 0.34 : 0.20)
    }

    private var cutoutRingColor: Color {
        isLightGlass
            ? Color(red: 246 / 255, green: 247 / 255, blue: 249 / 255)
            : Color(red: 13 / 255, green: 15 / 255, blue: 20 / 255)
    }

    @ViewBuilder
    private func chromaticSkinFill(shape: CssStadiumShape, alpha: Double) -> some View {
        if activeSkin == "ember" {
            shape.fill(
                LinearGradient(
                    colors: [
                        Color(red: 1.0, green: 45 / 255, blue: 85 / 255).opacity(alpha),
                        Color(red: 1.0, green: 106 / 255, blue: 0).opacity(alpha),
                        Color(red: 200 / 255, green: 1.0, blue: 0).opacity(alpha)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        } else if activeSkin == "apex" {
            shape.fill(
                LinearGradient(
                    colors: [
                        Color(red: 44 / 255, green: 196 / 255, blue: 128 / 255).opacity(alpha),
                        Color(red: 18 / 255, green: 76 / 255, blue: 52 / 255).opacity(alpha),
                        Color(red: 11 / 255, green: 19 / 255, blue: 16 / 255).opacity(min(1.0, alpha + 0.08))
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        } else if activeSkin == "dusk" {
            ZStack {
                shape.fill(Color(red: 15 / 255, green: 15 / 255, blue: 18 / 255).opacity(alpha))
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color(red: 81 / 255, green: 91 / 255, blue: 212 / 255),
                            Color(red: 221 / 255, green: 42 / 255, blue: 123 / 255),
                            Color(red: 245 / 255, green: 133 / 255, blue: 41 / 255)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.6
                )
            }
        } else if activeSkin == "outline" {
            ZStack {
                shape.fill(Color(red: 20 / 255, green: 20 / 255, blue: 22 / 255).opacity(alpha))
                shape.strokeBorder(Color(red: 242 / 255, green: 242 / 255, blue: 238 / 255).opacity(0.92), lineWidth: 1.5)
            }
        } else if activeSkin == "slate" {
            shape.fill(
                LinearGradient(
                    colors: [
                        Color(red: 36 / 255, green: 43 / 255, blue: 56 / 255).opacity(alpha),
                        Color(red: 24 / 255, green: 29 / 255, blue: 38 / 255).opacity(alpha)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        } else if activeSkin == "midnight" || activeSkin == "black" {
            shape.fill(Color(red: 6 / 255, green: 6 / 255, blue: 8 / 255).opacity(min(1.0, alpha + 0.04)))
        } else if isLightGlass {
            shape.fill(Color.white.opacity(isFrostedGlassFill ? 0.66 : (activeSkin == "clean" || activeSkin == "white" ? 0.97 : 0.92)))
        } else {
            shape.fill(Color(red: 14 / 255, green: 15 / 255, blue: 19 / 255).opacity(isFrostedGlassFill ? 0.56 : (open ? 0.94 : 0.90)))
        }
    }

    @ViewBuilder
    private func stadiumFill(shape: CssStadiumShape) -> some View {
        if isHoverOnlyHousing {
            Color.clear
        } else if isLiquidGlass && !hasExplicitChromaticSkin {
            LiquidGlassSurfaceFill(
                shape: shape,
                tintOpacity: isFrostedGlassFill ? 0.16 : (open ? 0.28 : 0.22),
                elevated: false
            )
        } else if isFrostedGlassFill || (isLiquidGlass && hasExplicitChromaticSkin) {
            ZStack {
                LiquidGlassBackdropView(material: isLightGlass ? .sheet : .hudWindow, vibrantDark: !isLightGlass)
                chromaticSkinFill(shape: shape, alpha: isFrostedGlassFill ? 0.64 : 0.80)
            }
            .clipShape(shape)
        } else {
            chromaticSkinFill(shape: shape, alpha: 0.95)
        }
    }

    private var hasActiveBubble: Bool {
        if model.announcement != nil { return true }
        if model.markPickerOpen && look == .toolbar { return true }
        if (model.tooltip ?? (vertical ? messageText : nil)) != nil { return true }
        return false
    }

    @ViewBuilder private var bubbleWithNeck: some View {
        let widePopover = model.markPickerOpen
        if isLiquidGlass && hasActiveBubble {
            switch model.edge {
            case .bottom:
                VStack(spacing: -2) {
                    bubble
                    LiquidGlassMetaballNeck(vertical: false, wide: widePopover)
                }
            case .left:
                HStack(spacing: -2) {
                    LiquidGlassMetaballNeck(vertical: true, wide: widePopover)
                    bubble
                }
            case .right:
                HStack(spacing: -2) {
                    bubble
                    LiquidGlassMetaballNeck(vertical: true, wide: widePopover)
                }
            }
        } else {
            bubble
        }
    }

    var body: some View {
        let _ = themeObserver.revision
        let size = FlowPillController.size(for: model.edge)
        let stackSpacing: CGFloat = (isLiquidGlass && hasActiveBubble) ? -2 : 6
        Group {
            switch model.edge {
            case .bottom:
                VStack(spacing: stackSpacing) {
                    Spacer(minLength: 0)
                    bubbleWithNeck
                    pillSurface
                }
            case .left:
                HStack(spacing: stackSpacing) {
                    pillSurface
                    bubbleWithNeck
                    Spacer(minLength: 0)
                }
            case .right:
                HStack(spacing: stackSpacing) {
                    Spacer(minLength: 0)
                    bubbleWithNeck
                    pillSurface
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(.spring(response: 0.26, dampingFraction: 0.86), value: model.announcement)
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: model.markPickerOpen)
        .animation(.easeOut(duration: 0.14), value: model.tooltip)
        .onChange(of: model.hovered) { _, isHovered in
            if !isHovered {
                pickerCloseTask?.cancel()
                pickerCloseTask = nil
                markHovered = false
                pickerCardHovered = false
                if model.markPickerOpen { model.markPickerOpen = false }
            }
        }
        .onDisappear {
            pickerCloseTask?.cancel()
            pickerCloseTask = nil
        }
    }

    private var bubbleAnchor: UnitPoint {
        switch model.edge {
        case .bottom: return .bottom
        case .left:   return .leading
        case .right:  return .trailing
        }
    }

    private var messageText: String? {
        switch model.phase {
        case .copied:      return String(localized: "flow.copied-noaccess")
        case .failed:      return String(localized: "flow.failed")
        case .pastedAgain: return String(localized: "flow.pasted-again")
        default:           return nil
        }
    }

    @ViewBuilder private var bubble: some View {
        if let announcement = model.announcement {
            FlowAnnouncementView(
                announcement: announcement,
                isLight: isLightGlass,
                primaryInk: primaryInk,
                secondaryInk: secondaryInk,
                hairline: borderLine,
                act: { model.announcementAction?() },
                dismiss: { model.dismissAnnouncement?() }
            )
            .transition(.scale(scale: 0.94, anchor: bubbleAnchor).combined(with: .opacity))
        } else if model.markPickerOpen && look == .toolbar {
            HeyApexMarkPickerPopover(
                selected: activeMark,
                selectedTint: model.markTint,
                isLight: isLightGlass,
                isLiquidGlass: isLiquidGlass,
                primaryInk: primaryInk,
                secondaryInk: secondaryInk,
                hairline: hairlineColor,
                chipHoverFill: chipHoverFill,
                onSelect: { chosen in
                    model.selectMark(chosen)
                },
                onSelectTint: { chosenTint in
                    model.markTint = chosenTint
                },
                onHoverChange: { inside in
                    pickerCardHovered = inside
                    if inside {
                        pickerCloseTask?.cancel()
                        pickerCloseTask = nil
                        if !model.markPickerOpen { model.markPickerOpen = true }
                    } else {
                        schedulePickerCloseIfNeeded()
                    }
                }
            )
            .transition(.scale(scale: 0.94, anchor: bubbleAnchor).combined(with: .opacity))
        } else if let text = model.tooltip ?? (vertical ? messageText : nil) {
            let tipShape = CssStadiumShape(maxRadius: 6.5)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(primaryInk)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    Group {
                        if isLiquidGlass {
                            LiquidGlassSurfaceFill(shape: tipShape, tintOpacity: 0.30, elevated: true)
                        } else {
                            tipShape.fill(
                                isLightGlass
                                    ? Color.white.opacity(0.96)
                                    : Color(red: 14 / 255, green: 14 / 255, blue: 18 / 255).opacity(0.94)
                            )
                        }
                    }
                    .shadow(color: .black.opacity(isLightGlass ? 0.12 : 0.36), radius: 8, y: 3)
                )
                .overlay(
                    Group {
                        if isLiquidGlass {
                            LiquidGlassBezelOverlay(shape: tipShape, prominent: false)
                        } else {
                            tipShape.strokeBorder(hairlineColor, lineWidth: 1)
                        }
                    }
                )
                .fixedSize()
                .transition(.scale(scale: 0.94, anchor: bubbleAnchor).combined(with: .opacity))
        }
    }

    private var pillSurface: some View {
        let activeRadius = open ? Self.unifiedRadius : Self.restingRadius
        let shape = CssStadiumShape(maxRadius: activeRadius)
        return pillContent
            .fixedSize()
            .background(
                stadiumFill(shape: shape)
                    .clipShape(CssStadiumShape(maxRadius: activeRadius))
                    .compositingGroup()
                    .shadow(
                        color: isHoverOnlyHousing
                            ? .clear
                            : (isLightGlass
                                ? Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(open ? 0.18 : 0.13)
                                : Color.black.opacity(open ? 0.54 : 0.42)),
                        radius: open ? 14 : 9,
                        y: open ? 5 : 3
                    )
            )
            .overlay(
                Group {
                    if isLiquidGlass && !isHoverOnlyHousing && activeSkin != "dusk" && activeSkin != "outline" {
                        LiquidGlassBezelOverlay(shape: shape, prominent: open)
                    } else {
                        ZStack {
                            shape
                                .inset(by: 0.5)
                                .stroke(
                                    LinearGradient(
                                        stops: [
                                            .init(color: specularTopColor, location: 0.0),
                                            .init(color: .clear, location: 0.45)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 1.0
                                )
                            shape.strokeBorder(borderLine, lineWidth: 1.0)
                        }
                        .allowsHitTesting(false)
                    }
                }
            )
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: look)
            .padding(model.edge == .bottom ? .bottom : (model.edge == .left ? .leading : .trailing), 4)
    }

    @ViewBuilder private var trackerLocationMenuItems: some View {
        let quickTasks = HeyApexTrackerOverlayController.shared.quickSwitchTasks(for: hudSync.counts.tracker)
        if !quickTasks.isEmpty {
            Section("Quick-Switch Recent Task") {
                ForEach(quickTasks, id: \.self) { recentTask in
                    Button {
                        HeyApexTrackerOverlayController.shared.quickSwitchToTask(recentTask, tracker: hudSync.counts.tracker)
                    } label: {
                        Label(recentTask, systemImage: "bolt.fill")
                    }
                }
            }
            Divider()
        }
        ForEach(TrackerOverlayAnchor.presetCases) { loc in
            Button {
                HeyApexTrackerOverlayController.shared.setAnchor(loc)
            } label: {
                if HeyApexTrackerOverlayController.shared.anchor == loc {
                    Label(loc.label, systemImage: "checkmark")
                } else {
                    Label(loc.label, systemImage: loc.iconName)
                }
            }
        }
        if HeyApexTrackerOverlayController.shared.anchor == .custom {
            Divider()
            Label("Free Position (Dragged)", systemImage: "checkmark")
            Button("Reset Timer to Top Right") {
                HeyApexTrackerOverlayController.shared.setAnchor(.topRight)
            }
        }
        Divider()
        Button {
            HeyApexTrackerOverlayController.shared.toggleAutoDodgeFullscreen()
        } label: {
            if HeyApexTrackerOverlayController.shared.autoDodgeFullscreen {
                Label("Auto-Dodge Fullscreen Presentations", systemImage: "checkmark")
            } else {
                Label("Auto-Dodge Fullscreen Presentations", systemImage: "rectangle.inset.topright.filled")
            }
        }
    }

    @ViewBuilder private var pillContextMenuItems: some View {
        Menu("Time Tracker Widget Location (\(HeyApexTrackerOverlayController.shared.anchor.shortLabel))") {
            trackerLocationMenuItems
        }
        Button {
            let next = !(model.pinnedOpen || hudSync.counts.pillPinnedOpen)
            model.pinnedOpen = next
            _ = HeyApexHudSync.sendRailAction("pill:pinned:\(next ? "true" : "false")")
        } label: {
            if model.pinnedOpen || hudSync.counts.pillPinnedOpen {
                Label("Keep Rail Expanded", systemImage: "checkmark")
            } else {
                Text("Keep Rail Expanded")
            }
        }
        Divider()
        Section("Bottom Pill Look") {
            ForEach(HeyApexPillPolarity.allCases) { pol in
                Button {
                    hudSync.polarity = pol
                } label: {
                    if hudSync.polarity == pol {
                        Label(pol.label, systemImage: "checkmark")
                    } else {
                        Text(pol.label)
                    }
                }
            }
        }
        Section("Mark Color") {
            ForEach(HeyApexMarkTint.allCases) { t in
                Button {
                    model.markTint = t
                } label: {
                    if model.markTint == t {
                        Label(t.label, systemImage: "checkmark")
                    } else {
                        Text(t.label)
                    }
                }
            }
        }
        Section("HeyApex & Rails") {
            ForEach(HeyApexPillMarkKind.allCases.filter { $0.category == .rails }) { mk in
                Button {
                    model.selectMark(mk)
                } label: {
                    if activeMark == mk {
                        Label(mk.label, systemImage: "checkmark")
                    } else {
                        Text(mk.label)
                    }
                }
            }
        }
        Section("Eyes & Optics") {
            ForEach(HeyApexPillMarkKind.allCases.filter { $0.category == .eyes }) { mk in
                Button {
                    model.selectMark(mk)
                } label: {
                    if activeMark == mk {
                        Label(mk.label, systemImage: "checkmark")
                    } else {
                        Text(mk.label)
                    }
                }
            }
        }
        Section("Signals & Marks") {
            ForEach(HeyApexPillMarkKind.allCases.filter { $0.category == .marks }) { mk in
                Button {
                    model.selectMark(mk)
                } label: {
                    if activeMark == mk {
                        Label(mk.label, systemImage: "checkmark")
                    } else {
                        Text(mk.label)
                    }
                }
            }
        }
        Divider()
        Menu("Dictation Hold Key (\(FlowDictation.shared.activeHoldLabel))") {
            ForEach(FlowKey.standardCases) { k in
                Button {
                    FlowDictation.shared.key = k
                } label: {
                    if FlowDictation.shared.key == k {
                        Label(k.label, systemImage: "checkmark")
                    } else {
                        Text(k.label)
                    }
                }
            }
            if FlowDictation.shared.key == .custom {
                Label("Custom (\(FlowDictation.shared.customHoldDisplay))", systemImage: "checkmark")
            }
            Divider()
            Button("Record Custom Key & All Shortcuts…") {
                FlowHubController.shared.show(.settings)
            }
        }
        Menu("Hands-Free Double-Tap (\(FlowDictation.shared.tapKey.label))") {
            ForEach(FlowTapKey.allCases) { tk in
                Button {
                    FlowDictation.shared.tapKey = tk
                } label: {
                    if FlowDictation.shared.tapKey == tk {
                        Label(tk.label, systemImage: "checkmark")
                    } else {
                        Text(tk.label)
                    }
                }
            }
        }
        Button("Keyboard Shortcuts Studio…") {
            FlowHubController.shared.show(.shortcuts)
        }
        Divider()
        Button("See & Ask Screen (⌃⌥)") { triggerRailAction("launch:ask") }
        Button(hudSync.counts.tracker.running ? "Stop Time Tracker (⌘⌥⌃T)" : "Start / Open Time Tracker (⌥T)") {
            if hudSync.counts.tracker.running {
                _ = HeyApexHudSync.shared.dispatchTrackerAction("tracker:stop")
            } else {
                HeyApexTrackerOverlayController.shared.togglePopover()
            }
        }
        Button(hudSync.counts.tracker.blurFrames ? "Screenshot Blur: On (⌘⌥⌃U)" : "Screenshot Blur: Off (⌘⌥⌃U)") {
            _ = HeyApexHudSync.shared.dispatchTrackerAction("tracker:blur:toggle")
        }
        Button("Add Manual Time…") {
            triggerRailAction("launch:tracker-manual")
        }
        Button("Dictate Hands-Free") { model.dictate?() }
        Button(model.noteStartedAt == nil ? "Start Meeting Note (⌘⇧M)" : "Stop Meeting Note") {
            if model.noteStartedAt != nil || NoteTaker.shared.isRecording {
                if let stop = model.stopNote { stop() } else { NoteTaker.shared.stop() }
            } else if HeyApexHost.isDesktopRunning {
                triggerRailAction("launch:meeting")
            } else {
                model.toggleNote?()
            }
        }
        Divider()
        if HeyApexHost.isDesktopRunning {
            Button("HeyApex Settings… (⌘,)") { triggerRailAction("launch:settings") }
        }
        Button("HeyApex Eye Studio…") { model.openHub?() }
    }

    @ViewBuilder private var pillContent: some View {
        switch look {
        case .resting:
            restingCapsule
        case .toolbar:
            openRailContent
        case .note:
            noteContent
        case .handsFree:
            handsFreeDictationContent
        case .live:
            liveDictationContent
        case .message:
            messageContent
        }
    }

    // MARK: - 1. Sleek Resting Capsule (Mark or 5-Icon Mode, Zero Clutter)

    @ViewBuilder private var restingCapsule: some View {
        let approvalsCount = HeyApexHost.isDesktopInstalled
            ? hudSync.counts.approvals
            : max(hudSync.counts.approvals, AppState.shared.pendingApproval != nil ? 1 : 0)
        let needsAttention = hudSync.counts.restNeedsAttention || approvalsCount > 0

        if hudSync.counts.restStyle == "icons" && !vertical {
            HStack(spacing: 4) {
                restingIconButton(glyph: .meeting, label: "Meeting") {
                    if HeyApexHost.isDesktopRunning { triggerRailAction("launch:meeting") } else { model.toggleNote?() }
                }
                restingIconButton(glyph: .dispatch, label: "Dispatch") {
                    triggerRailAction("launch:dispatch")
                }
                restingIconButton(glyph: .ask, label: "Ask") {
                    triggerRailAction("launch:ask")
                }
                restingIconButton(glyph: .sessions, label: "Sessions") {
                    triggerRailAction("launch:sessions")
                }
                restingIconButton(glyph: .settings, label: "Settings") {
                    if HeyApexHost.isDesktopRunning { triggerRailAction("launch:settings") } else { model.openHub?() }
                }
            }
            .padding(.horizontal, 6)
            .frame(height: Self.restingHeight)
            .contentShape(Rectangle())
            .contextMenu { pillContextMenuItems }
        } else {
            ZStack {
                HeyApexVesperMarkView(
                    kind: activeMark,
                    tint: model.markTint,
                    animated: true,
                    size: 18,
                    approvalTone: needsAttention,
                    isLight: isLightGlass,
                    fps: 30.0
                )
            }
            .frame(
                width: vertical ? Self.restingHeight : Self.restingWidth,
                height: vertical ? Self.restingWidth : Self.restingHeight
            )
            .contentShape(Rectangle())
            .onTapGesture {
                triggerRailAction("launch:ask")
            }
            .contextMenu { pillContextMenuItems }
        }
    }

    // MARK: - 2. Full 9-Control Symmetric Open Rail (1:1 Parity with Electron open-rail.js)

    private var openRailContent: some View {
        let sessionsCount = HeyApexHost.isDesktopInstalled
            ? hudSync.counts.sessions
            : max(hudSync.counts.sessions, AppState.shared.tasks.count)
        let boardCount = hudSync.counts.board
        let approvalsCount = HeyApexHost.isDesktopInstalled
            ? hudSync.counts.approvals
            : max(hudSync.counts.approvals, AppState.shared.pendingApproval != nil ? 1 : 0)
        let restWarn = hudSync.counts.restNeedsAttention || approvalsCount > 0

        return Group {
            if vertical {
                VStack(spacing: 4) {
                    railControl(id: "sessions", glyph: .sessions, label: "Sessions", tip: "⌥S", count: sessionsCount, warn: false) {
                        triggerRailAction("launch:sessions")
                    }
                    railControl(id: "board", glyph: .board, label: "Board", tip: "⌥B", count: boardCount, warn: false) {
                        triggerRailAction("launch:board")
                    }
                    railControl(id: "approvals", glyph: .approvals, label: "Approvals", tip: "⌥A", count: approvalsCount, warn: true) {
                        triggerRailAction("launch:approvals")
                    }
                    railControl(id: "dispatch", glyph: .dispatch, label: "Dispatch agent", tip: "⌥D", count: 0, warn: false) {
                        triggerRailAction("launch:dispatch")
                    }
                    railControl(
                        id: "tracker",
                        glyph: .tracker,
                        label: "Time tracker",
                        tip: "⌥T",
                        count: 0,
                        warn: false,
                        liveStatus: hudSync.counts.tracker.running ? .running : (hudSync.counts.tracker.paused ? .paused : .none)
                    ) {
                        toggleTrackerDeck()
                    }
                    railSeparator(verticalBar: false)
                    centerMarkButton(warn: restWarn)
                    railSeparator(verticalBar: false)
                    railControl(id: "dictate", glyph: .dictate, label: "Dictate", tip: model.keySymbol, count: 0, warn: false) {
                        model.dictate?()
                    }
                    railControl(id: "ask", glyph: .ask, label: "Ask", tip: "⌃⌥", count: 0, warn: false) {
                        triggerRailAction("launch:ask")
                    }
                    railControl(id: "meeting", glyph: .meeting, label: "Meeting", tip: "⌥M", count: 0, warn: false) {
                        if model.noteStartedAt != nil || NoteTaker.shared.isRecording {
                            if let stop = model.stopNote { stop() } else { NoteTaker.shared.stop() }
                            FlowDictation.shared.pill.setNote(nil)
                        } else if HeyApexHost.isDesktopRunning {
                            triggerRailAction("launch:meeting")
                        } else {
                            model.toggleNote?()
                        }
                    }
                    railControl(id: "screen", glyph: .screen, label: "Screen", tip: "⌥C", count: 0, warn: false) {
                        triggerRailAction("launch:screen")
                    }
                    railControl(id: "settings", glyph: .settings, label: "Settings", tip: "⌘,", count: 0, warn: false) {
                        if HeyApexHost.isDesktopRunning {
                            triggerRailAction("launch:settings")
                        } else {
                            model.openHub?()
                        }
                    }
                }
                .padding(.vertical, 5)
                .frame(width: Self.railHeight)
            } else {
                HStack(spacing: 0) {
                    HStack(spacing: 0) {
                        railControl(id: "sessions", glyph: .sessions, label: "Sessions", tip: "⌥S", count: sessionsCount, warn: false) {
                            triggerRailAction("launch:sessions")
                        }
                        Spacer(minLength: 0)
                        railControl(id: "board", glyph: .board, label: "Board", tip: "⌥B", count: boardCount, warn: false) {
                            triggerRailAction("launch:board")
                        }
                        Spacer(minLength: 0)
                        railControl(id: "approvals", glyph: .approvals, label: "Approvals", tip: "⌥A", count: approvalsCount, warn: true) {
                            triggerRailAction("launch:approvals")
                        }
                        Spacer(minLength: 0)
                        railControl(id: "dispatch", glyph: .dispatch, label: "Dispatch agent", tip: "⌥D", count: 0, warn: false) {
                            triggerRailAction("launch:dispatch")
                        }
                        Spacer(minLength: 0)
                        railControl(
                            id: "tracker",
                            glyph: .tracker,
                            label: "Time tracker",
                            tip: "⌥T",
                            count: 0,
                            warn: false,
                            liveStatus: hudSync.counts.tracker.running ? .running : (hudSync.counts.tracker.paused ? .paused : .none)
                        ) {
                            toggleTrackerDeck()
                        }
                        Spacer(minLength: 0)
                        railSeparator(verticalBar: true)
                    }
                    .frame(width: Self.symmetricWingWidth)

                    centerMarkButton(warn: restWarn)
                        .frame(width: 28)

                    HStack(spacing: 0) {
                        railSeparator(verticalBar: true)
                        Spacer(minLength: 0)
                        railControl(id: "dictate", glyph: .dictate, label: "Dictate", tip: model.keySymbol, count: 0, warn: false) {
                            model.dictate?()
                        }
                        Spacer(minLength: 0)
                        railControl(id: "ask", glyph: .ask, label: "Ask", tip: "⌃⌥", count: 0, warn: false) {
                            triggerRailAction("launch:ask")
                        }
                        Spacer(minLength: 0)
                        railControl(id: "meeting", glyph: .meeting, label: "Meeting", tip: "⌥M", count: 0, warn: false) {
                            if model.noteStartedAt != nil || NoteTaker.shared.isRecording {
                                if let stop = model.stopNote { stop() } else { NoteTaker.shared.stop() }
                                FlowDictation.shared.pill.setNote(nil)
                            } else if HeyApexHost.isDesktopRunning {
                                triggerRailAction("launch:meeting")
                            } else {
                                model.toggleNote?()
                            }
                        }
                        Spacer(minLength: 0)
                        railControl(id: "screen", glyph: .screen, label: "Screen", tip: "⌥C", count: 0, warn: false) {
                            triggerRailAction("launch:screen")
                        }
                        Spacer(minLength: 0)
                        railControl(id: "settings", glyph: .settings, label: "Settings", tip: "⌘,", count: 0, warn: false) {
                            if HeyApexHost.isDesktopRunning {
                                triggerRailAction("launch:settings")
                            } else {
                                model.openHub?()
                            }
                        }
                    }
                    .frame(width: Self.symmetricWingWidth)
                }
                .padding(.horizontal, 5)
                .frame(height: Self.railHeight)
            }
        }
    }

    private func railSeparator(verticalBar: Bool) -> some View {
        Rectangle()
            .fill(hairlineColor)
            .frame(width: verticalBar ? 1 : 15, height: verticalBar ? 15 : 1)
            .padding(verticalBar ? .horizontal : .vertical, 2)
    }

    private func schedulePickerCloseIfNeeded() {
        pickerCloseTask?.cancel()
        pickerCloseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(190))
            guard !Task.isCancelled else { return }
            if !markHovered && !pickerCardHovered {
                model.markPickerOpen = false
            }
        }
    }

    private func centerMarkButton(warn: Bool) -> some View {
        let mark = activeMark
        return Button {
            model.cycleMark()
        } label: {
            let tile = RoundedRectangle(cornerRadius: 6, style: .continuous)
            ZStack {
                if isLiquidGlass && (markHovered || model.markPickerOpen) {
                    LiquidGlassLensTile(cornerRadius: 6, active: true)
                } else if markHovered || model.markPickerOpen {
                    tile.fill(chipHoverFill)
                    tile.strokeBorder(hairlineColor, lineWidth: 1)
                }
                HeyApexVesperMarkView(
                    kind: mark,
                    tint: model.markTint,
                    animated: true,
                    size: 19,
                    approvalTone: warn,
                    isLight: isLightGlass
                )
                .scaleEffect(markHovered ? 1.08 : 1.0)
                .animation(.easeOut(duration: 0.14), value: markHovered)
            }
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { pillContextMenuItems }
        .onHover { inside in
            markHovered = inside
            if inside {
                pickerCloseTask?.cancel()
                pickerCloseTask = nil
                model.tooltip = nil
                if model.trackerPopoverOpen { model.trackerPopoverOpen = false }
                if !model.markPickerOpen { model.markPickerOpen = true }
            } else {
                schedulePickerCloseIfNeeded()
            }
        }
    }

    private func restingIconButton(glyph: ElectronRailGlyph, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ElectronRailIconView(glyph: glyph, color: primaryInk.opacity(0.88), size: 13.5)
                .frame(width: 18, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private enum RailLiveStatus {
        case none, running, paused
    }

    private func toggleTrackerDeck() {
        model.tooltip = nil
        model.markPickerOpen = false
        HeyApexTrackerOverlayController.shared.togglePopover()
    }

    private func railControl(
        id: String,
        glyph: ElectronRailGlyph,
        label: String,
        tip: String,
        count: Int,
        warn: Bool,
        liveStatus: RailLiveStatus = .none,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredControlID == id
        let activeHighlight = id == "tracker" && (model.trackerPopoverOpen || liveStatus == .running)
        let tipString = "\(label)  \(tip)"
        let iconTint: Color = liveStatus == .running
            ? Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
            : primaryInk.opacity(isHovered || activeHighlight ? 1.0 : 0.82)
        return Button(action: action) {
            let tile = RoundedRectangle(cornerRadius: 6, style: .continuous)
            ZStack {
                if isLiquidGlass && (isHovered || activeHighlight) {
                    LiquidGlassLensTile(cornerRadius: 6, active: true)
                } else {
                    tile
                        .fill((isHovered || model.trackerPopoverOpen && id == "tracker") ? chipHoverFill : Color.clear)
                    tile
                        .strokeBorder((isHovered || model.trackerPopoverOpen && id == "tracker") ? hairlineColor : Color.clear, lineWidth: 1)
                }
                ElectronRailIconView(
                    glyph: glyph,
                    color: iconTint,
                    size: 14.5
                )
            }
            .frame(width: 24, height: 24)
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    pillBadge(count: count, warn: warn)
                        .offset(x: 2, y: -2)
                } else if liveStatus != .none {
                    Circle()
                        .fill(
                            liveStatus == .running
                                ? Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
                                : Color(red: 255 / 255, green: 176 / 255, blue: 32 / 255)
                        )
                        .frame(width: 5.5, height: 5.5)
                        .offset(x: 0.5, y: 0.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .onHover { inside in
            if inside {
                hoveredControlID = id
                if !model.trackerPopoverOpen {
                    model.tooltip = tipString
                }
            } else {
                if hoveredControlID == id { hoveredControlID = nil }
                if model.tooltip == tipString { model.tooltip = nil }
            }
        }
    }

    private func pillBadge(count: Int, warn: Bool) -> some View {
        let bg = warn
            ? Color(red: 255 / 255, green: 176 / 255, blue: 32 / 255)
            : (isLightGlass ? Color.black.opacity(0.10) : Color.white.opacity(0.18))
        let fg = warn
            ? Color(red: 26 / 255, green: 15 / 255, blue: 0 / 255)
            : primaryInk
        return Text(count > 9 ? "9+" : "\(count)")
            .font(.system(size: 8, weight: .semibold).monospacedDigit())
            .foregroundColor(fg)
            .padding(.horizontal, 3)
            .frame(minWidth: 11, minHeight: 11)
            .background(Capsule().fill(bg))
            .allowsHitTesting(false)
    }

    private func triggerRailAction(_ actionId: String) {
        model.tooltip = nil
        model.markPickerOpen = false
        let sent = HeyApexHudSync.sendRailAction(actionId)
        appendAppLog("nb.log", "[FlowPill] triggerRailAction: \(actionId) sent=\(sent) desktopRunning=\(HeyApexHost.isDesktopRunning)")
        if sent {
            if actionId == "launch:board" || actionId == "launch:tracker-reports" || actionId == "launch:tracker" || actionId == "launch:tracker-manual" {
                NSRunningApplication.runningApplications(withBundleIdentifier: HeyApexHost.desktopBundleID)
                    .first?
                    .activate(options: [.activateAllWindows])
            }
            return
        }
        let deepLink: String
        switch actionId {
        case "launch:sessions":  deepLink = "heyapex://sessions"
        case "launch:board":     deepLink = "heyapex://board"
        case "launch:approvals": deepLink = "heyapex://approvals"
        case "launch:dispatch":  deepLink = "heyapex://agents"
        case "launch:tracker":   deepLink = "heyapex://tracker"
        case "launch:tracker-manual": deepLink = "heyapex://tracker"
        case "launch:tracker-reports": deepLink = "heyapex://timesheets"
        case "launch:ask":       deepLink = "heyapex://ask/review"
        case "launch:meeting":   deepLink = "heyapex://meetings"
        case "launch:screen":    deepLink = "heyapex://quick-capture"
        case "launch:settings":  deepLink = "heyapex://settings"
        default:                 deepLink = "heyapex://home"
        }
        if HeyApexHost.isDesktopInstalled {
            HeyApexHost.openDesktop(deepLink: deepLink)
        } else {
            model.openHub?()
        }
    }

    // MARK: - 3. Sleek Native Dictation Stadium (Symmetrical Flanking Waves + Streaming Words)

    @ViewBuilder private var liveDictationContent: some View {
        let trimmed = model.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasWords = !trimmed.isEmpty
        if vertical {
            VStack(spacing: 8) {
                recordingDot
                ElectronDictateBarsView(
                    bands: bands,
                    smoother: smoother,
                    thinking: model.phase == .thinking,
                    isLight: isLightGlass,
                    width: 20,
                    height: 44
                )
            }
            .padding(.vertical, 12)
            .frame(width: Self.liveHeight)
        } else {
            HStack(spacing: 8) {
                recordingDot
                if let appName = model.targetAppName, !appName.isEmpty, !hasWords {
                    Text(appName.uppercased())
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.4)
                        .foregroundColor(secondaryInk.opacity(0.75))
                        .lineLimit(1)
                }
                ElectronDictateBarsView(
                    bands: bands,
                    smoother: smoother,
                    thinking: model.phase == .thinking,
                    isLight: isLightGlass,
                    width: hasWords ? 36 : 54,
                    height: 18
                )
                if hasWords {
                    liveWordsLabel(trimmed: trimmed)
                    ElectronDictateBarsView(
                        bands: bands,
                        smoother: smoother,
                        thinking: model.phase == .thinking,
                        isLight: isLightGlass,
                        width: 36,
                        height: 18
                    )
                } else if model.phase == .thinking {
                    Text("Finishing…")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(primaryInk)
                        .lineLimit(1)
                }
                if model.phase != .thinking {
                    keycapBadge
                }
            }
            .padding(.horizontal, 9)
            .frame(height: Self.liveHeight)
        }
    }

    @ViewBuilder private var handsFreeDictationContent: some View {
        let trimmed = model.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasWords = !trimmed.isEmpty
        if vertical {
            VStack(spacing: 7) {
                handsFreeActionBtn(symbol: "xmark", filled: false) { model.cancelDictation?() }
                ElectronDictateBarsView(bands: bands, smoother: smoother, thinking: false, isLight: isLightGlass, width: 20, height: 42)
                handsFreeActionBtn(symbol: "checkmark", filled: true) { model.finishDictation?() }
            }
            .padding(.vertical, 8)
            .frame(width: Self.liveHeight)
        } else {
            HStack(spacing: 8) {
                handsFreeActionBtn(symbol: "xmark", filled: false) { model.cancelDictation?() }
                ElectronDictateBarsView(
                    bands: bands,
                    smoother: smoother,
                    thinking: false,
                    isLight: isLightGlass,
                    width: hasWords ? 34 : 52,
                    height: 18
                )
                if hasWords {
                    liveWordsLabel(trimmed: trimmed)
                    ElectronDictateBarsView(
                        bands: bands,
                        smoother: smoother,
                        thinking: false,
                        isLight: isLightGlass,
                        width: 34,
                        height: 18
                    )
                }
                handsFreeActionBtn(symbol: "checkmark", filled: true) { model.finishDictation?() }
            }
            .padding(.horizontal, 8)
            .frame(height: Self.liveHeight)
        }
    }

    private var recordingDot: some View {
        Circle()
            .fill(
                model.phase == .thinking
                    ? Color(red: 167 / 255, green: 124 / 255, blue: 255 / 255)
                    : Color(red: 255 / 255, green: 45 / 255, blue: 67 / 255)
            )
            .frame(width: 6.5, height: 6.5)
    }

    private var keycapBadge: some View {
        Text(model.keySymbol)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(primaryInk)
            .padding(.horizontal, 5.5)
            .frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(chipHoverFill))
    }

    private func liveWordsLabel(trimmed: String) -> some View {
        let visibleTail = String(trimmed.suffix(48))
        return Text(visibleTail)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(primaryInk)
            .lineLimit(1)
            .truncationMode(.head)
            .frame(maxWidth: 230, alignment: .leading)
    }

    private func handsFreeActionBtn(symbol: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundColor(
                    filled
                        ? (isLightGlass ? Color.white : Color(red: 11 / 255, green: 11 / 255, blue: 13 / 255))
                        : primaryInk
                )
                .frame(width: 21, height: 21)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(
                        filled
                            ? (isLightGlass ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255) : Color.white)
                            : chipHoverFill
                    )
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Standalone Meeting Note & Status States

    @ViewBuilder private var noteContent: some View {
        if let start = model.noteStartedAt {
            Group {
                if vertical {
                    VStack(spacing: 6) {
                        notePieces(start: start)
                    }
                    .padding(.vertical, 10)
                    .frame(width: Self.liveHeight)
                } else {
                    HStack(spacing: 8) {
                        notePieces(start: start)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: Self.liveHeight)
                }
            }
        }
    }

    @ViewBuilder private func notePieces(start: Date) -> some View {
        Circle()
            .fill(Color(red: 255 / 255, green: 45 / 255, blue: 67 / 255))
            .frame(width: 6.5, height: 6.5)
        TimelineView(.periodic(from: start, by: 1)) { context in
            Text(NoteBuilder.clock(context.date.timeIntervalSince(start)))
                .font(.system(size: vertical ? 10 : 12, weight: .semibold).monospacedDigit())
                .foregroundColor(primaryInk)
                .lineLimit(1)
        }
        Button {
            if let stop = model.stopNote {
                stop()
            } else {
                NoteTaker.shared.stop()
            }
            if model.noteStartedAt != nil {
                FlowDictation.shared.pill.setNote(nil)
            }
        } label: {
            ZStack {
                Circle()
                    .fill(chipHoverFill)
                    .frame(width: 22, height: 22)
                RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                    .fill(primaryInk)
                    .frame(width: 7, height: 7)
            }
            .frame(width: 24, height: 24)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(String(localized: "notes.stop"))
    }

    @ViewBuilder private var messageContent: some View {
        Group {
            if vertical {
                VStack(spacing: 7) {
                    HeyApexVesperMarkView(kind: activeMark, tint: model.markTint, animated: false, size: 15, isLight: isLightGlass)
                    Image(systemName: model.phase == .failed ? "mic.slash.fill" : "doc.on.clipboard.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(model.phase == .failed ? Pace.fail : primaryInk)
                }
                .padding(.vertical, 11)
                .frame(width: Self.liveHeight)
            } else {
                HStack(spacing: 8) {
                    HeyApexVesperMarkView(kind: activeMark, tint: model.markTint, animated: false, size: 16, isLight: isLightGlass)
                    Text(messageText ?? "")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(model.phase == .failed ? Pace.fail : primaryInk)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(height: Self.liveHeight)
            }
        }
    }
}

private struct FlowAnnouncementView: View {
    let announcement: FlowAnnouncement
    let isLight: Bool
    let primaryInk: Color
    let secondaryInk: Color
    let hairline: Color
    let act: () -> Void
    let dismiss: () -> Void

    var body: some View {
        let shape = CssStadiumShape(maxRadius: 16)
        HStack(spacing: 10) {
            Image(systemName: announcement.symbol)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(Color(hex: announcement.tint))
            Text(announcement.text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(primaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 280, alignment: .leading)
            if let action = announcement.action {
                Button(action: act) {
                    Text(action)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(isLight ? .white : Color(red: 13 / 255, green: 15 / 255, blue: 20 / 255))
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background(Capsule().fill(isLight ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255) : .white))
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(secondaryInk)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 9)
        .background(
            shape
                .fill(isLight ? Color.white.opacity(0.96) : Color(red: 13 / 255, green: 14 / 255, blue: 18 / 255).opacity(0.95))
                .shadow(color: .black.opacity(isLight ? 0.14 : 0.42), radius: 14, y: 4)
        )
        .overlay(shape.strokeBorder(hairline, lineWidth: 1))
    }
}

private struct HeyApexMarkPickerPopover: View {
    let selected: HeyApexPillMarkKind
    let selectedTint: HeyApexMarkTint
    let isLight: Bool
    var isLiquidGlass: Bool = false
    let primaryInk: Color
    let secondaryInk: Color
    let hairline: Color
    let chipHoverFill: Color
    let onSelect: (HeyApexPillMarkKind) -> Void
    let onSelectTint: (HeyApexMarkTint) -> Void
    let onHoverChange: (Bool) -> Void
    @State private var hoveredKind: HeyApexPillMarkKind? = nil
    @State private var activeCategory: HeyApexMarkCategory = .all

    private static let gridWidth: CGFloat = 5 * 54 + 4 * 4

    private let columns = [
        GridItem(.fixed(54), spacing: 4),
        GridItem(.fixed(54), spacing: 4),
        GridItem(.fixed(54), spacing: 4),
        GridItem(.fixed(54), spacing: 4),
        GridItem(.fixed(54), spacing: 4)
    ]

    private var visibleItems: [HeyApexPillMarkKind] {
        switch activeCategory {
        case .all:
            return HeyApexPillMarkKind.allCases
        case .rails, .eyes, .marks:
            return HeyApexPillMarkKind.allCases.filter { $0.category == activeCategory }
        }
    }

    @ViewBuilder
    private func swatchDot(_ tintOption: HeyApexMarkTint) -> some View {
        let isOn = selectedTint == tintOption
        Button {
            onSelectTint(tintOption)
        } label: {
            ZStack {
                if tintOption == .iridescent {
                    Circle()
                        .fill(
                            AngularGradient(
                                colors: [
                                    Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255),
                                    Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255),
                                    Color(red: 167 / 255, green: 139 / 255, blue: 250 / 255),
                                    Color.white,
                                    Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
                                ],
                                center: .center
                            )
                        )
                        .frame(width: 11, height: 11)
                } else {
                    Circle()
                        .fill(tintOption == .white && isLight ? Color(red: 24 / 255, green: 24 / 255, blue: 27 / 255) : tintOption.primaryColor)
                        .frame(width: 11, height: 11)
                }
            }
            .frame(width: 17, height: 17)
            .background(
                Circle()
                    .strokeBorder(isOn ? primaryInk : hairline.opacity(0.6), lineWidth: isOn ? 1.5 : 0.8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tintOption.label)
    }

    @ViewBuilder
    private var pickerHeader: some View {
        HStack(spacing: 4) {
            ForEach(HeyApexMarkCategory.allCases) { cat in
                let isCatOn = (activeCategory == cat)
                let pillShape = RoundedRectangle(cornerRadius: 5, style: .continuous)
                Button {
                    activeCategory = cat
                } label: {
                    Text(cat.pillTitle)
                        .font(.system(size: 9.5, weight: isCatOn ? .semibold : .medium))
                        .foregroundColor(isCatOn ? primaryInk : secondaryInk)
                        .padding(.horizontal, 6.5)
                        .frame(height: 19)
                        .background(
                            pillShape.fill(
                                isCatOn
                                    ? (isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.14))
                                    : Color.clear
                            )
                        )
                        .overlay(
                            pillShape.strokeBorder(isCatOn ? hairline : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                ForEach(HeyApexMarkTint.allCases) { tintOption in
                    swatchDot(tintOption)
                }
            }
        }
        .frame(width: Self.gridWidth)
    }

    @ViewBuilder
    private func pickerCell(_ item: HeyApexPillMarkKind) -> some View {
        let isSelected = item == selected
        let isHovered = item == hoveredKind
        let cellShape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        Button {
            onSelect(item)
        } label: {
            VStack(spacing: 2.5) {
                HeyApexVesperMarkView(
                    kind: item,
                    tint: selectedTint,
                    animated: true,
                    size: 18,
                    approvalTone: false,
                    isLight: isLight,
                    fps: 45.0
                )
                .frame(width: 20, height: 20)

                Text(item.shortLabel)
                    .font(.system(size: 8.5, weight: isSelected ? .semibold : .medium))
                    .foregroundColor(isSelected || isHovered ? primaryInk : secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(width: 54, height: 39)
            .background(
                cellShape.fill(
                    isSelected
                        ? (isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.14))
                        : (isHovered ? chipHoverFill : Color.clear)
                )
            )
            .overlay(
                cellShape.strokeBorder(
                    isSelected
                        ? (isLight ? Color.black.opacity(0.28) : Color.white.opacity(0.36))
                        : (isHovered ? hairline : Color.clear),
                    lineWidth: 1
                )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                hoveredKind = item
            } else if hoveredKind == item {
                hoveredKind = nil
            }
        }
    }

    @ViewBuilder
    private var pickerCardBackdrop: some View {
        let cardShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Group {
            if isLiquidGlass {
                LiquidGlassSurfaceFill(shape: cardShape, tintOpacity: 0.34, elevated: true)
            } else {
                cardShape
                    .fill(isLight ? Color.white.opacity(0.97) : Color(red: 12 / 255, green: 12 / 255, blue: 15 / 255).opacity(0.96))
            }
        }
        .shadow(color: .black.opacity(isLight ? 0.16 : 0.52), radius: 16, y: 6)
    }

    @ViewBuilder
    private var pickerCardBorder: some View {
        let cardShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        if isLiquidGlass {
            LiquidGlassBezelOverlay(shape: cardShape, prominent: true)
        } else {
            cardShape.strokeBorder(hairline, lineWidth: 1)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            pickerHeader
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(visibleItems) { item in
                    pickerCell(item)
                }
            }
            .frame(width: Self.gridWidth, alignment: .leading)
        }
        .padding(8)
        .fixedSize()
        .background(pickerCardBackdrop)
        .overlay(pickerCardBorder)
        .onHover { inside in
            onHoverChange(inside)
        }
    }
}

private enum HeyApexTrackerClockFmt {
    static func hhmmss(from startMs: Int64, now: Date) -> String {
        guard startMs > 0 else { return "00:00:00" }
        let sec = max(0, Int(now.timeIntervalSince1970 - Double(startMs) / 1000.0))
        let h = sec / 3600
        let m = (sec % 3600) / 60
        let s = sec % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    static func shortDuration(ms: Int64) -> String {
        let totalMin = max(0, Int(ms / 60_000))
        let h = totalMin / 60
        let m = totalMin % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}

private final class FlowDragGripNSView: NSView {
    var onTap: (() -> Void)?
    private var startMouse: NSPoint = .zero
    private var didMove = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureAccessibility()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureAccessibility()
    }

    private func configureAccessibility() {
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Drag Time Tracker or open location picker")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        startMouse = NSEvent.mouseLocation
        didMove = false
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        let cur = NSEvent.mouseLocation
        let dx = cur.x - startMouse.x
        let dy = cur.y - startMouse.y
        if !didMove && hypot(dx, dy) >= 3.5 {
            didMove = true
            MainActor.assumeIsolated {
                HeyApexTrackerOverlayController.shared.beginInteractiveDrag(at: startMouse)
            }
        }
        if didMove {
            MainActor.assumeIsolated {
                HeyApexTrackerOverlayController.shared.updateInteractiveDrag(to: cur)
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        NSCursor.pop()
        let cur = NSEvent.mouseLocation
        if didMove {
            MainActor.assumeIsolated {
                HeyApexTrackerOverlayController.shared.endInteractiveDrag(at: cur)
            }
        } else {
            let cb = onTap
            MainActor.assumeIsolated {
                cb?()
            }
        }
        didMove = false
    }
}

private struct FlowPillDragGrip: NSViewRepresentable {
    let onTap: () -> Void

    func makeNSView(context: Context) -> FlowDragGripNSView {
        let v = FlowDragGripNSView()
        v.onTap = onTap
        return v
    }

    func updateNSView(_ nsView: FlowDragGripNSView, context: Context) {
        nsView.onTap = onTap
    }
}

private struct HeyApexLiveTimerCapsule: View {
    let tracker: HeyApexBridgedTrackerState
    let isLight: Bool
    var isLiquidGlass: Bool = false
    let primaryInk: Color
    let secondaryInk: Color
    let hairline: Color
    let chipHoverFill: Color
    let onExpand: () -> Void
    let onAction: (String) -> Void

    @ObservedObject private var overlay = HeyApexTrackerOverlayController.shared

    var body: some View {
        let shape = CssStadiumShape(maxRadius: 11)
        let mint = Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
        let amber = Color(red: 255 / 255, green: 176 / 255, blue: 32 / 255)
        let coral = Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255)
        let compactForFullscreen = overlay.isDodgingFullscreen && !overlay.overlayHovered && overlay.detectedIdleSeconds == 0
        let effectiveStartMs = overlay.effectiveStartedAtMs(for: tracker)
        let quickTasks = overlay.quickSwitchTasks(for: tracker)

        HStack(spacing: 5.5) {
            ZStack {
                Circle()
                    .fill(chipHoverFill)
                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundColor(secondaryInk)
                FlowPillDragGrip(onTap: onExpand)
            }
            .frame(width: 19, height: 19)
            .help("Drag anywhere on screen (snaps within 28pt of corners), or click for options")
            .accessibilityLabel("Drag Time Tracker or open Time Tracker Popover")

            Button(action: onExpand) {
                HStack(spacing: 5.5) {
                    Circle()
                        .fill(overlay.detectedIdleSeconds >= 300 ? amber : (tracker.running ? mint : amber))
                        .frame(width: 6, height: 6)
                    if tracker.running && effectiveStartMs > 0 {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(HeyApexTrackerClockFmt.hhmmss(from: effectiveStartMs, now: ctx.date))
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundColor(primaryInk)
                        }
                    } else {
                        Text("Paused")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(amber)
                    }
                    let summary = [tracker.issueKey, tracker.projectName, tracker.task]
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .first { !$0.isEmpty } ?? "Session"
                    if !compactForFullscreen {
                        Text("· \(summary)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(secondaryInk)
                            .lineLimit(1)
                            .frame(maxWidth: overlay.detectedIdleSeconds >= 300 ? 78 : 118, alignment: .leading)
                        if tracker.running && overlay.detectedIdleSeconds == 0 {
                            Text("\(tracker.activityPct)%")
                                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                .foregroundColor(mint)
                                .padding(.horizontal, 4.5)
                                .frame(height: 15)
                                .background(Capsule().fill(mint.opacity(0.16)))
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Time Tracker Details")
            .accessibilityValue(tracker.running ? "Running" : "Paused")

            if overlay.detectedIdleSeconds >= 300 {
                HStack(spacing: 3.5) {
                    HStack(spacing: 2.5) {
                        Image(systemName: "moon.zzz.fill")
                            .font(.system(size: 8, weight: .bold))
                        Text("Idle \(HeyApexTrackerIdleMath.formatIdleDuration(seconds: overlay.detectedIdleSeconds))")
                            .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                    }
                    .foregroundColor(amber)
                    .padding(.horizontal, 5)
                    .frame(height: 17)
                    .background(Capsule().fill(amber.opacity(0.16)))

                    Button {
                        overlay.keepIdleTime()
                    } label: {
                        Text("Keep Idle")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(primaryInk)
                            .padding(.horizontal, 5.5)
                            .frame(height: 17)
                            .background(Capsule().fill(chipHoverFill))
                            .overlay(Capsule().strokeBorder(hairline, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .help("Keep idle time on current session")
                    .accessibilityLabel("Keep Idle Time")

                    Button {
                        overlay.trimIdleTime(for: tracker)
                    } label: {
                        Text("Trim Idle")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(Color(red: 28 / 255, green: 16 / 255, blue: 0 / 255))
                            .padding(.horizontal, 5.5)
                            .frame(height: 17)
                            .background(Capsule().fill(amber))
                    }
                    .buttonStyle(.plain)
                    .help("Deduct idle minutes from current running session")
                    .accessibilityLabel("Trim Idle Time")
                }
            }

            if !compactForFullscreen {
                Button {
                    onAction(tracker.running ? "tracker:pause" : "tracker:resume")
                } label: {
                    Image(systemName: tracker.running ? "pause.fill" : "play.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(primaryInk)
                        .frame(width: 19, height: 19)
                        .background(Circle().fill(chipHoverFill))
                }
                .buttonStyle(.plain)
                .help(tracker.running ? "Pause timer (⌘⌥⌃P)" : "Resume timer (⌘⌥⌃P)")
                .accessibilityLabel(tracker.running ? "Pause Time Tracker" : "Resume Time Tracker")

                Button {
                    onAction("tracker:stop")
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(coral)
                        .frame(width: 19, height: 19)
                        .background(Circle().fill(coral.opacity(0.15)))
                }
                .buttonStyle(.plain)
                .help("Stop timer (⌘⌥⌃T)")
                .accessibilityLabel("Stop Time Tracker")

                Button {
                    onAction("tracker:blur:toggle")
                } label: {
                    Image(systemName: tracker.blurFrames ? "eye.slash.fill" : "eye")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundColor(tracker.blurFrames ? mint : secondaryInk)
                        .frame(width: 19, height: 19)
                        .background(Circle().fill(tracker.blurFrames ? mint.opacity(0.16) : chipHoverFill))
                }
                .buttonStyle(.plain)
                .help(tracker.blurFrames ? "Screenshot blur ON (⌘⌥⌃U)" : "Screenshot blur OFF (⌘⌥⌃U)")
                .accessibilityLabel(tracker.blurFrames ? "Disable Screenshot Blur" : "Enable Screenshot Blur")

                Button {
                    HeyApexTrackerOverlayController.shared.minimizeCapsuleToPillDot()
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(secondaryInk)
                        .frame(width: 19, height: 19)
                        .background(Circle().fill(chipHoverFill))
                }
                .buttonStyle(.plain)
                .help("Hide floating timer (keeps green running dot on bottom pill)")
                .accessibilityLabel("Minimize Floating Timer to Bottom Pill Indicator")
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 6)
        .frame(height: 25)
        .background(
            Group {
                if isLiquidGlass {
                    LiquidGlassSurfaceFill(shape: shape, tintOpacity: 0.32, elevated: true)
                } else {
                    shape.fill(
                        isLight
                            ? Color.white.opacity(0.97)
                            : Color(red: 13 / 255, green: 14 / 255, blue: 18 / 255).opacity(0.95)
                    )
                }
            }
            .shadow(color: .black.opacity(isLight ? 0.14 : 0.44), radius: 10, y: 3)
        )
        .overlay(
            Group {
                if isLiquidGlass {
                    LiquidGlassBezelOverlay(shape: shape, prominent: false)
                } else {
                    shape.strokeBorder(overlay.detectedIdleSeconds >= 300 ? amber.opacity(0.55) : hairline, lineWidth: 1)
                }
            }
        )
        .onHover { inside in
            overlay.setOverlayHovered(inside)
        }
        .contextMenu {
            if overlay.detectedIdleSeconds >= 300 {
                Section("Idle Time Detected (\(HeyApexTrackerIdleMath.formatIdleDuration(seconds: overlay.detectedIdleSeconds)))") {
                    Button("Keep Idle") {
                        overlay.keepIdleTime()
                    }
                    Button("Trim Idle") {
                        overlay.trimIdleTime(for: tracker)
                    }
                }
            }
            if !quickTasks.isEmpty {
                Section("Quick-Switch Recent Task") {
                    ForEach(quickTasks, id: \.self) { recentTask in
                        Button {
                            overlay.quickSwitchToTask(recentTask, tracker: tracker)
                        } label: {
                            Label(recentTask, systemImage: "bolt.fill")
                        }
                    }
                }
            }
            Section("Timer Widget Location (Bottom Pill Stays Fixed)") {
                ForEach(TrackerOverlayAnchor.presetCases) { loc in
                    Button {
                        HeyApexTrackerOverlayController.shared.setAnchor(loc)
                    } label: {
                        if HeyApexTrackerOverlayController.shared.anchor == loc {
                            Label(loc.label, systemImage: "checkmark")
                        } else {
                            Label(loc.label, systemImage: loc.iconName)
                        }
                    }
                }
                Divider()
                Button {
                    overlay.toggleAutoDodgeFullscreen()
                } label: {
                    if overlay.autoDodgeFullscreen {
                        Label("Auto-Dodge Fullscreen Presentations", systemImage: "checkmark")
                    } else {
                        Label("Auto-Dodge Fullscreen Presentations", systemImage: "rectangle.inset.topright.filled")
                    }
                }
            }
        }
        .fixedSize()
    }
}

private struct HeyApexTrackerPopover: View {
    let tracker: HeyApexBridgedTrackerState
    let isLight: Bool
    var isLiquidGlass: Bool = false
    let primaryInk: Color
    let secondaryInk: Color
    let hairline: Color
    let chipHoverFill: Color
    let onSendAction: (String, [String: Any]?) -> String
    let onOpenDestination: (String) -> Void
    let onClose: () -> Void
    let onHoverChange: (Bool) -> Void

    @ObservedObject private var overlay = HeyApexTrackerOverlayController.shared
    @State private var taskDraft: String = ""
    @State private var selectedProjectId: String = ""
    @State private var billableDraft: Bool = true
    @State private var manualDrawerOpen: Bool = false
    @State private var locationDrawerOpen: Bool = false
    @State private var manualMinutes: Int = 30
    @State private var statusBanner: String? = nil
    @State private var statusSeq: Int = 0
    @State private var flashTask: Task<Void, Never>? = nil
    @State private var autoCloseTask: Task<Void, Never>? = nil
    @FocusState private var taskFocused: Bool

    private static let cardWidth: CGFloat = 336
    private let intervals: [Double] = [1, 3, 5, 10, 15]
    private let manualPresets: [Int] = [15, 30, 45, 60, 120]

    private var mint: Color { Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255) }
    private var amber: Color { Color(red: 255 / 255, green: 176 / 255, blue: 32 / 255) }
    private var coral: Color { Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255) }

    private var snoozeRemainingMin: Int {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        guard tracker.snoozedUntilMs > nowMs else { return 0 }
        return max(1, Int(ceil(Double(tracker.snoozedUntilMs - nowMs) / 60_000.0)))
    }

    private func nextInterval() -> Double {
        if let idx = intervals.firstIndex(where: { abs($0 - tracker.shotIntervalMin) < 0.25 }) {
            return intervals[(idx + 1) % intervals.count]
        }
        return 5
    }

    private func formatInterval(_ v: Double) -> String {
        v < 1 ? "\(Int(round(v * 60)))s" : "\(Int(round(v)))m"
    }

    private func flash(_ msg: String) {
        statusSeq += 1
        let token = statusSeq
        statusBanner = msg
        flashTask?.cancel()
        flashTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2100))
            guard !Task.isCancelled else { return }
            if statusSeq == token {
                statusBanner = nil
            }
        }
    }

    private func dispatch(_ act: String, _ payload: [String: Any]? = nil) {
        let msg = onSendAction(act, payload)
        if !msg.isEmpty {
            flash(msg)
        }
    }

    private func saveTaskIfChanged() {
        let desc = taskDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty else { return }
        overlay.recordRecentTask(desc)
        if desc != tracker.task {
            dispatch("tracker:task", ["description": desc])
        }
    }

    private func startFromDraft() {
        let desc = taskDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !desc.isEmpty {
            overlay.recordRecentTask(desc)
        }
        let pid = !selectedProjectId.isEmpty ? selectedProjectId : tracker.projectId
        var payload: [String: Any] = [
            "billable": billableDraft
        ]
        if !desc.isEmpty { payload["description"] = desc }
        if !pid.isEmpty { payload["projectId"] = pid }
        dispatch("tracker:start", payload)
        autoCloseTask?.cancel()
        autoCloseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            HeyApexTrackerOverlayController.shared.closePopover()
        }
    }

    private func submitManualEntry() {
        let desc = taskDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !desc.isEmpty {
            overlay.recordRecentTask(desc)
        }
        let pid = !selectedProjectId.isEmpty ? selectedProjectId : tracker.projectId
        var payload: [String: Any] = [
            "durationMin": manualMinutes,
            "billable": tracker.running ? tracker.billable : billableDraft
        ]
        payload["description"] = desc.isEmpty ? "Manual work block" : desc
        if !pid.isEmpty { payload["projectId"] = pid }
        dispatch("tracker:manual", payload)
        manualDrawerOpen = false
    }

    private var hasUnsavedTaskEdit: Bool {
        let trimmed = taskDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != tracker.task && (tracker.running || tracker.paused)
    }

    private var isBillableActive: Bool {
        tracker.running ? tracker.billable : billableDraft
    }

    @ViewBuilder
    private var headerTitleRegion: some View {
        let effectiveStartMs = overlay.effectiveStartedAtMs(for: tracker)
        let effectiveToday = overlay.effectiveTodayMs(for: tracker)
        HStack(spacing: 5.5) {
            Circle()
                .fill(tracker.running ? mint : (tracker.paused ? amber : secondaryInk.opacity(0.45)))
                .frame(width: 7, height: 7)
            if tracker.running && effectiveStartMs > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(HeyApexTrackerClockFmt.hhmmss(from: effectiveStartMs, now: ctx.date))
                        .font(.system(size: 15, weight: .bold).monospacedDigit())
                        .foregroundColor(primaryInk)
                }
            } else {
                Text(tracker.paused ? "Paused" : "Time Tracker")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(tracker.paused ? amber : primaryInk)
            }
            if tracker.running {
                Text("\(tracker.activityPct)% active")
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .foregroundColor(mint)
                    .padding(.horizontal, 6)
                    .frame(height: 17)
                    .background(Capsule().fill(mint.opacity(0.15)))
            }
            Spacer(minLength: 4)
            Text("Today \(HeyApexTrackerClockFmt.shortDuration(ms: effectiveToday))")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundColor(secondaryInk)
        }
        .overlay(
            FlowPillDragGrip {
                locationDrawerOpen.toggle()
            }
        )
        .help("Drag this header to move ONLY the time tracker anywhere on screen")
    }

    @ViewBuilder
    private var headerBar: some View {
        HStack(spacing: 5.5) {
            headerTitleRegion

            ZStack {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(locationDrawerOpen ? mint.opacity(0.16) : chipHoverFill)
                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(locationDrawerOpen ? mint : secondaryInk)
                FlowPillDragGrip {
                    locationDrawerOpen.toggle()
                }
            }
            .frame(width: 20, height: 20)
            .help("Drag to move timer anywhere, or click to choose corner / Top Eye / Pill Dot Only")
            .accessibilityLabel("Toggle Time Tracker Screen Anchor Picker")

            Button {
                billableDraft.toggle()
                dispatch("tracker:billable:toggle")
            } label: {
                Text("$")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(isBillableActive ? mint : secondaryInk)
                    .frame(width: 20, height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .fill(isBillableActive ? mint.opacity(0.16) : chipHoverFill)
                    )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("b", modifiers: [.command])
            .help(isBillableActive ? "Billable (⌘B to toggle)" : "Non-billable (⌘B to toggle)")
            .accessibilityLabel(isBillableActive ? "Billable Session, click to mark non-billable" : "Non-Billable Session, click to mark billable")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(secondaryInk)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(chipHoverFill))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help("Close Time Tracker Popover (Esc)")
            .accessibilityLabel("Close Time Tracker Popover")
        }
    }

    @ViewBuilder
    private var locationPickerBar: some View {
        if locationDrawerOpen {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Timer location · per-display memory · 28pt snap")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(secondaryInk)
                    Spacer()
                    if overlay.anchor == .custom {
                        Text("Free")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(mint)
                    }
                }
                let topRow: [TrackerOverlayAnchor] = [.topLeft, .topEye, .topRight]
                let botRow: [TrackerOverlayAnchor] = [.bottomLeft, .abovePill, .bottomRight, .railOnly]
                locationChipRow(topRow)
                locationChipRow(botRow)

                Button {
                    overlay.toggleAutoDodgeFullscreen()
                    flash(overlay.autoDodgeFullscreen ? "Fullscreen auto-dodge enabled" : "Fullscreen auto-dodge off")
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: overlay.autoDodgeFullscreen ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(overlay.autoDodgeFullscreen ? mint : secondaryInk)
                        Text("Auto-dodge fullscreen video & presentations")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(overlay.autoDodgeFullscreen ? primaryInk : secondaryInk)
                        Spacer()
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(overlay.autoDodgeFullscreen ? mint.opacity(0.12) : chipHoverFill)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Auto-Dodge Fullscreen Presentations")
                .accessibilityValue(overlay.autoDodgeFullscreen ? "Enabled" : "Disabled")
            }
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isLight ? Color.black.opacity(0.035) : Color.white.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(hairline, lineWidth: 1))
        }
    }

    @ViewBuilder
    private func locationChipRow(_ items: [TrackerOverlayAnchor]) -> some View {
        HStack(spacing: 4) {
            ForEach(items) { loc in
                let chosen = overlay.anchor == loc
                Button {
                    overlay.setAnchor(loc)
                    flash("Timer: \(loc.label)")
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: loc.iconName).font(.system(size: 8.5, weight: .semibold))
                        Text(loc.shortLabel).font(.system(size: 9, weight: chosen ? .bold : .medium)).lineLimit(1)
                    }
                    .foregroundColor(chosen ? mint : secondaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(chosen ? mint.opacity(0.16) : chipHoverFill))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(chosen ? mint.opacity(0.48) : Color.clear, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Move Time Tracker to \(loc.label)")
                .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : [.isButton])
            }
        }
    }

    @ViewBuilder
    private var idleBannerBar: some View {
        if overlay.detectedIdleSeconds >= 300 {
            let idleLabel = HeyApexTrackerIdleMath.formatIdleDuration(seconds: overlay.detectedIdleSeconds)
            HStack(spacing: 6) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(amber)
                Text("Idle \(idleLabel) detected")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundColor(primaryInk)
                Spacer(minLength: 4)
                Button {
                    overlay.keepIdleTime()
                    flash("Kept \(idleLabel) idle time")
                } label: {
                    Text("Keep Idle")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(primaryInk)
                        .padding(.horizontal, 7)
                        .frame(height: 19)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(chipHoverFill))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Keep Idle Time")

                Button {
                    let trimmed = overlay.trimIdleTime(for: tracker)
                    let mins = max(1, Int(trimmed / 60_000))
                    flash("Trimmed \(mins)m idle time")
                } label: {
                    Text("Trim Idle")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(Color(red: 28 / 255, green: 16 / 255, blue: 0 / 255))
                        .padding(.horizontal, 7)
                        .frame(height: 19)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(amber))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Trim Idle Time")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(amber.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(amber.opacity(0.38), lineWidth: 1))
        } else if tracker.idleStopped {
            HStack(spacing: 6) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 10))
                    .foregroundColor(amber)
                Text("Auto-paused on idle")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(primaryInk)
                Spacer(minLength: 4)
                Button("Log manual") {
                    manualDrawerOpen = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(amber)
                .accessibilityLabel("Open Manual Time Entry")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(amber.opacity(0.12)))
        }
    }

    @ViewBuilder
    private var taskInputBar: some View {
        HStack(spacing: 5) {
            TextField("What are you working on?", text: $taskDraft)
                .textFieldStyle(.plain)
                .focused($taskFocused)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(primaryInk)
                .accessibilityLabel("Current Task Description")
                .onSubmit {
                    if tracker.running || tracker.paused {
                        saveTaskIfChanged()
                        taskFocused = false
                    } else {
                        startFromDraft()
                    }
                }
            if hasUnsavedTaskEdit {
                Button {
                    saveTaskIfChanged()
                    taskFocused = false
                } label: {
                    Text("Save")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(Color(red: 6 / 255, green: 24 / 255, blue: 15 / 255))
                        .padding(.horizontal, 7)
                        .frame(height: 19)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(mint))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save Task Description")
            }
        }
        .padding(.horizontal, 8.5)
        .frame(height: 27)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isLight ? Color.black.opacity(0.045) : Color.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(hairline, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var recentTasksBar: some View {
        let quickTasks = overlay.quickSwitchTasks(for: tracker)
        if !quickTasks.isEmpty {
            VStack(alignment: .leading, spacing: 3.5) {
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(mint)
                    Text("1-tap switch:")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundColor(secondaryInk)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(quickTasks, id: \.self) { recent in
                            Button {
                                taskDraft = recent
                                taskFocused = false
                                let feedback = overlay.quickSwitchToTask(
                                    recent,
                                    tracker: tracker,
                                    projectId: !selectedProjectId.isEmpty ? selectedProjectId : tracker.projectId,
                                    billable: isBillableActive
                                )
                                flash(feedback)
                            } label: {
                                HStack(spacing: 3.5) {
                                    Circle()
                                        .fill(mint.opacity(0.85))
                                        .frame(width: 4.5, height: 4.5)
                                    Text(recent)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundColor(primaryInk)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 7.5)
                                .frame(height: 20)
                                .background(Capsule().fill(chipHoverFill))
                                .overlay(Capsule().strokeBorder(hairline, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                            .help("1-click switch to \"\(recent)\"")
                            .accessibilityLabel("Quick switch to task \(recent)")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var projectsBar: some View {
        if !tracker.projects.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(tracker.projects) { proj in
                        let activeId = !selectedProjectId.isEmpty ? selectedProjectId : tracker.projectId
                        let isChosen = proj.id == activeId
                        Button {
                            selectedProjectId = proj.id
                            billableDraft = proj.billable
                            dispatch("tracker:project:\(proj.id)")
                        } label: {
                            Text(proj.name)
                                .font(.system(size: 10, weight: isChosen ? .semibold : .medium))
                                .foregroundColor(isChosen ? primaryInk : secondaryInk)
                                .lineLimit(1)
                                .padding(.horizontal, 7.5)
                                .frame(height: 20)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isChosen ? mint.opacity(0.20) : chipHoverFill)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(isChosen ? mint.opacity(0.55) : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var actionButtonsBar: some View {
        HStack(spacing: 6) {
            if tracker.running {
                Button {
                    saveTaskIfChanged()
                    dispatch("tracker:pause")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "pause.fill").font(.system(size: 9.5, weight: .bold))
                        Text("Pause").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(primaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 27)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(chipHoverFill))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .accessibilityLabel("Pause Time Tracker")

                Button {
                    saveTaskIfChanged()
                    dispatch("tracker:stop")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "stop.fill").font(.system(size: 9.5, weight: .bold))
                        Text("Stop").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 27)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(coral))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(".", modifiers: [.command])
                .accessibilityLabel("Stop Time Tracker")
            } else if tracker.paused {
                Button {
                    saveTaskIfChanged()
                    dispatch("tracker:resume")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill").font(.system(size: 9.5, weight: .bold))
                        Text("Resume").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(Color(red: 6 / 255, green: 24 / 255, blue: 15 / 255))
                    .frame(maxWidth: .infinity)
                    .frame(height: 27)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(mint))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .accessibilityLabel("Resume Time Tracker")

                Button {
                    saveTaskIfChanged()
                    dispatch("tracker:stop")
                } label: {
                    Text("Stop")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(primaryInk)
                        .padding(.horizontal, 12)
                        .frame(height: 27)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(chipHoverFill))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(".", modifiers: [.command])
                .accessibilityLabel("Stop Time Tracker")
            } else {
                Button {
                    startFromDraft()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").font(.system(size: 9.5, weight: .bold))
                        Text("Start timer").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(Color(red: 6 / 255, green: 24 / 255, blue: 15 / 255))
                    .frame(maxWidth: .infinity)
                    .frame(height: 27)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(mint))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: [.command])
                .accessibilityLabel("Start Time Tracker")
            }

            Button {
                manualDrawerOpen.toggle()
            } label: {
                Text("+ Manual")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(manualDrawerOpen ? mint : primaryInk)
                    .padding(.horizontal, 9)
                    .frame(height: 27)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(manualDrawerOpen ? mint.opacity(0.16) : chipHoverFill))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(manualDrawerOpen ? mint.opacity(0.5) : hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("m", modifiers: [.command])
            .help("Add manual time entry (⌘M)")
            .accessibilityLabel("Toggle Manual Time Entry Drawer")
        }
    }

    @ViewBuilder
    private var manualEntryBar: some View {
        if manualDrawerOpen {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("Add manual:")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(secondaryInk)
                    ForEach(manualPresets, id: \.self) { preset in
                        let chosen = manualMinutes == preset
                        let lbl = preset >= 60 ? "\(preset / 60)h" : "\(preset)m"
                        Button {
                            manualMinutes = preset
                        } label: {
                            Text(lbl)
                                .font(.system(size: 9.5, weight: chosen ? .bold : .medium).monospacedDigit())
                                .foregroundColor(chosen ? mint : secondaryInk)
                                .padding(.horizontal, 6)
                                .frame(height: 19)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(chosen ? mint.opacity(0.16) : chipHoverFill))
                                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(chosen ? mint.opacity(0.45) : Color.clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 2)
                    Button {
                        submitManualEntry()
                    } label: {
                        Text("Log")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(Color(red: 6 / 255, green: 24 / 255, blue: 15 / 255))
                            .padding(.horizontal, 8)
                            .frame(height: 19)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(mint))
                    }
                    .buttonStyle(.plain)
                }
                HStack {
                    Text("No screenshots or input counts fabricated.")
                        .font(.system(size: 8.5, weight: .regular))
                        .foregroundColor(secondaryInk)
                    Spacer()
                    Button("Custom range ↗") {
                        onOpenDestination("launch:tracker-manual")
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(mint)
                }
            }
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isLight ? Color.black.opacity(0.035) : Color.white.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(hairline, lineWidth: 1))
        }
    }

    @ViewBuilder
    private var privacyPillsBar: some View {
        HStack(spacing: 4) {
            privacyPill(
                icon: tracker.shotsEnabled ? "camera.fill" : "camera",
                title: tracker.shotsEnabled ? "Shots \(formatInterval(tracker.shotIntervalMin))" : "Shots off",
                active: tracker.shotsEnabled
            ) {
                dispatch("tracker:shots:toggle")
            }
            if tracker.shotsEnabled {
                privacyPill(
                    icon: "clock",
                    title: formatInterval(nextInterval()),
                    active: false
                ) {
                    let nxt = nextInterval()
                    let key = nxt == floor(nxt) ? String(Int(nxt)) : String(nxt)
                    dispatch("tracker:interval:\(key)")
                }
            }
            privacyPill(
                icon: tracker.blurFrames ? "eye.slash.fill" : "eye",
                title: "Blur",
                active: tracker.blurFrames
            ) {
                dispatch("tracker:blur:toggle")
            }
            privacyPill(
                icon: "shield.lefthalf.filled",
                title: snoozeRemainingMin > 0 ? "\(snoozeRemainingMin)m" : "Snooze",
                active: snoozeRemainingMin > 0
            ) {
                dispatch("tracker:snooze:toggle")
            }
            privacyPill(
                icon: "arrow.uturn.backward",
                title: "Discard",
                active: false
            ) {
                dispatch("tracker:discard-last")
            }
        }
    }

    @ViewBuilder
    private var statusBannerBar: some View {
        if let statusBanner {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(mint)
                Text(statusBanner)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(primaryInk)
                Spacer()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(mint.opacity(0.12)))
        }
    }

    @ViewBuilder
    private var footerBar: some View {
        HStack {
            Button {
                onOpenDestination("launch:tracker")
            } label: {
                Text("HUD Tracker")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(secondaryInk)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                onOpenDestination("launch:tracker-reports")
            } label: {
                Text("Reports & Invoices ↗")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(mint)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 1)
    }

    @ViewBuilder
    private func popoverBackdrop(_ cardShape: RoundedRectangle) -> some View {
        Group {
            if isLiquidGlass {
                LiquidGlassSurfaceFill(shape: cardShape, tintOpacity: 0.36, elevated: true)
            } else {
                cardShape.fill(
                    isLight
                        ? Color.white.opacity(0.98)
                        : Color(red: 12 / 255, green: 13 / 255, blue: 17 / 255).opacity(0.97)
                )
            }
        }
        .shadow(color: .black.opacity(isLight ? 0.18 : 0.54), radius: 18, y: 6)
    }

    @ViewBuilder
    private func popoverBorder(_ cardShape: RoundedRectangle) -> some View {
        if isLiquidGlass {
            LiquidGlassBezelOverlay(shape: cardShape, prominent: true)
        } else {
            cardShape.strokeBorder(hairline, lineWidth: 1)
        }
    }

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            headerBar
            locationPickerBar
            idleBannerBar
            taskInputBar
            recentTasksBar
            projectsBar
            actionButtonsBar
            manualEntryBar
            privacyPillsBar
            statusBannerBar
            footerBar
        }
        .padding(10)
        .frame(width: Self.cardWidth, alignment: .leading)
        .fixedSize()
        .background(popoverBackdrop(cardShape))
        .overlay(popoverBorder(cardShape))
        .onAppear {
            autoCloseTask?.cancel()
            autoCloseTask = nil
            taskDraft = tracker.task
            selectedProjectId = tracker.projectId
            billableDraft = tracker.billable
        }
        .onDisappear {
            flashTask?.cancel()
            flashTask = nil
            autoCloseTask?.cancel()
            autoCloseTask = nil
        }
        .onChange(of: tracker.task) { _, newValue in
            if !taskFocused { taskDraft = newValue }
        }
        .onChange(of: tracker.projectId) { _, newValue in
            if !newValue.isEmpty { selectedProjectId = newValue }
        }
        .onChange(of: tracker.billable) { _, newValue in
            billableDraft = newValue
        }
        .onHover { inside in
            overlay.setOverlayHovered(inside)
            onHoverChange(inside)
        }
    }

    @ViewBuilder
    private func privacyPill(icon: String, title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 8.5, weight: .semibold))
                Text(title).font(.system(size: 9.5, weight: active ? .semibold : .medium)).lineLimit(1)
            }
            .foregroundColor(active ? mint : secondaryInk)
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(active ? mint.opacity(0.16) : chipHoverFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .strokeBorder(active ? mint.opacity(0.45) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tracker setting \(title)")
        .accessibilityValue(active ? "Active" : "Inactive")
    }
}

// MARK: - Detached Floating Time-Tracker Overlay Window (Moves Independently of Fixed Bottom Pill)

private struct TrackerContentSizeKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let nxt = nextValue()
        if nxt.width > 0 && nxt.height > 0 {
            value = nxt
        }
    }
}

private struct HeyApexTrackerOverlayRootView: View {
    @ObservedObject var overlay: HeyApexTrackerOverlayController
    @ObservedObject private var hudSync = HeyApexHudSync.shared
    @ObservedObject private var themeObserver = PaceThemeObserver.shared

    private var activeSkin: String { hudSync.counts.pillStyle.lowercased() }

    private var isLiquidGlass: Bool { hudSync.isLiquidGlassActive }

    private var isLightGlass: Bool {
        if activeSkin == "clean" || activeSkin == "white" { return true }
        if activeSkin == "midnight" || activeSkin == "black" || activeSkin == "apex" || activeSkin == "ember" || activeSkin == "dusk" || activeSkin == "outline" || activeSkin == "slate" {
            return false
        }
        if isLiquidGlass { return false }
        return hudSync.polarity.resolvesLight(paletteIsLight: Pace.isLight)
    }

    private var primaryInk: Color {
        isLightGlass
            ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255)
            : Color(red: 244 / 255, green: 245 / 255, blue: 247 / 255)
    }

    private var secondaryInk: Color {
        isLightGlass
            ? Color(red: 63 / 255, green: 63 / 255, blue: 70 / 255)
            : Color(red: 196 / 255, green: 200 / 255, blue: 208 / 255)
    }

    private var chipHoverFill: Color {
        isLightGlass ? Color.black.opacity(0.065) : Color.white.opacity(0.10)
    }

    private var hairlineColor: Color {
        isLightGlass ? Color.black.opacity(0.11) : Color.white.opacity(0.13)
    }

    var body: some View {
        let _ = themeObserver.revision
        Group {
            if overlay.popoverOpen {
                HeyApexTrackerPopover(
                    tracker: hudSync.counts.tracker,
                    isLight: isLightGlass,
                    isLiquidGlass: isLiquidGlass,
                    primaryInk: primaryInk,
                    secondaryInk: secondaryInk,
                    hairline: hairlineColor,
                    chipHoverFill: chipHoverFill,
                    onSendAction: { act, payload in
                        HeyApexHudSync.shared.dispatchTrackerAction(act, payload: payload)
                    },
                    onOpenDestination: { act in
                        overlay.closePopover()
                        overlay.openDesktopDestination(act)
                    },
                    onClose: {
                        overlay.closePopover()
                    },
                    onHoverChange: { _ in }
                )
                .padding(8)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: TrackerContentSizeKey.self, value: geo.size)
                    }
                )
            } else if overlay.shouldShowMiniCapsule {
                HeyApexLiveTimerCapsule(
                    tracker: hudSync.counts.tracker,
                    isLight: isLightGlass,
                    isLiquidGlass: isLiquidGlass,
                    primaryInk: primaryInk,
                    secondaryInk: secondaryInk,
                    hairline: hairlineColor,
                    chipHoverFill: chipHoverFill,
                    onExpand: {
                        overlay.openPopover()
                    },
                    onAction: { act in
                        _ = HeyApexHudSync.shared.dispatchTrackerAction(act)
                    }
                )
                .padding(6)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: TrackerContentSizeKey.self, value: geo.size)
                    }
                )
            }
        }
        .onPreferenceChange(TrackerContentSizeKey.self) { sz in
            if sz.width > 10 && sz.height > 10 {
                MainActor.assumeIsolated {
                    overlay.updateMeasuredSize(NSSize(width: ceil(sz.width), height: ceil(sz.height)))
                }
            }
        }
    }
}

final class TrackerOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    private var cmdDragStart: NSPoint?
    private var cmdDragging = false

    override init(
        contentRect: NSRect,
        styleMask style: NSWindow.StyleMask,
        backing backingStoreType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        setAccessibilityRole(.popover)
        setAccessibilityLabel("HeyApex Detached Time Tracker")
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow {
            makeKey()
        }
        if event.type == .keyDown, event.keyCode == 53 {
            MainActor.assumeIsolated {
                HeyApexTrackerOverlayController.shared.closePopover()
            }
            return
        }
        if event.type == .leftMouseDown, event.modifierFlags.contains(.command) {
            cmdDragStart = NSEvent.mouseLocation
            cmdDragging = false
            return
        }
        if event.type == .leftMouseDragged, let start = cmdDragStart {
            let cur = NSEvent.mouseLocation
            if !cmdDragging, hypot(cur.x - start.x, cur.y - start.y) >= 3.0 {
                cmdDragging = true
                MainActor.assumeIsolated {
                    HeyApexTrackerOverlayController.shared.beginInteractiveDrag(at: start)
                }
            }
            if cmdDragging {
                MainActor.assumeIsolated {
                    HeyApexTrackerOverlayController.shared.updateInteractiveDrag(to: cur)
                }
                return
            }
        }
        if event.type == .leftMouseUp, cmdDragStart != nil {
            let cur = NSEvent.mouseLocation
            let was = cmdDragging
            cmdDragStart = nil
            cmdDragging = false
            if was {
                MainActor.assumeIsolated {
                    HeyApexTrackerOverlayController.shared.endInteractiveDrag(at: cur)
                }
                return
            }
        }
        super.sendEvent(event)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

private final class TrackerHoverHostingView<Content: View>: NSHostingView<Content> {
    var onHoverChanged: ((Bool) -> Void)?
    private var hoverTrackingArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    required init(rootView: Content) {
        super.init(rootView: rootView)
        setAccessibilityRole(.group)
        setAccessibilityLabel("HeyApex Time Tracker Controls")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverChanged?(false)
    }
}

@MainActor
final class HeyApexTrackerOverlayController: ObservableObject {
    static let shared = HeyApexTrackerOverlayController()

    static let anchorDefaultsKey = "heyApexTrackerOverlayAnchor"
    static let customNXKey = "heyApexTrackerCustomNX"
    static let customNYKey = "heyApexTrackerCustomNY"
    static let customSavedKey = "heyApexTrackerCustomSaved"
    static let autoDodgeDefaultsKey = "heyApexTrackerAutoDodgeFullscreen"
    static let recentTasksDefaultsKey = "heyApexTrackerRecentTasksV1"

    static let popoverEnvelope = NSSize(width: 352, height: 196)
    static let capsuleEnvelope = NSSize(width: 318, height: 37)

    private var measuredPopoverSize: NSSize = NSSize(width: 352, height: 196)
    private var measuredCapsuleSize: NSSize = NSSize(width: 318, height: 37)

    @Published private(set) var anchor: TrackerOverlayAnchor = {
        if let raw = UserDefaults.standard.string(forKey: HeyApexTrackerOverlayController.anchorDefaultsKey),
           let parsed = TrackerOverlayAnchor(rawValue: raw) {
            return parsed
        }
        return .topRight
    }()

    @Published var autoDodgeFullscreen: Bool = {
        if UserDefaults.standard.object(forKey: HeyApexTrackerOverlayController.autoDodgeDefaultsKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: HeyApexTrackerOverlayController.autoDodgeDefaultsKey)
    }() {
        didSet {
            UserDefaults.standard.set(autoDodgeFullscreen, forKey: Self.autoDodgeDefaultsKey)
            syncWindow()
        }
    }

    @Published private(set) var popoverOpen: Bool = false
    @Published private(set) var capsuleMinimizedForRun: Bool = false
    @Published private(set) var isDodgingFullscreen: Bool = false
    @Published private(set) var overlayHovered: Bool = false
    @Published private(set) var detectedIdleSeconds: Int = 0
    @Published private(set) var trimmedMsForActiveRun: Int64 = 0
    @Published private(set) var localRecentTasks: [String] = {
        (UserDefaults.standard.stringArray(forKey: HeyApexTrackerOverlayController.recentTasksDefaultsKey) ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }()

    private var panel: TrackerOverlayPanel?
    private var countsCancellable: AnyCancellable?
    private var dismissMonitors: [Any] = []
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    private var appActivationObserver: NSObjectProtocol?
    private var idleMonitorTimer: Timer?
    private var activeDisplayUUID: String = ""
    private var openedAtMs: Int64 = 0
    private var lastStartedAtMs: Int64 = 0
    private var isDragging = false
    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero

    private init() {}

    deinit {
        idleMonitorTimer?.invalidate()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
        }
        if let appActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivationObserver)
        }
    }

    static func displayUUID(for screen: NSScreen) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let number = screen.deviceDescription[key] as? NSNumber,
           let cfUUID = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
           let str = CFUUIDCreateString(nil, cfUUID) as String?,
           !str.isEmpty {
            return str
        }
        let f = screen.frame
        return "frame:\(Int(f.origin.x))_\(Int(f.origin.y))_\(Int(f.width))_\(Int(f.height))"
    }

    static func currentHIDIdleSeconds() -> TimeInterval {
        var best = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .null)
        if let anyType = CGEventType(rawValue: ~0) {
            let anySec = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyType)
            if anySec.isFinite && anySec >= 0 {
                best = min(best, anySec)
            }
        }
        let hidEvents: [CGEventType] = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseDragged, .rightMouseDragged, .scrollWheel,
            .keyDown, .flagsChanged
        ]
        for ev in hidEvents {
            let sec = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: ev)
            if sec.isFinite && sec >= 0 {
                best = min(best, sec)
            }
        }
        return best.isFinite ? max(0, best) : 0
    }

    func bind() {
        guard countsCancellable == nil else { return }
        countsCancellable = HeyApexHudSync.shared.$counts
            .sink { [weak self] next in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let trk = next.tracker
                    if !trk.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.recordRecentTask(trk.task)
                    }
                    if trk.running, trk.startedAtMs != self.lastStartedAtMs {
                        self.lastStartedAtMs = trk.startedAtMs
                        self.capsuleMinimizedForRun = false
                        self.detectedIdleSeconds = 0
                        self.trimmedMsForActiveRun = 0
                    } else if !trk.running && !trk.paused {
                        self.lastStartedAtMs = 0
                        self.capsuleMinimizedForRun = false
                        self.detectedIdleSeconds = 0
                        self.trimmedMsForActiveRun = 0
                    } else if !trk.running {
                        self.detectedIdleSeconds = 0
                    }
                    self.updateIdleMonitor(running: trk.running)
                    self.syncWindow()
                }
            }
        updateIdleMonitor(running: HeyApexHudSync.shared.counts.tracker.running)
        syncWindow()
    }

    private func updateIdleMonitor(running: Bool) {
        if running {
            guard idleMonitorTimer == nil else { return }
            let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.sampleHIDIdleState()
                }
            }
            timer.tolerance = 0.4
            RunLoop.main.add(timer, forMode: .common)
            idleMonitorTimer = timer
        } else {
            idleMonitorTimer?.invalidate()
            idleMonitorTimer = nil
        }
    }

    private func sampleHIDIdleState() {
        let trk = HeyApexHudSync.shared.counts.tracker
        guard trk.running else {
            if detectedIdleSeconds != 0 {
                detectedIdleSeconds = 0
            }
            return
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let startMs = effectiveStartedAtMs(for: trk)
        let hidSec = Self.currentHIDIdleSeconds()
        let nextIdle = HeyApexTrackerIdleMath.evaluateIdleSeconds(
            hidIdleSeconds: hidSec,
            startedAtMs: startMs,
            nowMs: nowMs,
            previouslyLatchedIdleSeconds: detectedIdleSeconds
        )
        if nextIdle != detectedIdleSeconds {
            detectedIdleSeconds = nextIdle
            syncWindow()
        }
    }

    func effectiveStartedAtMs(for tracker: HeyApexBridgedTrackerState) -> Int64 {
        guard tracker.startedAtMs > 0 else { return 0 }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return min(nowMs, tracker.startedAtMs + max(0, trimmedMsForActiveRun))
    }

    func effectiveTodayMs(for tracker: HeyApexBridgedTrackerState) -> Int64 {
        max(0, tracker.todayMs - max(0, trimmedMsForActiveRun))
    }

    func keepIdleTime() {
        let kept = detectedIdleSeconds
        detectedIdleSeconds = 0
        if kept > 0 {
            _ = HeyApexHudSync.sendRailAction(
                "tracker:idle:keep",
                payload: ["idleSeconds": kept],
                requireDesktopRunning: false
            )
        }
        syncWindow()
    }

    @discardableResult
    func trimIdleTime(for tracker: HeyApexBridgedTrackerState) -> Int64 {
        let idleSec = detectedIdleSeconds
        detectedIdleSeconds = 0
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let currentStart = effectiveStartedAtMs(for: tracker)
        let trimResult = HeyApexTrackerIdleMath.computeTrim(
            startedAtMs: currentStart,
            nowMs: nowMs,
            idleSeconds: idleSec
        )
        if trimResult.trimmedMs > 0 {
            trimmedMsForActiveRun += trimResult.trimmedMs
            _ = HeyApexHudSync.sendRailAction(
                "tracker:idle:trim",
                payload: [
                    "idleSeconds": idleSec,
                    "trimMs": trimResult.trimmedMs,
                    "adjustedStartedAtMs": trimResult.adjustedStartedAtMs
                ],
                requireDesktopRunning: false
            )
        }
        syncWindow()
        return trimResult.trimmedMs
    }

    func recordRecentTask(_ rawTask: String) {
        let trimmed = rawTask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.caseInsensitiveCompare("Untitled work") != .orderedSame,
              trimmed.caseInsensitiveCompare("Tracked work session") != .orderedSame else {
            return
        }
        var updated = localRecentTasks.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        updated.insert(String(trimmed.prefix(96)), at: 0)
        if updated.count > 8 {
            updated = Array(updated.prefix(8))
        }
        if updated != localRecentTasks {
            localRecentTasks = updated
            UserDefaults.standard.set(updated, forKey: Self.recentTasksDefaultsKey)
        }
    }

    func quickSwitchTasks(for tracker: HeyApexBridgedTrackerState) -> [String] {
        HeyApexRecentTasksHelper.quickSwitchTasks(
            bridged: tracker.recentTasks,
            local: localRecentTasks,
            activeTask: tracker.task,
            isRunningOrPaused: tracker.running || tracker.paused,
            limit: 3
        )
    }

    @discardableResult
    func quickSwitchToTask(
        _ taskName: String,
        tracker: HeyApexBridgedTrackerState,
        projectId: String? = nil,
        billable: Bool? = nil
    ) -> String {
        let clean = taskName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "" }
        recordRecentTask(clean)
        if tracker.running {
            _ = HeyApexHudSync.shared.dispatchTrackerAction("tracker:task", payload: ["description": clean])
            return "Switched to: \(clean)"
        } else if tracker.paused {
            _ = HeyApexHudSync.shared.dispatchTrackerAction("tracker:task", payload: ["description": clean])
            _ = HeyApexHudSync.shared.dispatchTrackerAction("tracker:resume")
            return "Resumed: \(clean)"
        } else {
            var payload: [String: Any] = [
                "description": clean,
                "billable": billable ?? tracker.billable
            ]
            let pid = projectId ?? tracker.projectId
            if !pid.isEmpty {
                payload["projectId"] = pid
            }
            _ = HeyApexHudSync.shared.dispatchTrackerAction("tracker:start", payload: payload)
            return "Started: \(clean)"
        }
    }

    func toggleAutoDodgeFullscreen() {
        autoDodgeFullscreen.toggle()
    }

    func setOverlayHovered(_ inside: Bool) {
        guard overlayHovered != inside else { return }
        overlayHovered = inside
        if let panel, panel.isVisible {
            let targetAlpha: CGFloat = (isDodgingFullscreen && !popoverOpen && !inside) ? 0.55 : 1.0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = inside ? 0.10 : 0.22
                panel.animator().alphaValue = targetAlpha
            }
        }
    }

    var shouldShowMiniCapsule: Bool {
        let trk = HeyApexHudSync.shared.counts.tracker
        return (trk.running || trk.paused) && anchor != .railOnly && !capsuleMinimizedForRun
    }

    var isTopHalf: Bool {
        switch anchor {
        case .topRight, .topEye, .topLeft:
            return true
        case .bottomRight, .bottomLeft, .abovePill, .railOnly:
            return false
        case .custom:
            let placement = currentDisplayPlacement()
            return (placement.normalizedY ?? UserDefaults.standard.double(forKey: Self.customNYKey)) >= 0.5
        }
    }

    private func resolveActiveScreen(preferMouseWhenHidden: Bool = false) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }
        let mouse = NSEvent.mouseLocation

        if preferMouseWhenHidden,
           let mouseScreen = screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return mouseScreen
        }
        if !activeDisplayUUID.isEmpty,
           let matched = screens.first(where: { Self.displayUUID(for: $0) == activeDisplayUUID }) {
            return matched
        }
        let savedUUID = UserDefaults.standard.string(forKey: HeyApexTrackerDisplayStore.preferredDisplayUUIDKey) ?? ""
        if !savedUUID.isEmpty,
           let matched = screens.first(where: { Self.displayUUID(for: $0) == savedUUID }) {
            return matched
        }
        if let panelScreen = panel?.screen, screens.contains(panelScreen) {
            return panelScreen
        }
        return screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? screens.first
    }

    private func currentDisplayPlacement(for screen: NSScreen? = nil) -> HeyApexTrackerDisplayPlacement {
        let targetScreen = screen ?? resolveActiveScreen()
        let uuid = targetScreen.map { Self.displayUUID(for: $0) } ?? activeDisplayUUID
        let ud = UserDefaults.standard
        let fallbackNX = ud.bool(forKey: Self.customSavedKey) ? ud.double(forKey: Self.customNXKey) : nil
        let fallbackNY = ud.bool(forKey: Self.customSavedKey) ? ud.double(forKey: Self.customNYKey) : nil
        return HeyApexTrackerDisplayStore.placement(
            for: uuid,
            in: ud,
            fallbackAnchor: anchor,
            fallbackNX: fallbackNX,
            fallbackNY: fallbackNY
        )
    }

    private func persistPlacementForCurrentDisplay(
        _ nextAnchor: TrackerOverlayAnchor,
        nx: Double? = nil,
        ny: Double? = nil,
        screen: NSScreen? = nil
    ) {
        let ud = UserDefaults.standard
        ud.set(nextAnchor.rawValue, forKey: Self.anchorDefaultsKey)
        if let nx, let ny {
            ud.set(min(max(0, nx), 1), forKey: Self.customNXKey)
            ud.set(min(max(0, ny), 1), forKey: Self.customNYKey)
            ud.set(true, forKey: Self.customSavedKey)
        }
        let targetScreen = screen ?? resolveActiveScreen()
        if let targetScreen {
            let uuid = Self.displayUUID(for: targetScreen)
            activeDisplayUUID = uuid
            let existing = HeyApexTrackerDisplayStore.placement(for: uuid, in: ud, fallbackAnchor: nextAnchor)
            let placement = HeyApexTrackerDisplayPlacement(
                anchor: nextAnchor,
                normalizedX: nx ?? existing.normalizedX,
                normalizedY: ny ?? existing.normalizedY
            )
            HeyApexTrackerDisplayStore.savePlacement(placement, for: uuid, in: ud)
        }
    }

    func setAnchor(_ next: TrackerOverlayAnchor) {
        anchor = next
        persistPlacementForCurrentDisplay(next)
        if next != .railOnly {
            capsuleMinimizedForRun = false
        }
        syncWindow()
    }

    func minimizeCapsuleToPillDot() {
        capsuleMinimizedForRun = true
        popoverOpen = false
        syncPillHighlight()
        syncWindow()
    }

    func togglePopover() {
        if popoverOpen {
            closePopover()
        } else {
            openPopover()
        }
    }

    func openPopover() {
        openedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
        popoverOpen = true
        syncPillHighlight()
        syncWindow()
    }

    func closePopover() {
        guard popoverOpen else { return }
        popoverOpen = false
        syncPillHighlight()
        syncWindow()
    }

    private func syncPillHighlight() {
        if FlowDictation.shared.pill.model.trackerPopoverOpen != popoverOpen {
            FlowDictation.shared.pill.model.trackerPopoverOpen = popoverOpen
        }
    }

    func openDesktopDestination(_ actionId: String) {
        let sent = HeyApexHudSync.sendRailAction(actionId)
        if sent {
            NSRunningApplication.runningApplications(withBundleIdentifier: HeyApexHost.desktopBundleID)
                .first?
                .activate(options: [.activateAllWindows])
            return
        }
        let deepLink = actionId == "launch:tracker-reports" ? "heyapex://timesheets" : "heyapex://tracker"
        HeyApexHost.openDesktop(deepLink: deepLink)
    }

    private func ensurePanel() -> TrackerOverlayPanel {
        if let panel { return panel }
        let sz = popoverOpen ? Self.popoverEnvelope : Self.capsuleEnvelope
        let view = TrackerHoverHostingView(rootView: HeyApexTrackerOverlayRootView(overlay: self))
        view.onHoverChanged = { [weak self] inside in
            MainActor.assumeIsolated {
                self?.setOverlayHovered(inside)
            }
        }
        view.frame = NSRect(origin: .zero, size: sz)
        let p = TrackerOverlayPanel(
            contentRect: NSRect(origin: .zero, size: sz),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.ignoresMouseEvents = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.contentView = view
        panel = p
        return p
    }

    private func activeEnvelopeSize() -> NSSize {
        popoverOpen ? measuredPopoverSize : measuredCapsuleSize
    }

    func updateMeasuredSize(_ next: NSSize) {
        if popoverOpen {
            if abs(next.width - measuredPopoverSize.width) <= 1 && abs(next.height - measuredPopoverSize.height) <= 1 {
                return
            }
            let prev = measuredPopoverSize
            measuredPopoverSize = next
            if isDragging, let panel {
                let dy = isTopHalf ? (prev.height - next.height) : 0
                panel.setFrame(NSRect(x: panel.frame.origin.x, y: panel.frame.origin.y + dy, width: next.width, height: next.height), display: true)
                panel.contentView?.frame = NSRect(origin: .zero, size: next)
                return
            }
        } else {
            if abs(next.width - measuredCapsuleSize.width) <= 1 && abs(next.height - measuredCapsuleSize.height) <= 1 {
                return
            }
            measuredCapsuleSize = next
        }
        syncWindow()
    }

    private static func hasFullscreenNonFinderWindow(on screen: NSScreen, frontmostPID: pid_t?) -> Bool {
        guard let frontmostPID,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let sf = screen.frame
        for info in list {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == frontmostPID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let w = bounds["Width"],
                  let h = bounds["Height"] else {
                continue
            }
            if w >= sf.width - 4 && h >= sf.height - 4 {
                return true
            }
        }
        return false
    }

    private func evaluateFullscreenOnScreen(_ screen: NSScreen) -> Bool {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier
        if bundleID == Bundle.main.bundleIdentifier {
            return isDodgingFullscreen
        }
        let menuBarVis = screen == NSScreen.screens.first ? NSMenu.menuBarVisible() : true
        let hasFSWindow = Self.hasFullscreenNonFinderWindow(on: screen, frontmostPID: frontApp?.processIdentifier)
        return HeyApexTrackerGeometry.isFullscreenPresentation(
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            frontmostBundleID: bundleID,
            menuBarVisible: menuBarVis,
            hasFullscreenWindowOnScreen: hasFSWindow
        )
    }

    private func startEnvironmentObserversIfNeeded() {
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleDisplayConfigurationChanged()
                }
            }
        }
        if spaceObserver == nil {
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.syncWindow()
                }
            }
        }
        if appActivationObserver == nil {
            appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.syncWindow()
                }
            }
        }
    }

    private func stopEnvironmentObservers() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
            self.spaceObserver = nil
        }
        if let appActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivationObserver)
            self.appActivationObserver = nil
        }
    }

    private func handleDisplayConfigurationChanged() {
        guard let screen = resolveActiveScreen() else { return }
        let uuid = Self.displayUUID(for: screen)
        activeDisplayUUID = uuid
        let placement = currentDisplayPlacement(for: screen)
        if anchor != placement.anchor {
            anchor = placement.anchor
        }
        syncWindow()
    }

    private func targetOrigin(for sz: NSSize, on screen: NSScreen) -> NSPoint {
        let placement = currentDisplayPlacement(for: screen)
        let activeAnchor = placement.anchor
        if anchor != activeAnchor {
            anchor = activeAnchor
        }
        return HeyApexTrackerGeometry.anchorOrigin(
            for: activeAnchor,
            panelSize: sz,
            visibleFrame: screen.visibleFrame,
            customNX: placement.normalizedX,
            customNY: placement.normalizedY,
            popoverOpen: popoverOpen
        )
    }

    private func syncWindow() {
        let visible = popoverOpen || shouldShowMiniCapsule
        if !visible {
            if isDodgingFullscreen { isDodgingFullscreen = false }
            if overlayHovered { overlayHovered = false }
            panel?.alphaValue = 1.0
            panel?.orderOut(nil)
            removeDismissMonitors()
            stopEnvironmentObservers()
            return
        }
        startEnvironmentObserversIfNeeded()
        let p = ensurePanel()
        let wasHidden = !p.isVisible
        let sz = activeEnvelopeSize()
        if !isDragging, let screen = resolveActiveScreen(preferMouseWhenHidden: wasHidden && activeDisplayUUID.isEmpty) {
            let uuid = Self.displayUUID(for: screen)
            if activeDisplayUUID != uuid {
                activeDisplayUUID = uuid
                let remembered = currentDisplayPlacement(for: screen)
                if anchor != remembered.anchor {
                    anchor = remembered.anchor
                }
            }
            let normalOrigin = targetOrigin(for: sz, on: screen)
            let fullscreenActive = evaluateFullscreenOnScreen(screen)
            let dodge = HeyApexTrackerGeometry.resolveAutoDodge(
                normalOrigin: normalOrigin,
                panelSize: sz,
                visibleFrame: screen.visibleFrame,
                autoDodgeEnabled: autoDodgeFullscreen,
                isFullscreenPresentation: fullscreenActive,
                isHovered: overlayHovered,
                popoverOpen: popoverOpen
            )
            if isDodgingFullscreen != dodge.isDodging {
                isDodgingFullscreen = dodge.isDodging
            }
            p.setFrame(NSRect(origin: dodge.origin, size: sz), display: true)
            p.contentView?.frame = NSRect(origin: .zero, size: sz)
            p.alphaValue = dodge.alpha
        }
        if !p.isVisible {
            p.orderFrontRegardless()
        }
        if popoverOpen {
            installDismissMonitors()
        } else {
            removeDismissMonitors()
        }
    }

    private func installDismissMonitors() {
        guard dismissMonitors.isEmpty else { return }
        if let globalClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                self?.dismissIfClickedOutside()
            }
        }) {
            dismissMonitors.append(globalClick)
        }
        if let localClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] ev in
            MainActor.assumeIsolated {
                self?.dismissIfClickedOutside()
            }
            return ev
        }) {
            dismissMonitors.append(localClick)
        }
    }

    private func removeDismissMonitors() {
        dismissMonitors.forEach { NSEvent.removeMonitor($0) }
        dismissMonitors.removeAll()
    }

    private func dismissIfClickedOutside() {
        guard popoverOpen, !isDragging, let panel, panel.isVisible else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if nowMs - openedAtMs < 240 { return }
        let mouse = NSEvent.mouseLocation
        if !NSMouseInRect(mouse, panel.frame, false) {
            closePopover()
        }
    }

    func beginInteractiveDrag(at mouse: NSPoint) {
        guard let panel else { return }
        isDragging = true
        if isDodgingFullscreen {
            isDodgingFullscreen = false
            panel.alphaValue = 1.0
        }
        dragStartMouse = mouse
        dragStartOrigin = panel.frame.origin
    }

    func updateInteractiveDrag(to mouse: NSPoint) {
        guard let panel, isDragging else { return }
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? panel.screen ?? NSScreen.main
        let dx = mouse.x - dragStartMouse.x
        let dy = mouse.y - dragStartMouse.y
        var next = NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy)
        if let area = screen?.visibleFrame {
            next = HeyApexTrackerGeometry.clampOrigin(next, panelSize: panel.frame.size, visibleFrame: area)
        }
        panel.setFrameOrigin(next)
    }

    func endInteractiveDrag(at mouse: NSPoint) {
        guard let panel else {
            isDragging = false
            return
        }
        updateInteractiveDrag(to: mouse)
        isDragging = false
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? panel.screen
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return }
        activeDisplayUUID = Self.displayUUID(for: screen)

        let resolution = HeyApexTrackerGeometry.resolveDragRelease(
            panelFrame: panel.frame,
            visibleFrame: screen.visibleFrame,
            snapThreshold: HeyApexTrackerGeometry.magneticSnapThreshold
        )
        switch resolution {
        case .snapped(let snappedAnchor, let snappedOrigin, _):
            panel.setFrameOrigin(snappedOrigin)
            anchor = snappedAnchor
            persistPlacementForCurrentDisplay(snappedAnchor, screen: screen)
            syncWindow()
        case .floating(let clampedOrigin, let nx, let ny):
            panel.setFrameOrigin(clampedOrigin)
            anchor = .custom
            persistPlacementForCurrentDisplay(.custom, nx: nx, ny: ny, screen: screen)
            syncWindow()
        }
    }
}

// MARK: - Non-Activating First-Click Panel & Hosting View (Fixed Bottom Pill)

final class FlowPillPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override init(
        contentRect: NSRect,
        styleMask style: NSWindow.StyleMask,
        backing backingStoreType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        isMovable = false
        isMovableByWindowBackground = false
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel("HeyApex Bottom Voice and Action Pill")
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow {
            makeKey()
        }
        super.sendEvent(event)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Window Controller & Active Slot Handoff

@MainActor
final class FlowPillController {
    static let horizontalSize = NSSize(width: 560, height: 356)
    static let verticalSize   = NSSize(width: 400, height: 460)

    static func size(for edge: FlowPillEdge) -> NSSize {
        edge == .bottom ? horizontalSize : verticalSize
    }

    let model = FlowPillModel()
    private let bands: FlowAudioBands
    private let smoother = FlowLevelSmoother()
    private var panel: NSPanel?
    private var mouseMonitors: [Any] = []
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    private var polarityCancellable: AnyCancellable?
    private var countsCancellable: AnyCancellable?
    private var restTask: Task<Void, Never>?
    private var announceTask: Task<Void, Never>?
    private var unhoverTask: Task<Void, Never>?
    private var yieldWatchTask: Task<Void, Never>?
    private var dictationOn = false

    private var size: NSSize { Self.size(for: FlowPillBottomLock.lockedAnchor) }

    init(bands: FlowAudioBands) {
        self.bands = bands
        HeyApexTrackerOverlayController.shared.bind()
        polarityCancellable = HeyApexHudSync.shared.$polarity
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncActiveMarker()
                }
            }
        countsCancellable = HeyApexHudSync.shared.$counts
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updateVisibility()
                    self?.updateMouse()
                }
            }
    }

    deinit {
        restTask?.cancel()
        announceTask?.cancel()
        unhoverTask?.cancel()
        yieldWatchTask?.cancel()
        noteHoursTask?.cancel()
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
        }
    }

    var shouldOwnSlot: Bool {
        guard !HeyApexHost.managesBottomPill else { return false }
        return dictationOn || model.noteStartedAt != nil || model.announcement != nil
    }

    var shouldShowPanel: Bool {
        guard shouldOwnSlot else { return false }
        if model.phase != .idle { return true }
        if HeyApexHost.isDesktopRunning
            && HeyApexHudSync.shared.counts.electronSceneActive
            && HeyApexHost.hasLiveElectronPillWindow {
            return false
        }
        return true
    }

    func syncActiveMarker() {
        HeyApexHudSync.writeActiveMarker(
            visible: shouldOwnSlot,
            edge: model.edge,
            key: FlowKey(rawValue: model.keyRaw) ?? .option,
            tapKey: FlowTapKey(rawValue: model.tapKeyRaw) ?? .option,
            polarity: HeyApexHudSync.shared.polarity
        )
    }

    func setNote(_ start: Date?) {
        model.noteStartedAt = start
        model.noteHours = false
        noteHoursTask?.cancel()
        if let start {
            noteHoursTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(max(0, 3600 - Date().timeIntervalSince(start))))
                guard !Task.isCancelled, let self, self.model.noteStartedAt == start else { return }
                self.model.noteHours = true
            }
        }
        updateVisibility()
    }

    private var noteHoursTask: Task<Void, Never>?

    func setEdge(_ edge: FlowPillEdge) {
        let locked = FlowPillBottomLock.enforce(edge)
        guard locked != model.edge || panel == nil else {
            if let panel {
                place(panel, onMouseScreen: false)
            }
            return
        }
        model.edge = locked
        model.tooltip = nil
        guard let panel else {
            syncActiveMarker()
            return
        }
        panel.setContentSize(size)
        panel.contentView?.frame = NSRect(origin: .zero, size: size)
        place(panel, onMouseScreen: false)
        updateMouse()
        syncActiveMarker()
    }

    func setEnabled(_ on: Bool) {
        restTask?.cancel()
        model.phase = .idle
        model.liveTranscript = ""
        dictationOn = on
        updateVisibility()
    }

    private func updateVisibility() {
        syncActiveMarker()
        if shouldShowPanel {
            yieldWatchTask?.cancel()
            yieldWatchTask = nil
            if panel == nil { build() }
            guard let panel else { return }
            if !panel.isVisible {
                place(panel, onMouseScreen: false)
                panel.orderFrontRegardless()
            }
            watchMouse()
            if screenObserver == nil {
                screenObserver = NotificationCenter.default.addObserver(
                    forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, let panel = self.panel, panel.isVisible else { return }
                        self.place(panel, onMouseScreen: false)
                    }
                }
            }
            if spaceObserver == nil {
                spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                    forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, let panel = self.panel, panel.isVisible else { return }
                        self.place(panel, onMouseScreen: false)
                    }
                }
            }
        } else {
            panel?.orderOut(nil)
            stopWatchingMouse()
            model.hovered = false
            model.markPickerOpen = false
            HeyApexTrackerOverlayController.shared.closePopover()
            model.tooltip = nil
            if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
            screenObserver = nil
            if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
            spaceObserver = nil
            if shouldOwnSlot && yieldWatchTask == nil {
                yieldWatchTask = Task { @MainActor [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(450))
                        guard !Task.isCancelled, let self else { return }
                        if self.shouldShowPanel {
                            self.yieldWatchTask = nil
                            self.updateVisibility()
                            return
                        }
                    }
                }
            }
        }
    }

    func announce(_ announcement: FlowAnnouncement, for seconds: TimeInterval = 8,
                  perform: (@MainActor () -> Void)? = nil) {
        model.tooltip = nil
        model.announcementAction = { [weak self] in
            perform?()
            self?.dismissAnnouncement()
        }
        model.announcement = announcement
        updateVisibility()
        updateMouse()
        announceTask?.cancel()
        announceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            while !Task.isCancelled, self?.model.hovered == true {
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled else { return }
            self?.dismissAnnouncement()
        }
    }

    func dismissAnnouncement() {
        announceTask?.cancel()
        model.announcement = nil
        model.announcementAction = nil
        updateVisibility()
        updateMouse()
    }

    private func watchMouse() {
        guard mouseMonitors.isEmpty else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMouse() }
        }) { mouseMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.updateMouse() }
            return event
        }) { mouseMonitors.append(local) }
        updateMouse()
    }

    private func stopWatchingMouse() {
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors.removeAll()
        panel?.ignoresMouseEvents = true
    }

    private func hotRects(_ frame: NSRect) -> [NSRect] {
        let length: CGFloat
        let thickness: CGFloat
        if model.phase == .listening || model.phase == .locked || model.phase == .thinking {
            length = 440
            thickness = 46
        } else if model.noteStartedAt != nil {
            length = 190
            thickness = 46
        } else if model.hovered || model.pinnedOpen || HeyApexHudSync.shared.counts.pillPinnedOpen {
            length = 382
            thickness = 44
        } else {
            length = HeyApexHudSync.shared.counts.restStyle == "icons" ? 114 : 52
            thickness = 36
        }

        switch model.edge {
        case .bottom:
            var rects = [NSRect(x: frame.midX - length / 2, y: frame.minY, width: length, height: thickness)]
            if model.markPickerOpen {
                rects.append(NSRect(x: frame.midX - 184, y: frame.minY + 24, width: 368, height: 326))
            }
            if model.announcement != nil {
                rects.append(NSRect(x: frame.midX - 240, y: frame.minY + 40, width: 480, height: 108))
            }
            return rects
        case .left, .right:
            let left = model.edge == .left
            let pillX = left ? frame.minX : frame.maxX - thickness
            var rects = [NSRect(x: pillX, y: frame.midY - length / 2, width: thickness, height: length)]
            if model.markPickerOpen {
                let pickerX = left ? frame.minX + thickness - 4 : frame.maxX - thickness - 354
                rects.append(NSRect(x: pickerX, y: frame.midY - 160, width: 358, height: 324))
            }
            return rects
        }
    }

    private func updateMouse() {
        guard let panel, panel.isVisible else { return }
        let mouse = NSEvent.mouseLocation
        let over = hotRects(panel.frame).contains { NSMouseInRect(mouse, $0, false) }
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
        if over {
            unhoverTask?.cancel()
            unhoverTask = nil
            if !model.hovered { model.hovered = true }
        } else if model.hovered, unhoverTask == nil {
            unhoverTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled, let self else { return }
                self.unhoverTask = nil
                let mouse = NSEvent.mouseLocation
                if let panel = self.panel, self.hotRects(panel.frame).contains(where: { NSMouseInRect(mouse, $0, false) }) { return }
                self.model.hovered = false
                self.model.markPickerOpen = false
                self.model.tooltip = nil
                self.panel?.ignoresMouseEvents = true
            }
        }
    }

    func listen() {
        restTask?.cancel()
        guard !HeyApexHost.managesBottomPill else {
            panel?.orderOut(nil)
            syncActiveMarker()
            return
        }
        if panel == nil { build() }
        guard let panel else { return }
        place(panel, onMouseScreen: true)
        panel.orderFrontRegardless()
        smoother.reset()
        model.tooltip = nil
        model.phase = .listening
        syncActiveMarker()
    }

    func flash(_ phase: FlowPillModel.Phase) {
        restTask?.cancel()
        model.phase = phase
        rest(after: 1.8)
    }

    func rest(after delay: TimeInterval = 0) {
        restTask?.cancel()
        restTask = Task { @MainActor [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, let self else { return }
            self.model.phase = .idle
            self.model.liveTranscript = ""
            self.model.tooltip = nil
            self.updateVisibility()
            self.updateMouse()
        }
    }

    private func build() {
        let view = FirstMouseHostingView(rootView: FlowPillView(model: model, bands: bands, smoother: smoother))
        view.frame = NSRect(origin: .zero, size: size)
        let p = FlowPillPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isMovable = false
        p.isMovableByWindowBackground = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.contentView = view
        panel = p
    }

    private func place(_ panel: NSPanel, onMouseScreen: Bool) {
        let screens = NSScreen.screens
        let mouse = NSEvent.mouseLocation
        let existingScreen = panel.screen.flatMap { screens.contains($0) ? $0 : nil }
        let screen = onMouseScreen
            ? (screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? screens.first)
            : (existingScreen ?? NSScreen.main ?? screens.first)
        guard let area = screen?.visibleFrame else { return }
        let origin = FlowPillBottomLock.clampedBottomOrigin(pillSize: self.size, visibleFrame: area)
        panel.setFrameOrigin(origin)
    }
}
#endif
#endif
