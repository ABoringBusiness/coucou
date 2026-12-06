#if !APPSTORE
import AppKit
import Carbon
import SwiftUI

/// The pages of the Coucou window: Flow (the dictation, the Notetaker) and the notch's settings.
enum HubPage: String, CaseIterable, Identifiable {
    case dictation, notes, insights, dictionary, snippets, styles, settings
    case captures, clips, teammates
    case general, pills, agents, chat, integrations, voice, shortcuts

    var id: String { rawValue }

    static let flowPages: [HubPage] = [.dictation, .notes, .insights, .dictionary, .snippets, .styles, .settings, .captures, .clips]
    static let notchPages: [HubPage] = [.general, .pills, .agents, .teammates, .chat, .integrations, .voice, .shortcuts]

    /// The section of Settings this page shows, for the notch's pages.
    var settingsSection: String? {
        switch self {
        case .general:      return "general"
        case .pills:        return "activepills"
        case .agents:       return "agents"
        case .chat:         return "chat"
        case .integrations: return "integrations"
        case .voice:        return "voice"
        case .shortcuts:    return "shortcuts"
        default:            return nil
        }
    }

    /// The page showing a section of Settings ("chat", "voice"…).
    static func forSettings(_ section: String) -> HubPage {
        notchPages.first { $0.settingsSection == section } ?? .general
    }

    var title: String {
        switch self {
        case .dictation:    return "Overview"
        case .notes:        return "Meetings"
        case .insights:     return "Insights"
        case .dictionary:   return "Vocabulary"
        case .snippets:     return "Snippets"
        case .styles:       return "Tone"
        case .settings:     return "Dictation"
        case .captures:     return "Screenshots"
        case .clips:        return "Copies"
        case .teammates:    return "Teammates"
        case .agents:       return "Sessions"
        case .pills:        return "Modules"
        case .chat:         return "Quick Ask"
        case .integrations: return "Integrations"
        case .voice:        return "Voice & Wake"
        case .shortcuts:    return "Shortcuts"
        case .general:      return "Preferences"
        }
    }

    var symbol: String {
        switch self {
        case .dictation:  return "mic"
        case .notes:      return "record.circle"
        case .insights:   return "chart.bar"
        case .dictionary: return "book.closed"
        case .snippets:   return "bolt"
        case .styles:     return "textformat"
        case .settings:   return "slider.horizontal.3"
        case .captures:   return "photo.on.rectangle"
        case .clips:      return "doc.on.clipboard"
        case .teammates:  return "person.2.badge.gearshape"
        case .general:      return "gearshape"
        case .pills:        return "square.grid.2x2"
        case .agents:       return "terminal"
        case .chat:         return "bubble.left.and.bubble.right"
        case .integrations: return "puzzlepiece.extension"
        case .voice:        return "waveform"
        case .shortcuts:    return "keyboard"
        }
    }
}

/// The window's surface system: PACE, the same one the HeyApex HUD, the pill
/// and the twelve web surfaces use (electron/shared/pace.css in the frontend
/// repository). The names here are unchanged so upstream merges keep applying;
/// only the values moved, from an orange-accented generic dark theme onto the
/// product's own palette.
///
/// THE RULE, carried over from pace.css: colour reports STATE, never identity.
/// The window is graphite until something is happening, then exactly one tone
/// says what. Mint is rationed — ready, done, you beat something. The old
/// `accent` orange was on every control at rest, which made it mean nothing;
/// orange survives as `hold`, which is the one thing it was ever saying.
enum HubTheme {
    static let darkCanvasKey = "heyApexStudioDarkCanvas"

    static var isDarkCanvas: Bool {
        if UserDefaults.standard.object(forKey: darkCanvasKey) != nil {
            return UserDefaults.standard.bool(forKey: darkCanvasKey)
        }
        return false // Editorial #F2F3F5 stone paper default
    }

