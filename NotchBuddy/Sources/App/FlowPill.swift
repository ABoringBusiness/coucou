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
    case orbit
    case pulse
    case rings

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vesper: return "Vesper"
        case .comet:  return "Comet"
        case .eyes:   return "Eyes"
        case .apex:   return "Apex"
        case .orbit:  return "Orbit"
        case .pulse:  return "Pulse"
        case .rings:  return "Rings"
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
    @Published var tooltip: String?
    @Published var announcement: FlowAnnouncement?
    @Published var keyLabel = ""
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
        markKind = markKind.next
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

// MARK: - Native Backdrop Blur (Matches Electron backdrop-filter: blur(26px) saturate(180%))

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
        v.layer?.cornerRadius = cornerRadius
        v.layer?.cornerCurve = .continuous
        v.layer?.masksToBounds = true
        let r = min(cornerRadius, max(1, min(v.bounds.width, v.bounds.height) * 0.5))
        if v.bounds.width > 2, v.bounds.height > 2 {
            v.maskImage = Self.capsuleMaskImage(size: v.bounds.size, radius: r)
        }
    }

    static func capsuleMaskImage(size: NSSize, radius: CGFloat) -> NSImage {
        let img = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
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
        maskImage = HeyApexGlassBackdrop.capsuleMaskImage(size: bounds.size, radius: r)
    }
}

// MARK: - 1:1 Port of electron/hud/pill/vesper-canvas.js + shared/marks.js

