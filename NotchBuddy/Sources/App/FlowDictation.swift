#if !APPSTORE
import AppKit
import ApplicationServices
import Carbon
import Speech

/// Modifier double-tap gesture synced from HeyApex `dictTap` (`hud-settings.json`).
enum FlowTapKey: String, CaseIterable, Identifiable {
    case option, leftOption, rightOption, control, leftControl, rightControl, command, shift, fn, off

    var id: String { rawValue }

    var label: String {
        switch self {
        case .option:       return "Option ⌥⌥ (Either)"
        case .leftOption:   return "Left Option ⌥⌥"
        case .rightOption:  return "Right Option ⌥⌥"
        case .control:      return "Control ⌃⌃ (Either)"
        case .leftControl:  return "Left Control ⌃⌃"
        case .rightControl: return "Right Control ⌃⌃"
        case .command:      return "Command ⌘⌘"
        case .shift:        return "Shift ⇧⇧"
        case .fn:           return "Fn / Globe"
        case .off:          return "Off"
        }
    }

    var symbol: String {
        switch self {
        case .option:       return "⌥⌥"
        case .leftOption:   return "L⌥⌥"
        case .rightOption:  return "R⌥⌥"
        case .control:      return "⌃⌃"
        case .leftControl:  return "L⌃⌃"
        case .rightControl: return "R⌃⌃"
        case .command:      return "⌘⌘"
        case .shift:        return "⇧⇧"
        case .fn:           return "fn fn"
        case .off:          return "Off"
        }
    }

    func matchesKeyCode(_ code: UInt16) -> Bool {
        switch self {
        case .option:
            return code == UInt16(kVK_Option) || code == UInt16(kVK_RightOption)
        case .leftOption:
            return code == UInt16(kVK_Option)
        case .rightOption:
            return code == UInt16(kVK_RightOption)
        case .control:
            return code == UInt16(kVK_Control) || code == UInt16(kVK_RightControl)
        case .leftControl:
            return code == UInt16(kVK_Control)
        case .rightControl:
            return code == UInt16(kVK_RightControl)
        case .command:
            return code == UInt16(kVK_Command) || code == UInt16(kVK_RightCommand)
        case .shift:
            return code == UInt16(kVK_Shift) || code == UInt16(kVK_RightShift)
        case .fn:
            return code == UInt16(kVK_Function)
        case .off:
            return false
        }
    }

    func isDown(_ flags: NSEvent.ModifierFlags) -> Bool {
        let raw = flags.rawValue
        switch self {
        case .option:
            return flags.contains(.option) || (raw & 0x0000_0060 != 0)
        case .leftOption:
            return (raw & 0x0000_0020 != 0) || (flags.contains(.option) && (raw & 0x0000_0040 == 0))
        case .rightOption:
            return raw & 0x0000_0040 != 0
        case .control:
            return flags.contains(.control) || (raw & 0x0000_2001 != 0)
        case .leftControl:
            return (raw & 0x0000_0001 != 0) || (flags.contains(.control) && (raw & 0x0000_2000 == 0))
        case .rightControl:
            return raw & 0x0000_2000 != 0
        case .command:
            return flags.contains(.command) || (raw & 0x0000_0018 != 0)
        case .shift:
            return flags.contains(.shift) || (raw & 0x0000_0006 != 0)
        case .fn:
            return flags.contains(.function)
        case .off:
            return false
        }
    }

    func hasOtherModifiers(_ flags: NSEvent.ModifierFlags) -> Bool {
        let mods = flags.intersection([.command, .control, .option, .shift])
        switch self {
        case .option, .leftOption, .rightOption:
            return !mods.subtracting([.option]).isEmpty
        case .control, .leftControl, .rightControl:
            return !mods.subtracting([.control]).isEmpty
        case .command:
            return !mods.subtracting([.command]).isEmpty
        case .shift:
            return !mods.subtracting([.shift]).isEmpty
        case .fn:
            return !mods.isEmpty
        case .off:
            return true
        }
    }
}

/// The key that you hold to dictate.
enum FlowKey: String, CaseIterable, Identifiable {
    case option, rightOption, leftOption, fn, control, leftControl, rightControl, command, leftCommand, rightCommand, shift, leftShift, rightShift, custom

    static let quickStripCases: [FlowKey] = [.option, .leftOption, .rightOption, .fn, .rightCommand, .rightControl]
    static let standardCases: [FlowKey] = [.option, .leftOption, .rightOption, .fn, .control, .leftControl, .rightControl, .command, .leftCommand, .rightCommand, .shift, .leftShift, .rightShift]

    var id: String { rawValue }

    var keyCode: UInt16 {
        switch self {
        case .option, .leftOption:  return UInt16(kVK_Option)
        case .rightOption:          return UInt16(kVK_RightOption)
        case .command, .leftCommand:return UInt16(kVK_Command)
        case .rightCommand:         return UInt16(kVK_RightCommand)
        case .control, .leftControl:return UInt16(kVK_Control)
        case .rightControl:         return UInt16(kVK_RightControl)
        case .shift, .leftShift:    return UInt16(kVK_Shift)
        case .rightShift:           return UInt16(kVK_RightShift)
        case .fn:                   return UInt16(kVK_Function)
        case .custom:               return UInt16(kVK_F5)
        }
    }

