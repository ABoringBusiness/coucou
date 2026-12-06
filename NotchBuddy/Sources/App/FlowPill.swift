#if !APPSTORE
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

struct FlowAnnouncement: Equatable, Identifiable {
    let id = UUID()
    var symbol: String
    var tint: String = "#FFB020"
    var text: String
    var action: String?
}

enum HeyApexPillMarkKind: String, CaseIterable, Identifiable {
    case vesper
    case comet
    case eyes
    case apex
    case pulse
    case orbit
    case ember
    case wave
    case radar
    case rings
    case reticle
    case aperture

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vesper:   return "Vesper"
        case .comet:    return "Comet"
        case .eyes:     return "Eyes"
        case .apex:     return "Apex"
        case .pulse:    return "Pulse"
        case .orbit:    return "Orbit"
        case .ember:    return "Ember"
        case .wave:     return "Wave"
        case .radar:    return "Radar"
        case .rings:    return "Rings"
        case .reticle:  return "Optics · Reticle"
        case .aperture: return "Optics · Aperture"
        }
    }

    var shortLabel: String {
        switch self {
        case .reticle:  return "Reticle"
        case .aperture: return "Aperture"
        default:        return label
        }
    }

    static func fromBridge(_ raw: String?) -> HeyApexPillMarkKind? {
        guard let v = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !v.isEmpty else { return nil }
        if let direct = HeyApexPillMarkKind(rawValue: v) { return direct }
        switch v {
        case "swoop", "presence": return .vesper
        case "cluster", "icons", "quiet": return .orbit
        case "walle", "eve", "cozmo": return .eyes
        case "minimal": return .reticle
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

    @Published var phase: Phase = .idle
    @Published var noteStartedAt: Date?
    @Published var hovered = false
    @Published var markPickerOpen = false
    @Published var tooltip: String?
    @Published var announcement: FlowAnnouncement?
    @Published var keyLabel = "Option ⌥"
    @Published var keySymbol = "⌥"
    @Published var keyRaw = "option"
    @Published var liveTranscript = ""
    @Published var targetAppName: String? = nil
    @Published var edge: FlowPillEdge = .bottom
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

// MARK: - 12 Live 60fps Signature Marks (Vesper Fluid Torus + Full Mark Ring)

struct HeyApexVesperMarkView: View {
    var kind: HeyApexPillMarkKind = .vesper
    var animated: Bool
    var size: CGFloat = 20
    var approvalTone: Bool = false
    var isLight: Bool = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animated)) { timeline in
            Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
                let t = animated ? timeline.date.timeIntervalSinceReferenceDate : 2.4
                let fg = isLight
                    ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255)
                    : Color.white
                let fgSoft = isLight
                    ? Color(red: 63 / 255, green: 63 / 255, blue: 70 / 255)
                    : Color.white.opacity(0.76)
                switch kind {
                case .vesper:
                    Self.drawVesperFluidTorus(context: &context, size: canvasSize, t: t, approval: approvalTone, isLight: isLight)
                case .comet:
                    Self.drawComet(context: &context, size: canvasSize, t: t, fg: fg)
                case .eyes:
                    Self.drawEyes(context: &context, size: canvasSize, t: t, fg: fg)
                case .apex:
                    Self.drawApex(context: &context, size: canvasSize, t: t, fg: fg)
                case .orbit:
                    Self.drawOrbit(context: &context, size: canvasSize, t: t, fg: fg, fgSoft: fgSoft)
                case .pulse:
                    Self.drawPulse(context: &context, size: canvasSize, t: t, fg: fg)
                case .rings:
                    Self.drawRings(context: &context, size: canvasSize, t: t, fg: fg, fgSoft: fgSoft)
                case .ember:
                    Self.drawEmber(context: &context, size: canvasSize, t: t)
                case .wave:
                    Self.drawWave(context: &context, size: canvasSize, t: t, fg: fg)
                case .radar:
                    Self.drawRadar(context: &context, size: canvasSize, t: t, fg: fg)
                case .reticle:
                    Self.drawReticle(context: &context, size: canvasSize, t: t, fg: fg, fgSoft: fgSoft)
                case .aperture:
                    Self.drawAperture(context: &context, size: canvasSize, t: t, fg: fg, fgSoft: fgSoft)
                }
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func drawVesperFluidTorus(context: inout GraphicsContext, size: CGSize, t: Double, approval: Bool = false, isLight: Bool = false) {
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
        } else if isLight {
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

        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(stops: stops),
            startPoint: CGPoint(x: cx, y: cy - maxR),
            endPoint: CGPoint(x: cx, y: cy + maxR)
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

    private static func drawComet(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let center = CGPoint(x: 16 * s, y: 16 * s)
        let r = 11.5 * s
        var track = Path()
        track.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        var cTrack = context
        cTrack.opacity = 0.24
        cTrack.stroke(track, with: .color(fg), style: StrokeStyle(lineWidth: 2.0 * s))

        let baseAng = (t.truncatingRemainder(dividingBy: 3.2) / 3.2) * Double.pi * 2.0 - Double.pi * 0.5
        for i in (0...4).reversed() {
            let ang = baseAng - Double(i) * 0.24
            let dotR = (2.4 - CGFloat(i) * 0.24) * s
            let pt = CGPoint(x: center.x + CGFloat(cos(ang)) * r, y: center.y + CGFloat(sin(ang)) * r)
            var sub = context
            sub.opacity = i == 0 ? 1.0 : max(0.14, 0.72 - Double(i) * 0.15)
            sub.fill(Path(ellipseIn: CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)), with: .color(fg))
        }
    }

    private static func drawEyes(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let blinkCycle = t.truncatingRemainder(dividingBy: 4.2)
        let scaleY: CGFloat = (blinkCycle > 3.95) ? 0.16 : 1.0
        let driftX = CGFloat(sin(t * 0.9)) * 1.4 * s
        for xBase in [11.2, 20.8] {
            let w = 4.2 * s
            let h = max(1.4 * s, 9.2 * s * scaleY)
            let rect = CGRect(x: CGFloat(xBase) * s - w * 0.5 + driftX, y: 16 * s - h * 0.5, width: w, height: h)
            context.fill(Path(roundedRect: rect, cornerRadius: w * 0.5), with: .color(fg))
        }
    }

    private static func drawApex(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        var tri = Path()
        tri.move(to: CGPoint(x: 16 * s, y: 5.5 * s))
        tri.addLine(to: CGPoint(x: 26 * s, y: 24.5 * s))
        tri.addLine(to: CGPoint(x: 6 * s, y: 24.5 * s))
        tri.closeSubpath()
        var sub = context
        sub.opacity = 0.78 + 0.22 * sin(t * 2.2)
        sub.stroke(tri, with: .color(fg), style: StrokeStyle(lineWidth: 2.3 * s, lineJoin: .round))
    }

    private static func drawOrbit(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        let coreR = 3.2 * s
        context.fill(Path(ellipseIn: CGRect(x: c.x - coreR, y: c.y - coreR, width: coreR * 2, height: coreR * 2)), with: .color(fg))
        let r = 10.8 * s
        var ring = context
        ring.opacity = 0.28
        ring.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(fg), style: StrokeStyle(lineWidth: 1.6 * s))
        let ang = t * 1.9
        let sat = CGPoint(x: c.x + CGFloat(cos(ang)) * r, y: c.y + CGFloat(sin(ang)) * r)
        let satR = 2.3 * s
        context.fill(Path(ellipseIn: CGRect(x: sat.x - satR, y: sat.y - satR, width: satR * 2, height: satR * 2)), with: .color(fgSoft))
    }

    private static func drawPulse(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        let phase = (t * 0.85).truncatingRemainder(dividingBy: 1.0)
        let waveR = (4.0 + CGFloat(phase) * 10.0) * s
        var ring = context
        ring.opacity = (1.0 - phase) * 0.78
        ring.stroke(Path(ellipseIn: CGRect(x: c.x - waveR, y: c.y - waveR, width: waveR * 2, height: waveR * 2)), with: .color(fg), style: StrokeStyle(lineWidth: 1.8 * s))
        let coreR = 4.2 * s
        context.fill(Path(ellipseIn: CGRect(x: c.x - coreR, y: c.y - coreR, width: coreR * 2, height: coreR * 2)), with: .color(fg))
    }

    private static func drawRings(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        for idx in 0..<3 {
            let r = (5.0 + CGFloat(idx) * 3.4) * s
            var sub = context
            sub.opacity = 0.42 + 0.35 * sin(t * 2.0 + Double(idx) * 0.9)
            sub.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(idx == 1 ? fgSoft : fg), style: StrokeStyle(lineWidth: 1.6 * s))
        }
    }

    private static func drawEmber(context: inout GraphicsContext, size: CGSize, t: Double) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        let r = (8.8 + CGFloat(sin(t * 2.6)) * 1.4) * s
        let grad = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [
                Color(red: 1.0, green: 45 / 255, blue: 85 / 255),
                Color(red: 1.0, green: 140 / 255, blue: 0),
                Color(red: 1.0, green: 220 / 255, blue: 80 / 255)
            ]),
            startPoint: CGPoint(x: c.x - r, y: c.y + r),
            endPoint: CGPoint(x: c.x + r, y: c.y - r)
        )
        context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: grad, style: StrokeStyle(lineWidth: 2.6 * s))
    }

    private static func drawWave(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let mid = size.height * 0.5
        var p = Path()
        for i in 0...24 {
            let u = Double(i) / 24.0
            let env = sin(u * Double.pi)
            let y = mid + CGFloat(sin(u * Double.pi * 3.0 + t * 3.4) * env) * size.height * 0.30
            let pt = CGPoint(x: size.width * (0.12 + 0.76 * CGFloat(u)), y: y)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        context.stroke(p, with: .color(fg), style: StrokeStyle(lineWidth: max(1.6, size.width * 0.085), lineCap: .round))
    }

    private static func drawRadar(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        let r = 11 * s
        var outer = context
        outer.opacity = 0.30
        outer.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(fg), style: StrokeStyle(lineWidth: 1.6 * s))
        let ang = t * 2.4
        var needle = Path()
        needle.move(to: c)
        needle.addLine(to: CGPoint(x: c.x + CGFloat(cos(ang)) * r, y: c.y + CGFloat(sin(ang)) * r))
        context.stroke(needle, with: .color(fg), style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round))
    }

    private static func drawReticle(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        let r = 9.5 * s
        context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(fg), style: StrokeStyle(lineWidth: 1.7 * s))
        let dotR = (2.1 + CGFloat(sin(t * 2.5)) * 0.4) * s
        context.fill(Path(ellipseIn: CGRect(x: c.x - dotR, y: c.y - dotR, width: dotR * 2, height: dotR * 2)), with: .color(fgSoft))
    }

    private static func drawAperture(context: inout GraphicsContext, size: CGSize, t: Double, fg: Color, fgSoft: Color) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        let r = 10.5 * s
        for i in 0..<6 {
            let base = Double(i) * (Double.pi / 3.0) + t * 0.65
            var arc = Path()
            arc.addArc(center: c, radius: r, startAngle: .radians(base), endAngle: .radians(base + 0.72), clockwise: false)
            context.stroke(arc, with: .color(i % 2 == 0 ? fg : fgSoft), style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round))
        }
    }
}

