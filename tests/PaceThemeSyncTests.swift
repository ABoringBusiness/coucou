import Foundation
import SwiftUI

@inline(__always)
func check(_ cond: Bool, _ msg: String) {
    if !cond {
        fputs("FAIL: \(msg)\n", stderr)
        exit(1)
    }
}

@main
enum PaceThemeSyncTests {
    static func main() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("heyapex-eye-theme-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let themeFile = tmpDir.appendingPathComponent("heyapex-theme.json")

        _ = Pace.applySyncedTheme(theme: .pace, mode: .dark, custom: nil, persist: true, themeFileURL: themeFile)
        check(Pace.palette.groundHex == "#0B0B0D", "pace dark ground")
        check(Pace.palette.surfaceHex == "#131316", "pace dark surface")
        check(Pace.palette.cardHex == "#1B1B1F", "pace dark card")
        check(Pace.palette.inkHex == "#F4F4F6", "pace dark ink")
        check(Pace.palette.mintHex == "#34D399", "pace dark mint")
        check(!Pace.isLight, "pace dark isLight == false")

        _ = Pace.applySyncedTheme(theme: .pace, mode: .light, custom: nil, persist: true, themeFileURL: themeFile)
        check(Pace.palette.surfaceHex == "#FAFAFC", "pace light surface")
        check(Pace.palette.cardHex == "#FFFFFF", "pace light card")
        check(Pace.palette.inkHex == "#111113", "pace light ink")
        check(Pace.palette.mintHex == "#10B981", "pace light mint")
        check(Pace.isLight, "pace light isLight == true")

        _ = Pace.applyPayload(["theme": "mono", "mode": "dark"], persist: true, themeFileURL: themeFile)
        check(Pace.currentTheme == .mono && Pace.currentMode == .dark, "mono dark applied")
        check(Pace.palette.surfaceHex == "#111114", "mono dark surface")
        check(Pace.palette.mintHex == "#F4F4F6", "mono dark monochrome accent")
        check(Pace.r == 3, "mono radius")

        _ = Pace.applyPayload(["theme": "atelier", "mode": "light"], persist: true, themeFileURL: themeFile)
        check(Pace.currentTheme == .qoves && Pace.currentMode == .light, "legacy alias atelier -> qoves light")
        check(Pace.palette.surfaceHex == "#F4F6F9", "qoves light surface")
        check(Pace.palette.inkHex == "#0F172A", "qoves light ink")
        check(Pace.rCard == 14, "qoves card radius")

        _ = Pace.applyPayload(["theme": "heysaga", "mode": "light"], persist: true, themeFileURL: themeFile)
        check(Pace.currentTheme == .heysaga && Pace.currentMode == .light, "heysaga light applied")
        check(Pace.palette.mintHex == "#0B8A52", "heysaga light accent")

        _ = Pace.applyPayload([
            "theme": "pace",
            "mode": "dark",
            "customTokens": [
                "bg": "#141022",
                "surface": "#1E1833",
                "text": "#F8F6FF",
                "muted": "#B8B0D4",
                "border": "#362C59",
                "accent": "#A855F7",
                "accentInk": "#FFFFFF",
                "radius": 16
            ]
        ], persist: true, themeFileURL: themeFile)
        check(Pace.palette.surfaceHex == "#141022", "custom bg applied")
        check(Pace.palette.cardHex == "#1E1833", "custom surface applied")
        check(Pace.palette.mintHex == "#A855F7", "custom accent applied")
        check(Pace.rCtrl == 16, "custom radius applied")

        _ = Pace.applySyncedTheme(theme: .mono, mode: .light, custom: nil, persist: false)
        check(Pace.currentTheme == .mono, "in-memory switch before disk reload")
        let reloaded = Pace.reloadFromDisk(at: themeFile)
        check(reloaded, "reloadFromDisk succeeded")
        check(Pace.palette.mintHex == "#A855F7", "reloadFromDisk restored persisted custom snapshot")

        print("✓ PaceThemeSyncTests: all 8 Core-4 palettes, legacy aliases, custom tokens, and disk sync passed")
    }
}
