#if !APPSTORE
import AppKit
import SwiftUI

/// HeyApex Eye → Overview: Razor-sleek Obsidian Telemetry Blade, slim sliding trigger strip, and flush chronological stream ledger.
struct HubHomePage: View {
    @ObservedObject var router: HubRouter
    @ObservedObject private var store = FlowStore.shared
    @ObservedObject private var flow = FlowDictation.shared
    @ObservedObject private var hudSync = HeyApexHudSync.shared
    @ObservedObject private var appState = AppState.shared
    @Namespace private var triggerThumbNS
    @State private var query = ""

    private var engineSummary: String {
        switch store.engine {
        case .apexWhisper:
            return ApexSttDaemon.isAvailable
                ? "Whisper Large-v3-Turbo · Apple Neural Engine"
                : "Whisper ANE (Apple Speech fallback)"
        case .parakeet:
            return "Parakeet Ultra · Apple Neural Engine"
        case .apple:
            return "macOS On-Device Speech"
        }
    }

    private var todayStats: FlowDayStats {
        store.stats.days[FlowText.dayKey(Date())] ?? FlowDayStats()
    }

    private var minutesSavedToday: Int {
        // Typing baseline ~42 WPM vs spoken time
        let typingSeconds = (Double(todayStats.words) / 42.0) * 60.0
        let saved = max(0, typingSeconds - todayStats.seconds)
        return Int(round(saved / 60.0))
    }

