#if !APPSTORE
import AppKit
import ApplicationServices
import AVFoundation
import Combine
import Foundation

enum HeyApexPillPolarity: String, CaseIterable, Identifiable, Sendable {
    case dark
    case light
    case liquidGlass = "liquid-glass"
    case auto

    var id: String { rawValue }

    var label: String {
        switch self {
        case .light:       return "Light glass"
        case .dark:        return "Dark glass"
        case .liquidGlass: return "Liquid glass"
        case .auto:        return "Match app"
        }
    }

    func resolvesLight(paletteIsLight: Bool) -> Bool {
        switch self {
        case .dark:        return false
        case .light:       return true
        case .liquidGlass: return false
        case .auto:        return paletteIsLight
        }
    }

    static func normalize(_ raw: String?) -> HeyApexPillPolarity? {
        guard let v = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
        switch v {
        case "dark": return .dark
        case "light": return .light
        case "liquid-glass", "liquid_glass", "liquidglass", "liquid": return .liquidGlass
        case "auto": return .auto
        default: return nil
        }
    }
}

struct HeyApexAppPermSnapshot: Equatable, Sendable {
    var microphone: Bool? = nil
    var accessibility: Bool? = nil
    var inputMonitoring: Bool? = nil
    var screen: Bool? = nil
}

struct HeyApexTrackerProjectItem: Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var billable: Bool = true
}

struct HeyApexBridgedTrackerState: Equatable, Sendable {
    var running: Bool = false
    var paused: Bool = false
    var idleStopped: Bool = false
    var idleStoppedAtMs: Int64 = 0
    var startedAtMs: Int64 = 0
    var todayMs: Int64 = 0
    var projectId: String = ""
    var projectName: String = ""
    var task: String = ""
    var issueKey: String = ""
    var billable: Bool = true
    var activityPct: Int = 0
    var shotsEnabled: Bool = false
    var shotIntervalMin: Double = 3.0
    var blurFrames: Bool = false
    var snoozedUntilMs: Int64 = 0
    var shotCount: Int = 0
    var projects: [HeyApexTrackerProjectItem] = []
    var recentTasks: [String] = []
}

struct HeyApexRailCounts: Equatable, Sendable {
    var sessions: Int = 0
    var board: Int = 0
    var approvals: Int = 0
    var restCount: Int = 0
    var restNeedsAttention: Bool = false
    var orcaHeadline: String? = nil
    var desktopPerms = HeyApexAppPermSnapshot()
    var tracker = HeyApexBridgedTrackerState()
    var electronSceneActive: Bool = false
    var restStyle: String = "mark"
    var pillFill: String = "solid"
    var pillStyle: String = "pace"
    var accent: String = "mint"
    var pillPinnedOpen: Bool = false
    var markName: String? = nil
    var dictationLanguage: String = "en"
    var dictationAppleFinal: Bool = false
    var dictationMuteBackground: Bool = true
    var dictationAudioMode: String = "takeover"
    var dictationModel: String = "large-v3-turbo"
    var dictationStyle: String = "clean"
    var dictationAppendSpace: Bool = true
    var dictationIndustryPack: String = "realestate"
    var dictationSnippets: String = ""
}

/// Live macOS TCC inspector + stale-grant repair for HeyApex Eye (`ai.heyapex.eye`),
/// paired with bridged permission telemetry from HeyApex Desktop (`com.aboringbusiness.heyapex`).
@MainActor
final class HeyApexPermissionsDoctor: ObservableObject {
    static let shared = HeyApexPermissionsDoctor()

    enum GrantStatus: Equatable {
        case granted
        case notDetermined
        case denied

        var isGranted: Bool { self == .granted }

        var badgeText: String {
            switch self {
            case .granted:       return "Granted"
            case .notDetermined: return "Not set"
            case .denied:        return "Needs access"
            }
        }
    }

    @Published private(set) var microphone: GrantStatus = .notDetermined
    @Published private(set) var accessibility: GrantStatus = .notDetermined
    @Published private(set) var inputMonitoring: GrantStatus = .notDetermined
    @Published private(set) var screenRecording: GrantStatus = .notDetermined

    private var pollTask: Task<Void, Never>?

    private init() {
        refresh()
    }

