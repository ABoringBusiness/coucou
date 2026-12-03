import Combine
import Foundation
import SwiftUI
#if os(macOS)
import Darwin
#endif

public extension Notification.Name {
    static let heyApexThemeDidChange = Notification.Name("ai.heyapex.eye.themeDidChange")
}

public enum PaceCoreTheme: String, CaseIterable, Sendable, Codable {
    case pace
    case mono
    case qoves
    case heysaga

    public static func normalize(_ raw: String?) -> PaceCoreTheme {
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !key.isEmpty else {
            return .pace
        }
        switch key {
        case "pace", "workshop", "linear", "slack", "notion", "wow-electric":
            return .pace
        case "mono", "onyx", "kern", "essentials":
            return .mono
        case "qoves", "frosted", "atelier", "superhuman", "raycast", "wow":
            return .qoves
        case "heysaga", "apex":
            return .heysaga
        default:
            return .pace
        }
    }
}

public enum PaceColorMode: String, CaseIterable, Sendable, Codable {
    case light
    case dark

    public static func normalize(_ raw: String?) -> PaceColorMode {
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .dark
        }
        return key == "light" ? .light : .dark
    }
}

public struct PaceCustomTokens: Equatable, Sendable, Codable {
    public var bg: String?
    public var surface: String?
    public var text: String?
    public var muted: String?
    public var border: String?
    public var accent: String?
    public var accentInk: String?
    public var radius: Double?

    public init(
        bg: String? = nil,
        surface: String? = nil,
        text: String? = nil,
        muted: String? = nil,
        border: String? = nil,
        accent: String? = nil,
        accentInk: String? = nil,
        radius: Double? = nil
    ) {
        self.bg = Pace.cleanHex(bg)
        self.surface = Pace.cleanHex(surface)
        self.text = Pace.cleanHex(text)
        self.muted = Pace.cleanHex(muted)
        self.border = Pace.cleanHex(border)
        self.accent = Pace.cleanHex(accent)
        self.accentInk = Pace.cleanHex(accentInk)
        self.radius = radius
    }

    public var isEmpty: Bool {
        bg == nil && surface == nil && text == nil && muted == nil && border == nil && accent == nil && accentInk == nil && radius == nil
    }
}

public struct PaceRGB: Equatable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public var tuple: (Double, Double, Double) { (r, g, b) }
}

public struct PacePalette: Equatable, Sendable {
    public let theme: PaceCoreTheme
    public let mode: PaceColorMode
    public let isLight: Bool
    public let groundHex: String
    public let surfaceHex: String
    public let cardHex: String
    public let fieldHex: String
    public let inkHex: String
    public let bodyHex: String
    public let ink2Hex: String
    public let ink3Hex: String
    public let mintHex: String
    public let mint2Hex: String
    public let onMintHex: String
    public let borderHex: String?
    public let r: CGFloat
    public let rCtrl: CGFloat
    public let rCard: CGFloat
    public let rIslandCard: CGFloat
    public let orbTop: PaceRGB
    public let orbMid: PaceRGB
    public let orbBottom: PaceRGB

