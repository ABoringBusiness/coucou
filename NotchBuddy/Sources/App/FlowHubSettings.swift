#if !APPSTORE
import AppKit
import SwiftUI

/// Coucou Flow → Settings: the key, the permission, the recognition and the history.
struct HubSettingsPage: View {
    @ObservedObject private var flow = FlowDictation.shared
    @ObservedObject private var store = FlowStore.shared
    @ObservedObject private var hudSync = HeyApexHudSync.shared
    @AppStorage("dictationLanguage") private var language = MacDictation.automatic
    @State private var confirmClear = false
    @State private var showInDock = FlowHubController.showInDock
    @State private var openAtLaunch = FlowHubController.openAtLaunch
    @State private var duckAudio = FlowAudioDucking.shared.isEnabled

    var body: some View {
        HubPageScaffold(title: String(localized: "hub.page.settings")) {
            HubLabel(String(localized: "hub.settings.keys"))
            HubCard {
                HubRow(title: String(localized: "flow.enable")) {
                    Toggle("", isOn: $flow.isEnabled).toggleStyle(.switch).labelsHidden()
                }
                HubDivider()
                HubRow(title: String(localized: "hub.settings.hold"),
                       detail: flow.key == .fn ? String(localized: "flow.fn-help") : "Pick any modifier (Left ⌥, Right ⌥, Either ⌥, Fn, ⌃, ⌘, ⇧) or click Record key… to bind any key or chord") {
                    HStack(spacing: 8) {
                        Picker("", selection: $flow.key) {
                            ForEach(FlowKey.standardCases) { Text(verbatim: $0.label).tag($0) }
                            if flow.key == .custom {
                                Text(verbatim: "Custom (\(flow.customHoldDisplay))").tag(FlowKey.custom)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        HoldKeyRecorderButton()
                    }
                }
                HubDivider()
                HubRow(title: String(localized: "flow.edge")) {
                    Picker("", selection: $flow.pillEdge) {
                        ForEach(FlowPillEdge.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                HubDivider()
                HubRow(title: "Time tracker widget location", detail: "Moves ONLY the floating timer/control card (bottom pill stays anchored)") {
                    Picker("", selection: Binding(
                        get: { HeyApexTrackerOverlayController.shared.anchor },
                        set: { HeyApexTrackerOverlayController.shared.setAnchor($0) }
                    )) {
                        ForEach(TrackerOverlayAnchor.presetCases) { loc in
                            Text(verbatim: loc.label).tag(loc)
                        }
                        if HeyApexTrackerOverlayController.shared.anchor == .custom {
                            Text(verbatim: TrackerOverlayAnchor.custom.label).tag(TrackerOverlayAnchor.custom)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                HubDivider()
                HubRow(title: "Bottom pill glass", detail: "Dark glass, Light glass, Liquid glass, or Match app") {
                    Picker("", selection: $hudSync.polarity) {
                        ForEach(HeyApexPillPolarity.allCases) { pol in
                            Text(verbatim: pol.label).tag(pol)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                HubDivider()
                HubRow(title: "Duck background audio", detail: "Lower Mac output volume to 25% while dictating") {
                    Toggle("", isOn: Binding(
                        get: { duckAudio },
                        set: { next in
                            duckAudio = next
                            FlowAudioDucking.shared.isEnabled = next
                        }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
                HubDivider()
                HubRow(title: String(localized: "hub.settings.handsfree"),
                       detail: "Double-tap to latch hands-free dictation, or bind any chord in Shortcut Studio below") {
                    Picker("", selection: $flow.tapKey) {
                        ForEach(FlowTapKey.allCases) { tk in
                            Text(verbatim: tk.label).tag(tk)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                HubDivider()
                HubRow(title: String(localized: "hub.settings.cancel")) {
                    HubKeyCap(text: String(localized: "hub.key-esc"))
                }
            }

            HubLabel("Shortcut Studio — Bind Any Key for Any Action")
            HubCard {
                ShortcutsSettingsView()
            }

            HubLabel(String(localized: "flow.ai.title"))
            HubCard {
                HubRow(title: String(localized: "flow.prompt-mode"), detail: String(localized: "flow.prompt-mode-detail")) {
                    Toggle("", isOn: $store.promptMode)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .disabled(!FlowCleanup.hasKey && !store.promptMode)
                }
                HubDivider()
                HubRow(title: String(localized: "flow.translate"),
                       detail: FlowLanguages.language(store.translateTo).map {
                           String(format: String(localized: "flow.translate-on %@"), $0.name)
                       } ?? String(localized: "flow.translate-detail")) {
                    Picker("", selection: $store.translateTo) {
                        Text("flow.translate-off").tag("")
                        Divider()
                        ForEach(FlowLanguages.sorted) { Text(verbatim: $0.name).tag($0.code) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(!FlowCleanup.hasKey && store.translateTo.isEmpty)
                }
                if !FlowCleanup.hasKey {
                    HStack(spacing: 10) {
                        Image(systemName: "key")
                            .foregroundColor(Pace.hold)
                        Text("hub.cleanup-key")
                            .font(.system(size: 12.5))
                            .foregroundColor(HubTheme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(String(localized: "hub.open-settings")) {
                            NotificationCenter.default.post(name: .openFullSettings, object: "chat")
                        }
                        .buttonStyle(HubButtonStyle())
                    }
                }
                Text("flow.ai-privacy")
                    .font(.system(size: 12))
                    .foregroundColor(HubTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HubLabel("Permissions · HeyApex Eye & HeyApex Desktop")
            HubDualAppPermissionsSection()

            HubLabel(String(localized: "hub.settings.recognition"))
            HubCard {
                HubRecognitionSettings(language: $language)
            }

            HubLabel(String(localized: "hub.page.notes"))
            HubCard {
                HubSummaryEnginePicker()
                Text("notes.engine-detail")
                    .font(.system(size: 12))
                    .foregroundColor(HubTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HubDivider()
                Text("notes.legal")
                    .font(.system(size: 12))
                    .foregroundColor(HubTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HubLabel(String(localized: "hub.settings.app"))
            HubCard {
                HubRow(title: String(localized: "hub.settings.dock"), detail: String(localized: "hub.settings.dock-detail")) {
                    Toggle("", isOn: Binding(get: { showInDock }, set: { showInDock = $0; FlowHubController.showInDock = $0 }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                HubDivider()
                HubRow(title: String(localized: "hub.settings.open-at-launch")) {
                    Toggle("", isOn: Binding(get: { openAtLaunch }, set: { openAtLaunch = $0; FlowHubController.openAtLaunch = $0 }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }

            HubLabel(String(localized: "hub.settings.privacy"))
            HubCard {
                HubRow(title: String(localized: "hub.settings.keep")) {
                    Picker("", selection: $store.keepDays) {
                        Text("hub.keep.none").tag(0)
                        Text("hub.keep.week").tag(7)
                        Text("hub.keep.month").tag(30)
                        Text("hub.keep.year").tag(365)
                        Text("hub.keep.forever").tag(-1)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                HubDivider()
                HStack(spacing: 8) {
                    Button(String(localized: "hub.settings.clear-history")) { store.clearHistory() }
                        .buttonStyle(HubButtonStyle())
                    Button(String(localized: "hub.settings.clear-all")) { confirmClear = true }
                        .buttonStyle(HubButtonStyle())
                }
                Text("hub.settings.privacy-text")
                    .font(.system(size: 12))
                    .foregroundColor(HubTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { flow.recheckTrust() }
        .alert(String(localized: "hub.settings.clear-all-confirm"), isPresented: $confirmClear) {
            Button(String(localized: "hub.settings.clear-all"), role: .destructive) { store.clearEverything() }
            Button(String(localized: "hub.cancel"), role: .cancel) {}
        }
    }
}

/// A key drawn like a keycap.
struct HubKeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
            .foregroundColor(HubTheme.text)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: Pace.r, style: .continuous).fill(Pace.sunk))
            .overlay(RoundedRectangle(cornerRadius: Pace.r, style: .continuous).strokeBorder(Pace.line))
    }
}

/// How the voice becomes text: Parakeet on the Mac (once downloaded) or the Mac's recognizer.
struct HubRecognitionSettings: View {
    @Binding var language: String
    @ObservedObject private var store = FlowStore.shared
    @ObservedObject private var parakeet = Parakeet.shared

    var body: some View {
        HubEngineRow(selected: store.engine == .apexWhisper,
                     title: "HeyApex Whisper (Rust ANE)",
                     detail: "Streaming whisper.cpp + Apple Neural Engine with auto-gain & personal vocabulary.") {
            store.engine = .apexWhisper
        } trailing: {
            Text(ApexSttDaemon.isAvailable ? "Ready" : "Fallback")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(ApexSttDaemon.isAvailable ? HubTheme.green : HubTheme.secondary)
        }
        HubDivider()
        HubEngineRow(selected: store.engine == .parakeet,
                     title: String(localized: "hub.engine.parakeet"),
                     detail: String(localized: "hub.engine.parakeet-detail")) {
            store.engine = .parakeet
        } trailing: {
            parakeetStatus
        }
        HubDivider()
        HubEngineRow(selected: store.engine == .apple,
                     title: String(localized: "hub.settings.engine-apple"),
                     detail: String(localized: "hub.settings.engine-apple-detail")) {
            store.engine = .apple
        } trailing: {
            EmptyView()
        }
        if store.engine == .apple || store.engine == .apexWhisper {
            HubDivider()
            HubRow(title: String(localized: "Dictation language")) {
                Picker("", selection: $language) {
                    Text("Automatic").tag(MacDictation.automatic)
                    ForEach(MacDictation.allLanguages, id: \.self) { id in
                        Text(MacDictation.name(of: id)).tag(id)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
        } else if store.engine == .parakeet && !parakeet.isReady {
            Text("hub.engine.fallback")
                .font(.system(size: 12))
                .foregroundColor(HubTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var parakeetStatus: some View {
        switch parakeet.state {
        case .unsupported:
            Text("hub.engine.unsupported")
                .font(.system(size: 12))
                .foregroundColor(HubTheme.secondary)
        case .missing:
            Button(String(localized: "hub.engine.download")) { parakeet.download() }
                .buttonStyle(HubButtonStyle(primary: true))
        case .downloading(let fraction):
            HStack(spacing: 8) {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .frame(width: 110)
                Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: 12))
                    .foregroundColor(HubTheme.secondary)
                    .monospacedDigit()
            }
        case .ready:
            Menu {
                Button(String(localized: "hub.engine.remove"), role: .destructive) { parakeet.remove() }
            } label: {
                Label(String(localized: "hub.engine.installed"), systemImage: "checkmark.circle.fill")
                    .foregroundColor(HubTheme.green)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        case .failed:
            Button(String(localized: "hub.engine.retry")) { parakeet.download() }
                .buttonStyle(HubButtonStyle())
        }
    }
}

/// A recognizer to choose: a round mark, its name and what it does, and its status on the right.
private struct HubEngineRow<Trailing: View>: View {
    let selected: Bool
    let title: String
    let detail: String
    let choose: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Button(action: choose) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().strokeBorder(selected ? HubTheme.accent : Pace.lineCtrl,
                                              lineWidth: selected ? 5 : 1.5)
                    }
                    .frame(width: 17, height: 17)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 13.5, weight: .semibold))
                        Text(detail)
                            .font(.system(size: 12))
                            .foregroundColor(HubTheme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            trailing()
        }
    }
}

struct HubDualAppPermissionsSection: View {
    @ObservedObject private var doctor = HeyApexPermissionsDoctor.shared
    @ObservedObject private var hudSync = HeyApexHudSync.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // App 1: HeyApex Eye (ai.heyapex.eye)
            HubCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("HeyApex Eye.app  ·  ai.heyapex.eye")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(HubTheme.text)
                        Text("Owns Top Notch, Bottom Pill, Hold-Option Dictation & Local ANE Whisper")
                            .font(.system(size: 11.5))
                            .foregroundColor(HubTheme.secondary)
                    }
                    Spacer()
                    Button("Refresh") {
                        doctor.refresh()
                        FlowDictation.shared.recheckTrust()
                    }
                    .buttonStyle(HubButtonStyle())
                }

                HubDivider()

                permRow(
                    title: "Microphone",
                    subtitle: "Required for Option-hold dictation & voice notes",
                    granted: doctor.microphone.isGranted,
                    statusText: doctor.microphone.badgeText,
                    primaryLabel: doctor.microphone == .denied ? "Open Settings" : "Allow",
                    primaryAction: { doctor.requestMicrophone() }
                )

                HubDivider()

                permRow(
                    title: "Accessibility",
                    subtitle: "Required to detect global Option hold in other apps & paste dictated text (⌘V)",
                    granted: doctor.accessibility.isGranted,
                    statusText: doctor.accessibility.badgeText,
                    secondaryLabel: "Reset & Fix Stale",
                    secondaryAction: { doctor.requestAccessibility(resetStaleFirst: true) },
                    primaryLabel: "Enable",
                    primaryAction: { doctor.requestAccessibility(resetStaleFirst: false) }
                )

                HubDivider()

                permRow(
                    title: "Input Monitoring",
                    subtitle: "Global modifier-key fallback on macOS Sonoma/Sequoia",
                    granted: doctor.inputMonitoring.isGranted,
                    statusText: doctor.inputMonitoring.badgeText,
                    primaryLabel: "Enable",
                    primaryAction: { doctor.requestInputMonitoring() }
                )

                HubDivider()

                permRow(
                    title: "Screen & System Audio",
                    subtitle: "Optional — standalone call audio capture when Desktop is closed",
                    granted: doctor.screenRecording.isGranted,
                    statusText: doctor.screenRecording.badgeText,
                    primaryLabel: "Enable",
                    primaryAction: { doctor.requestScreenRecording() }
                )
            }

            // App 2: HeyApex Desktop (com.aboringbusiness.heyapex)
            HubCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("HeyApex.app  ·  com.aboringbusiness.heyapex")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HubTheme.text)
                            Circle()
                                .fill(HeyApexHost.isDesktopRunning ? HubTheme.green : HubTheme.muted)
                                .frame(width: 6, height: 6)
                        }
                        Text("Owns HUD Studio, Screen Ask Snapshots, Team Notetaker & Computer Control")
                            .font(.system(size: 11.5))
                            .foregroundColor(HubTheme.secondary)
                    }
                    Spacer()
                    Button("Open Desktop Permissions") {
                        doctor.openDesktopPermissionsPanel()
                    }
                    .buttonStyle(HubButtonStyle(primary: true))
                }

                if HeyApexHost.isDesktopRunning,
                   hudSync.counts.desktopPerms.microphone != nil || hudSync.counts.desktopPerms.accessibility != nil {
                    HubDivider()
                    HStack(spacing: 12) {
                        desktopPill("Microphone", ok: hudSync.counts.desktopPerms.microphone)
                        desktopPill("Accessibility", ok: hudSync.counts.desktopPerms.accessibility)
                        desktopPill("Input Monitoring", ok: hudSync.counts.desktopPerms.inputMonitoring)
                        desktopPill("Screen Recording", ok: hudSync.counts.desktopPerms.screen)
                    }
                }
            }
        }
        .onAppear { doctor.startPolling() }
        .onDisappear { doctor.stopPolling() }
    }

    private func permRow(
        title: String,
        subtitle: String,
        granted: Bool,
        statusText: String,
        secondaryLabel: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        primaryLabel: String,
        primaryAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(granted ? HubTheme.green : HubTheme.hold)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HubTheme.text)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(HubTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if granted {
                Text(statusText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(HubTheme.green)
            } else {
                if let secondaryLabel, let secondaryAction {
                    Button(secondaryLabel, action: secondaryAction)
                        .buttonStyle(HubButtonStyle())
                }
                Button(primaryLabel, action: primaryAction)
                    .buttonStyle(HubButtonStyle(primary: true))
            }
        }
    }

    private func desktopPill(_ label: String, ok: Bool?) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(ok == true ? HubTheme.green : (ok == false ? HubTheme.hold : HubTheme.muted))
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(HubTheme.text)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(Capsule().fill(HubTheme.window.opacity(0.7)))
        .overlay(Capsule().strokeBorder(HubTheme.line, lineWidth: 0.5))
    }
}
#endif