    func refresh() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            microphone = .granted
        case .notDetermined:
            microphone = .notDetermined
        case .denied, .restricted:
            microphone = .denied
        @unknown default:
            microphone = .notDetermined
        }

        accessibility = AXIsProcessTrusted() ? .granted : .denied
        inputMonitoring = CGPreflightListenEventAccess() ? .granted : .denied
        screenRecording = CGPreflightScreenCaptureAccess() ? .granted : .denied
    }

    /// Global modifier-key monitoring (`NSEvent.addGlobalMonitorForEvents` for `.flagsChanged`)
    /// works when either Accessibility OR Input Monitoring is granted; auto-pasting (`⌘V`) requires Accessibility.
    var canWatchGlobalOptionKey: Bool {
        accessibility.isGranted || inputMonitoring.isGranted
    }

    var canDictateAndPaste: Bool {
        microphone.isGranted && accessibility.isGranted
    }

    func startPolling() {
        guard pollTask == nil else { return }
        refresh()
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.5))
                guard let self, !Task.isCancelled else { return }
                let prevAX = self.accessibility
                let prevIM = self.inputMonitoring
                self.refresh()
                if self.accessibility != prevAX || self.inputMonitoring != prevIM {
                    FlowDictation.shared.recheckTrust()
                }
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func requestMicrophone() {
        if microphone == .notDetermined {
            Task { @MainActor in
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                self.refresh()
                FlowDictation.shared.pill.syncActiveMarker()
            }
        } else {
            openPrivacyPane("Privacy_Microphone")
        }
    }

    func requestAccessibility(resetStaleFirst: Bool = false) {
        if resetStaleFirst, let bundleID = Bundle.main.bundleIdentifier {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            proc.arguments = ["reset", "Accessibility", bundleID]
            try? proc.run()
            proc.waitUntilExit()
        }
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        let ok = AXIsProcessTrustedWithOptions(opts)
        refresh()
        if !ok {
            openPrivacyPane("Privacy_Accessibility")
        }
        FlowDictation.shared.recheckTrust()
    }

    func requestInputMonitoring() {
        let ok = CGRequestListenEventAccess()
        refresh()
        if !ok {
            openPrivacyPane("Privacy_ListenEvent")
        }
        FlowDictation.shared.recheckTrust()
    }

    func requestScreenRecording() {
        let ok = CGRequestScreenCaptureAccess()
        refresh()
        if !ok {
            openPrivacyPane("Privacy_ScreenCapture")
        }
    }

    func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    func openDesktopPermissionsPanel() {
        if !HeyApexHudSync.sendRailAction("launch:settings") {
            HeyApexHost.openDesktop(deepLink: "heyapex://home")
        } else {
            HeyApexHost.openDesktop(deepLink: "heyapex://home")
        }
    }
}

@MainActor
final class HeyApexHudSync: ObservableObject {
    static let shared = HeyApexHudSync()

    static let polarityDefaultsKey = "heyApexMonolithPolarity"
    static let explicitKeyChoiceDefaultsKey = "heyApexExplicitFlowKeyChosen"

    @Published var polarity: HeyApexPillPolarity = {
        if let saved = HeyApexPillPolarity.normalize(UserDefaults.standard.string(forKey: HeyApexHudSync.polarityDefaultsKey)) {
            return saved
        }
        return .dark
    }() {
        didSet {
            UserDefaults.standard.set(polarity.rawValue, forKey: Self.polarityDefaultsKey)
        }
    }

    @Published private(set) var vocabulary: [String] = []
    @Published private(set) var counts = HeyApexRailCounts()

    var isLiquidGlassActive: Bool {
        if polarity == .liquidGlass { return true }
        let style = counts.pillStyle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return style == "liquid-glass" || style == "liquid_glass" || style == "liquidglass"
    }

    private var hudWatchFD: Int32 = -1
    private var hudWatchSource: (any DispatchSourceFileSystemObject)?
    private var notchWatchFD: Int32 = -1
    private var notchWatchSource: (any DispatchSourceFileSystemObject)?
    private var lastSyncedVoiceHold: String?
    private var lastSyncedDictTap: String?
    private var lastBridgedMarkName: String?
    private var lastBridgedAccent: String?
    private var lastBridgedPinnedOpen: Bool?
    private var lastOptimisticTrackerAtMs: Int64 = 0

    static func mapAccentToMarkTint(_ raw: String?) -> HeyApexMarkTint? {
        guard let v = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !v.isEmpty else { return nil }
        switch v {
        case "white": return .white
        case "mint", "petronas", "emerald", "green": return .mint
        case "blue", "cyan", "sky": return .cyan
        case "purple", "violet", "indigo": return .violet
        case "orange", "amber", "gold": return .amber
        case "gradient", "iridescent", "rainbow": return .iridescent
        default: return nil
        }
    }

    func overrideLocalMark(_ raw: String) {
        var nextCounts = counts
        nextCounts.markName = raw
        counts = nextCounts
    }