struct HeyApexVesperMarkView: View {
    var kind: HeyApexPillMarkKind = .vesper
    var animated: Bool
    var size: CGFloat = 16
    var approvalTone: Bool = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animated)) { timeline in
            Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
                let t = animated ? timeline.date.timeIntervalSinceReferenceDate : 2.4
                switch kind {
                case .vesper:
                    Self.drawVesperFluidTorus(context: &context, size: canvasSize, t: t)
                case .comet:
                    Self.drawComet(context: &context, size: canvasSize, t: t)
                case .eyes:
                    Self.drawEyes(context: &context, size: canvasSize, t: t)
                case .apex:
                    Self.drawApex(context: &context, size: canvasSize, t: t)
                case .orbit:
                    Self.drawOrbit(context: &context, size: canvasSize, t: t)
                case .pulse:
                    Self.drawPulse(context: &context, size: canvasSize, t: t)
                case .rings:
                    Self.drawRings(context: &context, size: canvasSize, t: t)
                }
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Exact 5-ring harmonic fluid torus from `electron/hud/pill/vesper-canvas.js`.
    static func drawVesperFluidTorus(context: inout GraphicsContext, size: CGSize, t: Double) {
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        let maxR = min(size.width, size.height) * 0.45
        guard maxR > 1 else { return }

        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(stops: [
                .init(color: Color(red: 20 / 255, green: 241 / 255, blue: 120 / 255).opacity(0.95), location: 0.0),
                .init(color: Color(red: 34 / 255, green: 230 / 255, blue: 255 / 255).opacity(0.92), location: 0.52),
                .init(color: Color(red: 79 / 255, green: 70 / 255, blue: 229 / 255).opacity(0.95), location: 1.0)
            ]),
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
            sub.opacity = 0.36 + sin(frac * Double.pi) * 0.54
            sub.stroke(path, with: shading, style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
        }
    }

    private static let emerald = Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)

    private static func drawComet(context: inout GraphicsContext, size: CGSize, t: Double) {
        let s = size.width / 32.0
        let center = CGPoint(x: 16 * s, y: 16 * s)
        let r = 11.5 * s
        var track = Path()
        track.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        var cTrack = context
        cTrack.opacity = 0.24
        cTrack.stroke(track, with: .color(emerald), style: StrokeStyle(lineWidth: 2.0 * s))

        let baseAng = (t.truncatingRemainder(dividingBy: 3.6) / 3.6) * Double.pi * 2.0 - Double.pi * 0.5
        for i in (0...4).reversed() {
            let ang = baseAng - Double(i) * 0.24
            let dotR = (2.4 - CGFloat(i) * 0.24) * s
            let pt = CGPoint(x: center.x + CGFloat(cos(ang)) * r, y: center.y + CGFloat(sin(ang)) * r)
            var sub = context
            sub.opacity = i == 0 ? 1.0 : max(0.14, 0.72 - Double(i) * 0.15)
            sub.fill(Path(ellipseIn: CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)), with: .color(emerald))
        }
    }

    private static func drawEyes(context: inout GraphicsContext, size: CGSize, t: Double) {
        let s = size.width / 32.0
        let dx = CGFloat(sin(t * 1.3)) * 1.4 * s
        for cx in [10.0 * s, 22.0 * s] {
            let cy = 16.0 * s
            let outer = CGRect(x: cx - 5.2 * s, y: cy - 5.2 * s, width: 10.4 * s, height: 10.4 * s)
            context.stroke(Path(ellipseIn: outer), with: .color(emerald), style: StrokeStyle(lineWidth: 2.0 * s))
            let pupil = CGRect(x: cx + dx - 1.9 * s, y: cy - 1.9 * s, width: 3.8 * s, height: 3.8 * s)
            context.fill(Path(ellipseIn: pupil), with: .color(emerald))
        }
    }

    private static func drawApex(context: inout GraphicsContext, size: CGSize, t: Double) {
        let s = size.width / 32.0
        var tri = Path()
        tri.move(to: CGPoint(x: 6 * s, y: 25.5 * s))
        tri.addLine(to: CGPoint(x: 16 * s, y: 6.5 * s))
        tri.addLine(to: CGPoint(x: 26 * s, y: 25.5 * s))
        var bar = Path()
        bar.move(to: CGPoint(x: 10.6 * s, y: 20.5 * s))
        bar.addLine(to: CGPoint(x: 21.4 * s, y: 20.5 * s))
        let pulse = 0.82 + 0.18 * sin(t * 2.2)
        var sub = context
        sub.opacity = pulse
        sub.stroke(tri, with: .color(emerald), style: StrokeStyle(lineWidth: 2.3 * s, lineCap: .round, lineJoin: .round))
        sub.stroke(bar, with: .color(emerald), style: StrokeStyle(lineWidth: 2.1 * s, lineCap: .round))
    }

    private static func drawOrbit(context: inout GraphicsContext, size: CGSize, t: Double) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        for (tilt, speed) in [(0.45, 1.4), (-0.65, -1.9)] {
            var sub = context
            sub.translateBy(x: c.x, y: c.y)
            sub.rotate(by: .radians(tilt + t * speed * 0.35))
            let rect = CGRect(x: -12 * s, y: -4.6 * s, width: 24 * s, height: 9.2 * s)
            var ringSub = sub
            ringSub.opacity = 0.36
            ringSub.stroke(Path(ellipseIn: rect), with: .color(emerald), style: StrokeStyle(lineWidth: 1.8 * s))
            let ang = t * speed
            let px = CGFloat(cos(ang)) * 12 * s
            let py = CGFloat(sin(ang)) * 4.6 * s
            sub.fill(Path(ellipseIn: CGRect(x: px - 2.1 * s, y: py - 2.1 * s, width: 4.2 * s, height: 4.2 * s)), with: .color(emerald))
        }
        context.fill(Path(ellipseIn: CGRect(x: c.x - 2.2 * s, y: c.y - 2.2 * s, width: 4.4 * s, height: 4.4 * s)), with: .color(emerald))
    }

    private static func drawPulse(context: inout GraphicsContext, size: CGSize, t: Double) {
        let s = size.width / 32.0
        var ecg = Path()
        ecg.move(to: CGPoint(x: 3 * s, y: 16 * s))
        ecg.addLine(to: CGPoint(x: 9.5 * s, y: 16 * s))
        ecg.addLine(to: CGPoint(x: 12.5 * s, y: 8.5 * s))
        ecg.addLine(to: CGPoint(x: 16.5 * s, y: 23.5 * s))
        ecg.addLine(to: CGPoint(x: 19.5 * s, y: 16 * s))
        ecg.addLine(to: CGPoint(x: 29 * s, y: 16 * s))
        context.stroke(ecg, with: .color(emerald), style: StrokeStyle(lineWidth: 2.2 * s, lineCap: .round, lineJoin: .round))
    }

    private static func drawRings(context: inout GraphicsContext, size: CGSize, t: Double) {
        let s = size.width / 32.0
        let c = CGPoint(x: 16 * s, y: 16 * s)
        for i in 0..<3 {
            let phase = ((t * 0.45) + Double(i) * 0.33).truncatingRemainder(dividingBy: 1.0)
            let r = CGFloat(0.22 + phase * 0.88) * 12 * s
            var sub = context
            sub.opacity = (1.0 - phase) * 0.85
            sub.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(emerald), style: StrokeStyle(lineWidth: 1.9 * s))
        }
        context.fill(Path(ellipseIn: CGRect(x: c.x - 2.1 * s, y: c.y - 2.1 * s, width: 4.2 * s, height: 4.2 * s)), with: .color(emerald))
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
    var size: CGFloat = 13

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 24.0
            let stroke = StrokeStyle(lineWidth: 1.7 * s, lineCap: .round, lineJoin: .round)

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
                let ring = CGRect(x: 4 * s, y: 4 * s, width: 16 * s, height: 16 * s)
                context.stroke(Path(ellipseIn: ring), with: .color(color), style: stroke)
                let core = CGRect(x: 8.8 * s, y: 8.8 * s, width: 6.4 * s, height: 6.4 * s)
                context.fill(Path(ellipseIn: core), with: .color(color))

            case .screen:
                let display = CGRect(x: 3 * s, y: 5 * s, width: 18 * s, height: 13 * s)
                context.stroke(Path(roundedRect: display, cornerRadius: 2.5 * s), with: .color(color), style: stroke)
                var base = Path()
                base.move(to: CGPoint(x: 8 * s, y: 21 * s))
                base.addLine(to: CGPoint(x: 16 * s, y: 21 * s))
                context.stroke(base, with: .color(color), style: stroke)

            case .settings:
                let core = CGRect(x: 9 * s, y: 9 * s, width: 6 * s, height: 6 * s)
                context.stroke(Path(ellipseIn: core), with: .color(color), style: stroke)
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

