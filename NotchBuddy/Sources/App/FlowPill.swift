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

    @Published var phase: Phase = .idle
    @Published var noteStartedAt: Date?
    @Published var hovered = false
    @Published var tooltip: String?
    @Published var announcement: FlowAnnouncement?
    @Published var keyLabel = ""
    @Published var keySymbol = "⌥"
    @Published var keyRaw = "rightOption"
    @Published var liveTranscript = ""
    @Published var targetAppName: String? = nil
    @Published var edge: FlowPillEdge = .bottom
    @Published var noteHours = false

    var stopNote: (@MainActor () -> Void)?
    var toggleNote: (@MainActor () -> Void)?
    var dictate: (@MainActor () -> Void)?
    var finishDictation: (@MainActor () -> Void)?
    var cancelDictation: (@MainActor () -> Void)?
    var openHub: (@MainActor () -> Void)?
    var announcementAction: (@MainActor () -> Void)?
    var dismissAnnouncement: (@MainActor () -> Void)?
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

// MARK: - Native Liquid Quartz Backdrop

struct HeyApexGlassBackdrop: NSViewRepresentable {
    let isLight: Bool
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.state = .active
        v.wantsLayer = true
        updateView(v)
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        updateView(nsView)
    }

    private func updateView(_ v: NSVisualEffectView) {
        v.material = isLight ? .popover : .hudWindow
        v.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        v.layer?.cornerRadius = cornerRadius
        v.layer?.cornerCurve = .continuous
        v.layer?.masksToBounds = true
    }
}

// MARK: - Jewel-Precision 3D Vesper Core + Orbital Filament

struct HeyApexVesperMarkView: View {
    var animated: Bool
    var size: CGFloat = 15
    var approvalTone: Bool = false

    var body: some View {
        ZStack {
            NovaAvatarView(
                energy: animated ? 0.85 : 0,
                bodyScale: 0.90,
                tone: approvalTone ? .approval : .normal,
                fpsCap: 60,
                paused: !animated
            )
            .frame(width: size, height: size)

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animated)) { timeline in
                Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
                    let t = animated ? timeline.date.timeIntervalSinceReferenceDate : 2.4
                    Self.drawOrbitalRing(context: &context, size: canvasSize, t: t, approval: approvalTone)
                }
            }
            .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func drawOrbitalRing(context: inout GraphicsContext, size: CGSize, t: Double, approval: Bool) {
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        let maxR = min(size.width, size.height) * 0.45
        guard maxR > 1 else { return }

        let stops: [Gradient.Stop] = approval
            ? [
                .init(color: Color(red: 253 / 255, green: 224 / 255, blue: 71 / 255).opacity(0.92), location: 0.0),
                .init(color: Color(red: 249 / 255, green: 115 / 255, blue: 22 / 255).opacity(0.92), location: 1.0)
            ]
            : [
                .init(color: Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255).opacity(0.92), location: 0.0),
                .init(color: Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255).opacity(0.90), location: 0.55),
                .init(color: Color(red: 129 / 255, green: 140 / 255, blue: 248 / 255).opacity(0.92), location: 1.0)
            ]
        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(stops: stops),
            startPoint: CGPoint(x: cx - maxR, y: cy - maxR),
            endPoint: CGPoint(x: cx + maxR, y: cy + maxR)
        )
        let lw = max(0.95, maxR * 0.13)
        for ring in 0..<2 {
            var path = Path()
            for s in 0...44 {
                let ang = (Double(s) / 44.0) * Double.pi * 2.0
                let w = sin(ang * 3.0 + t * 1.5 + Double(ring) * 1.4) * 0.065
                let r = Double(maxR) * (0.82 + Double(ring) * 0.14) * (1.0 + w)
                let pt = CGPoint(x: cx + CGFloat(cos(ang) * r), y: cy + CGFloat(sin(ang) * r))
                if s == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            var c = context
            c.opacity = ring == 0 ? 0.72 : 0.42
            c.stroke(path, with: shading, style: StrokeStyle(lineWidth: lw, lineCap: .round))
        }
    }
}

// MARK: - Sub-Pixel Laser-Silk Multi-Harmonic Voice Thread (Shared by Pill & Studio Blade)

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

// MARK: - Razor-Sleek Liquid Quartz Bottom Pill