    public static func resolve(
        theme: PaceCoreTheme,
        mode: PaceColorMode,
        custom: PaceCustomTokens? = nil
    ) -> PacePalette {
        let base = Self.basePalette(theme: theme, mode: mode)
        guard let custom, !custom.isEmpty else { return base }

        let bg = custom.bg ?? base.surfaceHex
        let surf = custom.surface ?? base.cardHex
        let txt = custom.text ?? base.inkHex
        let mut = custom.muted ?? base.ink2Hex
        let acc = custom.accent ?? base.mintHex
        let accInk = custom.accentInk ?? base.onMintHex
        let customR = custom.radius.map { CGFloat(max(0, min(28, $0))) }

        let inferredLight: Bool = {
            if let customBg = custom.bg, let rgb = Pace.hexToRGB(customBg) {
                let lum = 0.2126 * rgb.r + 0.7152 * rgb.g + 0.0722 * rgb.b
                return lum > 0.52
            }
            return base.isLight
        }()

        let orb: (PaceRGB, PaceRGB, PaceRGB) = {
            if let accHex = custom.accent, let c = Pace.hexToRGB(accHex) {
                let top = PaceRGB(min(1, c.r * 1.08 + 0.04), min(1, c.g * 1.08 + 0.04), min(1, c.b * 1.08 + 0.04))
                let mid = c
                let bot = PaceRGB(max(0, c.r * 0.58), max(0, c.g * 0.58), min(1, max(0.18, c.b * 0.82)))
                return (top, mid, bot)
            }
            return (base.orbTop, base.orbMid, base.orbBottom)
        }()

        return PacePalette(
            theme: theme,
            mode: inferredLight ? .light : .dark,
            isLight: inferredLight,
            groundHex: custom.bg ?? base.groundHex,
            surfaceHex: bg,
            cardHex: surf,
            fieldHex: surf,
            inkHex: txt,
            bodyHex: txt,
            ink2Hex: mut,
            ink3Hex: mut,
            mintHex: acc,
            mint2Hex: acc,
            onMintHex: accInk,
            borderHex: custom.border,
            r: customR.map { max(2, min(14, $0 * 0.65)) } ?? base.r,
            rCtrl: customR ?? base.rCtrl,
            rCard: customR.map { max(4, $0 + 2) } ?? base.rCard,
            rIslandCard: customR.map { max(8, $0 + 4) } ?? base.rIslandCard,
            orbTop: orb.0,
            orbMid: orb.1,
            orbBottom: orb.2
        )
    }