// MARK: - Sub-Pixel Laser-Silk Wave (Shared with Studio Telemetry Blade)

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
                let threads: [(freq: Double, speed: Double, amp: Double, alpha: Double, color: Color, lw: CGFloat)] = [
                    (2.2, 4.4, 0.38, 0.38, Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255), 1.15),
                    (3.1, -3.6, 0.42, 0.64, Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255), 1.25),
                    (1.8, 5.8, 0.46, 0.96, isLight ? Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255) : Color.white, 1.35)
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

// MARK: - 1:1 Port of electron/hud/pill/scene-dictate.js Acoustic Bars

struct ElectronDictateBarsView: View {
    let bands: FlowAudioBands
    let smoother: FlowLevelSmoother
    let thinking: Bool
    let isLight: Bool
    var width: CGFloat = 56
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
                        .init(color: Color(red: 11 / 255, green: 138 / 255, blue: 82 / 255), location: 0.0),
                        .init(color: Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255), location: 1.0)
                    ] : [
                        .init(color: Color(red: 92 / 255, green: 242 / 255, blue: 166 / 255), location: 0.0),
                        .init(color: Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255), location: 0.55),
                        .init(color: Color(red: 34 / 255, green: 230 / 255, blue: 255 / 255), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: 0, y: mid),
                    endPoint: CGPoint(x: size.width, y: mid)
                )

                var mainPath = Path()
                for offset in (-maxPairs)...maxPairs {
                    let absOff = abs(offset)
                    let uDist = maxPairs > 0 ? Double(absOff) / Double(maxPairs) : 0
                    let env = 0.26 + 0.74 * pow(cos(uDist * Double.pi * 0.46), 1.3)
                    let bandIdx = min(max(0, levels.count - 1), Int(round((Double(offset + maxPairs) / Double(max(1, maxPairs * 2))) * Double(max(1, levels.count - 1)))))
                    let raw = levels[safe: bandIdx] ?? 0
                    let formant = 0.68 + 0.32 * cos(Double(absOff) * 0.68 - t * 8.4)
                    let s = min(1.0, raw * formant * env)
                    let h = s < 0.008 ? CGFloat(2.2) : max(2.2, min(size.height - 2.5, CGFloat(2.2 + s * Double(size.height - 4.2))))
                    let x = cx + CGFloat(offset) * pitch
                    mainPath.move(to: CGPoint(x: x, y: mid - h * 0.5))
                    mainPath.addLine(to: CGPoint(x: x, y: mid + h * 0.5))
                }

                var glow = context
                glow.opacity = thinking ? 0.12 : 0.16
                glow.stroke(mainPath, with: shading, style: StrokeStyle(lineWidth: 3.6, lineCap: .round))

                var core = context
                core.opacity = thinking ? 0.36 : 0.96
                core.stroke(mainPath, with: shading, style: StrokeStyle(lineWidth: 2.35, lineCap: .round))
            }
        }
        .frame(width: width, height: height)
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.07),
                    .init(color: .black, location: 0.93),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .allowsHitTesting(false)
    }
}

// MARK: - 1:1 Native Port of Electron Bottom Pill (Zero Clipping, Exact Open-Rail & Dictation)

struct FlowPillView: View {
    @ObservedObject var model: FlowPillModel
    @ObservedObject private var themeObserver = PaceThemeObserver.shared
    @ObservedObject private var hudSync = HeyApexHudSync.shared
    @State private var hoveredControlID: String? = nil
    @State private var markHovered: Bool = false
    let bands: FlowAudioBands
    let smoother: FlowLevelSmoother

    /// Single unified 22pt continuous stadium radius (`renderer.js:radiusFor() -> 22`).
    static let unifiedRadius: CGFloat = 22
    static let restingLength: CGFloat = 40
    static let restingThickness: CGFloat = 22
    static let railThickness: CGFloat = 26
    static let liveThickness: CGFloat = 34
    static let liveMinWidth: CGFloat = 120
    static let liveMaxWidth: CGFloat = 360