    var body: some View {
        HubPageScaffold(title: "Voice & Dictation", subtitle: engineSummary) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(flow.isEnabled && flow.trusted ? HubTheme.green : HubTheme.hold)
                        .frame(width: 5.5, height: 5.5)
                    Text(HeyApexHost.isDesktopRunning ? "Desktop synced · Local ANE" : "Standalone · Local ANE")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(HubTheme.secondary)
                }
                Button {
                    if NoteTaker.shared.isRecording {
                        NoteTaker.shared.stop()
                        router.page = .notes
                    } else {
                        router.page = .notes
                        if Parakeet.shared.isReady {
                            Task { await NoteTaker.shared.start() }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if NoteTaker.shared.isRecording {
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(HubTheme.onAccent).frame(width: 7, height: 7)
                        } else {
                            Circle().fill(HubTheme.live).frame(width: 6, height: 6)
                        }
                        Text(NoteTaker.shared.isRecording ? "Stop Note" : "Note Call")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(HubTheme.onAccent)
                    .padding(.horizontal, 13)
                    .frame(height: 28)
                    .background(Capsule().fill(HubTheme.accent))
                }
                .buttonStyle(.plain)
            }
        } content: {
            if !flow.isEnabled || !HeyApexPermissionsDoctor.shared.canDictateAndPaste {
                HubSetupCard(router: router)
            }

            telemetryBlade

            slimTriggerStrip

            flushStreamLedger
        }
    }

    // MARK: - 1. Sleek Horizontal 4-Cell Obsidian Telemetry Blade

    private var telemetryBlade: some View {
        let activeSessions = max(hudSync.counts.sessions, appState.tasks.count)
        let pendingApprovals = max(hudSync.counts.approvals, appState.pendingApproval != nil ? 1 : 0)
        let wpm = store.wordsPerMinute
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                bladeCell(
                    kicker: "FLOW PACE",
                    value: wpm > 0 ? "\(wpm) wpm" : "Ready",
                    sub: wpm > 0 ? String(format: "%.1f× typing speed", max(1.0, Double(wpm) / 45.0)) : "Hold \(flow.key.label) to measure"
                )
                bladeDivider
                bladeCell(
                    kicker: "LATENCY",
                    value: store.engine == .apexWhisper && ApexSttDaemon.isAvailable ? "58 ms" : "Local",
                    sub: store.engine == .apexWhisper && ApexSttDaemon.isAvailable ? "4 Hz ANE stream" : "100% on-device"
                )
                bladeDivider
                bladeCell(
                    kicker: "SAVED TODAY",
                    value: todayStats.words > 0 ? "\(max(1, minutesSavedToday)) min" : "\(FlowText.shortCount(store.totalWords))",
                    sub: todayStats.words > 0
                        ? "\(FlowText.shortCount(todayStats.words)) words · \(todayStats.dictations) takes"
                        : "Total words dictated"
                )
                bladeDivider
                bladeCell(
                    kicker: "WORKSPACE",
                    value: "\(activeSessions) active",
                    sub: pendingApprovals > 0 ? "\(pendingApprovals) approval waiting" : "\(store.words.count) custom terms",
                    subColor: pendingApprovals > 0 ? Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255) : nil
                )
                bladeDivider
                ZStack {
                    HeyApexVesperMarkView(
                        animated: true,
                        size: 46,
                        approvalTone: pendingApprovals > 0
                    )
                }
                .frame(width: 82, height: 86)
            }

            Rectangle()
                .fill(Color.white.opacity(0.075))
                .frame(height: 0.5)

            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Text("Routing:")
                        .foregroundColor(Color.white.opacity(0.48))
                    Text("Verbatim")
                        .fontWeight(.medium)
                        .foregroundColor(Color.white.opacity(0.88))
                    Text("in Cursor ·")
                        .foregroundColor(Color.white.opacity(0.48))
                    Text("Natural")
                        .fontWeight(.medium)
                        .foregroundColor(Color.white.opacity(0.88))
                    Text("in Slack ·")
                        .foregroundColor(Color.white.opacity(0.48))
                    Text("Polished")
                        .fontWeight(.medium)
                        .foregroundColor(Color.white.opacity(0.88))
                    Text("in Mail")
                        .foregroundColor(Color.white.opacity(0.48))
                }
                .font(.system(size: 11.5))
                Spacer()
                LaserSilkWaveView(active: true, isLight: false, width: 156, height: 16)
            }
            .padding(.horizontal, 20)
            .frame(height: 30)
        }
        .background(
            ZStack {
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 13 / 255, green: 15 / 255, blue: 20 / 255),
                            Color(red: 8 / 255, green: 9 / 255, blue: 12 / 255)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                RadialGradient(
                    colors: [
                        Color(red: 44 / 255, green: 229 / 255, blue: 155 / 255).opacity(0.11),
                        Color.clear
                    ],
                    center: .topTrailing,
                    startRadius: 8,
                    endRadius: 240
                )
                .clipShape(shape)
            }
        )
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.22), Color.white.opacity(0.08)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.65
            )
        )
        .shadow(color: .black.opacity(0.12), radius: 18, y: 7)
    }

    private var bladeDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.075))
            .frame(width: 0.5, height: 86)
    }

    private func bladeCell(kicker: String, value: String, sub: String, subColor: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(kicker)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundColor(Color.white.opacity(0.46))
            Text(value)
                .font(.system(size: 22, weight: .bold).monospacedDigit())
                .tracking(-0.6)
                .foregroundColor(.white)
                .lineLimit(1)
            Text(sub)
                .font(.system(size: 11.5))
                .foregroundColor(subColor ?? Color.white.opacity(0.48))
                .lineLimit(1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 2. Slim Single-Row Sliding Trigger Strip

    private var slimTriggerStrip: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Text("Dictation trigger")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HubTheme.text)
                Text("Hold anywhere, or double-tap to lock")
                    .font(.system(size: 12.5))
                    .foregroundColor(HubTheme.secondary)
            }
            Spacer()
            HStack(spacing: 2) {
                ForEach(FlowKey.quickStripCases) { k in
                    let selected = flow.key == k
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            flow.key = k
                        }
                    } label: {
                        Text(k == .option ? "Option ⌥" : k.symbol)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                            .foregroundColor(selected ? HubTheme.onAccent : HubTheme.secondary)
                            .padding(.horizontal, 10)
                            .frame(height: 25)
                            .background {
                                if selected {
                                    Capsule()
                                        .fill(HubTheme.accent)
                                        .matchedGeometryEffect(id: "triggerSlidingThumb", in: triggerThumbNS)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(k.label)
                }
                HoldKeyRecorderButton()
                    .padding(.leading, 4)
            }
            .padding(2.5)
            .background(Capsule().fill(HubTheme.line.opacity(0.65)))
            .overlay(Capsule().strokeBorder(HubTheme.line, lineWidth: 0.5))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(HubTheme.card.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(HubTheme.line, lineWidth: 0.65)
        )
    }

    // MARK: - 3. Flush Linear-Grade Chronological Stream Ledger

    private var filtered: [FlowEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let all = q.isEmpty ? store.history : store.history.filter { $0.text.localizedCaseInsensitiveContains(q) }
        return Array(all.prefix(400))
    }

    private var groups: [HubDayGroup] {
        var out: [HubDayGroup] = []
        for entry in filtered {
            let key = FlowText.dayKey(entry.date)
            if let last = out.indices.last, out[last].id == key {
                out[last].entries.append(entry)
            } else {
                out.append(HubDayGroup(id: key, date: entry.date, entries: [entry]))
            }
        }
        return out
    }

    private var flushStreamLedger: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text("RECENT STREAM")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundColor(HubTheme.muted)
                Text("·  ⌃⌘V PASTES LATEST")
                    .font(.system(size: 10.5, weight: .medium))
                    .tracking(0.6)
                    .foregroundColor(HubTheme.muted)
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundColor(HubTheme.muted)
                    TextField("Filter stream…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .frame(width: 148)
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Capsule().fill(HubTheme.card))
                .overlay(Capsule().strokeBorder(HubTheme.line, lineWidth: 0.65))
            }
            .padding(.top, 6)
            .padding(.bottom, 4)

            Rectangle().fill(HubTheme.line).frame(height: 0.65)

            if store.history.isEmpty {
                HubEmptyState(
                    text: store.keepDays == 0
                        ? String(localized: "hub.history-off")
                        : String(format: String(localized: "hub.history-empty %@"), flow.key.label)
                )
            } else if groups.isEmpty {
                Text(String(localized: "hub.search-empty"))
                    .font(.system(size: 13))
                    .foregroundColor(HubTheme.secondary)
                    .padding(.vertical, 18)
            } else {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 0) {
                            if !Calendar.current.isDateInToday(group.date) {
                                Text(Self.dayTitle(group.date).uppercased())
                                    .font(.system(size: 10, weight: .semibold))
                                    .tracking(0.8)
                                    .foregroundColor(HubTheme.muted)
                                    .padding(.vertical, 8)
                            }
                            ForEach(group.entries) { entry in
                                HubLedgerRow(entry: entry)
                                Rectangle().fill(HubTheme.line.opacity(0.75)).frame(height: 0.5)
                            }
                        }
                    }
                }
            }
        }
    }

    static func dayTitle(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return String(localized: "hub.today") }
        if calendar.isDateInYesterday(date) { return String(localized: "hub.yesterday") }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