    static var window: Color {
        isDarkCanvas ? Color(red: 8 / 255, green: 9 / 255, blue: 12 / 255) : Color(red: 242 / 255, green: 243 / 255, blue: 245 / 255)
    }
    static var sidebar: Color { window }
    static var panel: Color { window }
    static var card: Color {
        isDarkCanvas ? Color(red: 17 / 255, green: 19 / 255, blue: 25 / 255) : Color.white
    }
    static var field: Color {
        isDarkCanvas ? Color(red: 22 / 255, green: 25 / 255, blue: 32 / 255) : Color.white
    }
    static var line: Color {
        isDarkCanvas ? Color.white.opacity(0.085) : Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255).opacity(0.09)
    }
    static var text: Color {
        isDarkCanvas ? Color(red: 242 / 255, green: 244 / 255, blue: 247 / 255) : Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255)
    }
    static var body: Color { text }
    static var secondary: Color {
        isDarkCanvas ? Color(red: 138 / 255, green: 146 / 255, blue: 158 / 255) : Color(red: 90 / 255, green: 96 / 255, blue: 104 / 255)
    }
    static var muted: Color {
        isDarkCanvas ? Color(red: 85 / 255, green: 92 / 255, blue: 104 / 255) : Color(red: 140 / 255, green: 147 / 255, blue: 157 / 255)
    }
    static var obsidian: Color { Color(red: 9 / 255, green: 10 / 255, blue: 13 / 255) }
    static var accent: Color { isDarkCanvas ? Color.white : obsidian }
    static var onAccent: Color { isDarkCanvas ? obsidian : Color.white }
    static var green: Color { Color(red: 22 / 255, green: 163 / 255, blue: 74 / 255) }
    static var red: Color { Color(red: 220 / 255, green: 38 / 255, blue: 38 / 255) }

    static var live: Color { Color(red: 255 / 255, green: 51 / 255, blue: 75 / 255) }
    static var act: Color { Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255) }
    static var think: Color { Color(red: 129 / 255, green: 140 / 255, blue: 248 / 255) }
    static var hold: Color { Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255) }
    static var fail: Color { Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255) }

    static let r: CGFloat = 6
    static let rCtrl: CGFloat = 999
    static let rCard: CGFloat = 14
    static let rPill = Pace.rPill

    static var speakers: [Color] { [act, green, think, hold, live] }

    static func speaker(_ index: Int) -> Color {
        let current = speakers
        return current[max(0, index) % current.count]
    }
}

/// Every `GroupBox` in the window, reskinned in one place.
///
/// The settings pages build 32 of them and upstream keeps adding more; styling
/// them through the environment means a new one is on Pace the day it lands,
/// with no diff of ours in the file that declares it.
struct PaceGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(HubTheme.secondary)
            configuration.content
                .foregroundColor(HubTheme.body)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Pace.rCard, style: .continuous).fill(HubTheme.card))
        .overlay(
            RoundedRectangle(cornerRadius: Pace.rCard, style: .continuous)
                .strokeBorder(HubTheme.line)
        )
    }
}

private struct HubPageKey: EnvironmentKey {
    static let defaultValue: HubPage = .dictation
}

extension EnvironmentValues {
    /// The page shown, for the colour and the Mochis of its top band.
    var hubPage: HubPage {
        get { self[HubPageKey.self] }
        set { self[HubPageKey.self] = newValue }
    }
}

extension HubPage {
    /// The line under the title of the notch's pages.
    static func notchSubtitle(_ page: HubPage) -> String? {
        switch page {
        case .general:      return "Notch presence, live agent telemetry, and ambient sound cues — synced with HeyApex Desktop."
        case .pills:        return String(localized: "hub.notch.pills")
        case .agents:       return String(localized: "hub.notch.agents")
        case .chat:         return String(localized: "hub.notch.chat")
        case .integrations: return String(localized: "hub.notch.integrations")
        case .voice:        return String(localized: "hub.notch.voice")
        case .shortcuts:    return String(localized: "hub.notch.shortcuts")
        default:            return nil
        }
    }
}

@MainActor
final class HubRouter: ObservableObject {
    @Published var page: HubPage = .dictation
}

/// Opens the Coucou Flow window: the history of the dictations, the Notetaker, the numbers, the
/// dictionary, the snippets, the styles and the settings of the dictation.
@MainActor
final class FlowHubController {
    static let shared = FlowHubController()
    let router = HubRouter()
    let windowState = HubWindowState()
    private var window: NSWindow?
    private var themeObserverToken: NSObjectProtocol?