    func matchesKeyCode(_ code: UInt16) -> Bool {
        switch self {
        case .option:
            return code == UInt16(kVK_Option) || code == UInt16(kVK_RightOption)
        case .leftOption:
            return code == UInt16(kVK_Option)
        case .rightOption:
            return code == UInt16(kVK_RightOption)
        case .control:
            return code == UInt16(kVK_Control) || code == UInt16(kVK_RightControl)
        case .leftControl:
            return code == UInt16(kVK_Control)
        case .rightControl:
            return code == UInt16(kVK_RightControl)
        case .command:
            return code == UInt16(kVK_Command) || code == UInt16(kVK_RightCommand)
        case .leftCommand:
            return code == UInt16(kVK_Command)
        case .rightCommand:
            return code == UInt16(kVK_RightCommand)
        case .shift:
            return code == UInt16(kVK_Shift) || code == UInt16(kVK_RightShift)
        case .leftShift:
            return code == UInt16(kVK_Shift)
        case .rightShift:
            return code == UInt16(kVK_RightShift)
        case .fn:
            return code == UInt16(kVK_Function)
        case .custom:
            return false
        }
    }

    func isDown(_ flags: NSEvent.ModifierFlags) -> Bool {
        let raw = flags.rawValue
        switch self {
        case .option:
            return flags.contains(.option) || (raw & 0x0000_0060 != 0)
        case .leftOption:
            return (raw & 0x0000_0020 != 0) || (flags.contains(.option) && (raw & 0x0000_0040 == 0))
        case .rightOption:
            return raw & 0x0000_0040 != 0
        case .control:
            return flags.contains(.control) || (raw & 0x0000_2001 != 0)
        case .leftControl:
            return (raw & 0x0000_0001 != 0) || (flags.contains(.control) && (raw & 0x0000_2000 == 0))
        case .rightControl:
            return raw & 0x0000_2000 != 0
        case .command:
            return flags.contains(.command) || (raw & 0x0000_0018 != 0)
        case .leftCommand:
            return (raw & 0x0000_0008 != 0) || (flags.contains(.command) && (raw & 0x0000_0010 == 0))
        case .rightCommand:
            return raw & 0x0000_0010 != 0
        case .shift:
            return flags.contains(.shift) || (raw & 0x0000_0006 != 0)
        case .leftShift:
            return (raw & 0x0000_0002 != 0) || (flags.contains(.shift) && (raw & 0x0000_0004 == 0))
        case .rightShift:
            return raw & 0x0000_0004 != 0
        case .fn:
            return flags.contains(.function)
        case .custom:
            return false
        }
    }

    func hasOtherModifiers(_ flags: NSEvent.ModifierFlags) -> Bool {
        let mods = flags.intersection([.command, .control, .option, .shift])
        switch self {
        case .option, .leftOption, .rightOption:
            return !mods.subtracting([.option]).isEmpty || flags.contains(.function)
        case .control, .leftControl, .rightControl:
            return !mods.subtracting([.control]).isEmpty || flags.contains(.function)
        case .command, .leftCommand, .rightCommand:
            return !mods.subtracting([.command]).isEmpty || flags.contains(.function)
        case .shift, .leftShift, .rightShift:
            return !mods.subtracting([.shift]).isEmpty || flags.contains(.function)
        case .fn:
            return !mods.isEmpty
        case .custom:
            return false
        }
    }

    var symbol: String {
        switch self {
        case .option:        return "⌥"
        case .leftOption:    return "L⌥"
        case .rightOption:   return "R⌥"
        case .command:       return "⌘"
        case .leftCommand:   return "L⌘"
        case .rightCommand:  return "R⌘"
        case .control:       return "⌃"
        case .leftControl:   return "L⌃"
        case .rightControl:  return "R⌃"
        case .shift:         return "⇧"
        case .leftShift:     return "L⇧"
        case .rightShift:    return "R⇧"
        case .fn:            return "fn"
        case .custom:        return "Key"
        }
    }

    var label: String {
        switch self {
        case .option:        return "Option ⌥ (Either)"
        case .leftOption:    return "Left Option ⌥"
        case .rightOption:   return "Right Option ⌥"
        case .command:       return "Command ⌘ (Either)"
        case .leftCommand:   return "Left Command ⌘"
        case .rightCommand:  return "Right Command ⌘"
        case .control:       return "Control ⌃ (Either)"
        case .leftControl:   return "Left Control ⌃"
        case .rightControl:  return "Right Control ⌃"
        case .shift:         return "Shift ⇧ (Either)"
        case .leftShift:     return "Left Shift ⇧"
        case .rightShift:    return "Right Shift ⇧"
        case .fn:            return "Fn / Globe"
        case .custom:        return "Custom Key"
        }
    }

    static func fromModifierKeyCode(_ code: UInt16) -> FlowKey? {
        switch Int(code) {
        case kVK_Option:       return .leftOption
        case kVK_RightOption:  return .rightOption
        case kVK_Control:      return .leftControl
        case kVK_RightControl: return .rightControl
        case kVK_Command:      return .leftCommand
        case kVK_RightCommand: return .rightCommand
        case kVK_Shift:        return .leftShift
        case kVK_RightShift:   return .rightShift
        case kVK_Function:     return .fn
        default:               return nil
        }
    }
}