    private static func basePalette(theme: PaceCoreTheme, mode: PaceColorMode) -> PacePalette {
        switch (theme, mode) {
        case (.pace, .dark):
            return PacePalette(
                theme: .pace,
                mode: .dark,
                isLight: false,
                groundHex: "#0B0B0D",
                surfaceHex: "#131316",
                cardHex: "#1B1B1F",
                fieldHex: "#25252A",
                inkHex: "#F4F4F6",
                bodyHex: "#DCE0E6",
                ink2Hex: "#C8C8D0",
                ink3Hex: "#9696A0",
                mintHex: "#34D399",
                mint2Hex: "#55F4A6",
                onMintHex: "#04150C",
                borderHex: nil,
                r: 5,
                rCtrl: 8,
                rCard: 12,
                rIslandCard: 14,
                orbTop: PaceRGB(0.20, 0.90, 0.62),
                orbMid: PaceRGB(0.12, 0.82, 0.96),
                orbBottom: PaceRGB(0.24, 0.18, 0.96)
            )
        case (.pace, .light):
            return PacePalette(
                theme: .pace,
                mode: .light,
                isLight: true,
                groundHex: "#F3F3F6",
                surfaceHex: "#FAFAFC",
                cardHex: "#FFFFFF",
                fieldHex: "#EEEEF2",
                inkHex: "#111113",
                bodyHex: "#27272A",
                ink2Hex: "#3F3F46",
                ink3Hex: "#52525B",
                mintHex: "#10B981",
                mint2Hex: "#0D9468",
                onMintHex: "#FFFFFF",
                borderHex: nil,
                r: 5,
                rCtrl: 8,
                rCard: 12,
                rIslandCard: 14,
                orbTop: PaceRGB(0.06, 0.73, 0.51),
                orbMid: PaceRGB(0.08, 0.65, 0.78),
                orbBottom: PaceRGB(0.22, 0.34, 0.86)
            )
        case (.mono, .dark):
            return PacePalette(
                theme: .mono,
                mode: .dark,
                isLight: false,
                groundHex: "#09090C",
                surfaceHex: "#111114",
                cardHex: "#18181C",
                fieldHex: "#202026",
                inkHex: "#F4F4F6",
                bodyHex: "#E4E4E7",
                ink2Hex: "#C4C4CC",
                ink3Hex: "#9898A2",
                mintHex: "#F4F4F6",
                mint2Hex: "#E4E4E7",
                onMintHex: "#09090B",
                borderHex: nil,
                r: 3,
                rCtrl: 5,
                rCard: 6,
                rIslandCard: 10,
                orbTop: PaceRGB(0.96, 0.96, 0.97),
                orbMid: PaceRGB(0.76, 0.76, 0.80),
                orbBottom: PaceRGB(0.46, 0.46, 0.52)
            )
        case (.mono, .light):
            return PacePalette(
                theme: .mono,
                mode: .light,
                isLight: true,
                groundHex: "#ECECEE",
                surfaceHex: "#F4F4F5",
                cardHex: "#FFFFFF",
                fieldHex: "#EAEAEF",
                inkHex: "#09090B",
                bodyHex: "#18181B",
                ink2Hex: "#27272A",
                ink3Hex: "#52525B",
                mintHex: "#09090B",
                mint2Hex: "#27272A",
                onMintHex: "#FFFFFF",
                borderHex: nil,
                r: 3,
                rCtrl: 5,
                rCard: 6,
                rIslandCard: 10,
                orbTop: PaceRGB(0.08, 0.08, 0.10),
                orbMid: PaceRGB(0.28, 0.28, 0.32),
                orbBottom: PaceRGB(0.52, 0.52, 0.58)
            )
        case (.qoves, .dark):
            return PacePalette(
                theme: .qoves,
                mode: .dark,
                isLight: false,
                groundHex: "#0C1015",
                surfaceHex: "#10151C",
                cardHex: "#171E27",
                fieldHex: "#1F2834",
                inkHex: "#EFF3F8",
                bodyHex: "#DCE5EE",
                ink2Hex: "#C0CBD6",
                ink3Hex: "#93A2B1",
                mintHex: "#38BDF8",
                mint2Hex: "#5EEAD4",
                onMintHex: "#08131C",
                borderHex: nil,
                r: 10,
                rCtrl: 12,
                rCard: 14,
                rIslandCard: 16,
                orbTop: PaceRGB(0.22, 0.74, 0.97),
                orbMid: PaceRGB(0.18, 0.83, 0.75),
                orbBottom: PaceRGB(0.39, 0.40, 0.95)
            )
        case (.qoves, .light):
            return PacePalette(
                theme: .qoves,
                mode: .light,
                isLight: true,
                groundHex: "#ECF0F5",
                surfaceHex: "#F4F6F9",
                cardHex: "#FFFFFF",
                fieldHex: "#EAEFF5",
                inkHex: "#0F172A",
                bodyHex: "#1E293B",
                ink2Hex: "#334155",
                ink3Hex: "#505E6F",
                mintHex: "#0F172A",
                mint2Hex: "#1E4D4A",
                onMintHex: "#FFFFFF",
                borderHex: nil,
                r: 10,
                rCtrl: 12,
                rCard: 14,
                rIslandCard: 16,
                orbTop: PaceRGB(0.06, 0.09, 0.16),
                orbMid: PaceRGB(0.12, 0.45, 0.68),
                orbBottom: PaceRGB(0.12, 0.30, 0.29)
            )
        case (.heysaga, .dark):
            return PacePalette(
                theme: .heysaga,
                mode: .dark,
                isLight: false,
                groundHex: "#0C0E10",
                surfaceHex: "#111416",
                cardHex: "#181C1F",
                fieldHex: "#202529",
                inkHex: "#F2F5F4",
                bodyHex: "#DCE4E1",
                ink2Hex: "#C4CEC9",
                ink3Hex: "#94A09B",
                mintHex: "#34D399",
                mint2Hex: "#6EE7B7",
                onMintHex: "#04150C",
                borderHex: nil,
                r: 6,
                rCtrl: 8,
                rCard: 8,
                rIslandCard: 12,
                orbTop: PaceRGB(0.20, 0.83, 0.60),
                orbMid: PaceRGB(0.06, 0.73, 0.51),
                orbBottom: PaceRGB(0.04, 0.47, 0.34)
            )
        case (.heysaga, .light):
            return PacePalette(
                theme: .heysaga,
                mode: .light,
                isLight: true,
                groundHex: "#EAECEF",
                surfaceHex: "#F3F4F6",
                cardHex: "#FFFFFF",
                fieldHex: "#E6E8EC",
                inkHex: "#090A0B",
                bodyHex: "#1F2225",
                ink2Hex: "#3A3A3C",
                ink3Hex: "#505358",
                mintHex: "#0B8A52",
                mint2Hex: "#15803D",
                onMintHex: "#FFFFFF",
                borderHex: nil,
                r: 6,
                rCtrl: 8,
                rCard: 8,
                rIslandCard: 12,
                orbTop: PaceRGB(0.04, 0.54, 0.32),
                orbMid: PaceRGB(0.08, 0.63, 0.42),
                orbBottom: PaceRGB(0.04, 0.35, 0.23)
            )
        }
    }
}

