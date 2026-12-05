#if !APPSTORE
import AppKit
import Combine
import Foundation

enum HeyApexPillPolarity: String, CaseIterable, Identifiable, Sendable {
    case dark
    case light
    case auto

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dark:  return "Dark glass"
        case .light: return "Light glass"
        case .auto:  return "Match app"
        }
    }

    func resolvesLight(paletteIsLight: Bool) -> Bool {
        switch self {
        case .dark:  return false
        case .light: return true
        case .auto:  return paletteIsLight
        }
    }

    static func normalize(_ raw: String?) -> HeyApexPillPolarity? {
        guard let v = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
        switch v {
        case "dark": return .dark
        case "light": return .light
        case "auto": return .auto
        default: return nil
        }
    }
}

struct HeyApexRailCounts: Equatable, Sendable {
    var sessions: Int = 0
    var board: Int = 0
    var approvals: Int = 0
    var restCount: Int = 0
    var restNeedsAttention: Bool = false
    var orcaHeadline: String? = nil
}

@MainActor
final class HeyApexHudSync: ObservableObject {
    static let shared = HeyApexHudSync()

    static let polarityDefaultsKey = "heyApexPillPolarity"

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

    private var hudWatchFD: Int32 = -1
    private var hudWatchSource: (any DispatchSourceFileSystemObject)?
    private var notchWatchFD: Int32 = -1
    private var notchWatchSource: (any DispatchSourceFileSystemObject)?
    private var lastSyncedVoiceHold: String?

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
        reloadHudSettings(applyHotkeyIfChanged: false)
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

        if let rawHold = json["voiceHold"] as? String, rawHold != lastSyncedVoiceHold {
            lastSyncedVoiceHold = rawHold
            if applyHotkeyIfChanged || UserDefaults.standard.object(forKey: FlowDictation.keyKey) == nil {
                if let mapped = Self.mapHudHoldKey(rawHold), FlowDictation.shared.key != mapped {
                    FlowDictation.shared.key = mapped
                }
            }
        }
    }

    func reloadPillBridge() {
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
        if nextCounts != counts {
            counts = nextCounts
        }
    }

    static func mapHudHoldKey(_ raw: String) -> FlowKey? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "rightAlt", "alt": return .rightOption
        case "fn": return .fn
        case "rightMeta": return .rightCommand
        case "rightCtrl": return .rightControl
        default: return nil
        }
    }

    func combinedPromptWords(flowWords: [String]) -> String? {
        var seen = Set<String>()
        var merged: [String] = []
        for w in flowWords + vocabulary {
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

    static func writeActiveMarker(visible: Bool, edge: FlowPillEdge, key: FlowKey, polarity: HeyApexPillPolarity) {
        let url = activeMarkerURL
        let fm = FileManager.default
        if !visible {
            try? fm.removeItem(at: url)
            return
        }
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let payload: [String: Any] = [
            "pid": Int(ProcessInfo.processInfo.processIdentifier),
            "bundleId": "ai.heyapex.eye",
            "edge": edge.rawValue,
            "key": key.rawValue,
            "polarity": polarity.rawValue,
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

    static func sendRailAction(_ actionId: String) -> Bool {
        guard HeyApexHost.isDesktopRunning else { return false }
        let dir = actionRequestURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let payload: [String: Any] = [
            "id": UUID().uuidString,
            "action": actionId,
            "atMs": Int64(Date().timeIntervalSince1970 * 1000)
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return false }
        let tmp = dir.appendingPathComponent(".flow-pill.action.\(UUID().uuidString).tmp")
        do {
            try data.write(to: tmp, options: .atomic)
            _ = try FileManager.default.replaceItemAt(actionRequestURL, withItemAt: tmp)
            return true
        } catch {
            do {
                try data.write(to: actionRequestURL, options: .atomic)
                try? FileManager.default.removeItem(at: tmp)
                return true
            } catch {
                try? FileManager.default.removeItem(at: tmp)
                return false
            }
        }
    }
}
#endif