/// Flow dictation, like Wispr Flow (GitHub build): hold a key anywhere on the Mac, speak, let go,
/// and the words are pasted where you type. A small pill at the bottom of the screen shows that
/// Coucou listens, its dots moving with the graves and the aigus of your voice.
///
/// Speech is recognised by the Mac (on-device when it can, see MacDictation); pasting goes
/// through the clipboard and ⌘V, then the clipboard gets back what it held. Watching the key and
/// pasting both need the Accessibility permission. Off by default; nothing listens until you hold the key.
@MainActor
final class FlowDictation: ObservableObject {
    static let shared = FlowDictation()

    static let enabledKey = "flowDictationEnabled"
    static let tailMilliseconds = 35
    static let keyKey = "flowDictationKey"
    static let tapKeyDefaultsKey = "flowDictationTapKey"
    static let customKeyCodeDefaultsKey = "flowDictationCustomKeyCode"
    static let customFlagsDefaultsKey = "flowDictationCustomFlags"
    static let rightOptionMigratedDefaultsKey = "flowDictationMigratedRightOptionV2"

    @Published var isEnabled: Bool = {
        if UserDefaults.standard.object(forKey: FlowDictation.enabledKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: FlowDictation.enabledKey)
    }() {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled && !AXIsProcessTrusted() { askForAccessibility() }
            refresh()
        }
    }
    private var suppressExplicitKeySave = false
    private var suppressTapKeySave = false

    @Published var customHoldKeyCode: UInt16 = {
        if let v = UserDefaults.standard.object(forKey: FlowDictation.customKeyCodeDefaultsKey) as? Int {
            return UInt16(v)
        }
        return UInt16(kVK_F5)
    }() {
        didSet {
            UserDefaults.standard.set(Int(customHoldKeyCode), forKey: Self.customKeyCodeDefaultsKey)
            updatePillKeyDisplay()
        }
    }

    @Published var customHoldFlags: UInt = {
        if let v = UserDefaults.standard.object(forKey: FlowDictation.customFlagsDefaultsKey) as? Int {
            return UInt(v)
        }
        return 0
    }() {
        didSet {
            UserDefaults.standard.set(Int(customHoldFlags), forKey: Self.customFlagsDefaultsKey)
            updatePillKeyDisplay()
        }
    }

    @Published var key: FlowKey = {
        let ud = UserDefaults.standard
        let saved = ud.string(forKey: FlowDictation.keyKey) ?? ""
        if !ud.bool(forKey: FlowDictation.rightOptionMigratedDefaultsKey) {
            ud.set(true, forKey: FlowDictation.rightOptionMigratedDefaultsKey)
            if saved == FlowKey.rightOption.rawValue && !ud.bool(forKey: HeyApexHudSync.explicitKeyChoiceDefaultsKey) {
                ud.set(FlowKey.option.rawValue, forKey: FlowDictation.keyKey)
                return .option
            }
        }
        return FlowKey(rawValue: saved) ?? .option
    }() {
        didSet {
            UserDefaults.standard.set(key.rawValue, forKey: Self.keyKey)
            if !suppressExplicitKeySave {
                UserDefaults.standard.set(true, forKey: HeyApexHudSync.explicitKeyChoiceDefaultsKey)
                HeyApexHudSync.writeHudDictationPrefs(voiceHold: hudHoldString, dictTap: nil)
            }
            updatePillKeyDisplay()
            pill.syncActiveMarker()
            cancelAll()
        }
    }

    var customHoldDisplay: String {
        ShortcutLogic.displayString(for: ShortcutSpec(keyCode: customHoldKeyCode, nsFlags: customHoldFlags))
    }

    var activeHoldLabel: String {
        key == .custom ? customHoldDisplay : key.label
    }

    var activeHoldSymbol: String {
        key == .custom ? customHoldDisplay : key.symbol
    }

    private var hudHoldString: String {
        switch key {
        case .option:       return "option"
        case .leftOption:   return "leftOption"
        case .rightOption:  return "rightOption"
        case .fn:           return "fn"
        case .control:      return "control"
        case .leftControl:  return "leftControl"
        case .rightControl: return "rightControl"
        case .command:      return "command"
        case .leftCommand:  return "leftCommand"
        case .rightCommand: return "rightCommand"
        case .shift, .leftShift, .rightShift: return "shift"
        case .custom:       return "custom:\(customHoldKeyCode):\(customHoldFlags)"
        }
    }

    private func updatePillKeyDisplay() {
        pill.model.keyLabel = activeHoldLabel
        pill.model.keySymbol = activeHoldSymbol
        pill.model.keyRaw = key.rawValue
    }

    func recordHoldKey(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        if let modKey = FlowKey.fromModifierKeyCode(keyCode) {
            key = modKey
            return
        }
        let cleanMods = flags.intersection([.command, .control, .option, .shift]).rawValue & ShortcutSpec.modMask
        customHoldKeyCode = keyCode
        customHoldFlags = cleanMods
        key = .custom
        HeyApexHudSync.writeHudDictationPrefs(voiceHold: hudHoldString, dictTap: nil)
    }

    func syncKeyFromDesktop(_ next: FlowKey, customCode: UInt16? = nil, customFlags: UInt? = nil) {
        suppressExplicitKeySave = true
        if let customCode { customHoldKeyCode = customCode }
        if let customFlags { customHoldFlags = customFlags }
        key = next
        suppressExplicitKeySave = false
    }

    @Published var tapKey: FlowTapKey = FlowTapKey(rawValue: UserDefaults.standard.string(forKey: FlowDictation.tapKeyDefaultsKey) ?? "") ?? .option {
        didSet {
            UserDefaults.standard.set(tapKey.rawValue, forKey: Self.tapKeyDefaultsKey)
            if !suppressTapKeySave {
                HeyApexHudSync.writeHudDictationPrefs(voiceHold: nil, dictTap: tapKey.rawValue)
            }
            resetTapKeyState()
            pill.model.tapKeyRaw = tapKey.rawValue
            pill.syncActiveMarker()
        }
    }

    func syncTapKeyFromDesktop(_ next: FlowTapKey) {
        if tapKey != next {
            suppressTapKeySave = true
            tapKey = next
            suppressTapKeySave = false
        }
    }

    private var tapKeyDownAt: Double?
    private var tapKeyChorded = false
    private var lastCleanTapKeyUpAt: Double = 0
    private var holdKeyChordDisqualified = false

    private func resetTapKeyState() {
        tapKeyDownAt = nil
        tapKeyChorded = false
        lastCleanTapKeyUpAt = 0
    }
    /// Where the bottom pill lives: centred along the bottom (or optional left/right edge).
    @Published var pillEdge: FlowPillEdge = {
        let saved = UserDefaults.standard.string(forKey: "flowPillEdge") ?? ""
        if let valid = FlowPillEdge(rawValue: saved) {
            return valid
        }
        UserDefaults.standard.set(FlowPillEdge.bottom.rawValue, forKey: "flowPillEdge")
        return .bottom
    }() {
        didSet {
            UserDefaults.standard.set(pillEdge.rawValue, forKey: "flowPillEdge")
            pill.setEdge(pillEdge)
        }
    }
    /// Whether macOS lets Coucou watch the key and paste (System Settings → Privacy & Security → Accessibility).
    @Published private(set) var trusted: Bool = AXIsProcessTrusted()

    private var logic = FlowKeyLogic()
    private var monitors: [Any] = []
    private var hostObservers: [NSObjectProtocol] = []
    private var current: Listen?
    private var startTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var trustTask: Task<Void, Never>?
    private let bands: FlowAudioBands
    /// The system's Accessibility prompt is shown at most once per launch, when a paste could not happen.
    private var promptedThisRun = false
    let pill: FlowPillController

    private init() {
        let bands = FlowAudioBands()
        self.bands = bands
        pill = FlowPillController(bands: bands)
        pill.model.keyLabel = key == .custom
            ? ShortcutLogic.displayString(for: ShortcutSpec(keyCode: customHoldKeyCode, nsFlags: customHoldFlags))
            : key.label
        pill.model.keySymbol = key == .custom
            ? ShortcutLogic.displayString(for: ShortcutSpec(keyCode: customHoldKeyCode, nsFlags: customHoldFlags))
            : key.symbol
        pill.model.keyRaw = key.rawValue
        pill.model.tapKeyRaw = tapKey.rawValue
        pill.setEdge(pillEdge)
        pill.model.dictate = { [weak self] in self?.startHandsFree() }
        pill.model.finishDictation = { [weak self] in self?.finishFromPill() }
        pill.model.cancelDictation = { [weak self] in self?.cancelAll() }
        pill.model.stopNote = { NoteTaker.shared.stop() }
        pill.model.toggleNote = { NoteTaker.shared.toggleFromPill() }
        pill.model.openHub = { FlowHubController.shared.show() }
        hostObservers = HeyApexHost.observeLifecycle { [weak self] in
            self?.refresh()
        }
    }

    /// The pill's microphone: hands-free, as after a double tap, until ✓ or the key.
    func startHandsFree() {
        guard isEnabled, !HeyApexHost.managesBottomPill, logic.phase == .idle, current == nil else { return }
        logic.lock()
        begin()
        pill.model.phase = .locked
    }

    func toggleHandsFreeFromShortcut() {
        if logic.phase == .locked {
            finishFromPill()
        } else if logic.phase != .idle || current != nil {
            cancelAll()
        } else {
            if !isEnabled { isEnabled = true }
            startHandsFree()
        }
    }

    /// The pill's ✓: stop listening and paste.
    func finishFromPill() {
        guard logic.phase == .locked else { return }
        logic.reset()
        finish()
    }

    /// At launch: listens for the key if Flow dictation is on.
    func start() {
        HeyApexHudSync.shared.activateSync()
        HeyApexPermissionsDoctor.shared.refresh()
        refresh()
        guard isEnabled, !HeyApexHost.managesBottomPill else { return }
        if !AXIsProcessTrusted() && !CGPreflightListenEventAccess() {
            pill.announce(
                FlowAnnouncement(
                    symbol: "lock.shield.fill",
                    tint: "#FFB020",
                    text: "Allow Accessibility for HeyApex Eye so holding ⌥ dictates anywhere.",
                    action: "Enable"
                ),
                for: 14
            ) {
                HeyApexPermissionsDoctor.shared.requestAccessibility(resetStaleFirst: false)
            }
        }
        if Parakeet.shared.isReady {
            Parakeet.shared.preload()
        }
        if FlowStore.shared.engine == .apexWhisper && ApexSttDaemon.isAvailable {
            ApexSttDaemon.shared.preload()
        }
    }

    func refresh() {
        removeMonitors()
        trusted = AXIsProcessTrusted()
        pill.setEnabled(isEnabled)
        guard isEnabled, !HeyApexHost.managesBottomPill else {
            cancelAll()
            trustTask?.cancel(); trustTask = nil
            return
        }
        installMonitors()
        if !trusted { waitForTrust() }
    }

    func askForAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        trusted = AXIsProcessTrustedWithOptions(options)
    }

    /// Reads the permission again (Settings shows it; a new build of Coucou loses it, see flow.accessibility).
    /// Once it is there, the monitors are reinstalled so the global one starts getting Esc and the other keys.
    func recheckTrust() {
        let now = AXIsProcessTrusted()
        HeyApexPermissionsDoctor.shared.refresh()
        pill.syncActiveMarker()
        guard now != trusted else { return }
        trusted = now
        guard isEnabled, !HeyApexHost.managesBottomPill else { return }
        removeMonitors()
        installMonitors()
        if !now { waitForTrust() }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - The key

    private func installMonitors() {
        // A global monitor sees the key in other apps, a local one while Coucou itself is in front.
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .keyUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let info = (event.type, event.keyCode, event.modifierFlags,
                        event.type == .keyDown ? event.charactersIgnoringModifiers : nil,
                        event.type == .keyDown ? event.isARepeat : false)
            MainActor.assumeIsolated { self?.handle(type: info.0, keyCode: info.1, flags: info.2, characters: info.3, isRepeat: info.4) }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let info = (event.type, event.keyCode, event.modifierFlags,
                        event.type == .keyDown ? event.charactersIgnoringModifiers : nil,
                        event.type == .keyDown ? event.isARepeat : false)
            MainActor.assumeIsolated { self?.handle(type: info.0, keyCode: info.1, flags: info.2, characters: info.3, isRepeat: info.4) }
            return event
        }) { monitors.append(local) }
    }

    private func removeMonitors() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
    }

    /// Until macOS trusts Coucou, the global monitor gets nothing: check again every 2 s and
    /// reinstall the monitors once it does.
    private func waitForTrust() {
        trustTask?.cancel()
        trustTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, self.isEnabled, !HeyApexHost.managesBottomPill else { return }
                if AXIsProcessTrusted() {
                    self.trusted = true
                    HeyApexPermissionsDoctor.shared.refresh()
                    self.pill.syncActiveMarker()
                    self.removeMonitors()
                    self.installMonitors()
                    return
                }
            }
        }
    }

    /// ⌃⌘V: the last dictation, pasted again.
    static func isPasteAgain(characters: String?, flags: NSEvent.ModifierFlags) -> Bool {
        let mods = flags.intersection([.command, .control, .option, .shift])
        return mods == [.command, .control] && characters?.lowercased() == "v"
    }

    /// Pastes the last dictation again (⌃⌘V, or the button of the history).
    func pasteAgain(_ text: String? = nil) {
        guard let text = text ?? FlowStore.shared.lastText, !text.isEmpty else { return }
        switch FlowPaste.insert(text) {
        case .pasted:   pill.flash(.pastedAgain)
        case .noAccess: announceNoAccess()
        case .noField:  announceNoField()
        }
    }

    private func matchesCustomHoldDown(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        guard key == .custom, keyCode == customHoldKeyCode else { return false }
        let activeMods = flags.intersection([.command, .control, .option, .shift]).rawValue & ShortcutSpec.modMask
        return activeMods == (customHoldFlags & ShortcutSpec.modMask)
    }

    private func handle(type: NSEvent.EventType, keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String?, isRepeat: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if type == .flagsChanged {
            if tapKeyDownAt != nil, tapKey.hasOtherModifiers(flags) {
                tapKeyChorded = true
            }
            if key != .custom {
                if key.hasOtherModifiers(flags) {
                    if key.isDown(flags) {
                        holdKeyChordDisqualified = true
                    }
                    lastCleanTapKeyUpAt = 0
                    if logic.phase != .idle && logic.phase != .locked {
                        apply(logic.chordCancel())
                    } else if current != nil && logic.phase != .locked {
                        abort()
                    }
                } else if !key.isDown(flags) {
                    holdKeyChordDisqualified = false
                }
            }
        }
        switch type {
        case .keyDown:
            if matchesCustomHoldDown(keyCode: keyCode, flags: flags) {
                guard !isRepeat else { return }
                resetTapKeyState()
                apply(logic.keyDown(at: now))
                return
            }
            tapKeyChorded = true
            lastCleanTapKeyUpAt = 0
            if keyCode == UInt16(kVK_Escape) { apply(logic.escape()) }
            else if logic.phase == .idle, !ShortcutLogic.isEnabled(.pasteLastDictation), Self.isPasteAgain(characters: characters, flags: flags) { pasteAgain() }
            else { apply(logic.otherKey()) }
        case .keyUp:
            if key == .custom, keyCode == customHoldKeyCode {
                apply(logic.keyUp(at: now))
            }
        case .flagsChanged where key.matchesKeyCode(keyCode):
            resetTapKeyState()
            if key.isDown(flags) {
                if key.hasOtherModifiers(flags) || holdKeyChordDisqualified {
                    holdKeyChordDisqualified = true
                    apply(logic.chordCancel())
                } else {
                    apply(logic.keyDown(at: now))
                }
            } else {
                if !key.hasOtherModifiers(flags) {
                    holdKeyChordDisqualified = false
                }
                apply(logic.keyUp(at: now))
            }
        case .flagsChanged where tapKey != .off && tapKey.matchesKeyCode(keyCode):
            handleSecondaryTapKey(flags: flags, now: now)
        default:
            break
        }
    }

    private func handleSecondaryTapKey(flags: NSEvent.ModifierFlags, now: Double) {
        if tapKey.isDown(flags) {
            if logic.phase == .locked {
                if tapKey.hasOtherModifiers(flags) {
                    tapKeyChorded = true
                    return
                }
                resetTapKeyState()
                finishFromPill()
                return
            }
            tapKeyDownAt = now
            tapKeyChorded = tapKey.hasOtherModifiers(flags)
        } else {
            defer {
                tapKeyDownAt = nil
                tapKeyChorded = false
            }
            guard !tapKeyChorded, let downAt = tapKeyDownAt, (now - downAt) < FlowKeyLogic.holdThreshold else {
                lastCleanTapKeyUpAt = 0
                return
            }
            if lastCleanTapKeyUpAt > 0, (now - lastCleanTapKeyUpAt) <= FlowKeyLogic.doubleTapWindow {
                lastCleanTapKeyUpAt = 0
                if logic.phase == .idle, current == nil {
                    startHandsFree()
                }
            } else {
                lastCleanTapKeyUpAt = now
            }
        }
    }

    private func apply(_ action: FlowKeyLogic.Action) {
        switch action {
        case .none:    break
        case .start:   begin()
        case .restart: abort(); begin()
        case .lock:    pill.model.phase = .locked
        case .finish:  finish()
        case .cancel:  abort()
        }
        if case .tapWait(let until) = logic.phase { scheduleTick(at: until) }
    }

    private func scheduleTick(at until: Double) {
        tickTask?.cancel()
        let wait = max(0, until - ProcessInfo.processInfo.systemUptime) + 0.02
        tickTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.apply(self.logic.tick(at: ProcessInfo.processInfo.systemUptime))
        }
    }

    // MARK: - Listening

    @MainActor private final class Listen {
        let apexWhisper: ApexSttDictation?
        let apple: MacDictation?
        let parakeet: ParakeetDictation?
        let promptWords: String?
        let languageCode: String?
        var cancelled = false
        let app = NSWorkspace.shared.frontmostApplication
        let startedAt = Date()
        var stoppedAt: Date?

        init(engine: FlowEngine, promptWords: String?, languageCode: String?) {
            self.promptWords = promptWords
            self.languageCode = languageCode
            if engine == .apexWhisper && ApexSttDaemon.isAvailable {
                apexWhisper = ApexSttDictation()
                parakeet = nil
                apple = nil
            } else if engine == .parakeet && Parakeet.shared.isReady {
                apexWhisper = nil
                parakeet = ParakeetDictation()
                apple = nil
            } else if ApexSttDaemon.isAvailable && engine != .apple {
                apexWhisper = ApexSttDictation()
                parakeet = nil
                apple = nil
            } else {
                apexWhisper = nil
                parakeet = nil
                let mac = MacDictation()
                if let languageCode, !languageCode.isEmpty, languageCode != "auto" {
                    mac.language = languageCode
                }
                apple = mac
            }
        }

        var isRecording: Bool { apexWhisper?.isRecording ?? apple?.isRecording ?? parakeet?.isRecording ?? false }

        func start(bands: FlowAudioBands, onPartial: @escaping @MainActor @Sendable (String) -> Void) async {
            if let apexWhisper {
                apexWhisper.bands = bands
                apexWhisper.onPartial = onPartial
                await apexWhisper.start(language: languageCode, prompt: promptWords)
                if !apexWhisper.isRecording {
                    let fallback = MacDictation()
                    fallback.bands = bands
                    fallback.onPartial = onPartial
                    await fallback.start(from: "")
                    if fallback.isRecording {
                        fallbackApple = fallback
                    }
                }
            } else if let apple {
                apple.bands = bands
                apple.onPartial = onPartial
                await apple.start(from: "")
            } else if let parakeet {
                parakeet.bands = bands
                await parakeet.start()
            }
        }

        private var fallbackApple: MacDictation?

        var anyRecording: Bool { isRecording || (fallbackApple?.isRecording ?? false) }

        func finish() async -> String {
            if let fallbackApple { return await fallbackApple.finish() }
            if let apexWhisper { return await apexWhisper.finish(prompt: promptWords) }
            if let apple { return await apple.finish() }
            if let parakeet { return await parakeet.finish() }
            return ""
        }

        func stop() {
            fallbackApple?.stop()
            apexWhisper?.stop()
            apple?.stop()
            parakeet?.stop()
        }
    }

    @MainActor
    private static func normalizedWhisperLanguage() -> String {
        let userDef = UserDefaults.standard.string(forKey: "dictationLanguage") ?? ""
        let synced = HeyApexHudSync.shared.counts.dictationLanguage
        let raw = (!userDef.isEmpty && userDef != MacDictation.automatic) ? userDef : synced
        if raw.isEmpty || raw == MacDictation.automatic {
            let sys = Locale.preferredLanguages.first ?? "en"
            let code = sys.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? "en"
            return code.isEmpty ? "en" : code.lowercased()
        }
        let base = raw.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? raw
        return base.isEmpty ? "en" : base.lowercased()
    }

    private func begin() {
        Task { @MainActor [weak self] in self?.recheckTrust() }
        let promptWords = HeyApexHudSync.shared.combinedPromptWords(flowWords: FlowStore.shared.words)
        let lang = Self.normalizedWhisperLanguage()
        let listen = Listen(engine: FlowStore.shared.engine, promptWords: promptWords, languageCode: lang)
        current = listen
        bands.reset()
        pill.model.liveTranscript = ""
        pill.model.targetAppName = listen.app?.localizedName
        pill.listen()
        SoundEngine.shared.play("blip")
        FlowAudioDucking.shared.duckForDictation()
        let bands = self.bands
        startTask = Task { @MainActor [weak self] in
            await listen.start(bands: bands) { [weak self, weak listen] partial in
                guard let self, let listen, !listen.cancelled, self.current === listen else { return }
                let clean = partial.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    self.pill.model.liveTranscript = clean
                }
            }
            guard let self else { return }
            if listen.cancelled { listen.stop(); return }
            if !listen.anyRecording, self.current === listen {
                FlowAudioDucking.shared.restoreNow()
                self.logic.reset()
                self.current = nil
                self.pill.flash(.failed)
                self.pill.announce(FlowAnnouncement(symbol: "mic.slash.fill", tint: "#FF6A4D", text: String(localized: "flow.ann.mic"),
                                                    action: String(localized: "flow.ann.settings"))) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
    }

    private func finish() {
        guard let listen = current else { pill.rest(); return }
        pill.model.phase = .thinking
        listen.stoppedAt = Date()
        let opening = startTask
        Task { @MainActor [weak self] in
            await opening?.value
            // The key often comes up while the last word is still being said: keep listening a
            // moment so it makes it in.
            try? await Task.sleep(for: .milliseconds(Self.tailMilliseconds))
            guard !listen.cancelled else { return }
            let heard = await listen.finish().trimmingCharacters(in: .whitespacesAndNewlines)
            FlowAudioDucking.shared.restoreNow()
            guard let self, !listen.cancelled else { return }
            // Replacements and the dictionary, then clean filler/punctuation formatting or Claude's clean-up, then snippets.
            let store = FlowStore.shared
            let prepared = store.prepare(heard)
            var body = prepared.text
            let hudCounts = HeyApexHudSync.shared.counts
            let appStyle = store.style(for: listen.app?.bundleIdentifier)
            let effectiveStyle = (appStyle == .verbatim || hudCounts.dictationStyle == "verbatim") ? "verbatim" : "clean"
            let language = FlowLanguages.language(store.translateTo)
            if (store.promptMode || language != nil), !body.isEmpty {
                let shaped = await FlowCleanup.transform(body, prompt: store.promptMode, language: language,
                                                         style: appStyle,
                                                         app: listen.app?.localizedName, words: store.words)
                guard !listen.cancelled else { return }
                if FlowText.keepsMarks(shaped, prepared.snippets) { body = shaped }
            } else if store.cleanupEnabled && FlowCleanup.hasKey, !body.isEmpty {
                let cleaned = await FlowCleanup.clean(body, style: appStyle,
                                                      app: listen.app?.localizedName, words: store.words)
                guard !listen.cancelled else { return }
                if FlowText.keepsMarks(cleaned, prepared.snippets) { body = cleaned }
            } else if !body.isEmpty {
                body = FlowText.cleanFormat(
                    body,
                    style: effectiveStyle,
                    language: Self.normalizedWhisperLanguage(),
                    hudSnippets: hudCounts.dictationSnippets,
                    appendSpace: false
                )
            }
            var text = FlowText.finish(body, snippets: prepared.snippets)
            if hudCounts.dictationAppendSpace, !text.isEmpty, !text.hasSuffix(" "), !text.hasSuffix("\n") {
                text += " "
            }
            if !text.isEmpty {
                let spoken = (listen.stoppedAt ?? Date()).timeIntervalSince(listen.startedAt)
                store.record(text: text, app: listen.app?.localizedName, seconds: spoken)
            }
            // A new listen may have begun meanwhile: its pill is left alone, but these words still go in.
            let latest = self.current === listen
            if latest { self.current = nil }
            guard !text.isEmpty else { if latest { self.pill.rest() }; return }
            // A capture waiting on the island (⌘⇧S): the image goes in first, then the words.
            _ = await ScreenCapture.shared.pasteForDictation()
            let result = FlowPaste.insert(text)
            if latest { self.pill.rest() }
            switch result {
            case .pasted:
                break
            case .noAccess:
                // No Accessibility: the words wait on the clipboard, and macOS is asked once.
                self.trusted = false
                if !self.promptedThisRun { self.promptedThisRun = true; self.askForAccessibility() }
                self.waitForTrust()
                self.announceNoAccess()
            case .noField:
                self.announceNoField()
            }
        }
    }

    /// The words could not be pasted: they are on the clipboard, and the pill says how to get them in.
    private func announceNoAccess() {
        pill.announce(FlowAnnouncement(symbol: "lock.fill", text: String(localized: "flow.ann.no-access"),
                                       action: String(localized: "flow.ann.allow"))) { [weak self] in
            self?.openAccessibilitySettings()
        }
    }

    private func announceNoField() {
        pill.announce(FlowAnnouncement(symbol: "doc.on.clipboard.fill", text: String(localized: "flow.ann.no-field")))
    }

    private func abort() {
        tickTask?.cancel()
        if let listen = current {
            listen.cancelled = true
            listen.stop()
        }
        current = nil
        FlowAudioDucking.shared.restoreNow()
        pill.rest()
    }

    func cancelAll() {
        holdKeyChordDisqualified = false
        resetTapKeyState()
        logic.reset()
        abort()
    }

    func cancelFromDesktopBridge(reason: String?) {
        if reason == "chord" || logic.phase != .locked {
            cancelAll()
        }
    }
}

