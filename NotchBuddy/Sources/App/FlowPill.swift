#if !APPSTORE
import AppKit
import Combine
import SwiftUI

/// Coordinates HeyApex Eye (`ai.heyapex.eye`) with HeyApex Desktop (`com.aboringbusiness.heyapex`).
/// By default HeyApex Eye owns the bottom-center smoked-glass pill and Rust `apex-stt` dictation;
/// Electron yields its pill BrowserWindow when `flow-pill.active` + `nb.sock` are live.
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

    /// True only when the user explicitly opts into Electron owning the bottom pill and Desktop is running.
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
                goal = 0.14 + 0.28 * max(0, sin(t * 7.2 - Double(i) * 0.72))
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

// MARK: - Native Smoked Frosted Glass Material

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

// MARK: - Exact HeyApex Vesper Fluid Torus Mark (Ported 1:1 from vesper-canvas.js)

struct HeyApexVesperMarkView: View {
    var animated: Bool
    var size: CGFloat = 15

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animated)) { timeline in
            Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
                let t = animated ? timeline.date.timeIntervalSinceReferenceDate : 2.4
                Self.drawTorus(context: &context, size: canvasSize, t: t)
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func drawTorus(context: inout GraphicsContext, size: CGSize, t: Double) {
        let w = size.width
        let h = size.height
        let cx = w * 0.5
        let cy = h * 0.5
        let maxR = min(w, h) * 0.45
        guard maxR > 1 else { return }

        let gradient = Gradient(stops: [
            .init(color: Color(red: 20 / 255, green: 241 / 255, blue: 120 / 255).opacity(0.95), location: 0.0),
            .init(color: Color(red: 34 / 255, green: 230 / 255, blue: 255 / 255).opacity(0.92), location: 0.52),
            .init(color: Color(red: 79 / 255, green: 70 / 255, blue: 229 / 255).opacity(0.95), location: 1.0)
        ])
        let shading = GraphicsContext.Shading.linearGradient(
            gradient,
            startPoint: CGPoint(x: cx, y: cy - maxR),
            endPoint: CGPoint(x: cx, y: cy + maxR)
        )

        let rings = 5
        let lineWidth = max(1.25, maxR * 0.16)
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
            var ringCtx = context
            ringCtx.opacity = 0.36 + sin(frac * Double.pi) * 0.54
            ringCtx.stroke(
                path,
                with: shading,
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )
        }
    }
}

// MARK: - HeyApex Signature Bottom Pill View

struct FlowPillView: View {
    @ObservedObject var model: FlowPillModel
    @ObservedObject private var themeObserver = PaceThemeObserver.shared
    @ObservedObject private var hudSync = HeyApexHudSync.shared
    let bands: FlowAudioBands
    let smoother: FlowLevelSmoother

    /// Single unified 22pt continuous radius across every pill state and card.
    static let unifiedRadius: CGFloat = 22
    /// 60%-scale compact HeyApex geometry matching Electron's redesigned bottom pill.
    static let restingLength: CGFloat = 40
    static let restingThickness: CGFloat = 22
    static let railThickness: CGFloat = 26
    static let liveThickness: CGFloat = 32
    static let liveMinWidth: CGFloat = 120
    static let liveMaxWidth: CGFloat = 300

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

    private var glassTint: Color {
        if isLightGlass {
            return Color.white.opacity(open ? 0.76 : 0.68)
        }
        return Color(red: 14 / 255, green: 16 / 255, blue: 22 / 255).opacity(open ? 0.66 : 0.58)
    }

