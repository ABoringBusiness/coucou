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
        if let explicit = UserDefaults.standard.object(forKey: preferElectronPillKey) as? Bool {
            return explicit
        }
        return true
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

/// Clamped architectural corner shape (`r = min(cornerRadius, min(w, h) * 0.5)`) with zero squircle cat-eye overshoot.
struct CssStadiumShape: InsettableShape {
    var maxRadius: CGFloat = 9
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let rRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard rRect.width > 0, rRect.height > 0 else { return Path() }
        let r = max(0, min(maxRadius - insetAmount, min(rRect.width, rRect.height) * 0.5))
        return Path(roundedRect: rRect, cornerRadius: r, style: .circular)
    }

    func inset(by amount: CGFloat) -> CssStadiumShape {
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

    private func updateView(_ v: MaskedVisualEffectView) {
        v.material = isLight ? .popover : .hudWindow
        v.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        v.needsLayout = true
    }

    static func capsuleMaskImage(size: NSSize, radius: CGFloat) -> NSImage {
        let img = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        img.resizingMode = .stretch
        return img
    }
}

final class MaskedVisualEffectView: NSVisualEffectView {
    var cornerRadius: CGFloat = 9 {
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

// MARK: - Vesper 5-Ring Harmonic Fluid Torus

struct HeyApexVesperMarkView: View {
    var kind: HeyApexPillMarkKind = .vesper
    var animated: Bool
    var size: CGFloat = 14
    var approvalTone: Bool = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animated)) { timeline in
            Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
                let t = animated ? timeline.date.timeIntervalSinceReferenceDate : 2.4
                Self.drawVesperFluidTorus(context: &context, size: canvasSize, t: t, approval: approvalTone)
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func drawVesperFluidTorus(context: inout GraphicsContext, size: CGSize, t: Double, approval: Bool = false) {
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        let maxR = min(size.width, size.height) * 0.45
        guard maxR > 1 else { return }

        let stops: [Gradient.Stop] = approval
            ? [
                .init(color: Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255).opacity(0.96), location: 0.0),
                .init(color: Color(red: 249 / 255, green: 115 / 255, blue: 22 / 255).opacity(0.95), location: 1.0)
            ]
            : [
                .init(color: Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255).opacity(0.96), location: 0.0),
                .init(color: Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255).opacity(0.94), location: 0.55),
                .init(color: Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255).opacity(0.96), location: 1.0)
            ]

        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(stops: stops),
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: size.width, y: size.height)
        )

        let rings = 4
        let lw = max(1.15, maxR * 0.16)
        for b in 0..<rings {
            let frac = Double(b) / Double(rings - 1)
            let baseFrac = 0.50 + frac * 0.36
            let phase = Double(b) * 0.85
            var path = Path()
            for s in 0...44 {
                let ang = (Double(s) / 44.0) * Double.pi * 2.0
                let w = sin(ang * 3.0 + t * 1.55 + phase) * 0.135
                let r = Double(maxR) * baseFrac * (1.0 + w)
                let pt = CGPoint(x: cx + CGFloat(cos(ang) * r), y: cy + CGFloat(sin(ang) * r))
                if s == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            var sub = context
            sub.opacity = 0.42 + sin(frac * Double.pi) * 0.52
            sub.stroke(path, with: shading, style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Sub-Pixel Dual-Thread Laser-Silk Wave (Shared by Write Blade & Studio Telemetry Blade)

struct LaserSilkWaveView: View {
    var bands: FlowAudioBands? = nil
    var active: Bool = true
    var thinking: Bool = false
    var isLight: Bool = false
    var width: CGFloat = 60
    var height: CGFloat = 18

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
                        return 0.26 + 0.18 * max(0, sin(t * 2.5) * cos(t * 1.2))
                    }
                    let sum = rawLevels.reduce(Float(0), +)
                    return min(1.0, max(0.18, Double(sum) / Double(max(1, rawLevels.count)) * 1.4))
                }()

                let mid = size.height * 0.5
                let threads: [(freq: Double, speed: Double, amp: Double, alpha: Double, color: Color, lw: CGFloat)] = [
                    (2.2, 4.5, 0.34, 0.52, Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255), 1.3),
                    (3.0, -3.8, 0.40, 0.95, isLight ? Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255) : Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255), 1.55)
                ]

                let steps = max(28, Int(size.width / 1.8))
                for th in threads {
                    var path = Path()
                    for i in 0...steps {
                        let u = Double(i) / Double(steps)
                        let env = pow(sin(u * Double.pi), 1.5)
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

// MARK: - HeyApex Editorial Monolith Dock (Signature A — Zero Wispr-Flow Bean)

struct FlowPillView: View {
    @ObservedObject var model: FlowPillModel
    @ObservedObject private var themeObserver = PaceThemeObserver.shared
    @ObservedObject private var hudSync = HeyApexHudSync.shared
    @State private var hoveredID: String? = nil
    let bands: FlowAudioBands
    let smoother: FlowLevelSmoother

    /// Sharp architectural 9pt Monolith radius at rest; 12pt on expanded Command Bar & Write Blade.
    static let monolithRestRadius: CGFloat = 9
    static let deckRadius: CGFloat = 12
    static let restingHeight: CGFloat = 26
    static let deckHeight: CGFloat = 38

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
    private var isEditorialStone: Bool {
        hudSync.polarity.resolvesLight(paletteIsLight: true)
    }

    private var activeRadius: CGFloat {
        look == .resting ? Self.monolithRestRadius : Self.deckRadius
    }

    private var chassisFill: Color {
        if isEditorialStone {
            return Color.white.opacity(open ? 0.95 : 0.93)
        }
        return Color(red: 11 / 255, green: 13 / 255, blue: 18 / 255).opacity(open ? 0.93 : 0.90)
    }

    private var primaryInk: Color {
        isEditorialStone
            ? Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255)
            : Color(red: 244 / 255, green: 245 / 255, blue: 247 / 255)
    }

    private var secondaryInk: Color {
        isEditorialStone
            ? Color(red: 82 / 255, green: 88 / 255, blue: 102 / 255)
            : Color(red: 160 / 255, green: 166 / 255, blue: 180 / 255)
    }

    private var borderLine: Color {
        isEditorialStone
            ? Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255).opacity(0.13)
            : Color.white.opacity(0.14)
    }

    private var innerHighlight: Color {
        isEditorialStone ? Color.white.opacity(0.95) : Color.white.opacity(0.16)
    }

    private var hoverChipBg: Color {
        isEditorialStone
            ? Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255).opacity(0.06)
            : Color.white.opacity(0.10)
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
                    monolithSurface
                }
            case .left:
                HStack(spacing: 6) {
                    monolithSurface
                    bubble
                    Spacer(minLength: 0)
                }
            case .right:
                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    bubble
                    monolithSurface
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(.spring(response: 0.26, dampingFraction: 0.85), value: model.announcement)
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
                isLight: isEditorialStone,
                primaryInk: primaryInk,
                secondaryInk: secondaryInk,
                hairline: borderLine,
                act: { model.announcementAction?() },
                dismiss: { model.dismissAnnouncement?() }
            )
            .transition(.scale(scale: 0.94, anchor: bubbleAnchor).combined(with: .opacity))
        }
    }

    private var monolithSurface: some View {
        let shape = CssStadiumShape(maxRadius: activeRadius)
        return monolithContent
            .fixedSize()
            .background(
                ZStack {
                    HeyApexGlassBackdrop(isLight: isEditorialStone, cornerRadius: activeRadius)
                    shape.fill(chassisFill)
                }
                .clipShape(CssStadiumShape(maxRadius: activeRadius))
                .compositingGroup()
                .shadow(
                    color: isEditorialStone
                        ? Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255).opacity(open ? 0.20 : 0.15)
                        : Color.black.opacity(open ? 0.52 : 0.38),
                    radius: open ? 14 : 8,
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
                                    .init(color: innerHighlight, location: 0.0),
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
                Section("Monolith Surface") {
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
                Divider()
                Button("See & Ask Screen (⌃⌥)") { triggerRailAction("launch:ask") }
                Button("Dictate Hands-Free") { model.dictate?() }
                Button(model.noteStartedAt == nil ? "Start Meeting Note" : "Stop Meeting Note") { model.toggleNote?() }
                Divider()
                Button("Open HeyApex Studio…") { model.openHub?() }
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: look)
            .padding(model.edge == .bottom ? .bottom : (model.edge == .left ? .leading : .trailing), 8)
    }

    @ViewBuilder private var monolithContent: some View {
        switch look {
        case .resting:
            editorialMonolithRest
        case .toolbar:
            architecturalHoverDeck
        case .note:
            noteContent
        case .handsFree:
            handsFreeWriteBlade
        case .live:
            architecturalWriteBlade
        case .message:
            messageContent
        }
    }

    // MARK: - 1. Signature A: Editorial Monolith Key (9pt Sharp Stone Frame + Inset Obsidian Vesper Tile)

    private var editorialMonolithRest: some View {
        let approvalsCount = max(hudSync.counts.approvals, AppState.shared.pendingApproval != nil ? 1 : 0)
        let sessionsCount = max(hudSync.counts.sessions, AppState.shared.tasks.count)
        let count = approvalsCount > 0 ? approvalsCount : max(hudSync.counts.restCount, sessionsCount)
        let needsAttention = hudSync.counts.restNeedsAttention || approvalsCount > 0

        return Group {
            if vertical {
                VStack(spacing: 5) {
                    obsidianCoreTile(animated: false, approval: needsAttention)
                    Circle()
                        .fill(needsAttention ? Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255) : Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255))
                        .frame(width: 5, height: 5)
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 3)
            } else {
                HStack(spacing: 6) {
                    obsidianCoreTile(animated: false, approval: needsAttention)

                    Text("Apex")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(-0.12)
                        .foregroundColor(primaryInk)

                    Circle()
                        .fill(needsAttention ? Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255) : Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255))
                        .frame(width: 5, height: 5)

                    if count > 0 {
                        Text(count > 9 ? "9+" : "\(count)")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundColor(needsAttention ? Color(red: 217 / 255, green: 119 / 255, blue: 6 / 255) : secondaryInk)
                    }
                }
                .padding(.leading, 3.5)
                .padding(.trailing, 8.5)
                .frame(height: Self.restingHeight)
            }
        }
    }

    private func obsidianCoreTile(animated: Bool, approval: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .circular)
                .fill(isEditorialStone ? Color(red: 9 / 255, green: 10 / 255, blue: 13 / 255) : Color.white.opacity(0.09))
            HeyApexVesperMarkView(kind: model.markKind, animated: animated, size: 13, approvalTone: approval)
        }
        .frame(width: 20, height: 19)
    }

    // MARK: - 2. Hover Architectural Command Bar (Matches heyapex_vs_clicky_10x_preview.html 1:1)

    private var architecturalHoverDeck: some View {
        let sessionsCount = max(hudSync.counts.sessions, AppState.shared.tasks.count)
        let approvalsCount = max(hudSync.counts.approvals, AppState.shared.pendingApproval != nil ? 1 : 0)

        return Group {
            if vertical {
                VStack(spacing: 4) {
                    primaryVisionButton(compact: true)
                    deckButton(id: "write", title: "Write", kbd: model.keySymbol, badge: nil, warn: false) {
                        model.dictate?()
                    }
                    deckButton(id: "note", title: "Note", kbd: "⌥M", badge: nil, warn: false) {
                        if HeyApexHost.isDesktopRunning {
                            triggerRailAction("launch:meeting")
                        } else {
                            model.toggleNote?()
                        }
                    }
                    deckButton(id: "studio", title: "Studio", kbd: "⌘,", badge: nil, warn: false) {
                        model.openHub?()
                    }
                }
                .padding(5)
            } else {
                HStack(spacing: 4) {
                    primaryVisionButton(compact: false)

                    deckButton(id: "write", title: "Dictate", kbd: model.keySymbol, badge: nil, warn: false) {
                        model.dictate?()
                    }

                    deckButton(id: "note", title: "Note Call", kbd: "⌥M", badge: nil, warn: false) {
                        if HeyApexHost.isDesktopRunning {
                            triggerRailAction("launch:meeting")
                        } else {
                            model.toggleNote?()
                        }
                    }

                    Rectangle()
                        .fill(borderLine)
                        .frame(width: 1, height: 16)
                        .padding(.horizontal, 2)

                    deckButton(
                        id: "agents",
                        title: "Agents",
                        kbd: nil,
                        badge: sessionsCount > 0 ? "\(sessionsCount)" : nil,
                        warn: false
                    ) {
                        triggerRailAction("launch:sessions")
                    }

                    if approvalsCount > 0 {
                        deckButton(
                            id: "approvals",
                            title: "Approvals",
                            kbd: nil,
                            badge: "\(approvalsCount)",
                            warn: true
                        ) {
                            NotificationCenter.default.post(name: .hookReveal, object: nil)
                            triggerRailAction("launch:approvals")
                        }
                    }

                    deckButton(id: "studio", title: "Studio", kbd: "⌘,", badge: nil, warn: false) {
                        model.openHub?()
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
            }
        }
    }

    private func primaryVisionButton(compact: Bool) -> some View {
        let fg = isEditorialStone ? Color.white : Color(red: 9 / 255, green: 10 / 255, blue: 13 / 255)
        let bg = isEditorialStone ? Color(red: 9 / 255, green: 10 / 255, blue: 13 / 255) : Color.white
        return Button {
            triggerRailAction("launch:ask")
        } label: {
            HStack(spacing: 6) {
                HeyApexVesperMarkView(kind: model.markKind, animated: true, size: 13)
                Text(compact ? "Ask" : "See & Ask")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(fg)
                if !compact {
                    Text("⌃⌥")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(fg.opacity(0.62))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .circular).fill(bg))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func deckButton(
        id: String,
        title: String,
        kbd: String?,
        badge: String?,
        warn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredID == id
        return Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(primaryInk.opacity(isHovered ? 1.0 : 0.84))
                if let badge {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                        .foregroundColor(
                            warn
                                ? Color(red: 217 / 255, green: 119 / 255, blue: 6 / 255)
                                : (isEditorialStone ? Color(red: 5 / 255, green: 150 / 255, blue: 105 / 255) : Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255))
                        )
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .circular)
                                .fill(warn ? Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255).opacity(0.16) : Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255).opacity(0.16))
                        )
                } else if let kbd {
                    Text(kbd)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(secondaryInk.opacity(0.75))
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .circular)
                    .fill(isHovered ? hoverChipBg : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hoveredID = inside ? id : (hoveredID == id ? nil : hoveredID)
        }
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
        default:
            model.openHub?()
        }
    }

    // MARK: - 3. Architectural Write Blade (Hold ⌥ — Obsidian App Tag + Live Words + Laser-Silk Thread)

    private var activeAppTag: String {
        let raw = (model.targetAppName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty || raw == "HeyApex Eye" { return "WRITE" }
        let short = String(raw.prefix(12))
        return "WRITE · \(short.uppercased())"
    }

    @ViewBuilder private var architecturalWriteBlade: some View {
        let trimmed = model.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        if vertical {
            VStack(spacing: 8) {
                Circle()
                    .fill(Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255))
                    .frame(width: 6, height: 6)
                LaserSilkWaveView(bands: bands, active: true, thinking: model.phase == .thinking, isLight: isEditorialStone, width: 22, height: 44)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 7)
        } else {
            HStack(spacing: 11) {
                HStack(spacing: 5.5) {
                    Circle()
                        .fill(model.phase == .thinking ? Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255) : Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255))
                        .frame(width: 5.5, height: 5.5)
                    Text(model.phase == .thinking ? "FINISHING" : activeAppTag)
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.4)
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .circular)
                        .fill(isEditorialStone ? Color(red: 9 / 255, green: 10 / 255, blue: 13 / 255) : Color.white.opacity(0.13))
                )

                Text(trimmed.isEmpty ? (model.phase == .thinking ? "Polishing text…" : "Speak to write…") : String(trimmed.suffix(52)))
                    .font(.system(size: 13, weight: .medium))
                    .tracking(-0.1)
                    .foregroundColor(trimmed.isEmpty ? secondaryInk : primaryInk)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(minWidth: 120, maxWidth: 280, alignment: .leading)
                    .contentTransition(.interpolate)
                    .animation(.easeOut(duration: 0.15), value: trimmed)

                LaserSilkWaveView(
                    bands: bands,
                    active: true,
                    thinking: model.phase == .thinking,
                    isLight: isEditorialStone,
                    width: 58,
                    height: 18
                )

                Text(model.keySymbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(secondaryInk)
            }
            .padding(.leading, 8)
            .padding(.trailing, 12)
            .frame(height: Self.deckHeight)
        }
    }

    @ViewBuilder private var handsFreeWriteBlade: some View {
        let trimmed = model.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        HStack(spacing: 10) {
            squareActionButton(symbol: "xmark", primary: false) { model.cancelDictation?() }

            HStack(spacing: 5) {
                Circle()
                    .fill(Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255))
                    .frame(width: 5.5, height: 5.5)
                Text(activeAppTag)
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.4)
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .circular)
                    .fill(isEditorialStone ? Color(red: 9 / 255, green: 10 / 255, blue: 13 / 255) : Color.white.opacity(0.13))
            )

            Text(trimmed.isEmpty ? "Hands-free dictation…" : String(trimmed.suffix(48)))
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(trimmed.isEmpty ? secondaryInk : primaryInk)
                .lineLimit(1)
                .truncationMode(.head)
                .frame(minWidth: 120, maxWidth: 250, alignment: .leading)

            LaserSilkWaveView(bands: bands, active: true, thinking: false, isLight: isEditorialStone, width: 48, height: 18)

            squareActionButton(symbol: "checkmark", primary: true) { model.finishDictation?() }
        }
        .padding(.horizontal, 7)
        .frame(height: Self.deckHeight)
    }

    private func squareActionButton(symbol: String, primary: Bool, action: @escaping () -> Void) -> some View {
        let bg: Color = primary
            ? (isEditorialStone ? Color(red: 9 / 255, green: 10 / 255, blue: 13 / 255) : Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255))
            : hoverChipBg
        let fg: Color = primary
            ? (isEditorialStone ? .white : Color(red: 4 / 255, green: 21 / 255, blue: 12 / 255))
            : primaryInk
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(fg)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .circular).fill(bg))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Meeting Note & Status States

    @ViewBuilder private var noteContent: some View {
        if let start = model.noteStartedAt {
            HStack(spacing: 9) {
                HStack(spacing: 5) {
                    Circle().fill(Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255)).frame(width: 5.5, height: 5.5)
                    Text("REC")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.5)
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .circular).fill(Color(red: 9 / 255, green: 10 / 255, blue: 13 / 255)))

                TimelineView(.periodic(from: start, by: 1)) { context in
                    Text(NoteBuilder.clock(context.date.timeIntervalSince(start)))
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .foregroundColor(primaryInk)
                }

                squareActionButton(symbol: "stop.fill", primary: false) { model.stopNote?() }
            }
            .padding(.horizontal, 8)
            .frame(height: 34)
        }
    }

    @ViewBuilder private var messageContent: some View {
        HStack(spacing: 8) {
            obsidianCoreTile(animated: false, approval: model.phase == .failed)
            Text(messageText ?? "")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(model.phase == .failed ? Pace.fail : primaryInk)
                .lineLimit(1)
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .frame(height: 32)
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
        let shape = CssStadiumShape(maxRadius: FlowPillView.deckRadius)
        HStack(spacing: 10) {
            Image(systemName: announcement.symbol)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(Color(hex: announcement.tint))
            Text(announcement.text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(primaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 290, alignment: .leading)
            if let action = announcement.action {
                Button(action: act) {
                    Text(action)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(isLight ? .white : Color(red: 9 / 255, green: 10 / 255, blue: 13 / 255))
                        .padding(.horizontal, 11)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 7, style: .circular).fill(isLight ? Color(red: 9 / 255, green: 10 / 255, blue: 13 / 255) : .white))
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(secondaryInk)
                    .frame(width: 20, height: 20)
                    .background(RoundedRectangle(cornerRadius: 6, style: .circular).fill(isLight ? Color.black.opacity(0.06) : Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(
            ZStack {
                HeyApexGlassBackdrop(isLight: isLight, cornerRadius: FlowPillView.deckRadius)
                shape.fill(isLight ? Color.white.opacity(0.95) : Color(red: 11 / 255, green: 13 / 255, blue: 18 / 255).opacity(0.93))
            }
            .clipShape(shape)
            .compositingGroup()
            .shadow(color: .black.opacity(isLight ? 0.16 : 0.42), radius: 12, y: 4)
        )
        .overlay(shape.strokeBorder(hairline, lineWidth: 1))
        .fixedSize()
    }
}

// MARK: - Panel Controller & Smart Spatial Vision Deck Yield

@MainActor
final class FlowPillController {
    static func size(for edge: FlowPillEdge) -> NSSize {
        edge == .bottom ? NSSize(width: 640, height: 180) : NSSize(width: 480, height: 380)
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
    private var countsCancellable: AnyCancellable?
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
                HeyApexHudSync.writeActiveMarker(visible: false, edge: .bottom, key: .option, polarity: .light)
            }
        }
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

    /// Whether HeyApex Eye owns the idle bottom-dock slot (keeps `flow-pill.active` alive).
    var shouldOwnSlot: Bool {
        guard !HeyApexHost.managesBottomPill else { return false }
        return dictationOn || model.noteStartedAt != nil || model.announcement != nil
    }

    /// Hides the visual Monolith whenever Electron's active Spatial Vision Deck (`⌃⌥`) or Meeting/Ghost card is open.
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
            length = 540
            thickness = 54
        } else if model.noteStartedAt != nil {
            length = 190
            thickness = 50
        } else if model.hovered {
            length = 560
            thickness = 54
        } else {
            length = 112
            thickness = 38
        }

        switch model.edge {
        case .bottom:
            var rects = [NSRect(x: frame.midX - length / 2, y: frame.minY, width: length, height: thickness)]
            if model.announcement != nil {
                rects.append(NSRect(x: frame.midX - 240, y: frame.minY + 42, width: 480, height: 110))
            }
            return rects
        case .left, .right:
            let left = model.edge == .left
            let pillX = left ? frame.minX : frame.maxX - thickness
            return [NSRect(x: pillX, y: frame.midY - length / 2, width: thickness, height: length)]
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