public final class PaceThemeObserver: ObservableObject, @unchecked Sendable {
    public static let shared = PaceThemeObserver()

    @Published public private(set) var revision: Int = 0
    @Published public private(set) var theme: PaceCoreTheme = .pace
    @Published public private(set) var mode: PaceColorMode = .dark

    private init() {
        let current = Pace.palette
        self.theme = current.theme
        self.mode = current.mode
    }

    fileprivate func notifyChanged(theme: PaceCoreTheme, mode: PaceColorMode) {
        let apply = {
            self.theme = theme
            self.mode = mode
            self.revision &+= 1
            NotificationCenter.default.post(name: .heyApexThemeDidChange, object: nil)
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }
}

private final class PaceThemeStore: @unchecked Sendable {
    static let shared = PaceThemeStore()

    private let lock = NSLock()
    private var currentPalette: PacePalette
    private var currentCustom: PaceCustomTokens?
    #if os(macOS)
    private var dirFD: Int32 = -1
    private var watcher: (any DispatchSourceFileSystemObject)?
    #endif

    static var defaultThemeFileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchBuddy", isDirectory: true)
            .appendingPathComponent("heyapex-theme.json", isDirectory: false)
    }

    private init() {
        if let diskData = try? Data(contentsOf: Self.defaultThemeFileURL),
           let parsed = Self.decodePayload(from: diskData) {
            self.currentCustom = parsed.custom
            self.currentPalette = PacePalette.resolve(theme: parsed.theme, mode: parsed.mode, custom: parsed.custom)
            return
        }
        if let storedData = UserDefaults.standard.data(forKey: "heyapexThemeSnapshot"),
           let parsed = Self.decodePayload(from: storedData) {
            self.currentCustom = parsed.custom
            self.currentPalette = PacePalette.resolve(theme: parsed.theme, mode: parsed.mode, custom: parsed.custom)
            return
        }
        self.currentCustom = nil
        self.currentPalette = PacePalette.resolve(theme: .pace, mode: .dark, custom: nil)
    }

    var palette: PacePalette {
        lock.lock()
        defer { lock.unlock() }
        return currentPalette
    }

    var customTokens: PaceCustomTokens? {
        lock.lock()
        defer { lock.unlock() }
        return currentCustom
    }

    @discardableResult
    func update(
        theme: PaceCoreTheme,
        mode: PaceColorMode,
        custom: PaceCustomTokens?,
        persistTo url: URL?
    ) -> Bool {
        let next = PacePalette.resolve(theme: theme, mode: mode, custom: custom)
        lock.lock()
        let changed = (next != currentPalette) || (custom != currentCustom)
        currentPalette = next
        currentCustom = custom
        lock.unlock()

        if let targetURL = url {
            Self.writeSnapshot(theme: theme, mode: mode, custom: custom, to: targetURL)
        }

        if changed {
            PaceThemeObserver.shared.notifyChanged(theme: next.theme, mode: next.mode)
        }
        return changed
    }

    @discardableResult
    func reloadFromDisk(url: URL? = nil) -> Bool {
        let fileURL = url ?? Self.defaultThemeFileURL
        guard let data = try? Data(contentsOf: fileURL),
              let parsed = Self.decodePayload(from: data) else {
            return false
        }
        return update(theme: parsed.theme, mode: parsed.mode, custom: parsed.custom, persistTo: nil)
    }

    #if os(macOS)
    func startWatching(directoryURL: URL? = nil) {
        lock.lock()
        if watcher != nil {
            lock.unlock()
            return
        }
        lock.unlock()

        let fileURL = directoryURL?.appendingPathComponent("heyapex-theme.json") ?? Self.defaultThemeFileURL
        let dirURL = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        _ = reloadFromDisk(url: fileURL)

        let fd = open(dirURL.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend, .attrib],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            _ = self?.reloadFromDisk(url: fileURL)
        }
        source.setCancelHandler {
            close(fd)
        }