    private var primaryInk: Color {
        isLightGlass ? Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255) : Color(red: 248 / 255, green: 250 / 255, blue: 252 / 255)
    }

    private var secondaryInk: Color {
        isLightGlass ? Color(red: 71 / 255, green: 85 / 255, blue: 105 / 255) : Color(red: 203 / 255, green: 213 / 255, blue: 225 / 255)
    }

    private var hairlineColor: Color {
        isLightGlass ? Color.black.opacity(0.11) : Color.white.opacity(0.14)
    }

    private var specularTopColor: Color {
        isLightGlass ? Color.white.opacity(0.70) : Color.white.opacity(0.22)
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
        .animation(.spring(response: 0.30, dampingFraction: 0.80), value: model.announcement)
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
            .transition(.scale(scale: 0.88, anchor: bubbleAnchor).combined(with: .opacity))
        } else if let text = model.tooltip ?? (vertical ? messageText : nil) {
            Text(text)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(primaryInk)
                .padding(.horizontal, 11)
                .frame(height: 25)
                .background(
                    ZStack {
                        HeyApexGlassBackdrop(isLight: isLightGlass, cornerRadius: Self.unifiedRadius)
                        RoundedRectangle(cornerRadius: Self.unifiedRadius, style: .continuous)
                            .fill(glassTint)
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Self.unifiedRadius, style: .continuous)
                        .strokeBorder(hairlineColor, lineWidth: 1)
                )
                .shadow(color: .black.opacity(isLightGlass ? 0.12 : 0.30), radius: 8, y: 3)
                .fixedSize()
                .transition(.scale(scale: 0.9, anchor: bubbleAnchor).combined(with: .opacity))
        }
    }

    // MARK: - Capsule Geometry

    private var activeThickness: CGFloat {
        switch look {
        case .resting: return Self.restingThickness
        case .toolbar, .note: return Self.railThickness
        case .live, .handsFree, .message: return Self.liveThickness
        }
    }

    static func liveDictationWidth(transcript: String, handsFree: Bool) -> CGFloat {
        let clean = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseMin: CGFloat = handsFree ? 148 : liveMinWidth
        let baseMax: CGFloat = handsFree ? 320 : liveMaxWidth
        guard !clean.isEmpty else { return baseMin }
        let displaySlice = String(clean.suffix(36))
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let textW = ceil((displaySlice as NSString).size(withAttributes: [.font: font]).width)
        let chrome: CGFloat = handsFree ? 132 : 108
        return min(baseMax, max(baseMin, textW + chrome))
    }

    static func messageWidth(_ text: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let w = (text as NSString).size(withAttributes: [.font: font]).width
        return min(320, max(124, ceil(w) + 52))
    }

    private var activeLength: CGFloat {
        switch look {
        case .resting:   return Self.restingLength
        case .toolbar:   return vertical ? 276 : 296
        case .note:      return vertical ? 122 : (model.noteHours ? 148 : 132)
        case .handsFree: return vertical ? 156 : Self.liveDictationWidth(transcript: model.liveTranscript, handsFree: true)
        case .live:      return vertical ? 128 : Self.liveDictationWidth(transcript: model.liveTranscript, handsFree: false)
        case .message:   return vertical ? 76 : Self.messageWidth(messageText ?? "")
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
                lineWidth: 1
            )
            capsuleContent
        }
        .frame(width: vertical ? thickness : length, height: vertical ? length : thickness)
        .clipShape(shape)
        .shadow(
            color: .black.opacity(isLightGlass ? (open ? 0.16 : 0.10) : (open ? 0.36 : 0.24)),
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
            Divider()
            Button("Voice & Pill Settings…") { triggerRailAction("launch:settings") }
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.82), value: look)
        .animation(.spring(response: 0.26, dampingFraction: 0.86), value: activeLength)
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
            symmetricRail
        case .note:
            noteContent
                .padding(vertical ? .vertical : .horizontal, 10)
        case .handsFree:
            handsFreeDictationContent
                .padding(vertical ? .vertical : .horizontal, 7)
        case .live:
            liveDictationContent
                .padding(vertical ? .vertical : .horizontal, 9)
        case .message:
            messageContent
                .padding(vertical ? .vertical : .horizontal, 11)
        }
    }

    // MARK: - 1. Resting Capsule (40x22pt, Centered Vesper Mark + Count Badge)

    private var restingFace: some View {
        ZStack {
            HeyApexVesperMarkView(animated: false, size: 15)
            if hudSync.counts.restCount > 0 {
                let badgeText = hudSync.counts.restCount > 9 ? "9+" : "\(hudSync.counts.restCount)"
                Text(badgeText)
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 3.5)
                    .frame(height: 12)
                    .background(
                        Capsule().fill(
                            hudSync.counts.restNeedsAttention
                                ? Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
                                : Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)
                        )
                    )
                    .offset(x: 10, y: -5)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 2. Symmetric Hover Rail (HeySaga Left Wing | Vesper Mark | Mac Right Wing)

    private var symmetricRail: some View {
        line(spacing: 3) {
            line(spacing: 2) {
                HeyApexRailIconButton(
                    symbol: "rectangle.stack",
                    tip: "Sessions  ⌥S",
                    badge: hudSync.counts.sessions,
                    badgeWarn: false,
                    isLight: isLightGlass,
                    ink: primaryInk,
                    model: model
                ) { triggerRailAction("launch:sessions") }

                HeyApexRailIconButton(
                    symbol: "rectangle.split.3x1",
                    tip: "Board  ⌥B",
                    badge: hudSync.counts.board,
                    badgeWarn: false,
                    isLight: isLightGlass,
                    ink: primaryInk,
                    model: model
                ) { triggerRailAction("launch:board") }

                HeyApexRailIconButton(
                    symbol: "checkmark.shield",
                    tip: "Approvals  ⌥A",
                    badge: hudSync.counts.approvals,
                    badgeWarn: true,
                    isLight: isLightGlass,
                    ink: primaryInk,
                    model: model
                ) { triggerRailAction("launch:approvals") }

                HeyApexRailIconButton(
                    symbol: "arrow.right.circle",
                    tip: "Dispatch agent  ⌥D",
                    badge: 0,
                    badgeWarn: false,
                    isLight: isLightGlass,
                    ink: primaryInk,
                    model: model
                ) { triggerRailAction("launch:dispatch") }
            }
            .frame(width: vertical ? nil : 116, height: vertical ? 112 : nil, alignment: vertical ? .bottom : .trailing)

            railSeparator

            Button {
                if HeyApexHost.isDesktopInstalled {
                    HeyApexHost.openDesktop(deepLink: "heyapex://home")
                } else {
                    model.openHub?()
                }
            } label: {
                HeyApexVesperMarkView(animated: true, size: 18)
                    .frame(width: 22, height: 22)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { inside in
                let label = hudSync.counts.orcaHeadline ?? "Open HeyApex"
                if inside { model.tooltip = label } else if model.tooltip == label { model.tooltip = nil }
            }

            railSeparator

            line(spacing: 2) {
                HeyApexRailIconButton(
                    symbol: "mic",
                    tip: "Dictate  \(model.keySymbol)",
                    badge: 0,
                    badgeWarn: false,
                    isLight: isLightGlass,
                    ink: primaryInk,
                    model: model
                ) { model.dictate?() }

                HeyApexRailIconButton(
                    symbol: "sparkles",
                    tip: "Ask  ⌘⇧A",
                    badge: 0,
                    badgeWarn: false,
                    isLight: isLightGlass,
                    ink: primaryInk,
                    model: model
                ) { triggerRailAction("launch:ask") }

                HeyApexRailIconButton(
                    symbol: "record.circle",
                    tip: "Meeting  ⌥M",
                    badge: 0,
                    badgeWarn: false,
                    isLight: isLightGlass,
                    ink: primaryInk,
                    model: model
                ) { model.toggleNote?() }

                HeyApexRailIconButton(
                    symbol: "viewfinder",
                    tip: "Screen  ⌥C",
                    badge: 0,
                    badgeWarn: false,
                    isLight: isLightGlass,
                    ink: primaryInk,
                    model: model
                ) { triggerRailAction("launch:screen") }

                HeyApexRailIconButton(
                    symbol: "gearshape",
                    tip: "Settings  ⌘,",
                    badge: 0,
                    badgeWarn: false,
                    isLight: isLightGlass,
                    ink: primaryInk,
                    model: model
                ) { triggerRailAction("launch:settings") }
            }
            .frame(width: vertical ? nil : 116, height: vertical ? 112 : nil, alignment: vertical ? .top : .leading)
        }
        .padding(vertical ? .vertical : .horizontal, 6)
        .fixedSize()
    }

    private var railSeparator: some View {
        Rectangle()
            .fill(hairlineColor)
            .frame(width: vertical ? 12 : 1, height: vertical ? 1 : 12)
            .padding(vertical ? .vertical : .horizontal, 2)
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
        case "launch:settings":
            model.openHub?()
        default:
            if HeyApexHost.isDesktopInstalled {
                HeyApexHost.openDesktop(deepLink: "heyapex://home")
            } else {
                model.openHub?()
            }
        }
    }

    // MARK: - 3. Live Dictation Capsule (6pt Red Dot + Symmetric Flanking Waves + Live Words + Keycap)

    @ViewBuilder private var liveDictationContent: some View {
        if vertical {
            VStack(spacing: 6) {
                recordingDot
                flankingWaveSlice(indices: [1, 3, 5, 7], vertical: true)
            }
        } else {
            HStack(spacing: 7) {
                recordingDot
                flankingWaveSlice(indices: [0, 2, 4, 6, 8], vertical: false)
                liveWordsLabel
                flankingWaveSlice(indices: [8, 6, 4, 2, 0], vertical: false)
                keycapBadge
            }
        }
    }

    @ViewBuilder private var handsFreeDictationContent: some View {
        if vertical {
            VStack(spacing: 6) {
                compactCircleAction(symbol: "xmark", filled: false, tip: String(localized: "flow.tip.cancel")) {
                    model.cancelDictation?()
                }
                flankingWaveSlice(indices: [1, 3, 5, 7], vertical: true)
                compactCircleAction(symbol: "checkmark", filled: true, tip: String(format: String(localized: "flow.tip.finish %@"), model.keyLabel)) {
                    model.finishDictation?()
                }
            }
        } else {
            HStack(spacing: 6) {
                compactCircleAction(symbol: "xmark", filled: false, tip: String(localized: "flow.tip.cancel")) {
                    model.cancelDictation?()
                }
                recordingDot
                flankingWaveSlice(indices: [0, 2, 4, 6], vertical: false)
                liveWordsLabel
                flankingWaveSlice(indices: [6, 4, 2, 0], vertical: false)
                compactCircleAction(symbol: "checkmark", filled: true, tip: String(format: String(localized: "flow.tip.finish %@"), model.keyLabel)) {
                    model.finishDictation?()
                }
            }
        }
    }

    private var recordingDot: some View {
        Circle()
            .fill(model.phase == .thinking ? Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255) : Color(red: 1.0, green: 45 / 255, blue: 67 / 255))
            .frame(width: 6, height: 6)
            .shadow(
                color: (model.phase == .thinking ? Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255) : Color(red: 1.0, green: 45 / 255, blue: 67 / 255)).opacity(0.65),
                radius: 3.5
            )
    }

    @ViewBuilder private var liveWordsLabel: some View {
        let trimmed = model.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            Text(String(trimmed.suffix(38)))
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(primaryInk.opacity(model.phase == .thinking ? 0.82 : 0.96))
                .lineLimit(1)
                .truncationMode(.head)
                .frame(maxWidth: 168)
        } else if model.phase == .thinking {
            Text("Finishing…")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(secondaryInk)
                .lineLimit(1)
        }
    }

    private var keycapBadge: some View {
        Text(model.keySymbol)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundColor(secondaryInk)
            .padding(.horizontal, 5.5)
            .frame(height: 17)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isLightGlass ? Color.black.opacity(0.06) : Color.white.opacity(0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(hairlineColor, lineWidth: 0.8)
            )
    }

    private func compactCircleAction(symbol: String, filled: Bool, tip: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundColor(filled ? Color(red: 4 / 255, green: 21 / 255, blue: 12 / 255) : primaryInk)
                .frame(width: 20, height: 20)
                .background(
                    Circle().fill(
                        filled
                            ? Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
                            : (isLightGlass ? Color.black.opacity(0.06) : Color.white.opacity(0.10))
                    )
                )
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { model.tooltip = tip } else if model.tooltip == tip { model.tooltip = nil }
        }
    }

    private func flankingWaveSlice(indices: [Int], vertical: Bool) -> some View {
        let active = model.phase == .listening || model.phase == .locked || model.phase == .thinking
        return TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !active)) { context in
            let levels = smoother.frame(
                at: context.date,
                target: model.phase == .thinking ? nil : bands.levels,
                thinking: model.phase == .thinking
            )
            let barFill = LinearGradient(
                colors: isLightGlass
                    ? [
                        Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(0.92),
                        Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255).opacity(0.88)
                    ]
                    : [
                        Color.white.opacity(0.96),
                        Color(red: 110 / 255, green: 231 / 255, blue: 183 / 255).opacity(0.86)
                    ],
                startPoint: .top,
                endPoint: .bottom
            )
            Group {
                if vertical {
                    VStack(alignment: .center, spacing: 2.4) {
                        ForEach(Array(indices.enumerated()), id: \.offset) { _, bandIdx in
                            let lv = CGFloat(levels[safe: bandIdx] ?? 0)
                            Capsule()
                                .fill(barFill)
                                .frame(width: 3.0 + 13.0 * lv, height: 2.5)
                        }
                    }
                } else {
                    HStack(alignment: .center, spacing: 2.4) {
                        ForEach(Array(indices.enumerated()), id: \.offset) { _, bandIdx in
                            let lv = CGFloat(levels[safe: bandIdx] ?? 0)
                            Capsule()
                                .fill(barFill)
                                .frame(width: 2.5, height: 3.2 + 14.5 * lv)
                        }
                    }
                    .frame(height: 18)
                }
            }
        }
    }

    // MARK: - 4. Meeting Note & Status Flash States

    @ViewBuilder private var noteContent: some View {
        if let start = model.noteStartedAt {
            line(spacing: vertical ? 5 : 7) {
                Circle()
                    .fill(Color(red: 1.0, green: 45 / 255, blue: 67 / 255))
                    .frame(width: 6.5, height: 6.5)
                    .shadow(color: Color(red: 1.0, green: 45 / 255, blue: 67 / 255).opacity(0.6), radius: 3)
                TimelineView(.periodic(from: start, by: 1)) { context in
                    Text(NoteBuilder.clock(context.date.timeIntervalSince(start)))
                        .font(.system(size: vertical ? 10 : 11.5, weight: .semibold).monospacedDigit())
                        .foregroundColor(primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Button { model.stopNote?() } label: {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(primaryInk)
                        .frame(width: 7, height: 7)
                        .frame(width: 19, height: 19)
                        .background(Circle().fill(isLightGlass ? Color.black.opacity(0.07) : Color.white.opacity(0.11)))
                }
                .buttonStyle(.plain)
                .help(String(localized: "notes.stop"))
            }
        }
    }

    @ViewBuilder private var messageContent: some View {
        line(spacing: 7) {
            HeyApexVesperMarkView(animated: false, size: 15)
            if vertical {
                Image(systemName: model.phase == .failed ? "mic.slash.fill" : "doc.on.clipboard.fill")
                    .font(.system(size: 12, weight: .semibold))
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

private struct HeyApexRailIconButton: View {
    let symbol: String
    let tip: String
    let badge: Int
    let badgeWarn: Bool
    let isLight: Bool
    let ink: Color
    @ObservedObject var model: FlowPillModel
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(ink.opacity(hover ? 1.0 : 0.84))
                    .frame(width: 22, height: 21)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(hover ? (isLight ? Color.black.opacity(0.07) : Color.white.opacity(0.12)) : Color.clear)
                    )
                if badge > 0 {
                    Text(badge > 9 ? "9+" : "\(badge)")
                        .font(.system(size: 7.5, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 3)
                        .frame(height: 11)
                        .background(
                            Capsule().fill(
                                badgeWarn
                                    ? Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
                                    : Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)
                            )
                        )
                        .offset(x: 3, y: -2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tip)
        .onHover { inside in
            hover = inside
            if inside { model.tooltip = tip } else if model.tooltip == tip { model.tooltip = nil }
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
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color(hex: announcement.tint))
            Text(announcement.text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(primaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 270, alignment: .leading)
            if let action = announcement.action {
                Button(action: act) {
                    Text(action)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(red: 4 / 255, green: 21 / 255, blue: 12 / 255))
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(Capsule().fill(Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)))
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(secondaryInk)
                    .frame(width: 20, height: 20)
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
                shape.fill(isLight ? Color.white.opacity(0.80) : Color(red: 14 / 255, green: 16 / 255, blue: 22 / 255).opacity(0.72))
            }
        )
        .overlay(shape.strokeBorder(hairline, lineWidth: 1))
        .shadow(color: .black.opacity(isLight ? 0.15 : 0.36), radius: 14, y: 5)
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
        let length: CGFloat = open ? 324 : 68
        let thickness: CGFloat = open ? 44 : 30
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
                try? await Task.sleep(for: .milliseconds(240))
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