// MARK: - Paste

/// Puts the words where the cursor is: on the clipboard, then ⌘V, then the clipboard gets back what it held.
enum FlowPaste {
    /// Marks the words as passing through, so clipboard managers leave them out of their history
    /// (the nspasteboard.org convention).
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    static let autoGeneratedType = NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType")

    enum Result {
        /// ⌘V was sent where you type.
        case pasted
        /// No Accessibility permission: the words are only on the clipboard.
        case noAccess
        /// Nothing seems to take text where the focus is: ⌘V was sent anyway, and the words stay on
        /// the clipboard for you to paste.
        case noField
    }

    @MainActor static func insert(_ text: String) -> Result {
        let board = NSPasteboard.general
        let saved = snapshot(board)
        board.clearContents()
        board.declareTypes([.string, transientType, autoGeneratedType], owner: nil)
        board.setString(text, forType: .string)
        board.setData(Data(), forType: transientType)
        board.setData(Data(), forType: autoGeneratedType)
        guard AXIsProcessTrusted() else { return .noAccess }
        let field = focusTakesText()

        let source = CGEventSource(stateID: .combinedSessionState)
        let v = vKeyCode()
        let down = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)

        // No text field: the words stay on the clipboard.
        if field == false { return .noField }
        // Give the app time to read the clipboard, then put back what was there, unless something
        // else was copied meanwhile.
        let count = board.changeCount
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard board.changeCount == count else { return }
            restore(saved, to: board)
        }
        return .pasted
    }

    /// Whether the focused element takes text: true for a text field, false only when the focus is
    /// clearly somewhere that never takes text (the desktop, a list, a button…), nil when it can't
    /// be told (then the paste is trusted).
    ///
    /// Chromium and Electron apps (Claude, Slack, VS Code, Chrome…) build their accessibility
    /// lazily: while their text box has the focus they often report no focused element, or a plain
    /// group or window. Those used to count as "no text field" and the pill said the words were
    /// only copied when they had in fact been pasted.
    @MainActor static func focusTakesText() -> Bool? {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
        let system = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value)
        if status == .noValue {
            // Nothing focused: only the desktop says so reliably.
            return front == "com.apple.finder" ? false : nil
        }
        guard status == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        var roleValue: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue)
        let role = roleValue as? String
        let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXWebArea"]
        if let role, textRoles.contains(role) { return true }
        var settable: DarwinBoolean = false
        if AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success, settable.boolValue {
            return true
        }
        var range: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success { return true }
        // Only roles that never take text say "no field"; any other one (AXGroup, AXWindow,
        // AXUnknown… what web views often report) is trusted.
        let notText: Set<String> = ["AXList", "AXOutline", "AXTable", "AXRow", "AXCell", "AXBrowser", "AXImage",
                                    "AXButton", "AXCheckBox", "AXRadioButton", "AXSlider", "AXPopUpButton",
                                    "AXMenu", "AXMenuItem", "AXMenuBar", "AXMenuBarItem", "AXDockItem"]
        if let role, notText.contains(role) {
            appendAppLog("nb.log", "[Flow] no text field in \(front) (\(role)): the words stay on the clipboard")
            return false
        }
        return nil
    }

    /// The key that types "v" with ⌘ held in the current keyboard layout: the same key on QWERTY
    /// and AZERTY, another one on Dvorak. Layouts with no "v" (Russian, Greek…) fall back to the
    /// QWERTY key, which macOS uses for shortcuts there.
    @MainActor static func vKeyCode() -> CGKeyCode {
        let fallback = CGKeyCode(kVK_ANSI_V)
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return fallback }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        let commandState = UInt32((cmdKey >> 8) & 0xFF)
        let found: CGKeyCode? = data.withUnsafeBytes { bytes in
            guard let layout = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            for code in 0..<128 {
                var dead: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), commandState,
                                            UInt32(LMGetKbdType()), OptionBits(1 << kUCKeyTranslateNoDeadKeysBit),
                                            &dead, 4, &length, &chars)
                if status == noErr, length == 1, chars[0] == 0x76 { return CGKeyCode(code) }   // "v"
            }
            return nil
        }
        return found ?? fallback
    }

    private static func snapshot(_ board: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (board.pasteboardItems ?? []).map { item in
            var out: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types { if let data = item.data(forType: type) { out[type] = data } }
            return out
        }
    }

    private static func restore(_ items: [[NSPasteboard.PasteboardType: Data]], to board: NSPasteboard) {
        board.clearContents()
        guard !items.isEmpty else { return }
        let objects: [NSPasteboardItem] = items.map { entry in
            let item = NSPasteboardItem()
            for (type, data) in entry { item.setData(data, forType: type) }
            return item
        }
        board.writeObjects(objects)
    }
}
#endif