    nonisolated static var heyApexSupportDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HeyApex", isDirectory: true)
    }

    nonisolated static var hudSettingsURL: URL {
        heyApexSupportDir.appendingPathComponent("hud-settings.json")
    }

    nonisolated static var pillBridgeURL: URL {
        HookServer.supportDir.appendingPathComponent("heyapex-pill-bridge.json")
    }

    nonisolated static var activeMarkerURL: URL {
        HookServer.supportDir.appendingPathComponent("flow-pill.active")
    }

    nonisolated static var actionRequestURL: URL {
        HookServer.supportDir.appendingPathComponent("flow-pill.action.json")
    }

    private init() {
        reloadPillBridge()
    }

    func activateSync() {
        reloadHudSettings(applyHotkeyIfChanged: true)
        reloadPillBridge()
        startWatching()
    }

    func startWatching() {
        if hudWatchSource == nil {
            let dir = Self.heyApexSupportDir
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let fd = open(dir.path, O_EVTONLY)
            if fd >= 0 {
                hudWatchFD = fd
                let src = DispatchSource.makeFileSystemObjectSource(
                    fileDescriptor: fd,
                    eventMask: [.write, .rename, .extend, .attrib],
                    queue: .main
                )
                src.setEventHandler { [weak self] in
                    MainActor.assumeIsolated {
                        self?.reloadHudSettings(applyHotkeyIfChanged: true)
                        self?.reloadPillBridge()
                    }
                }
                src.setCancelHandler {
                    close(fd)
                }
                src.resume()
                hudWatchSource = src
            }
        }

        if notchWatchSource == nil {
            let dir = HookServer.supportDir
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let fd = open(dir.path, O_EVTONLY)
            if fd >= 0 {
                notchWatchFD = fd
                let src = DispatchSource.makeFileSystemObjectSource(
                    fileDescriptor: fd,
                    eventMask: [.write, .rename, .extend],
                    queue: .main
                )
                src.setEventHandler { [weak self] in
                    MainActor.assumeIsolated {
                        self?.reloadPillBridge()
                    }
                }
                src.setCancelHandler {
                    close(fd)
                }
                src.resume()
                notchWatchSource = src
            }
        }
    }

    func reloadHudSettings(applyHotkeyIfChanged: Bool) {
        guard let data = try? Data(contentsOf: Self.hudSettingsURL),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return
        }

        if let rawVocab = json["dictationVocabulary"] as? [String] {
            vocabulary = rawVocab.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        } else if let rawVocabStr = json["dictationVocabulary"] as? String {
            vocabulary = rawVocabStr
                .split(whereSeparator: { $0 == "," || $0 == "\n" })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        if let rawHold = json["voiceHold"] as? String {
            let voiceHoldChosen = (json["voiceHoldChosen"] as? Bool) ?? false
            let normalizedHold = (rawHold == "rightOption" && !voiceHoldChosen) ? "option" : rawHold
            let changed = (normalizedHold != lastSyncedVoiceHold)
            lastSyncedVoiceHold = normalizedHold
            if (applyHotkeyIfChanged && changed) || !UserDefaults.standard.bool(forKey: Self.explicitKeyChoiceDefaultsKey) {
                if let custom = Self.parseCustomHudHoldKey(normalizedHold) {
                    DispatchQueue.main.async {
                        FlowDictation.shared.syncKeyFromDesktop(.custom, customCode: custom.code, customFlags: custom.flags)
                    }
                } else if let mapped = Self.mapHudHoldKey(normalizedHold) {
                    DispatchQueue.main.async {
                        if FlowDictation.shared.key != mapped {
                            FlowDictation.shared.syncKeyFromDesktop(mapped)
                        }
                    }
                }
            }
        }

        if let rawTap = json["dictTap"] as? String {
            let changed = (rawTap != lastSyncedDictTap)
            lastSyncedDictTap = rawTap
            if changed || applyHotkeyIfChanged, let mappedTap = Self.mapHudTapKey(rawTap) {
                DispatchQueue.main.async {
                    FlowDictation.shared.syncTapKeyFromDesktop(mappedTap)
                }
            }
        }

        var nextCounts = counts
        if let rawPol = json["pillPolarity"] as? String,
           let nextPol = HeyApexPillPolarity.normalize(rawPol),
           nextPol != polarity {
            polarity = nextPol
        }
        if let pf = json["pillFill"] as? String, !pf.isEmpty {
            nextCounts.pillFill = pf
        }
        if let rs = json["pillRestStyle"] as? String, !rs.isEmpty {
            nextCounts.restStyle = rs
        }
        if let ps = json["pillStyle"] as? String, !ps.isEmpty {
            nextCounts.pillStyle = ps
        }
        if let ppo = json["pillPinnedOpen"] as? Bool {
            nextCounts.pillPinnedOpen = ppo
            if ppo != lastBridgedPinnedOpen {
                lastBridgedPinnedOpen = ppo
                DispatchQueue.main.async {
                    if FlowDictation.shared.pill.model.pinnedOpen != ppo {
                        FlowDictation.shared.pill.model.pinnedOpen = ppo
                    }
                }
            }
        }
        if let acc = json["accent"] as? String, !acc.isEmpty {
            nextCounts.accent = acc
            if acc != lastBridgedAccent {
                lastBridgedAccent = acc
                if let tint = Self.mapAccentToMarkTint(acc) {
                    DispatchQueue.main.async {
                        FlowDictation.shared.pill.model.markTint = tint
                    }
                }
            }
        }
        if let dl = json["dictationLanguage"] as? String, !dl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            nextCounts.dictationLanguage = dl.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let af = json["dictationAppleFinal"] as? Bool {
            nextCounts.dictationAppleFinal = af
        }
        if let mb = json["dictationMuteBackground"] as? Bool {
            nextCounts.dictationMuteBackground = mb
        }
        if let am = json["dictationAudioMode"] as? String, !am.isEmpty {
            nextCounts.dictationAudioMode = am
        }
        if let dm = json["dictationModel"] as? String, !dm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            nextCounts.dictationModel = dm.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let ds = json["dictationStyle"] as? String, !ds.isEmpty {
            nextCounts.dictationStyle = ds
        }
        if let aspace = json["dictationAppendSpace"] as? Bool {
            nextCounts.dictationAppendSpace = aspace
        }
        if let ip = json["dictationIndustryPack"] as? String {
            nextCounts.dictationIndustryPack = ip
        }
        if let sn = json["dictationSnippets"] as? String {
            nextCounts.dictationSnippets = sn
        }
        if nextCounts != counts {
            counts = nextCounts
        }
    }

    private func consumeDesktopActionIfNeeded() {
        guard let data = try? Data(contentsOf: Self.actionRequestURL),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let action = json["action"] as? String else {
            return
        }
        guard action == "cancelDictation" else {
            return
        }
        try? FileManager.default.removeItem(at: Self.actionRequestURL)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if let ts = (json["ts"] as? NSNumber)?.int64Value ?? (json["atMs"] as? NSNumber)?.int64Value,
           abs(nowMs - ts) > 15_000 {
            return
        }
        let reason = json["reason"] as? String
        FlowDictation.shared.cancelFromDesktopBridge(reason: reason)
    }

    func reloadPillBridge() {
        consumeDesktopActionIfNeeded()
        guard let data = try? Data(contentsOf: Self.pillBridgeURL),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return
        }
        if let rawPol = json["polarity"] as? String,
           let nextPol = HeyApexPillPolarity.normalize(rawPol),
           nextPol != polarity {
            polarity = nextPol
        }
        var nextCounts = counts
        if let map = json["counts"] as? [String: Any] {
            nextCounts.sessions = (map["sessions"] as? Int) ?? 0
            nextCounts.board = (map["board"] as? Int) ?? 0
            nextCounts.approvals = (map["approvals"] as? Int) ?? 0
        }
        if let rc = json["restCount"] as? Int {
            nextCounts.restCount = max(0, rc)
        }
        if let tone = json["restTone"] as? String {
            nextCounts.restNeedsAttention = (tone == "needs")
        }
        nextCounts.orcaHeadline = (json["orcaHeadline"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawSceneKind = (json["electronSceneKind"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let isRichElectronScene = !rawSceneKind.isEmpty && rawSceneKind != "idle" && rawSceneKind != "launcher"
        if let sceneActive = json["electronSceneActive"] as? Bool {
            nextCounts.electronSceneActive = sceneActive && isRichElectronScene
        } else {
            nextCounts.electronSceneActive = false
        }
        if let rs = json["restStyle"] as? String, !rs.isEmpty {
            nextCounts.restStyle = rs
        }
        if let pf = (json["pillFill"] as? String) ?? (json["fill"] as? String), !pf.isEmpty {
            nextCounts.pillFill = pf
        }
        if let ps = (json["pillStyle"] as? String) ?? (json["theme"] as? String), !ps.isEmpty {
            nextCounts.pillStyle = ps
        }
        if let ppo = json["pillPinnedOpen"] as? Bool {
            nextCounts.pillPinnedOpen = ppo
            if ppo != lastBridgedPinnedOpen {
                lastBridgedPinnedOpen = ppo
                DispatchQueue.main.async {
                    if FlowDictation.shared.pill.model.pinnedOpen != ppo {
                        FlowDictation.shared.pill.model.pinnedOpen = ppo
                    }
                }
            }
        }
        if let acc = json["accent"] as? String, !acc.isEmpty {
            nextCounts.accent = acc
            if acc != lastBridgedAccent {
                lastBridgedAccent = acc
                if let tint = Self.mapAccentToMarkTint(acc) {
                    DispatchQueue.main.async {
                        FlowDictation.shared.pill.model.markTint = tint
                    }
                }
            }
        }
        if let mn = json["markName"] as? String, !mn.isEmpty, mn != lastBridgedMarkName {
            let wasInitialRead = (lastBridgedMarkName == nil)
            lastBridgedMarkName = mn
            if let savedLocal = UserDefaults.standard.string(forKey: "heyApexPillMarkKind"),
               !savedLocal.isEmpty,
               wasInitialRead {
                nextCounts.markName = savedLocal
            } else {
                nextCounts.markName = mn
            }
        }
        if let perms = json["permissions"] as? [String: Any] {
            nextCounts.desktopPerms = HeyApexAppPermSnapshot(
                microphone: perms["microphone"] as? Bool,
                accessibility: perms["accessibility"] as? Bool,
                inputMonitoring: perms["inputMonitoring"] as? Bool,
                screen: perms["screen"] as? Bool
            )
        }
        if let trk = json["tracker"] as? [String: Any] {
            var parsed = HeyApexBridgedTrackerState()
            parsed.running = (trk["running"] as? Bool) ?? false
            parsed.paused = (trk["paused"] as? Bool) ?? false
            parsed.idleStopped = (trk["idleStopped"] as? Bool) ?? false
            if let v = trk["idleStoppedAtMs"] as? NSNumber { parsed.idleStoppedAtMs = v.int64Value }
            if let v = trk["startedAtMs"] as? NSNumber { parsed.startedAtMs = v.int64Value }
            if let v = trk["todayMs"] as? NSNumber { parsed.todayMs = v.int64Value }
            parsed.projectId = (trk["projectId"] as? String) ?? ""
            parsed.projectName = (trk["projectName"] as? String) ?? ""
            parsed.task = (trk["task"] as? String) ?? ""
            parsed.issueKey = (trk["issueKey"] as? String) ?? ""
            parsed.billable = (trk["billable"] as? Bool) ?? true
            if let v = trk["activityPct"] as? NSNumber { parsed.activityPct = max(0, min(100, v.intValue)) }
            parsed.shotsEnabled = (trk["shotsEnabled"] as? Bool) ?? false
            if let v = trk["shotIntervalMin"] as? NSNumber { parsed.shotIntervalMin = max(0.5, v.doubleValue) }
            parsed.blurFrames = (trk["blurFrames"] as? Bool) ?? false
            if let v = trk["snoozedUntilMs"] as? NSNumber { parsed.snoozedUntilMs = v.int64Value }
            if let v = trk["shotCount"] as? NSNumber { parsed.shotCount = max(0, v.intValue) }
            if let rawProjs = trk["projects"] as? [[String: Any]] {
                parsed.projects = rawProjs.compactMap { item in
                    guard let id = item["id"] as? String, !id.isEmpty else { return nil }
                    let name = (item["name"] as? String) ?? "Project"
                    let bill = (item["billable"] as? Bool) ?? true
                    return HeyApexTrackerProjectItem(id: id, name: name, billable: bill)
                }
            }
            if let rawRecent = trk["recentTasks"] as? [String] {
                parsed.recentTasks = rawRecent.filter { !$0.isEmpty }
            }
            nextCounts.tracker = parsed
        } else {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            if nowMs - lastOptimisticTrackerAtMs > 4_000 {
                nextCounts.tracker = Self.loadDesktopTrackingFallback()
            }
        }
        if nextCounts != counts {
            counts = nextCounts
        }
    }

    static func mapHudTapKey(_ raw: String) -> FlowTapKey? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "option", "alt":
            return .option
        case "leftOption", "leftAlt":
            return .leftOption
        case "rightOption", "rightAlt":
            return .rightOption
        case "control", "ctrl":
            return .control
        case "leftControl", "leftCtrl":
            return .leftControl
        case "rightControl", "rightCtrl":
            return .rightControl
        case "command", "meta", "leftCommand", "rightCommand":
            return .command
        case "shift", "leftShift", "rightShift":
            return .shift
        case "fn", "globe":
            return .fn
        case "off", "none", "disabled":
            return .off
        default:
            return nil
        }
    }

    static func parseCustomHudHoldKey(_ raw: String) -> (code: UInt16, flags: UInt)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("custom:") else { return nil }
        let parts = trimmed.split(separator: ":")
        guard parts.count == 3,
              let code = UInt16(parts[1]),
              let flags = UInt(parts[2]) else { return nil }
        return (code, flags)
    }

    static func mapHudHoldKey(_ raw: String) -> FlowKey? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "option", "alt":
            return .option
        case "leftOption", "leftAlt":
            return .leftOption
        case "rightOption", "rightAlt":
            return .rightOption
        case "fn", "globe":
            return .fn
        case "command", "meta":
            return .command
        case "leftCommand", "leftMeta":
            return .leftCommand
        case "rightMeta", "rightCommand":
            return .rightCommand
        case "control", "ctrl":
            return .control
        case "leftControl", "leftCtrl":
            return .leftControl
        case "rightCtrl", "rightControl":
            return .rightControl
        case "shift":
            return .shift
        case "leftShift":
            return .leftShift
        case "rightShift":
            return .rightShift
        default:
            return nil
        }
    }

    static func writeHudDictationPrefs(voiceHold: String?, dictTap: String?) {
        let url = hudSettingsURL
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var json: [String: Any] = [:]
        if let data = try? Data(contentsOf: url),
           let existing = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            json = existing
        }
        if let voiceHold {
            shared.lastSyncedVoiceHold = voiceHold
            json["voiceHold"] = voiceHold
            json["voiceHoldChosen"] = true
        }
        if let dictTap {
            shared.lastSyncedDictTap = dictTap
            json["dictTap"] = dictTap
        }
        guard let out = try? JSONSerialization.data(withJSONObject: json, options: []) else { return }
        let tmp = dir.appendingPathComponent(".hud-settings.\(UUID().uuidString).tmp")
        do {
            try out.write(to: tmp, options: .atomic)
            _ = try fm.replaceItemAt(url, withItemAt: tmp)
        } catch {
            try? fm.removeItem(at: tmp)
        }
    }

    static let realEstateTerms: [String] = [
        "HeyApex", "MLS", "CMA", "escrow", "earnest money", "contingencies",
        "HOA", "closing disclosure", "appraisal", "counteroffer", "buyer representation",
        "listing agreement", "pre-approval", "walkthrough", "cap rate"
    ]

    func combinedPromptWords(flowWords: [String]) -> String? {
        var seen = Set<String>()
        var merged: [String] = []
        let packTerms = counts.dictationIndustryPack.lowercased() == "realestate" ? Self.realEstateTerms : []
        for w in flowWords + vocabulary + packTerms {
            let trimmed = w.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                merged.append(trimmed)
            }
        }
        guard !merged.isEmpty else { return nil }
        return String(merged.joined(separator: ", ").prefix(880))
    }

    static func writeActiveMarker(visible: Bool, edge: FlowPillEdge, key: FlowKey, tapKey: FlowTapKey = .option, polarity: HeyApexPillPolarity) {
        let url = activeMarkerURL
        let fm = FileManager.default
        if !visible {
            try? fm.removeItem(at: url)
            return
        }
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let micOK = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let axOK = AXIsProcessTrusted()
        let imOK = CGPreflightListenEventAccess()
        let screenOK = CGPreflightScreenCaptureAccess()
        let payload: [String: Any] = [
            "pid": Int(ProcessInfo.processInfo.processIdentifier),
            "bundleId": "ai.heyapex.eye",
            "edge": edge.rawValue,
            "key": key.rawValue,
            "tapKey": tapKey.rawValue,
            "polarity": polarity.rawValue,
            "trusted": axOK,
            "canWatchKeys": axOK || imOK,
            "micGranted": micOK,
            "permissions": [
                "microphone": micOK,
                "accessibility": axOK,
                "inputMonitoring": imOK,
                "screen": screenOK
            ],
            "updatedAtMs": Int64(Date().timeIntervalSince1970 * 1000)
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else { return }
        let tmp = dir.appendingPathComponent(".flow-pill.active.\(UUID().uuidString).tmp")
        do {
            try data.write(to: tmp, options: .atomic)
            _ = try fm.replaceItemAt(url, withItemAt: tmp)
        } catch {
            try? data.write(to: url, options: .atomic)
            try? fm.removeItem(at: tmp)
        }
    }

    nonisolated static var desktopTrackingStateURL: URL {
        heyApexSupportDir.appendingPathComponent("tracking-state.json")
    }

    nonisolated static func loadDesktopTrackingFallback() -> HeyApexBridgedTrackerState {
        var parsed = HeyApexBridgedTrackerState()
        guard let data = try? Data(contentsOf: desktopTrackingStateURL),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return parsed
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        parsed.shotsEnabled = (json["shotsEnabled"] as? Bool) ?? false
        if let v = json["shotIntervalMin"] as? NSNumber { parsed.shotIntervalMin = max(0.5, v.doubleValue) }
        parsed.blurFrames = (json["blurFrames"] as? Bool) ?? false
        if let v = json["privateSnoozeUntilMs"] as? NSNumber, v.int64Value > nowMs {
            parsed.snoozedUntilMs = v.int64Value
        }
        if let rawProjs = json["projects"] as? [[String: Any]] {
            parsed.projects = rawProjs.prefix(12).compactMap { item in
                guard let id = item["id"] as? String, !id.isEmpty else { return nil }
                let name = (item["name"] as? String) ?? "Project"
                let bill = (item["billable"] as? Bool) ?? true
                return HeyApexTrackerProjectItem(id: id, name: name, billable: bill)
            }
        }
        let currentId = json["currentId"] as? String
        let acts = (json["activities"] as? [[String: Any]]) ?? []
        let cal = Calendar.current
        let todayStartMs = Int64(cal.startOfDay(for: Date()).timeIntervalSince1970 * 1000)
        var todaySum: Int64 = 0
        var openAct: [String: Any]? = nil
        var seenTasks = Set<String>()
        for a in acts {
            let status = (a["status"] as? String) ?? ""
            let id = (a["id"] as? String) ?? ""
            if let currentId, !currentId.isEmpty, id == currentId, status == "open" {
                openAct = a
            }
            if let st = (a["startedAt"] as? NSNumber)?.int64Value, st >= todayStartMs {
                let end = status == "open" ? nowMs : ((a["endedAt"] as? NSNumber)?.int64Value ?? st)
                todaySum += max(0, end - st)
            }
            if let desc = (a["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !desc.isEmpty, desc != "Untitled work", seenTasks.count < 6 {
                let key = desc.lowercased()
                if seenTasks.insert(key).inserted {
                    parsed.recentTasks.append(String(desc.prefix(96)))
                }
            }
        }
        parsed.todayMs = todaySum
        let shots = (json["shots"] as? [[String: Any]]) ?? []
        if let openAct {
            parsed.running = true
            parsed.startedAtMs = (openAct["startedAt"] as? NSNumber)?.int64Value ?? nowMs
            parsed.projectId = (openAct["projectId"] as? String) ?? ""
            parsed.projectName = (openAct["projectName"] as? String) ?? ""
            parsed.task = (openAct["description"] as? String) ?? ""
            parsed.billable = (openAct["billable"] as? Bool) ?? true
            if let pct = openAct["activityPct"] as? NSNumber {
                parsed.activityPct = max(0, min(100, pct.intValue))
            }
            let openId = (openAct["id"] as? String) ?? ""
            parsed.shotCount = shots.filter { ($0["activityId"] as? String) == openId }.count
        } else {
            parsed.shotCount = shots.count
            if let lastStop = json["lastStop"] as? [String: Any] {
                let reason = (lastStop["reason"] as? String) ?? ""
                parsed.paused = (reason == "pause")
                parsed.idleStopped = (reason == "idle")
                parsed.idleStoppedAtMs = (lastStop["endedAt"] as? NSNumber)?.int64Value ?? 0
                parsed.projectId = (lastStop["projectId"] as? String) ?? ""
                parsed.projectName = (lastStop["projectName"] as? String) ?? ""
                parsed.task = (lastStop["description"] as? String) ?? ""
                parsed.billable = (lastStop["billable"] as? Bool) ?? true
            }
        }
        return parsed
    }

    @discardableResult
    func dispatchTrackerAction(_ actionId: String, payload: [String: Any]? = nil) -> String {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        lastOptimisticTrackerAtMs = nowMs
        var next = counts
        var t = next.tracker
        var feedback = "Updated"

        if actionId == "tracker:start" {
            let desc = (payload?["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !desc.isEmpty { t.task = desc }
            else if t.task.isEmpty { t.task = "Tracked work session" }
            if let pid = payload?["projectId"] as? String, !pid.isEmpty {
                t.projectId = pid
                if let hit = t.projects.first(where: { $0.id == pid }) { t.projectName = hit.name }
            }
            if let bill = payload?["billable"] as? Bool { t.billable = bill }
            t.running = true
            t.paused = false
            t.idleStopped = false
            t.startedAtMs = nowMs
            feedback = "Timer started"
        } else if actionId == "tracker:pause" {
            if t.running, t.startedAtMs > 0 {
                t.todayMs += max(0, nowMs - t.startedAtMs)
            }
            t.running = false
            t.paused = true
            t.startedAtMs = 0
            feedback = "Timer paused"
        } else if actionId == "tracker:resume" {
            t.running = true
            t.paused = false
            t.idleStopped = false
            t.startedAtMs = nowMs
            feedback = "Timer resumed"
        } else if actionId == "tracker:stop" {
            if t.running, t.startedAtMs > 0 {
                t.todayMs += max(0, nowMs - t.startedAtMs)
            }
            t.running = false
            t.paused = false
            t.idleStopped = false
            t.startedAtMs = 0
            feedback = "Session saved"
        } else if actionId == "tracker:toggle" {
            if t.running {
                if t.startedAtMs > 0 { t.todayMs += max(0, nowMs - t.startedAtMs) }
                t.running = false
                t.paused = false
                t.startedAtMs = 0
                feedback = "Session saved"
            } else {
                t.running = true
                t.paused = false
                t.idleStopped = false
                t.startedAtMs = nowMs
                if t.task.isEmpty { t.task = "Tracked work session" }
                feedback = "Timer started"
            }
        } else if actionId == "tracker:task" {
            if let desc = (payload?["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !desc.isEmpty {
                t.task = desc
                feedback = "Task updated"
            }
        } else if actionId == "tracker:manual" {
            let mins = (payload?["durationMin"] as? Int) ?? ((payload?["durationMin"] as? NSNumber)?.intValue ?? 30)
            if mins > 0 {
                t.todayMs += Int64(mins) * 60_000
                t.idleStopped = false
                feedback = "Logged \(mins)m manual time"
            }
        } else if actionId == "tracker:billable:toggle" {
            t.billable.toggle()
            feedback = t.billable ? "Marked billable ($)" : "Marked non-billable"
        } else if actionId == "tracker:shots:toggle" {
            t.shotsEnabled.toggle()
            feedback = t.shotsEnabled ? "Screenshots enabled" : "Screenshots paused"
        } else if actionId == "tracker:blur:toggle" {
            t.blurFrames.toggle()
            feedback = t.blurFrames ? "Privacy blur enabled" : "Privacy blur off"
        } else if actionId == "tracker:snooze:toggle" {
            if t.snoozedUntilMs > nowMs {
                t.snoozedUntilMs = 0
                feedback = "Snooze cleared"
            } else {
                t.snoozedUntilMs = nowMs + 15 * 60_000
                feedback = "Screenshots snoozed 15m"
            }
        } else if actionId == "tracker:discard-last" {
            if t.shotCount > 0 {
                t.shotCount -= 1
                feedback = "Discarded last screenshot"
            } else {
                feedback = "No recent screenshot to discard"
            }
        } else if actionId.hasPrefix("tracker:interval:") {
            let raw = String(actionId.dropFirst("tracker:interval:".count))
            if let val = Double(raw), val > 0 {
                t.shotIntervalMin = val
                let lbl = val < 1 ? "\(Int(round(val * 60)))s" : "\(Int(round(val)))m"
                feedback = "Capture cadence: \(lbl)"
            }
        } else if actionId.hasPrefix("tracker:project:") {
            let pid = String(actionId.dropFirst("tracker:project:".count))
            t.projectId = pid
            if let hit = t.projects.first(where: { $0.id == pid }) {
                t.projectName = hit.name
                t.billable = hit.billable
                feedback = "Project: \(hit.name)"
            } else {
                feedback = "Project updated"
            }
        }

        next.tracker = t
        counts = next

        let wrote = Self.sendRailAction(actionId, payload: payload, requireDesktopRunning: false)
        if !HeyApexHost.isDesktopRunning, HeyApexHost.isDesktopInstalled, wrote {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/HeyApex.app"), configuration: cfg)
        }
        return feedback
    }

    static func sendRailAction(_ actionId: String, payload: [String: Any]? = nil, requireDesktopRunning: Bool = true) -> Bool {
        if requireDesktopRunning && !HeyApexHost.isDesktopRunning { return false }
        let dir = actionRequestURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var envelope: [String: Any] = [
            "id": UUID().uuidString,
            "action": actionId,
            "atMs": Int64(Date().timeIntervalSince1970 * 1000)
        ]
        if let payload, !payload.isEmpty {
            envelope["payload"] = payload
        }
        guard let data = try? JSONSerialization.data(withJSONObject: envelope) else { return false }
        let tmp = dir.appendingPathComponent(".flow-pill.action.\(UUID().uuidString).tmp")
        do {
            try data.write(to: tmp, options: .atomic)
            _ = try FileManager.default.replaceItemAt(actionRequestURL, withItemAt: tmp)
            return true
        } catch {
            try? data.write(to: actionRequestURL, options: .atomic)
            try? FileManager.default.removeItem(at: tmp)
            return FileManager.default.fileExists(atPath: actionRequestURL.path)
        }
    }
}
#endif