    /// Symmetrical wing width (`renderer.js:237` — keeps `.rail-mark` pinned dead-center at 50%).
    static let railWingLength: CGFloat = 120
    static let railHorizontalLength: CGFloat = railWingLength * 2 + 22 + 12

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
    private var isLightGlass: Bool {
        hudSync.polarity.resolvesLight(paletteIsLight: Pace.isLight)
    }

    /// Matches `pill.css:974-998` exact smoked translucent glass & clean light glass.
    private var glassTint: Color {
        if isLightGlass {
            return Color.white.opacity(0.74)
        }
        switch look {
        case .resting:
            return Color(red: 14 / 255, green: 16 / 255, blue: 22 / 255).opacity(0.56)
        case .toolbar:
            return Color(red: 14 / 255, green: 16 / 255, blue: 22 / 255).opacity(0.60)
        case .live, .handsFree, .note, .message:
            return Color(red: 14 / 255, green: 16 / 255, blue: 22 / 255).opacity(0.64)
        }
    }

    private var cutoutRingColor: Color {
        isLightGlass
            ? Color(red: 245 / 255, green: 246 / 255, blue: 248 / 255)
            : Color(red: 14 / 255, green: 16 / 255, blue: 22 / 255)
    }

    private var primaryInk: Color {
        isLightGlass ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255) : Color(red: 244 / 255, green: 244 / 255, blue: 246 / 255)
    }

    private var secondaryInk: Color {
        isLightGlass ? Color(red: 63 / 255, green: 63 / 255, blue: 70 / 255) : Color(red: 200 / 255, green: 200 / 255, blue: 208 / 255)
    }

    private var chipHoverFill: Color {
        isLightGlass ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255).opacity(0.06) : Color.white.opacity(0.09)
    }

    private var outerRingColor: Color {
        isLightGlass ? Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(0.11) : Color.white.opacity(0.13)
    }

    private var hairlineColor: Color {
        isLightGlass ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255).opacity(0.10) : Color.white.opacity(0.12)
    }

    private var specularTopColor: Color {
        isLightGlass ? Color.white.opacity(0.86) : Color.white.opacity(0.20)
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
                    capsule
                }
            case .left:
                HStack(spacing: 6) {
                    capsule
                    bubble
                    Spacer(minLength: 0)
                }
            case .right:
                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    bubble
                    capsule
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: model.announcement)
        .animation(.easeOut(duration: 0.14), value: model.tooltip)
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
                hairline: outerRingColor,
                act: { model.announcementAction?() },
                dismiss: { model.dismissAnnouncement?() }
            )
            .transition(.scale(scale: 0.92, anchor: bubbleAnchor).combined(with: .opacity))
        } else if let text = model.tooltip ?? (vertical ? messageText : nil) {
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(primaryInk)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(
                    ZStack {
                        HeyApexGlassBackdrop(isLight: isLightGlass, cornerRadius: Self.unifiedRadius)
                        RoundedRectangle(cornerRadius: Self.unifiedRadius, style: .continuous)
                            .fill(glassTint)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Self.unifiedRadius, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Self.unifiedRadius, style: .continuous)
                        .strokeBorder(outerRingColor, lineWidth: 1)
                )
                .shadow(color: .black.opacity(isLightGlass ? 0.12 : 0.38), radius: 9, y: 3)
                .fixedSize()
                .transition(.scale(scale: 0.94, anchor: bubbleAnchor).combined(with: .opacity))
        }
    }

    static func liveDictationWidth(transcript: String, handsFree: Bool) -> CGFloat {
        let clean = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseMin: CGFloat = handsFree ? 148 : liveMinWidth
        let baseMax: CGFloat = handsFree ? 380 : liveMaxWidth
        guard !clean.isEmpty else { return baseMin }
        let displaySlice = String(clean.suffix(44))
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let textW = ceil((displaySlice as NSString).size(withAttributes: [.font: font]).width)
        let chrome: CGFloat = handsFree ? 144 : 132
        return min(baseMax, max(baseMin, textW + chrome))
    }

    // MARK: - Self-Sizing Capsule (Structural Anti-Clipping: Background Hugs Content)

    private var capsule: some View {
        let shape = RoundedRectangle(cornerRadius: Self.unifiedRadius, style: .continuous)
        return capsuleContent
            .fixedSize()
            .background(
                ZStack {
                    HeyApexGlassBackdrop(isLight: isLightGlass, cornerRadius: Self.unifiedRadius)
                    shape.fill(glassTint)
                }
                .clipShape(RoundedRectangle(cornerRadius: Self.unifiedRadius, style: .continuous))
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
                    shape.strokeBorder(outerRingColor, lineWidth: 1.0)
                }
                .allowsHitTesting(false)
            )
            .shadow(
                color: isLightGlass
                    ? Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(0.18)
                    : Color.black.opacity(0.52),
                radius: 13,
                y: 4
            )
            .contextMenu {
                Section("Bottom Pill Glass") {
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
                Section("Resting Mark") {
                    ForEach(HeyApexPillMarkKind.allCases) { mk in
                        Button {
                            model.markKind = mk
                        } label: {
                            if model.markKind == mk {
                                Label(mk.label, systemImage: "checkmark")
                            } else {
                                Text(mk.label)
                            }
                        }
                    }
                }
                Divider()
                Button("Dictate Hands-Free") { model.dictate?() }
                Button(model.noteStartedAt == nil ? "Start Meeting Note" : "Stop Meeting Note") { model.toggleNote?() }
                Button("Screen Capture") { triggerRailAction("launch:screen") }
                Divider()
                Button("Open HeyApex Studio…") { model.openHub?() }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.85), value: look)
            .padding(model.edge == .bottom ? .bottom : (model.edge == .left ? .leading : .trailing), 4)
    }

    @ViewBuilder private var capsuleContent: some View {
        switch look {
        case .resting:
            restingFace
        case .toolbar:
            electronOpenRail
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

    // MARK: - 1. Resting Capsule (Exact 40x22pt, Center Vesper Mark + Corner Badge)

    private var restingFace: some View {
        let approvalsCount = max(hudSync.counts.approvals, AppState.shared.pendingApproval != nil ? 1 : 0)
        let sessionsCount = max(hudSync.counts.sessions, AppState.shared.tasks.count)
        let restCount = approvalsCount > 0 ? approvalsCount : max(hudSync.counts.restCount, sessionsCount)
        let needsAttention = hudSync.counts.restNeedsAttention || AppState.shared.pendingApproval != nil
        return ZStack {
            HeyApexVesperMarkView(
                kind: model.markKind,
                animated: false,
                size: 15,
                approvalTone: needsAttention
            )
        }
        .frame(
            width: vertical ? Self.restingThickness : Self.restingLength,
            height: vertical ? Self.restingLength : Self.restingThickness
        )
        .overlay(alignment: .topTrailing) {
            if restCount > 0 {
                pillBadge(count: restCount, warn: needsAttention)
                    .offset(x: -2.5, y: 1.5)
            }
        }
    }

    // MARK: - 2. Open Hover Rail (1:1 Port of electron/hud/pill/open-rail.js + pill.css:1063-1120)

    private var electronOpenRail: some View {
        let sessionsCount = max(hudSync.counts.sessions, AppState.shared.tasks.count)
        let boardCount = hudSync.counts.board
        let approvalsCount = max(hudSync.counts.approvals, AppState.shared.pendingApproval != nil ? 1 : 0)
        let restCount = approvalsCount > 0 ? approvalsCount : max(hudSync.counts.restCount, sessionsCount)
        let restWarn = hudSync.counts.restNeedsAttention || approvalsCount > 0

        return Group {
            if vertical {
                VStack(spacing: 0) {
                    VStack(spacing: 4) {
                        railControl(id: "sessions", glyph: .sessions, label: "Sessions", tip: "⌥S", count: sessionsCount, warn: false) {
                            triggerRailAction("launch:sessions")
                        }
                        railControl(id: "board", glyph: .board, label: "Board", tip: "⌥B", count: boardCount, warn: false) {
                            triggerRailAction("launch:board")
                        }
                        railControl(id: "approvals", glyph: .approvals, label: "Approvals", tip: "⌥A", count: approvalsCount, warn: true) {
                            NotificationCenter.default.post(name: .hookReveal, object: nil)
                            triggerRailAction("launch:approvals")
                        }
                        railControl(id: "dispatch", glyph: .dispatch, label: "Dispatch agent", tip: "⌥D", count: 0, warn: false) {
                            triggerRailAction("launch:dispatch")
                        }
                        railSeparator(verticalBar: false)
                    }
                    .frame(height: Self.railWingLength, alignment: .bottom)

                    centerMarkButton(restCount: restCount, warn: restWarn)
                        .padding(.vertical, 2)

                    VStack(spacing: 2) {
                        railSeparator(verticalBar: false)
                        railControl(id: "dictate", glyph: .dictate, label: "Dictate", tip: "\(model.keySymbol)Space", count: 0, warn: false) {
                            model.dictate?()
                        }
                        railControl(id: "ask", glyph: .ask, label: "Ask", tip: "⌘⇧A", count: 0, warn: false) {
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
                            model.openHub?()
                        }
                    }
                    .frame(height: Self.railWingLength, alignment: .top)
                }
                .padding(.vertical, 6)
                .frame(width: Self.railThickness)
            } else {
                HStack(spacing: 0) {
                    // Left Wing: HeySaga ("over there") — 6pt gap balances 4 items against right wing's 5 items
                    HStack(spacing: 6) {
                        railControl(id: "sessions", glyph: .sessions, label: "Sessions", tip: "⌥S", count: sessionsCount, warn: false) {
                            triggerRailAction("launch:sessions")
                        }
                        railControl(id: "board", glyph: .board, label: "Board", tip: "⌥B", count: boardCount, warn: false) {
                            triggerRailAction("launch:board")
                        }
                        railControl(id: "approvals", glyph: .approvals, label: "Approvals", tip: "⌥A", count: approvalsCount, warn: true) {
                            NotificationCenter.default.post(name: .hookReveal, object: nil)
                            triggerRailAction("launch:approvals")
                        }
                        railControl(id: "dispatch", glyph: .dispatch, label: "Dispatch agent", tip: "⌥D", count: 0, warn: false) {
                            triggerRailAction("launch:dispatch")
                        }
                        railSeparator(verticalBar: true)
                    }
                    .frame(width: Self.railWingLength, alignment: .trailing)

                    // Center Mark: Vesper / Mark Ring ("us") — pinned dead-center at 50%
                    centerMarkButton(restCount: restCount, warn: restWarn)
                        .padding(.horizontal, 2)

                    // Right Wing: This Machine ("right here")
                    HStack(spacing: 2) {
                        railSeparator(verticalBar: true)
                        railControl(id: "dictate", glyph: .dictate, label: "Dictate", tip: "\(model.keySymbol)Space", count: 0, warn: false) {
                            model.dictate?()
                        }
                        railControl(id: "ask", glyph: .ask, label: "Ask", tip: "⌘⇧A", count: 0, warn: false) {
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
                            model.openHub?()
                        }
                    }
                    .frame(width: Self.railWingLength, alignment: .leading)
                }
                .padding(.horizontal, 6)
                .frame(height: Self.railThickness)
            }
        }
    }

    private func railSeparator(verticalBar: Bool) -> some View {
        Rectangle()
            .fill(hairlineColor)
            .frame(width: verticalBar ? 1 : 15, height: verticalBar ? 15 : 1)
            .padding(verticalBar ? .horizontal : .vertical, 2)
    }

    private func centerMarkButton(restCount: Int, warn: Bool) -> some View {
        let tipText: String = {
            let base = "Animation: \(model.markKind.label) · \(model.markKind.next.label) next"
            if let headline = hudSync.counts.orcaHeadline, !headline.isEmpty {
                return "\(headline)  ·  \(base)"
            }
            return base
        }()

        return Button {
            model.cycleMark()
            model.tooltip = "Animation: \(model.markKind.label)"
        } label: {
            ZStack {
                HeyApexVesperMarkView(
                    kind: model.markKind,
                    animated: true,
                    size: 16,
                    approvalTone: warn
                )
                .scaleEffect(markHovered ? 1.09 : 1.0)
                .animation(.easeOut(duration: 0.14), value: markHovered)
            }
            .frame(width: 22, height: 22)
            .overlay(alignment: .topTrailing) {
                if restCount > 0 {
                    pillBadge(count: restCount, warn: warn)
                        .offset(x: 2, y: -1)
                }
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            markHovered = inside
            if inside {
                model.tooltip = tipText
            } else if model.tooltip == tipText || (model.tooltip?.hasPrefix("Animation:") == true) {
                model.tooltip = nil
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
            ZStack {
                Circle()
                    .fill(isHovered ? chipHoverFill : Color.clear)
                Circle()
                    .strokeBorder(isHovered ? hairlineColor : Color.clear, lineWidth: 1)
                ElectronRailIconView(
                    glyph: glyph,
                    color: primaryInk.opacity(isHovered ? 1.0 : 0.78),
                    size: 13
                )
            }
            .frame(width: 21, height: 21)
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    pillBadge(count: count, warn: warn)
                        .offset(x: 2, y: -2)
                }
            }
            .contentShape(Circle())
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
            : Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
        let fg = warn
            ? Color(red: 26 / 255, green: 15 / 255, blue: 0 / 255)
            : Color(red: 4 / 255, green: 21 / 255, blue: 12 / 255)
        return Text(count > 9 ? "9+" : "\(count)")
            .font(.system(size: 8.5, weight: .heavy).monospacedDigit())
            .foregroundColor(fg)
            .padding(.horizontal, 3)
            .frame(minWidth: 12.5, minHeight: 12.5)
            .background(Capsule().fill(bg))
            .overlay(
                Capsule()
                    .stroke(cutoutRingColor, lineWidth: 1.5)
            )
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
        case "launch:sessions", "launch:board", "launch:approvals", "launch:dispatch", "launch:meeting":
            if HeyApexHost.isDesktopInstalled {
                HeyApexHost.openDesktop(deepLink: "heyapex://home")
            } else {
                model.openHub?()
            }
        default:
            model.openHub?()
        }
    }

    // MARK: - 3. Live Dictation (1:1 Port of electron/hud/pill/scene-dictate.js + Symmetrical Flanking Waves)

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
            .frame(width: Self.liveThickness)
        } else {
            HStack(spacing: 8) {
                recordingDot
                ElectronDictateBarsView(
                    bands: bands,
                    smoother: smoother,
                    thinking: model.phase == .thinking,
                    isLight: isLightGlass,
                    width: hasWords ? 36 : 58,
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
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(primaryInk)
                        .lineLimit(1)
                }
                if model.phase != .thinking {
                    keycapBadge
                }
            }
            .padding(.horizontal, 11)
            .frame(height: Self.liveThickness)
        }
    }

    @ViewBuilder private var handsFreeDictationContent: some View {
        let trimmed = model.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasWords = !trimmed.isEmpty
        if vertical {
            VStack(spacing: 7) {
                compactCircleAction(symbol: "xmark", filled: false) { model.cancelDictation?() }
                ElectronDictateBarsView(
                    bands: bands,
                    smoother: smoother,
                    thinking: model.phase == .thinking,
                    isLight: isLightGlass,
                    width: 20,
                    height: 40
                )
                compactCircleAction(symbol: "checkmark", filled: true) { model.finishDictation?() }
            }
            .padding(.vertical, 9)
            .frame(width: Self.liveThickness)
        } else {
            HStack(spacing: 8) {
                compactCircleAction(symbol: "xmark", filled: false) { model.cancelDictation?() }
                recordingDot
                ElectronDictateBarsView(
                    bands: bands,
                    smoother: smoother,
                    thinking: model.phase == .thinking,
                    isLight: isLightGlass,
                    width: hasWords ? 34 : 52,
                    height: 18
                )
                if hasWords {
                    liveWordsLabel(trimmed: trimmed)
                    ElectronDictateBarsView(
                        bands: bands,
                        smoother: smoother,
                        thinking: model.phase == .thinking,
                        isLight: isLightGlass,
                        width: 34,
                        height: 18
                    )
                }
                compactCircleAction(symbol: "checkmark", filled: true) { model.finishDictation?() }
            }
            .padding(.horizontal, 8)
            .frame(height: Self.liveThickness)
        }
    }

    private var recordingDot: some View {
        let color = model.phase == .thinking
            ? Color(red: 167 / 255, green: 124 / 255, blue: 255 / 255)
            : Color(red: 255 / 255, green: 45 / 255, blue: 67 / 255)
        return Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .shadow(color: model.phase == .thinking ? color.opacity(0.55) : .clear, radius: 4)
    }

    private var keycapBadge: some View {
        Text(model.keySymbol)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(primaryInk)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(chipHoverFill))
    }

    private func liveWordsLabel(trimmed: String) -> some View {
        Text(String(trimmed.suffix(44)))
            .font(.system(size: 12, weight: .medium))
            .tracking(-0.06)
            .foregroundColor(primaryInk)
            .lineLimit(1)
            .truncationMode(.head)
            .frame(maxWidth: 200)
            .contentTransition(.interpolate)
            .animation(.easeOut(duration: 0.16), value: trimmed)
    }

    private func compactCircleAction(symbol: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundColor(filled ? Color(red: 4 / 255, green: 21 / 255, blue: 12 / 255) : primaryInk)
                .frame(width: 21, height: 21)
                .background(
                    Circle().fill(
                        filled
                            ? Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
                            : chipHoverFill
                    )
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Meeting Note & Status States

    @ViewBuilder private var noteContent: some View {
        if let start = model.noteStartedAt {
            Group {
                if vertical {
                    VStack(spacing: 6) {
                        notePieces(start: start)
                    }
                    .padding(.vertical, 10)
                    .frame(width: Self.liveThickness)
                } else {
                    HStack(spacing: 8) {
                        notePieces(start: start)
                    }
                    .padding(.horizontal, 11)
                    .frame(height: Self.liveThickness)
                }
            }
        }
    }

    @ViewBuilder private func notePieces(start: Date) -> some View {
        Circle()
            .fill(Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255))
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
                    HeyApexVesperMarkView(kind: model.markKind, animated: false, size: 14)
                    Image(systemName: model.phase == .failed ? "mic.slash.fill" : "doc.on.clipboard.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(model.phase == .failed ? Pace.fail : primaryInk)
                }
                .padding(.vertical, 11)
                .frame(width: Self.liveThickness)
            } else {
                HStack(spacing: 8) {
                    HeyApexVesperMarkView(kind: model.markKind, animated: false, size: 15)
                    Text(messageText ?? "")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(model.phase == .failed ? Pace.fail : primaryInk)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(height: Self.liveThickness)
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
        let shape = RoundedRectangle(cornerRadius: FlowPillView.unifiedRadius, style: .continuous)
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
                        .foregroundColor(isLight ? .white : Color(red: 14 / 255, green: 16 / 255, blue: 22 / 255))
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background(Capsule().fill(isLight ? Color(red: 17 / 255, green: 17 / 255, blue: 19 / 255) : .white))
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(secondaryInk)
                    .frame(width: 19, height: 19)
                    .background(Circle().fill(isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "flow.ann.dismiss"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 9)
        .padding(.vertical, 8)
        .background(
            ZStack {
                HeyApexGlassBackdrop(isLight: isLight, cornerRadius: FlowPillView.unifiedRadius)
                shape.fill(isLight ? Color.white.opacity(0.76) : Color(red: 14 / 255, green: 16 / 255, blue: 22 / 255).opacity(0.66))
            }
            .clipShape(RoundedRectangle(cornerRadius: FlowPillView.unifiedRadius, style: .continuous))
        )
        .overlay(shape.strokeBorder(hairline, lineWidth: 1))
        .shadow(color: .black.opacity(isLight ? 0.14 : 0.44), radius: 14, y: 5)
        .fixedSize()
    }
}

// MARK: - Panel Controller & Lifecycle Marker

@MainActor
final class FlowPillController {
    static func size(for edge: FlowPillEdge) -> NSSize {
        edge == .bottom ? NSSize(width: 560, height: 180) : NSSize(width: 480, height: 380)
    }

    private var size: NSSize { Self.size(for: model.edge) }

    let model = FlowPillModel()
    private let smoother = FlowLevelSmoother()
    private let bands: FlowAudioBands
    private var panel: NSPanel?
    private var restTask: Task<Void, Never>?
    private var announceTask: Task<Void, Never>?
    private var unhoverTask: Task<Void, Never>?
    private var screenObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?
    private var hostObservers: [NSObjectProtocol] = []
    private var polarityCancellable: AnyCancellable?
    private var mouseMonitors: [Any] = []

    private var dictationOn = false

    init(bands: FlowAudioBands) {
        self.bands = bands
        model.stopNote = { NoteTaker.shared.stop() }
        model.dismissAnnouncement = { [weak self] in self?.dismissAnnouncement() }
        hostObservers = HeyApexHost.observeLifecycle { [weak self] in
            self?.updateVisibility()
        }
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                HeyApexHudSync.writeActiveMarker(visible: false, edge: .bottom, key: .option, polarity: .dark)
            }
        }
        polarityCancellable = HeyApexHudSync.shared.$polarity
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncActiveMarker()
                }
            }
    }

    var shouldShow: Bool {
        guard !HeyApexHost.managesBottomPill else { return false }
        return dictationOn || model.noteStartedAt != nil || model.announcement != nil
    }

    func syncActiveMarker() {
        let visible = shouldShow && panel != nil
        HeyApexHudSync.writeActiveMarker(
            visible: visible,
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
        if shouldShow {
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
            syncActiveMarker()
        } else {
            panel?.orderOut(nil)
            stopWatchingMouse()
            model.hovered = false
            model.tooltip = nil
            if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
            screenObserver = nil
            HeyApexHudSync.writeActiveMarker(
                visible: false,
                edge: model.edge,
                key: .option,
                polarity: HeyApexHudSync.shared.polarity
            )
        }
    }

    // MARK: - Announcements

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

    // MARK: - Surgical Pointer Hit-Testing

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
            length = 410
            thickness = 46
        } else if model.noteStartedAt != nil {
            length = 170
            thickness = 44
        } else if model.hovered {
            length = FlowPillView.railHorizontalLength + 20
            thickness = 40
        } else {
            length = 54
            thickness = 32
        }

        let bubble = model.announcement != nil || model.tooltip != nil
        switch model.edge {
        case .bottom:
            var rects = [NSRect(x: frame.midX - length / 2, y: frame.minY, width: length, height: thickness)]
            if model.announcement != nil {
                rects.append(NSRect(x: frame.midX - 240, y: frame.minY + 34, width: 480, height: 110))
            }
            return rects
        case .left, .right:
            let left = model.edge == .left
            let pillX = left ? frame.minX : frame.maxX - thickness
            var rects = [NSRect(x: pillX, y: frame.midY - length / 2, width: thickness, height: length)]
            if model.announcement != nil && bubble {
                let width: CGFloat = frame.width - 40
                let height: CGFloat = 130
                let x = left ? frame.minX + 40 : frame.maxX - 40 - width
                rects.append(NSRect(x: x, y: frame.midY - height / 2, width: width, height: height))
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
                self.model.tooltip = nil
                self.panel?.ignoresMouseEvents = true
            }
        }
    }

    // MARK: - Dictation Transitions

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
            panel.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.minY + 4))
        case .left:
            panel.setFrameOrigin(NSPoint(x: area.minX + 4, y: area.midY - size.height / 2))
        case .right:
            panel.setFrameOrigin(NSPoint(x: area.maxX - size.width - 4, y: area.midY - size.height / 2))
        }
    }
}
#endif