// MARK: - 1:1 Vector Icons from electron/hud/pill/open-rail.js (24x24 viewBox, 1.7px stroke)

enum ElectronRailGlyph: CaseIterable {
    case sessions
    case board
    case approvals
    case dispatch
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
    @State private var pickerCloseTask: Task<Void, Never>? = nil
    let bands: FlowAudioBands
    let smoother: FlowLevelSmoother

    static let unifiedRadius: CGFloat = 9
    static let restingRadius: CGFloat = 7.5
    static let restingWidth: CGFloat = 36
    static let restingHeight: CGFloat = 26
    static let railHeight: CGFloat = 32
    static let liveHeight: CGFloat = 32
    static let symmetricWingWidth: CGFloat = 138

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
            return model.hovered ? .toolbar : .resting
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

    private var isLightGlass: Bool {
        if activeSkin == "clean" || activeSkin == "white" { return true }
        if activeSkin == "midnight" || activeSkin == "black" || activeSkin == "ember" || activeSkin == "dusk" { return false }
        return hudSync.polarity.resolvesLight(paletteIsLight: Pace.isLight)
    }

    private var isHoverOnlyHousing: Bool {
        hudSync.counts.pillFill == "hover" && look == .resting
    }

    private var isGlassDiscMode: Bool {
        hudSync.counts.pillFill == "glass" && (look == .resting || look == .toolbar)
    }