        lock.lock()
        if watcher != nil {
            lock.unlock()
            source.cancel()
            return
        }
        dirFD = fd
        watcher = source
        lock.unlock()
        source.resume()
    }
    #endif

    static func parsePayloadDictionary(_ dict: [String: Any]) -> (theme: PaceCoreTheme, mode: PaceColorMode, custom: PaceCustomTokens?) {
        let rawTheme = (dict["theme"] as? String) ?? (dict["designTheme"] as? String)
        let rawMode = (dict["mode"] as? String) ?? (dict["colorMode"] as? String)
        let theme = PaceCoreTheme.normalize(rawTheme)
        let mode = PaceColorMode.normalize(rawMode)

        let tokensDict = (dict["customTokens"] as? [String: Any]) ?? (dict["tokens"] as? [String: Any])
        var custom: PaceCustomTokens? = nil
        if let t = tokensDict {
            let candidate = PaceCustomTokens(
                bg: t["bg"] as? String,
                surface: t["surface"] as? String,
                text: t["text"] as? String,
                muted: t["muted"] as? String,
                border: t["border"] as? String,
                accent: t["accent"] as? String,
                accentInk: t["accentInk"] as? String,
                radius: (t["radius"] as? NSNumber)?.doubleValue
            )
            if !candidate.isEmpty {
                custom = candidate
            }
        }
        return (theme, mode, custom)
    }

    private static func decodePayload(from data: Data) -> (theme: PaceCoreTheme, mode: PaceColorMode, custom: PaceCustomTokens?)? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return parsePayloadDictionary(obj)
    }

    private static func writeSnapshot(theme: PaceCoreTheme, mode: PaceColorMode, custom: PaceCustomTokens?, to fileURL: URL) {
        var payload: [String: Any] = [
            "version": 1,
            "theme": theme.rawValue,
            "mode": mode.rawValue
        ]
        if let custom, !custom.isEmpty {
            var tokens: [String: Any] = [:]
            if let v = custom.bg { tokens["bg"] = v }
            if let v = custom.surface { tokens["surface"] = v }
            if let v = custom.text { tokens["text"] = v }
            if let v = custom.muted { tokens["muted"] = v }
            if let v = custom.border { tokens["border"] = v }
            if let v = custom.accent { tokens["accent"] = v }
            if let v = custom.accentInk { tokens["accentInk"] = v }
            if let v = custom.radius { tokens["radius"] = v }
            payload["customTokens"] = tokens
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else {
            return
        }
        UserDefaults.standard.set(data, forKey: "heyapexThemeSnapshot")
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(".heyapex-theme.\(UUID().uuidString).tmp")
        do {
            try data.write(to: tmp, options: .atomic)
            _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: tmp)
        } catch {
            try? data.write(to: fileURL, options: .atomic)
            try? FileManager.default.removeItem(at: tmp)
        }
    }
}

public enum Pace {
    public static var palette: PacePalette { PaceThemeStore.shared.palette }
    public static var currentTheme: PaceCoreTheme { palette.theme }
    public static var currentMode: PaceColorMode { palette.mode }
    public static var isLight: Bool { palette.isLight }
    public static var customTokens: PaceCustomTokens? { PaceThemeStore.shared.customTokens }

    public static var ground: Color { Color(hex: palette.groundHex) }
    public static let notchBlack = Color.black
    public static var surface: Color { Color(hex: palette.surfaceHex) }
    public static var bg: Color { surface }
    public static var card: Color { Color(hex: palette.cardHex) }
    public static var field: Color { Color(hex: palette.fieldHex) }
    public static var sunk: Color { field }
    public static var raised: Color {
        palette.isLight ? Color.black.opacity(0.04) : Color.white.opacity(0.055)
    }
    public static var raised2: Color {
        palette.isLight ? Color.black.opacity(0.075) : Color.white.opacity(0.09)
    }

    public static var ink: Color { Color(hex: palette.inkHex) }
    public static var body: Color { Color(hex: palette.bodyHex) }
    public static var ink2: Color { Color(hex: palette.ink2Hex) }
    public static var ink3: Color { Color(hex: palette.ink3Hex) }