    private func applyWindowAppearance(_ win: NSWindow) {
        win.appearance = NSAppearance(named: HubTheme.isDarkCanvas ? .darkAqua : .aqua)
        win.backgroundColor = NSColor(HubTheme.window)
    }

    static let showInDockKey = "coucouShowInDock"
    static let openAtLaunchKey = "coucouOpenAtLaunch"

    /// HeyApex Eye in the Dock: off by default when HeyApex Desktop is installed so only one
    /// HeyApex icon occupies the Dock and HeyApex Eye runs cleanly as an accessory companion.
    static var showInDock: Bool {
        get {
            if let stored = UserDefaults.standard.object(forKey: showInDockKey) as? Bool {
                return stored
            }
            return !HeyApexHost.isDesktopInstalled
        }
        set {
            UserDefaults.standard.set(newValue, forKey: showInDockKey)
            NSApp.setActivationPolicy(newValue ? .regular : .accessory)
            if newValue { NSApp.activate(ignoringOtherApps: true) }
        }
    }

    /// Off by default so launching HeyApex Eye does not pop open a second desktop window over HeyApex.
    static var openAtLaunch: Bool {
        get { UserDefaults.standard.object(forKey: openAtLaunchKey) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: openAtLaunchKey) }
    }

    /// Whether macOS opened Coucou at login, rather than you from the Finder, the Dock or Spotlight.
    static func launchedAtLogin() -> Bool {
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) {
            return true
        }
        // A login item started by launchd may come without that flag: the first minutes after
        // the Mac starts count as a login.
        return ProcessInfo.processInfo.systemUptime < 180
    }

    func show(_ page: HubPage? = nil) {
        if let page { router.page = page }
        if let window {
            applyWindowAppearance(window)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        win.title = "HeyApex Eye"
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        applyWindowAppearance(win)
        win.contentView = NSHostingView(rootView: FlowHubView(router: router, windowState: windowState))
        windowState.watch(win)
        win.contentMinSize = NSSize(width: 940, height: 600)
        win.isReleasedWhenClosed = false
        win.setFrameAutosaveName("CoucouFlowWindow")
        if !win.setFrameUsingName("CoucouFlowWindow") { win.center() }
        window = win
        if themeObserverToken == nil {
            themeObserverToken = NotificationCenter.default.addObserver(
                forName: .heyApexThemeDidChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    if let active = self?.window {
                        self?.applyWindowAppearance(active)
                    }
                }
            }
        }
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct FlowHubView: View {
    @ObservedObject var router: HubRouter
    @ObservedObject var windowState: HubWindowState
    @ObservedObject private var themeObserver = PaceThemeObserver.shared
    @AppStorage(HubTheme.darkCanvasKey) private var darkCanvas = false

    var body: some View {
        let _ = themeObserver.revision
        let _ = darkCanvas
        HStack(spacing: 0) {
            HubSidebar(router: router, darkCanvas: $darkCanvas)
            page
                .id("\(router.page.rawValue)-\(darkCanvas)")
                .transition(.opacity)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(HubTheme.window)
        .foregroundColor(HubTheme.text)
        .preferredColorScheme(darkCanvas ? .dark : .light)
        .tint(HubTheme.accent)
        .groupBoxStyle(PaceGroupBoxStyle())
        .environment(\.hubVisible, windowState.visible)
        .environment(\.hubPage, router.page)
        .animation(.easeOut(duration: 0.18), value: router.page)
    }

    @ViewBuilder private var page: some View {
        switch router.page {
        case .dictation:  HubHomePage(router: router)
        case .notes:      HubNotesPage()
        case .insights:   HubInsightsPage()
        case .dictionary: HubDictionaryPage()
        case .snippets:   HubSnippetsPage()
        case .styles:     HubStylesPage(router: router)
        case .settings:   HubSettingsPage()
        case .captures:   HubCapturesPage()
        case .clips:      HubClipsPage()
        case .teammates:  HubTeammatesPage()
        default:
            if let section = router.page.settingsSection {
                VStack(alignment: .leading, spacing: 0) {
                    HubHero(page: router.page, title: router.page.title, subtitle: HubPage.notchSubtitle(router.page))
                        .padding(.horizontal, 28)
                        .padding(.top, 24)
                    SettingsView(embeddedSection: section)
                        .id(section)
                }
            }
        }
    }
}

// MARK: - Sidebar

private struct HubSidebar: View {
    @ObservedObject var router: HubRouter
    @Binding var darkCanvas: Bool
    @ObservedObject private var flow = FlowDictation.shared
    @State private var desktopRunning = HeyApexHost.isDesktopRunning

    private static let voicePages: [HubPage] = [.dictation, .notes, .insights, .dictionary, .snippets, .styles, .settings]
    private static let memoryPages: [HubPage] = [.clips, .captures]
    private static let agentPages: [HubPage] = [.agents, .teammates, .chat, .pills]
    private static let surfacePages: [HubPage] = [.voice, .integrations, .shortcuts, .general]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                HeyApexVesperMarkView(animated: true, size: 17)
                Text(verbatim: "HeyApex Eye")
                    .font(.system(size: 14, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundColor(HubTheme.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    darkCanvas.toggle()
                } label: {
                    Image(systemName: darkCanvas ? "sun.max" : "moon")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(HubTheme.secondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(HubTheme.line))
                }
                .buttonStyle(.plain)
                .help(darkCanvas ? "Switch to Light Stone Canvas" : "Switch to Dark Obsidian Canvas")
            }
            .padding(.top, 36)
            .padding(.bottom, 24)
            .padding(.horizontal, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    spineGroup("VOICE", pages: Self.voicePages)
                    spineGroup("MEMORY", pages: Self.memoryPages)
                    spineGroup("AGENTS", pages: Self.agentPages)
                    spineGroup("SURFACE", pages: Self.surfacePages)
                }
                .padding(.horizontal, 6)
            }
            .scrollIndicators(.never)

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: 8) {
                if HeyApexHost.isDesktopInstalled {
                    Button {
                        HeyApexHost.openDesktop(deepLink: "heyapex://home")
                    } label: {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(desktopRunning ? HubTheme.green : HubTheme.muted)
                                .frame(width: 5.5, height: 5.5)
                            Text(desktopRunning ? "Desktop synced" : "Open HeyApex")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(HubTheme.secondary)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(HubTheme.muted)
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
                status
            }
            .padding(.horizontal, 6)
            .padding(.top, 10)
        }
        .padding(.leading, 22)
        .padding(.trailing, 14)
        .padding(.bottom, 18)
        .frame(width: 204)
        .frame(maxHeight: .infinity)
        .background(HubTheme.sidebar)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            desktopRunning = HeyApexHost.isDesktopRunning
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            desktopRunning = HeyApexHost.isDesktopRunning
        }
    }

    private func spineGroup(_ header: String, pages: [HubPage]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(header)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.9)
                .foregroundColor(HubTheme.muted)
                .padding(.bottom, 2)
            ForEach(pages) { p in
                HubSidebarItem(page: p, selected: router.page == p) { router.page = p }
            }
        }
    }

    @ViewBuilder private var status: some View {
        let ready = flow.isEnabled && flow.trusted
        Button { router.page = .settings } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(ready ? HubTheme.green : (flow.isEnabled ? HubTheme.hold : HubTheme.muted))
                    .frame(width: 5.5, height: 5.5)
                Text(ready ? "Ready · \(flow.key.label)" : (flow.isEnabled ? "Grant Accessibility" : "Dictation paused"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(HubTheme.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
    }
}

/// Canonical Vesper launch-arc square badge shared with HeyApex Desktop & LexLease.
struct HubVesperMark: View {
    var size: CGFloat = 28

    var body: some View {
        Canvas { ctx, sz in
            let rect = CGRect(origin: .zero, size: sz)
            let rr = RoundedRectangle(cornerRadius: sz.width * 0.27, style: .continuous)
            ctx.fill(rr.path(in: rect), with: .color(Color(red: 0.043, green: 0.063, blue: 0.125)))
            ctx.stroke(rr.path(in: rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(Color.white.opacity(0.14)), lineWidth: 1)

            var arc = Path()
            arc.move(to: CGPoint(x: sz.width * 0.24, y: sz.height * 0.74))
            arc.addQuadCurve(
                to: CGPoint(x: sz.width * 0.75, y: sz.height * 0.25),
                control: CGPoint(x: sz.width * 0.42, y: sz.height * 0.36)
            )
            ctx.stroke(
                arc,
                with: .color(Color(red: 0.898, green: 0.976, blue: 0.941)),
                style: StrokeStyle(lineWidth: max(1.8, sz.width * 0.075), lineCap: .round)
            )

            let dotR = max(2.0, sz.width * 0.085)
            let dotCenter = CGPoint(x: sz.width * 0.75, y: sz.height * 0.25)
            let dotRect = CGRect(x: dotCenter.x - dotR, y: dotCenter.y - dotR, width: dotR * 2, height: dotR * 2)
            ctx.fill(Path(ellipseIn: dotRect), with: .color(Pace.mint))
        }
        .frame(width: size, height: size)
    }
}

/// Calm sentence-case section header above a group of pages.
private struct HubSidebarHeader: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(HubTheme.muted)
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
    }
}

private struct HubSidebarItem: View {
    let page: HubPage
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Capsule()
                    .fill(selected ? HubTheme.green : HubTheme.line)
                    .frame(width: selected ? 15 : 9, height: 1.5)
                    .animation(.spring(response: 0.24, dampingFraction: 0.82), value: selected)
                Text(page.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .tracking(-0.1)
                Spacer(minLength: 0)
            }
            .foregroundColor(selected ? HubTheme.text : (hover ? HubTheme.text : HubTheme.secondary))
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Shared pieces

/// HeyApex Eye emblem rendered via the shared `MochiStill` / `HeyApexEyeGlyph` specular glyph.
struct HubMochi: View {
    var size: CGFloat = 28

    var body: some View {
        MochiStill(state: .idle, showBadge: false)
            .frame(width: size, height: size)
    }
}

/// A page: its title, an optional line under it, and the content, scrolling.
struct HubPageScaffold<Trailing: View, Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    @Environment(\.hubPage) private var page

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HubHero(page: page, title: title, subtitle: subtitle, trailing: trailing)
                content()
            }
            .padding(.horizontal, 34)
            .padding(.top, 36)
            .padding(.bottom, 32)
            .frame(maxWidth: 960, alignment: .leading)
        }
        .scrollIndicators(.automatic)
    }
}