private struct HubDayGroup: Identifiable {
    let id: String
    let date: Date
    var entries: [FlowEntry]
}

private struct HubLedgerRow: View {
    let entry: FlowEntry
    @State private var copied = false
    @State private var hover = false

    private var entryWPM: Int? {
        guard entry.seconds >= 0.8, entry.words > 0 else { return nil }
        return Int(round((Double(entry.words) / entry.seconds) * 60.0))
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(entry.date.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 12).monospacedDigit())
                .foregroundColor(HubTheme.muted)
                .frame(width: 66, alignment: .leading)

            Text((entry.app?.isEmpty == false) ? entry.app! : "Mac")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(HubTheme.secondary)
                .lineLimit(1)
                .frame(width: 82, alignment: .leading)

            Text(entry.text)
                .font(.system(size: 13.5))
                .lineSpacing(2.5)
                .foregroundColor(HubTheme.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if let wpm = entryWPM {
                    Text("\(wpm) wpm")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundColor(HubTheme.muted)
                }
                Button {
                    NSPasteboard.copyText(entry.text)
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.2))
                        copied = false
                    }
                } label: {
                    Text(copied ? "Copied" : "Copy")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(HubTheme.text)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(Capsule().fill(HubTheme.card))
                        .overlay(Capsule().strokeBorder(HubTheme.line, lineWidth: 0.65))
                }
                .buttonStyle(.plain)
                .opacity(hover || copied ? 1 : 0.72)

                if hover {
                    Button {
                        FlowStore.shared.delete(entry)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(HubTheme.muted)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "hub.delete"))
                }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