    public static var line: Color {
        if let customBorder = palette.borderHex {
            return Color(hex: customBorder)
        }
        return palette.isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.08)
    }
    public static var line2: Color {
        palette.isLight ? Color.black.opacity(0.05) : Color.white.opacity(0.05)
    }
    public static var lineCtrl: Color {
        palette.isLight ? Color.black.opacity(0.36) : Color.white.opacity(0.38)
    }

    public static var mint: Color { Color(hex: palette.mintHex) }
    public static var mint2: Color { Color(hex: palette.mint2Hex) }
    public static var mintSoft: Color { Color(hex: palette.mintHex).opacity(0.14) }
    public static var live: Color { Color(hex: palette.isLight ? "#DC2626" : "#FF2D43") }
    public static var act: Color { Color(hex: palette.isLight ? "#2563EB" : "#3E8BFF") }
    public static var think: Color { Color(hex: palette.isLight ? "#7C3AED" : "#A77CFF") }
    public static var hold: Color { Color(hex: palette.isLight ? "#D97706" : "#FFB020") }
    public static var fail: Color { Color(hex: palette.isLight ? "#DC2626" : "#FF6A4D") }

    public static var onMint: Color { Color(hex: palette.onMintHex) }
    public static let onLive = Color(hex: "#FFF2F3")
    public static let onHold = Color(hex: "#1A0F00")

    public static var r: CGFloat { palette.r }
    public static var rCtrl: CGFloat { palette.rCtrl }
    public static var rCard: CGFloat { palette.rCard }
    public static var rIslandCard: CGFloat { palette.rIslandCard }
    public static let rPill: CGFloat = 999

    public static var orbPaletteRGB: (top: (Double, Double, Double), mid: (Double, Double, Double), bottom: (Double, Double, Double)) {
        let p = palette
        return (p.orbTop.tuple, p.orbMid.tuple, p.orbBottom.tuple)
    }

    public static func gaugeTone(for pct: Double?) -> Color {
        guard let pct else { return ink3 }
        if pct >= 80 { return fail }
        if pct >= 50 { return hold }
        return mint
    }

    @discardableResult
    public static func applySyncedTheme(
        theme: PaceCoreTheme,
        mode: PaceColorMode,
        custom: PaceCustomTokens? = nil,
        persist: Bool = true,
        themeFileURL: URL? = nil
    ) -> Bool {
        let url = persist ? (themeFileURL ?? PaceThemeStore.defaultThemeFileURL) : nil
        return PaceThemeStore.shared.update(theme: theme, mode: mode, custom: custom, persistTo: url)
    }

    @discardableResult
    public static func applyPayload(_ payload: [String: Any], persist: Bool = true, themeFileURL: URL? = nil) -> Bool {
        let parsed = PaceThemeStore.parsePayloadDictionary(payload)
        return applySyncedTheme(
            theme: parsed.theme,
            mode: parsed.mode,
            custom: parsed.custom,
            persist: persist,
            themeFileURL: themeFileURL
        )
    }

    @discardableResult
    public static func reloadFromDisk(at url: URL? = nil) -> Bool {
        PaceThemeStore.shared.reloadFromDisk(url: url)
    }

    #if os(macOS)
    public static func startWatchingDisk(directoryURL: URL? = nil) {
        PaceThemeStore.shared.startWatching(directoryURL: directoryURL)
    }
    #endif

    public static func cleanHex(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3, s.allSatisfy({ $0.isASCII && $0.isHexDigit }) {
            s = s.map { "\($0)\($0)" }.joined()
        }
        guard s.count == 6, s.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return "#" + s.uppercased()
    }

    public static func hexToRGB(_ hex: String) -> PaceRGB? {
        guard let clean = cleanHex(hex) else { return nil }
        let digits = String(clean.dropFirst())
        guard let v = UInt64(digits, radix: 16) else { return nil }
        return PaceRGB(
            Double((v >> 16) & 0xFF) / 255.0,
            Double((v >> 8) & 0xFF) / 255.0,
            Double(v & 0xFF) / 255.0
        )
    }
}