extension HubPageScaffold where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = { EmptyView() }
        self.content = content
    }
}

/// A dark rounded card.
struct HubCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Pace.rCard, style: .continuous).fill(HubTheme.card))
            .overlay(RoundedRectangle(cornerRadius: Pace.rCard, style: .continuous).strokeBorder(HubTheme.line))
    }
}

/// Calm sentence-case label above a section or list.
struct HubLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(HubTheme.secondary)
    }
}

/// A row of a settings card: the label on the left, the control on the right.
struct HubRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13.5, weight: .medium))
                if let detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundColor(HubTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.vertical, 2)
    }
}

struct HubDivider: View {
    var body: some View { Rectangle().fill(Pace.line2).frame(height: 1) }
}

/// Mint (primary) or sunken obsidian (secondary) button.
struct HubButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: primary ? .bold : .semibold))
            .foregroundColor(primary ? HubTheme.onAccent : HubTheme.text)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: Pace.rCtrl, style: .continuous)
                .fill(primary ? HubTheme.accent : Pace.sunk))
            .overlay(RoundedRectangle(cornerRadius: Pace.rCtrl, style: .continuous)
                .strokeBorder(primary ? Color.clear : Pace.line))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// A small square icon button (copy, delete).
struct HubIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(hover ? HubTheme.text : HubTheme.muted)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: Pace.rCtrl, style: .continuous)
                    .fill(hover ? Pace.raised2 : Pace.raised))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hover = $0 }
    }
}

/// A text field drawn like the rest of the window.
struct HubField: View {
    let placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void = {}

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: Pace.rCtrl, style: .continuous).fill(HubTheme.field))
            .overlay(RoundedRectangle(cornerRadius: Pace.rCtrl, style: .continuous).strokeBorder(Pace.line))
            .onSubmit(onSubmit)
    }
}

/// Lays its children out in rows, wrapping to the next row when one is full (the dictionary's words).
struct HubWrap: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

extension NSPasteboard {
    /// Copies plain text, as the copy buttons of the window do.
    @MainActor static func copyText(_ text: String) {
        general.clearContents()
        general.setString(text, forType: .string)
    }
}
#endif