struct FlowPillView: View {
    @ObservedObject var model: FlowPillModel
    @ObservedObject private var themeObserver = PaceThemeObserver.shared
    @ObservedObject private var hudSync = HeyApexHudSync.shared
    @Namespace private var railLensNS
    @State private var hoveredRailID: String = "dictate"
    let bands: FlowAudioBands
    let smoother: FlowLevelSmoother

    /// Single unified 22pt continuous radius across every pill state and card.
    static let unifiedRadius: CGFloat = 22
    static let restingLength: CGFloat = 40
    static let restingThickness: CGFloat = 22
    static let railThickness: CGFloat = 28
    static let liveThickness: CGFloat = 32
    static let liveMinWidth: CGFloat = 118
    static let liveMaxWidth: CGFloat = 310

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
        if look == .live || look == .handsFree {
            // Live dictation renders as the high-contrast obsidian telemetry capsule unless explicitly forced light
            return hudSync.polarity == .light
        }
        return hudSync.polarity.resolvesLight(paletteIsLight: Pace.isLight)
    }

    private var glassTint: Color {
        if isLightGlass {
            return Color.white.opacity(open ? 0.84 : 0.76)
        }
        if look == .live || look == .handsFree {
            return Color(red: 9 / 255, green: 10 / 255, blue: 14 / 255).opacity(0.88)
        }
        return Color(red: 11 / 255, green: 13 / 255, blue: 18 / 255).opacity(open ? 0.80 : 0.72)
    }

    private var primaryInk: Color {
        isLightGlass ? Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255) : Color(red: 245 / 255, green: 247 / 255, blue: 250 / 255)
    }

    private var secondaryInk: Color {
        isLightGlass ? Color(red: 90 / 255, green: 96 / 255, blue: 104 / 255) : Color(red: 155 / 255, green: 163 / 255, blue: 175 / 255)
    }

    private var hairlineColor: Color {
        isLightGlass ? Color.black.opacity(0.10) : Color.white.opacity(0.16)
    }

    private var specularTopColor: Color {
        isLightGlass ? Color.white.opacity(0.92) : Color.white.opacity(0.28)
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
                hairline: hairlineColor,
                act: { model.announcementAction?() },
                dismiss: { model.dismissAnnouncement?() }
            )
            .transition(.scale(scale: 0.92, anchor: bubbleAnchor).combined(with: .opacity))
        } else if let text = model.tooltip ?? (vertical ? messageText : nil) {
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(primaryInk)
                .padding(.horizontal, 10)
                .frame(height: 23)
                .background(
                    ZStack {
                        HeyApexGlassBackdrop(isLight: isLightGlass, cornerRadius: Self.unifiedRadius)
                        RoundedRectangle(cornerRadius: Self.unifiedRadius, style: .continuous)
                            .fill(glassTint)
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Self.unifiedRadius, style: .continuous)
                        .strokeBorder(hairlineColor, lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(isLightGlass ? 0.08 : 0.24), radius: 8, y: 3)
                .fixedSize()
                .transition(.scale(scale: 0.94, anchor: bubbleAnchor).combined(with: .opacity))
        }
    }

    // MARK: - Capsule Geometry

    private var activeThickness: CGFloat {
        switch look {
        case .resting: return Self.restingThickness
        case .toolbar, .note: return Self.railThickness
        case .live, .handsFree, .message: return 30
        }
    }

    static func liveDictationWidth(transcript: String, handsFree: Bool) -> CGFloat {
        let clean = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseMin: CGFloat = handsFree ? 142 : liveMinWidth
        let baseMax: CGFloat = handsFree ? 324 : liveMaxWidth
        guard !clean.isEmpty else { return baseMin }
        let displaySlice = String(clean.suffix(42))
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let textW = ceil((displaySlice as NSString).size(withAttributes: [.font: font]).width)
        let chrome: CGFloat = handsFree ? 116 : 94
        return min(baseMax, max(baseMin, textW + chrome))
    }

    static func messageWidth(_ text: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let w = (text as NSString).size(withAttributes: [.font: font]).width
        return min(320, max(120, ceil(w) + 48))
    }

    private var activeLength: CGFloat {
        switch look {
        case .resting:
            return hudSync.counts.restCount > 0 ? 48 : Self.restingLength
        case .toolbar:
            return vertical ? 216 : 292
        case .note:
            return vertical ? 118 : (model.noteHours ? 142 : 126)
        case .handsFree:
            return vertical ? 150 : Self.liveDictationWidth(transcript: model.liveTranscript, handsFree: true)
        case .live:
            return vertical ? 120 : Self.liveDictationWidth(transcript: model.liveTranscript, handsFree: false)
        case .message:
            return vertical ? 72 : Self.messageWidth(messageText ?? "")
        }
    }

    private var capsule: some View {
        let length = activeLength
        let thickness = activeThickness
        let shape = RoundedRectangle(cornerRadius: Self.unifiedRadius, style: .continuous)
        return ZStack {
            HeyApexGlassBackdrop(isLight: isLightGlass, cornerRadius: Self.unifiedRadius)
            shape.fill(glassTint)
            shape.strokeBorder(
                LinearGradient(
                    colors: [specularTopColor, hairlineColor],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.65
            )
            capsuleContent
        }
        .frame(width: vertical ? thickness : length, height: vertical ? length : thickness)
        .clipShape(shape)
        .shadow(
            color: (look == .live || look == .handsFree)
                ? Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255).opacity(0.16)
                : .black.opacity(isLightGlass ? 0.10 : (open ? 0.28 : 0.20)),
            radius: open ? 12 : 7,
            y: open ? 4 : 2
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
            Divider()
            Button("Dictate Hands-Free") { model.dictate?() }
            Button(model.noteStartedAt == nil ? "Start Meeting Note" : "Stop Meeting Note") { model.toggleNote?() }
            Button("Screen Capture") { triggerRailAction("launch:screen") }
            Divider()
            Button("Open HeyApex Studio…") { model.openHub?() }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: look)
        .animation(.spring(response: 0.24, dampingFraction: 0.88), value: activeLength)
        .padding(model.edge == .bottom ? .bottom : (model.edge == .left ? .leading : .trailing), 2)
    }

    @ViewBuilder private func line<Content: View>(spacing: CGFloat, @ViewBuilder _ pieces: () -> Content) -> some View {
        if vertical {
            VStack(spacing: spacing) { pieces() }
        } else {
            HStack(spacing: spacing) { pieces() }
        }
    }

    @ViewBuilder private var capsuleContent: some View {
        switch look {
        case .resting:
            restingFace
        case .toolbar:
            sleekLensRail
        case .note:
            noteContent
                .padding(vertical ? .vertical : .horizontal, 10)
        case .handsFree:
            handsFreeDictationContent
                .padding(vertical ? .vertical : .horizontal, 8)
        case .live:
            liveDictationContent
                .padding(vertical ? .vertical : .horizontal, 11)
        case .message:
            messageContent
                .padding(vertical ? .vertical : .horizontal, 11)
        }
    }

    // MARK: - 1. Resting Jewel Capsule (40×22pt)

    private var restingFace: some View {
        HStack(spacing: 5) {
            HeyApexVesperMarkView(
                animated: false,
                size: 14,
                approvalTone: hudSync.counts.restNeedsAttention
            )
            if hudSync.counts.restCount > 0 {
                Text(hudSync.counts.restCount > 9 ? "9+" : "\(hudSync.counts.restCount)")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundColor(
                        hudSync.counts.restNeedsAttention
                            ? Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
                            : primaryInk
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 2. Sleek VisionOS Sliding-Lens Hover Rail (28pt height)

    private var sleekLensRail: some View {
        let activeSessions = max(hudSync.counts.sessions, AppState.shared.tasks.count)
        let pendingApprovals = max(hudSync.counts.approvals, AppState.shared.pendingApproval != nil ? 1 : 0)

        return line(spacing: 2) {
            Button {
                if HeyApexHost.isDesktopInstalled {
                    HeyApexHost.openDesktop(deepLink: "heyapex://home")
                } else {
                    model.openHub?()
                }
            } label: {
                HeyApexVesperMarkView(
                    animated: true,
                    size: 15,
                    approvalTone: pendingApprovals > 0
                )
                .frame(width: 22, height: 22)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(hairlineColor)
                .frame(width: vertical ? 11 : 0.5, height: vertical ? 0.5 : 11)
                .padding(vertical ? .vertical : .horizontal, 2)

            railLensButton(id: "dictate", label: "Dictate", lead: true) {
                model.dictate?()
            }
            railLensButton(id: "ask", label: "Ask", lead: false) {
                triggerRailAction("launch:ask")
            }
            railLensButton(id: "note", label: "Note", lead: false) {
                model.toggleNote?()
            }
            if pendingApprovals > 0 {
                railLensButton(
                    id: "approvals",
                    label: "Hold · \(pendingApprovals)",
                    lead: false,
                    accent: Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
                ) {
                    NotificationCenter.default.post(name: .hookReveal, object: nil)
                    triggerRailAction("launch:approvals")
                }
            } else {
                railLensButton(
                    id: "agents",
                    label: activeSessions > 0 ? "Agents · \(activeSessions)" : "Agents",
                    lead: false
                ) {
                    triggerRailAction("launch:sessions")
                }
            }
            railLensButton(id: "studio", label: "Studio", lead: false) {
                model.openHub?()
            }
        }
        .padding(vertical ? .vertical : .horizontal, 5)
        .fixedSize()
    }

    private func railLensButton(
        id: String,
        label: String,
        lead: Bool,
        accent: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredRailID == id
        return Button(action: action) {
            Text(label)
                .font(.system(size: 11.5, weight: (isHovered || lead) ? .semibold : .medium))
                .tracking(-0.1)
                .foregroundColor(accent ?? primaryInk.opacity(isHovered || lead ? 1.0 : 0.78))
                .padding(.horizontal, 9.5)
                .frame(height: 20)
                .background {
                    if isHovered {
                        Capsule()
                            .fill(isLightGlass ? Color.black.opacity(0.075) : Color.white.opacity(0.13))
                            .overlay(
                                Capsule().strokeBorder(
                                    isLightGlass ? Color.white.opacity(0.6) : Color.white.opacity(0.22),
                                    lineWidth: 0.5
                                )
                            )
                            .matchedGeometryEffect(id: "railSlidingLens", in: railLensNS)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                    hoveredRailID = id
                }
            }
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

    // MARK: - 3. Live Dictation (Sub-Pixel Laser-Silk Wave + Blur-to-Sharp Words)

    @ViewBuilder private var liveDictationContent: some View {
        if vertical {
            VStack(spacing: 6) {
                recordingPip
                LaserSilkWaveView(bands: bands, active: true, thinking: model.phase == .thinking, isLight: isLightGlass, width: 18, height: 34)
            }
        } else {
            HStack(spacing: 8) {
                recordingPip
                LaserSilkWaveView(
                    bands: bands,
                    active: true,
                    thinking: model.phase == .thinking,
                    isLight: isLightGlass,
                    width: 44,
                    height: 16
                )
                liveWordsLabel
                Text(model.keySymbol)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(secondaryInk.opacity(0.8))
            }
        }
    }

    @ViewBuilder private var handsFreeDictationContent: some View {
        if vertical {
            VStack(spacing: 6) {
                compactCircleAction(symbol: "xmark", filled: false) { model.cancelDictation?() }
                LaserSilkWaveView(bands: bands, active: true, thinking: model.phase == .thinking, isLight: isLightGlass, width: 18, height: 34)
                compactCircleAction(symbol: "checkmark", filled: true) { model.finishDictation?() }
            }
        } else {
            HStack(spacing: 7) {
                compactCircleAction(symbol: "xmark", filled: false) { model.cancelDictation?() }
                recordingPip
                LaserSilkWaveView(
                    bands: bands,
                    active: true,
                    thinking: model.phase == .thinking,
                    isLight: isLightGlass,
                    width: 40,
                    height: 16
                )
                liveWordsLabel
                compactCircleAction(symbol: "checkmark", filled: true) { model.finishDictation?() }
            }
        }
    }

    private var recordingPip: some View {
        Circle()
            .fill(model.phase == .thinking ? Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255) : Color(red: 1.0, green: 51 / 255, blue: 75 / 255))
            .frame(width: 5, height: 5)
            .shadow(
                color: (model.phase == .thinking ? Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255) : Color(red: 1.0, green: 51 / 255, blue: 75 / 255)).opacity(0.8),
                radius: 3.5
            )
    }

    @ViewBuilder private var liveWordsLabel: some View {
        let trimmed = model.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            Text(String(trimmed.suffix(42)))
                .font(.system(size: 12, weight: .medium))
                .tracking(-0.1)
                .foregroundColor(primaryInk.opacity(model.phase == .thinking ? 0.80 : 0.96))
                .lineLimit(1)
                .truncationMode(.head)
                .frame(maxWidth: 184)
                .contentTransition(.interpolate)
                .animation(.easeOut(duration: 0.18), value: trimmed)
        } else if model.phase == .thinking {
            Text("Finishing…")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(secondaryInk)
                .lineLimit(1)
        }
    }

    private func compactCircleAction(symbol: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(filled ? Color(red: 4 / 255, green: 21 / 255, blue: 12 / 255) : primaryInk)
                .frame(width: 19, height: 19)
                .background(
                    Circle().fill(
                        filled
                            ? Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255)
                            : (isLightGlass ? Color.black.opacity(0.06) : Color.white.opacity(0.11))
                    )
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Meeting Note & Status States

    @ViewBuilder private var noteContent: some View {
        if let start = model.noteStartedAt {
            line(spacing: vertical ? 5 : 7) {
                Circle()
                    .fill(Color(red: 1.0, green: 51 / 255, blue: 75 / 255))
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: Color(red: 1.0, green: 51 / 255, blue: 75 / 255).opacity(0.7), radius: 3)
                TimelineView(.periodic(from: start, by: 1)) { context in
                    Text(NoteBuilder.clock(context.date.timeIntervalSince(start)))
                        .font(.system(size: vertical ? 10 : 11.5, weight: .semibold).monospacedDigit())
                        .foregroundColor(primaryInk)
                        .lineLimit(1)
                }
                Button { model.stopNote?() } label: {
                    RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                        .fill(primaryInk)
                        .frame(width: 6.5, height: 6.5)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(isLightGlass ? Color.black.opacity(0.07) : Color.white.opacity(0.11)))
                }
                .buttonStyle(.plain)
                .help(String(localized: "notes.stop"))
            }
        }
    }

    @ViewBuilder private var messageContent: some View {
        line(spacing: 7) {
            HeyApexVesperMarkView(animated: false, size: 14)
            if vertical {
                Image(systemName: model.phase == .failed ? "mic.slash.fill" : "doc.on.clipboard.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(model.phase == .failed ? Pace.fail : primaryInk)
            } else {
                Text(messageText ?? "")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(model.phase == .failed ? Pace.fail : primaryInk)
                    .lineLimit(1)
                    .fixedSize()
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
                .frame(maxWidth: 270, alignment: .leading)
            if let action = announcement.action {
                Button(action: act) {
                    Text(action)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(isLight ? .white : Color(red: 9 / 255, green: 10 / 255, blue: 14 / 255))
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background(Capsule().fill(isLight ? Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255) : .white))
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
                shape.fill(isLight ? Color.white.opacity(0.86) : Color(red: 11 / 255, green: 13 / 255, blue: 18 / 255).opacity(0.84))
            }
        )
        .overlay(shape.strokeBorder(hairline, lineWidth: 0.65))
        .shadow(color: .black.opacity(isLight ? 0.12 : 0.30), radius: 14, y: 5)
        .fixedSize()
    }
}

// MARK: - Panel Controller & Lifecycle Marker

@MainActor
final class FlowPillController {
    static func size(for edge: FlowPillEdge) -> NSSize {
        edge == .bottom ? NSSize(width: 540, height: 170) : NSSize(width: 480, height: 340)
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
                HeyApexHudSync.writeActiveMarker(visible: false, edge: .bottom, key: .rightOption, polarity: .dark)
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
            key: FlowKey(rawValue: model.keyRaw) ?? .rightOption,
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
                key: .rightOption,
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

    // MARK: - Pointer Hit-Testing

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
        let open = model.hovered || model.phase != .idle || model.noteStartedAt != nil
        let length: CGFloat = open ? 324 : 64
        let thickness: CGFloat = open ? 42 : 28
        let bubble = model.announcement != nil || model.tooltip != nil
        switch model.edge {
        case .bottom:
            var rects = [NSRect(x: frame.midX - length / 2, y: frame.minY, width: length, height: thickness)]
            if model.announcement != nil {
                rects.append(NSRect(x: frame.midX - 240, y: frame.minY + 34, width: 480, height: 110))
            } else if bubble {
                rects.append(NSRect(x: frame.midX - 150, y: frame.minY + 30, width: 300, height: 38))
            }
            return rects
        case .left, .right:
            let left = model.edge == .left
            let pillX = left ? frame.minX : frame.maxX - thickness
            var rects = [NSRect(x: pillX, y: frame.midY - length / 2, width: thickness, height: length)]
            if bubble {
                let width: CGFloat = model.announcement != nil ? frame.width - 40 : 300
                let height: CGFloat = model.announcement != nil ? 130 : 44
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