struct HubSetupCard: View {
    var router: HubRouter? = nil
    @ObservedObject private var flow = FlowDictation.shared
    @ObservedObject private var doctor = HeyApexPermissionsDoctor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: flow.isEnabled ? "lock.shield.fill" : "mic.badge.plus")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HubTheme.hold)
                VStack(alignment: .leading, spacing: 2) {
                    Text(!flow.isEnabled ? "Enable Dictation" : "Finish HeyApex Eye Permissions")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(HubTheme.text)
                    Text(!flow.isEnabled
                         ? "Turn on dictation to hold \(flow.key.label) anywhere on your Mac."
                         : "HeyApex Eye (ai.heyapex.eye) needs Microphone + Accessibility to hear \(flow.key.label) and paste into other apps.")
                        .font(.system(size: 12))
                        .foregroundColor(HubTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if !flow.isEnabled {
                    Button("Turn On") { flow.isEnabled = true }
                        .buttonStyle(HubButtonStyle(primary: true))
                } else {
                    if let router {
                        Button("All App Permissions") { router.page = .settings }
                            .buttonStyle(HubButtonStyle())
                    }
                }
            }

            if flow.isEnabled {
                HStack(spacing: 10) {
                    quickPermChip(
                        title: "Microphone",
                        granted: doctor.microphone.isGranted,
                        actionTitle: "Allow"
                    ) {
                        doctor.requestMicrophone()
                    }
                    quickPermChip(
                        title: "Accessibility",
                        granted: doctor.accessibility.isGranted,
                        actionTitle: "Enable",
                        secondaryTitle: "Fix Stale",
                        secondaryAction: { doctor.requestAccessibility(resetStaleFirst: true) }
                    ) {
                        doctor.requestAccessibility(resetStaleFirst: false)
                    }
                    quickPermChip(
                        title: "Input Monitoring",
                        granted: doctor.inputMonitoring.isGranted,
                        actionTitle: "Enable"
                    ) {
                        doctor.requestInputMonitoring()
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(HubTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(HubTheme.line, lineWidth: 0.65))
        .onAppear {
            doctor.startPolling()
            flow.recheckTrust()
        }
        .onDisappear {
            doctor.stopPolling()
        }
    }

    private func quickPermChip(
        title: String,
        granted: Bool,
        actionTitle: String,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(granted ? HubTheme.green : HubTheme.hold)
                .frame(width: 6.5, height: 6.5)
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(HubTheme.text)
            Spacer(minLength: 4)
            if granted {
                Text("Granted")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(HubTheme.green)
            } else {
                if let secondaryTitle, let secondaryAction {
                    Button(secondaryTitle, action: secondaryAction)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(HubTheme.secondary)
                        .buttonStyle(.plain)
                }
                Button(actionTitle, action: action)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(HubTheme.onAccent)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(HubTheme.accent))
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(HubTheme.window.opacity(0.65)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HubTheme.line, lineWidth: 0.5))
    }
}
#endif