    private var primaryInk: Color {
        if activeSkin == "ember" { return .white }
        return isLightGlass
            ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255)
            : Color(red: 244 / 255, green: 245 / 255, blue: 247 / 255)
    }

    private var secondaryInk: Color {
        isLightGlass
            ? Color(red: 63 / 255, green: 63 / 255, blue: 70 / 255)
            : Color(red: 196 / 255, green: 200 / 255, blue: 208 / 255)
    }

    private var chipHoverFill: Color {
        if activeSkin == "ember" { return Color.black.opacity(0.24) }
        return isLightGlass
            ? Color.black.opacity(0.065)
            : Color.white.opacity(0.10)
    }

    private var borderLine: Color {
        if isHoverOnlyHousing || isGlassDiscMode { return .clear }
        if activeSkin == "ember" { return .clear }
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
        if isHoverOnlyHousing || isGlassDiscMode { return .clear }
        return isLightGlass ? Color.white.opacity(0.88) : Color.white.opacity(0.20)
    }

    private var cutoutRingColor: Color {
        isLightGlass
            ? Color(red: 246 / 255, green: 247 / 255, blue: 249 / 255)
            : Color(red: 13 / 255, green: 15 / 255, blue: 20 / 255)
    }

    @ViewBuilder
    private func stadiumFill(shape: CssStadiumShape) -> some View {
        if isHoverOnlyHousing || isGlassDiscMode {
            Color.clear
        } else if activeSkin == "ember" {
            shape.fill(
                LinearGradient(
                    colors: [
                        Color(red: 1.0, green: 45 / 255, blue: 85 / 255),
                        Color(red: 1.0, green: 106 / 255, blue: 0),
                        Color(red: 200 / 255, green: 1.0, blue: 0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        } else if activeSkin == "dusk" {
            ZStack {
                shape.fill(Color(red: 15 / 255, green: 15 / 255, blue: 18 / 255))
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
        } else if activeSkin == "midnight" || activeSkin == "black" {
            shape.fill(Color(red: 9 / 255, green: 9 / 255, blue: 11 / 255).opacity(0.95))
        } else if isLightGlass {
            shape.fill(Color.white.opacity(activeSkin == "clean" || activeSkin == "white" ? 0.97 : 0.94))
        } else {
            shape.fill(Color(red: 12 / 255, green: 12 / 255, blue: 15 / 255).opacity(open ? 0.94 : 0.90))
        }
    }

    var body: some View {
        let _ = themeObserver.revision
        let size = FlowPillController.size(for: model.edge)
        Group {
            switch model.edge {
            case .bottom:
                VStack(spacing: 6) {
                    Spacer(minLength: 0)
                    bubble
                    pillSurface
                }
            case .left:
                HStack(spacing: 6) {
                    pillSurface
                    bubble
                    Spacer(minLength: 0)
                }
            case .right:
                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    bubble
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
                isLight: isLightGlass,
                primaryInk: primaryInk,
                secondaryInk: secondaryInk,
                hairline: hairlineColor,
                chipHoverFill: chipHoverFill,
                onSelect: { chosen in
                    model.selectMark(chosen)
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
                    tipShape
                        .fill(
                            isLightGlass
                                ? Color.white.opacity(0.96)
                                : Color(red: 14 / 255, green: 14 / 255, blue: 18 / 255).opacity(0.94)
                        )
                        .shadow(color: .black.opacity(isLightGlass ? 0.12 : 0.36), radius: 8, y: 3)
                )
                .overlay(tipShape.strokeBorder(hairlineColor, lineWidth: 1))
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
                        color: (isHoverOnlyHousing || isGlassDiscMode)
                            ? .clear
                            : (isLightGlass
                                ? Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(open ? 0.18 : 0.13)
                                : Color.black.opacity(open ? 0.54 : 0.42)),
                        radius: open ? 14 : 9,
                        y: open ? 5 : 3
                    )
            )
            .overlay(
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
            )
            .contextMenu {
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
                Section("Animation Mark") {
                    ForEach(HeyApexPillMarkKind.allCases) { mk in
                        Button {
                            model.markKind = mk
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
                Button("See & Ask Screen (⌃⌥)") { triggerRailAction("launch:ask") }
                Button("Dictate Hands-Free") { model.dictate?() }
                Button(model.noteStartedAt == nil ? "Start Meeting Note (⌥M)" : "Stop Meeting Note") {
                    if HeyApexHost.isDesktopRunning {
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
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: look)
            .padding(model.edge == .bottom ? .bottom : (model.edge == .left ? .leading : .trailing), 4)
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
            HStack(spacing: 5) {
                ForEach([ElectronRailGlyph.meeting, .dispatch, .ask, .sessions, .settings], id: \.self) { g in
                    ElectronRailIconView(glyph: g, color: secondaryInk.opacity(0.86), size: 13.5)
                }
            }
            .padding(.horizontal, 7)
            .frame(height: Self.restingHeight)
            .contentShape(Rectangle())
            .onTapGesture {
                triggerRailAction("launch:ask")
            }
        } else {
            ZStack {
                if isGlassDiscMode {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(red: 10 / 255, green: 12 / 255, blue: 15 / 255).opacity(0.72))
                        .frame(width: 26, height: 26)
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                }
                HeyApexVesperMarkView(
                    kind: activeMark,
                    animated: false,
                    size: 18,
                    approvalTone: needsAttention,
                    isLight: isLightGlass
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
                        if HeyApexHost.isDesktopRunning {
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
                            if HeyApexHost.isDesktopRunning {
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
                if isGlassDiscMode {
                    tile
                        .fill(Color(red: 10 / 255, green: 12 / 255, blue: 15 / 255).opacity(0.74))
                        .overlay(tile.strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                } else if markHovered || model.markPickerOpen {
                    tile.fill(chipHoverFill)
                    tile.strokeBorder(hairlineColor, lineWidth: 1)
                }
                HeyApexVesperMarkView(
                    kind: mark,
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
        .onHover { inside in
            markHovered = inside
            if inside {
                pickerCloseTask?.cancel()
                pickerCloseTask = nil
                model.tooltip = nil
                if !model.markPickerOpen { model.markPickerOpen = true }
            } else {
                schedulePickerCloseIfNeeded()
            }
        }
    }

    private func railControl(
        id: String,
        glyph: ElectronRailGlyph,
        label: String,
        tip: String,
        count: Int,
        warn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredControlID == id
        let tipString = "\(label)  \(tip)"
        return Button(action: action) {
            let tile = RoundedRectangle(cornerRadius: 6, style: .continuous)
            ZStack {
                if isGlassDiscMode {
                    tile
                        .fill(Color(red: 10 / 255, green: 12 / 255, blue: 15 / 255).opacity(isHovered ? 0.78 : 0.60))
                        .overlay(tile.strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                } else {
                    tile
                        .fill(isHovered ? chipHoverFill : Color.clear)
                    tile
                        .strokeBorder(isHovered ? hairlineColor : Color.clear, lineWidth: 1)
                }
                ElectronRailIconView(
                    glyph: glyph,
                    color: (isGlassDiscMode ? Color.white : primaryInk).opacity(isHovered ? 1.0 : 0.80),
                    size: 14.5
                )
            }
            .frame(width: 24, height: 24)
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    pillBadge(count: count, warn: warn)
                        .offset(x: 2, y: -2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .onHover { inside in
            if inside {
                hoveredControlID = id
                model.tooltip = tipString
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
        if HeyApexHudSync.sendRailAction(actionId) {
            return
        }
        switch actionId {
        case "launch:ask":
            if HeyApexHost.isDesktopInstalled {
                HeyApexHost.openDesktop(deepLink: "heyapex://ask/review")
            } else {
                model.openHub?()
            }
        case "launch:screen":
            if HeyApexHost.isDesktopInstalled {
                HeyApexHost.openDesktop(deepLink: "heyapex://quick-capture")
            } else {
                model.openHub?()
            }
        case "launch:sessions", "launch:board", "launch:approvals", "launch:dispatch", "launch:meeting", "launch:settings":
            if HeyApexHost.isDesktopInstalled {
                HeyApexHost.openDesktop(deepLink: "heyapex://home")
            } else {
                model.openHub?()
            }
        default:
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
        Button { model.stopNote?() } label: {
            RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                .fill(primaryInk)
                .frame(width: 6.5, height: 6.5)
                .frame(width: 20, height: 20)
                .background(Circle().fill(chipHoverFill))
        }
        .buttonStyle(.plain)
        .help(String(localized: "notes.stop"))
    }

    @ViewBuilder private var messageContent: some View {
        Group {
            if vertical {
                VStack(spacing: 7) {
                    HeyApexVesperMarkView(kind: activeMark, animated: false, size: 15, isLight: isLightGlass)
                    Image(systemName: model.phase == .failed ? "mic.slash.fill" : "doc.on.clipboard.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(model.phase == .failed ? Pace.fail : primaryInk)
                }
                .padding(.vertical, 11)
                .frame(width: Self.liveHeight)
            } else {
                HStack(spacing: 8) {
                    HeyApexVesperMarkView(kind: activeMark, animated: false, size: 16, isLight: isLightGlass)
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
    let isLight: Bool
    let primaryInk: Color
    let secondaryInk: Color
    let hairline: Color
    let chipHoverFill: Color
    let onSelect: (HeyApexPillMarkKind) -> Void
    let onHoverChange: (Bool) -> Void
    @State private var hoveredKind: HeyApexPillMarkKind? = nil

    private let columns = [
        GridItem(.fixed(56), spacing: 5),
        GridItem(.fixed(56), spacing: 5),
        GridItem(.fixed(56), spacing: 5),
        GridItem(.fixed(56), spacing: 5)
    ]

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(spacing: 6) {
            HStack {
                Text("Animations")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(secondaryInk)
                Spacer(minLength: 8)
                Text((hoveredKind ?? selected).label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(primaryInk)
            }
            .frame(width: 239)

            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(HeyApexPillMarkKind.allCases) { item in
                    let isSelected = item == selected
                    let isHovered = item == hoveredKind
                    let cellShape = RoundedRectangle(cornerRadius: 7, style: .continuous)
                    Button {
                        onSelect(item)
                    } label: {
                        VStack(spacing: 3.5) {
                            HeyApexVesperMarkView(
                                kind: item,
                                animated: true,
                                size: 18,
                                approvalTone: false,
                                isLight: isLight
                            )
                            .frame(width: 20, height: 20)

                            Text(item.shortLabel)
                                .font(.system(size: 9, weight: isSelected ? .semibold : .medium))
                                .foregroundColor(isSelected || isHovered ? primaryInk : secondaryInk)
                                .lineLimit(1)
                        }
                        .frame(width: 56, height: 42)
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
            }
        }
        .padding(8)
        .fixedSize()
        .background(
            cardShape
                .fill(isLight ? Color.white.opacity(0.97) : Color(red: 12 / 255, green: 12 / 255, blue: 15 / 255).opacity(0.96))
                .shadow(color: .black.opacity(isLight ? 0.16 : 0.52), radius: 16, y: 6)
        )
        .overlay(cardShape.strokeBorder(hairline, lineWidth: 1))
        .onHover { inside in
            onHoverChange(inside)
        }
    }
}

// MARK: - Window Controller & Active Slot Handoff

@MainActor
final class FlowPillController {
    static let horizontalSize = NSSize(width: 560, height: 240)
    static let verticalSize   = NSSize(width: 360, height: 420)

    static func size(for edge: FlowPillEdge) -> NSSize {
        edge == .bottom ? horizontalSize : verticalSize
    }

    let model = FlowPillModel()
    private let bands: FlowAudioBands
    private let smoother = FlowLevelSmoother()
    private var panel: NSPanel?
    private var mouseMonitors: [Any] = []
    private var screenObserver: NSObjectProtocol?
    private var polarityCancellable: AnyCancellable?
    private var countsCancellable: AnyCancellable?
    private var restTask: Task<Void, Never>?
    private var announceTask: Task<Void, Never>?
    private var unhoverTask: Task<Void, Never>?
    private var dictationOn = false

    private var size: NSSize { Self.size(for: model.edge) }

    init(bands: FlowAudioBands) {
        self.bands = bands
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
                }
            }
    }

    var shouldOwnSlot: Bool {
        guard !HeyApexHost.managesBottomPill else { return false }
        return dictationOn || model.noteStartedAt != nil || model.announcement != nil
    }

    var shouldShowPanel: Bool {
        guard shouldOwnSlot else { return false }
        if model.phase != .idle { return true }
        if HeyApexHost.isDesktopRunning && HeyApexHudSync.shared.counts.electronSceneActive {
            return false
        }
        return true
    }

    func syncActiveMarker() {
        HeyApexHudSync.writeActiveMarker(
            visible: shouldOwnSlot,
            edge: model.edge,
            key: FlowKey(rawValue: model.keyRaw) ?? .option,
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
        guard edge != model.edge || panel == nil else { return }
        model.edge = edge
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
        } else {
            panel?.orderOut(nil)
            stopWatchingMouse()
            model.hovered = false
            model.markPickerOpen = false
            model.tooltip = nil
            if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
            screenObserver = nil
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
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMouse() }
        }) { mouseMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { [weak self] event in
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
        } else if model.hovered {
            length = 328
            thickness = 44
        } else {
            length = HeyApexHudSync.shared.counts.restStyle == "icons" ? 114 : 52
            thickness = 36
        }

        switch model.edge {
        case .bottom:
            var rects = [NSRect(x: frame.midX - length / 2, y: frame.minY, width: length, height: thickness)]
            if model.markPickerOpen {
                rects.append(NSRect(x: frame.midX - 142, y: frame.minY + 30, width: 284, height: 205))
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
                let pickerX = left ? frame.minX + thickness - 4 : frame.maxX - thickness - 276
                rects.append(NSRect(x: pickerX, y: frame.midY - 102, width: 280, height: 204))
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
        let view = NSHostingView(rootView: FlowPillView(model: model, bands: bands, smoother: smoother))
        view.frame = NSRect(origin: .zero, size: size)
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.contentView = view
        panel = p
    }

    private func place(_ panel: NSPanel, onMouseScreen: Bool) {
        let mouse = NSEvent.mouseLocation
        let screen = onMouseScreen
            ? (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)
            : (panel.screen ?? NSScreen.main)
        guard let area = screen?.visibleFrame else { return }
        let size = self.size
        switch model.edge {
        case .bottom:
            panel.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.minY + 2))
        case .left:
            panel.setFrameOrigin(NSPoint(x: area.minX + 4, y: area.midY - size.height / 2))
        case .right:
            panel.setFrameOrigin(NSPoint(x: area.maxX - size.width - 4, y: area.midY - size.height / 2))
        }
    }
}
#endif
