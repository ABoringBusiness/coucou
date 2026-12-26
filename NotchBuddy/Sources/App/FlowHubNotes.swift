#if !APPSTORE
import Foundation

enum HubNotesMarkdownFormatter {
    static func todosMarkdown(_ todos: [NoteTodo]) -> String {
        todos.map { todo in
            let text = todo.text.trimmingCharacters(in: .whitespacesAndNewlines)
            var line = "- [\(todo.done ? "x" : " ")] \(text)"
            let meta = [todo.owner, todo.due]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !meta.isEmpty {
                line += " (\(meta.joined(separator: " · ")))"
            }
            return line
        }
        .joined(separator: "\n")
    }

    static func todosMarkdown(for note: Note) -> String {
        todosMarkdown(note.todos)
    }

    static func recapMarkdown(
        for note: Note,
        summaryTitle: String = "Summary",
        keyPointsTitle: String = "Key Points",
        todosTitle: String = "To-Dos",
        transcriptTitle: String = "Transcript"
    ) -> String {
        var out = "# \(note.title)\n\n"
        let date = note.start.formatted(date: .complete, time: .shortened)
        let minutes = max(1, Int((note.duration / 60).rounded()))
        var metaParts = [date, "\(minutes) min"]
        if let app = note.app?.trimmingCharacters(in: .whitespacesAndNewlines), !app.isEmpty {
            metaParts.append(app)
        }
        out += "_\(metaParts.joined(separator: " · "))_"
        if !note.speakers.isEmpty {
            out += "  \n_" + note.speakers.map(\.name).joined(separator: ", ") + "_"
        }
        out += "\n\n"

        var hasStructuredRecap = false
        if let summary = note.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
            out += "## \(summaryTitle)\n\n\(summary)\n\n"
            hasStructuredRecap = true
        }
        if !note.keyPoints.isEmpty {
            let bullets = note.keyPoints
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { "- \($0)" }
                .joined(separator: "\n")
            if !bullets.isEmpty {
                out += "## \(keyPointsTitle)\n\n\(bullets)\n\n"
                hasStructuredRecap = true
            }
        }
        if !note.todos.isEmpty {
            out += "## \(todosTitle)\n\n\(todosMarkdown(note.todos))\n\n"
            hasStructuredRecap = true
        }
        if !hasStructuredRecap && !note.lines.isEmpty {
            out += "## \(transcriptTitle)\n\n"
            out += note.lines.map { line in
                let name = note.speaker(line.speaker)?.name ?? line.speaker
                return "**\(name)** (\(NoteBuilder.clock(line.start))): \(line.text)"
            }.joined(separator: "\n\n") + "\n\n"
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }
}

enum HubNotesSearchFilter {
    struct TranscriptFilterResult: Equatable, Sendable {
        var lines: [NoteLine]
        var matchedLineCount: Int
        var totalOccurrences: Int
    }

    static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    static func queryTokens(_ query: String) -> [String] {
        normalize(query)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    static func countOccurrences(of token: String, in normalizedHaystack: String) -> Int {
        guard !token.isEmpty, !normalizedHaystack.isEmpty else { return 0 }
        var count = 0
        var searchRange = normalizedHaystack.startIndex..<normalizedHaystack.endIndex
        while let found = normalizedHaystack.range(of: token, options: [], range: searchRange) {
            count += 1
            searchRange = found.upperBound..<normalizedHaystack.endIndex
        }
        return count
    }

    static func filterNotes(_ notes: [Note], query: String) -> [Note] {
        let tokens = queryTokens(query)
        guard !tokens.isEmpty else { return notes }
        return notes.filter { note in
            let corpusParts: [String] = [
                note.title,
                note.app ?? "",
                note.summary ?? "",
                note.keyPoints.joined(separator: " "),
                note.speakers.map(\.name).joined(separator: " "),
                note.todos.map { "\($0.text) \($0.owner ?? "") \($0.due ?? "")" }.joined(separator: " "),
                note.lines.map(\.text).joined(separator: " ")
            ]
            let haystack = normalize(corpusParts.joined(separator: " "))
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    static func filterLines(of note: Note, query: String, speakerID: String? = nil) -> TranscriptFilterResult {
        let tokens = queryTokens(query)
        var matched: [NoteLine] = []
        var occurrences = 0
        for line in note.lines {
            if let speakerID, line.speaker != speakerID {
                continue
            }
            if tokens.isEmpty {
                matched.append(line)
                continue
            }
            let speakerName = note.speaker(line.speaker)?.name ?? line.speaker
            let combined = normalize("\(speakerName) \(line.text)")
            if tokens.allSatisfy({ combined.contains($0) }) {
                matched.append(line)
                let normalizedLine = normalize(line.text)
                let lineHits = tokens.reduce(0) { $0 + countOccurrences(of: $1, in: normalizedLine) }
                occurrences += max(1, lineHits)
            }
        }
        let total = tokens.isEmpty ? matched.count : occurrences
        return TranscriptFilterResult(lines: matched, matchedLineCount: matched.count, totalOccurrences: total)
    }

    static func countMatches(in note: Note, query: String, speakerID: String? = nil) -> Int {
        let tokens = queryTokens(query)
        let lineResult = filterLines(of: note, query: query, speakerID: speakerID)
        guard !tokens.isEmpty else {
            return speakerID == nil ? 0 : lineResult.matchedLineCount
        }
        if speakerID != nil {
            return lineResult.totalOccurrences
        }
        var extraHits = 0
        let extraFields = [note.summary ?? ""] + note.keyPoints + note.todos.map(\.text)
        for field in extraFields where !field.isEmpty {
            let norm = normalize(field)
            for tok in tokens {
                extraHits += countOccurrences(of: tok, in: norm)
            }
        }
        return lineResult.totalOccurrences + extraHits
    }
}

#if !HEYAPEX_STANDALONE_UNIT_TESTS
import AppKit
import SwiftUI

private final class HubAccessibleToolbarNSView: NSView {
    func configure(label: String, role: NSAccessibility.Role) {
        setAccessibilityElement(true)
        setAccessibilityRole(role)
        setAccessibilityLabel(label)
    }
}

private struct HubAccessibleContainer: NSViewRepresentable {
    let label: String
    var role: NSAccessibility.Role = .toolbar

    func makeNSView(context: Context) -> HubAccessibleToolbarNSView {
        let view = HubAccessibleToolbarNSView(frame: .zero)
        view.configure(label: label, role: role)
        return view
    }

    func updateNSView(_ nsView: HubAccessibleToolbarNSView, context: Context) {
        nsView.configure(label: label, role: role)
    }
}

private enum HubNotesPalette {
    static var emerald: Color {
        HubTheme.isDarkCanvas
            ? Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
            : Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)
    }

    static var cardShadow: Color {
        Color.black.opacity(HubTheme.isDarkCanvas ? 0.22 : 0.045)
    }
}

private struct HubPulsingEmeraldDot: View {
    var size: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(HubNotesPalette.emerald.opacity(pulsing ? 0.12 : 0.34))
                .frame(width: size * 2.0, height: size * 2.0)
                .scaleEffect(reduceMotion ? 1.0 : (pulsing ? 1.18 : 0.78))
            Circle()
                .fill(HubNotesPalette.emerald)
                .frame(width: size, height: size)
                .shadow(color: HubNotesPalette.emerald.opacity(0.55), radius: 3)
        }
        .frame(width: size * 1.8, height: size * 1.8)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            pulsing = false
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                pulsing = true
            }
        }
        .onDisappear {
            pulsing = false
        }
    }
}

struct HubNotesPage: View {
    @ObservedObject private var taker = NoteTaker.shared
    @ObservedObject private var parakeet = Parakeet.shared
    @State private var selected: UUID?

    private var shown: Note? {
        if let recording = taker.recording, selected == nil || selected == recording.id { return recording }
        if let selected, let note = taker.note(selected) { return note }
        return taker.notes.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HubHero(
                page: .notes,
                title: String(localized: "hub.page.notes"),
                subtitle: String(localized: "hub.notes-promo"),
                compact: true
            ) {
                heroStatusPill
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)

            HStack(spacing: 0) {
                HubNotesList(selected: $selected)
                    .frame(width: 292)
                    .overlay(alignment: .trailing) {
                        Rectangle().fill(HubTheme.line).frame(width: 1)
                    }

                detailStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    @ViewBuilder private var heroStatusPill: some View {
        if taker.isRecording {
            HStack(spacing: 6) {
                HubPulsingEmeraldDot(size: 6.5)
                Text("notes.recording")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(HubNotesPalette.emerald)
            }
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Capsule().fill(HubNotesPalette.emerald.opacity(0.12)))
            .overlay(Capsule().strokeBorder(HubNotesPalette.emerald.opacity(0.32), lineWidth: 1))
        } else {
            HStack(spacing: 6) {
                Circle()
                    .fill(parakeet.isReady ? HubNotesPalette.emerald : HubTheme.hold)
                    .frame(width: 6, height: 6)
                Text(verbatim: parakeet.isReady
                     ? (taker.notes.isEmpty ? "Local Parakeet · Ready" : "\(taker.notes.count) \(taker.notes.count == 1 ? "call" : "calls") · On-device")
                     : "Setup needed")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundColor(HubTheme.secondary)
            }
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Capsule().fill(HubTheme.card))
            .overlay(Capsule().strokeBorder(Pace.line, lineWidth: 1))
        }
    }

    @ViewBuilder private var detailStage: some View {
        if !parakeet.isReady && taker.notes.isEmpty && taker.recording == nil {
            HubNotesSetup()
        } else if let note = shown {
            if note.id == taker.recording?.id {
                HubLiveNote(note: note)
            } else {
                HubNoteDetail(note: note)
            }
        } else {
            HubNotesEmpty()
        }
    }
}

private struct HubNotesList: View {
    @Binding var selected: UUID?
    @ObservedObject private var taker = NoteTaker.shared
    @State private var searchQuery = ""

    private var hasActiveFilter: Bool {
        !HubNotesSearchFilter.normalize(searchQuery).isEmpty
    }

    private var filteredNotes: [Note] {
        HubNotesSearchFilter.filterNotes(taker.notes, query: searchQuery)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HubRecordButton {
                selected = nil
            }
            .padding(.top, 16)

            if !taker.notes.isEmpty {
                notesSearchBar
            }

            if let error = taker.startError {
                errorBanner(error)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if hasActiveFilter && filteredNotes.isEmpty {
                        emptyFilterCard
                    } else {
                        ForEach(groups) { group in
                            Text(group.title.uppercased())
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(0.85)
                                .foregroundColor(HubTheme.muted)
                                .padding(.horizontal, 8)
                                .padding(.top, 12)
                                .padding(.bottom, 2)

                            ForEach(group.notes) { note in
                                HubNoteRow(note: note, selected: isSelected(note)) {
                                    selected = note.id
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.never)

            privacyNoticeCard
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
    }

    private var notesSearchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(hasActiveFilter ? HubNotesPalette.emerald : HubTheme.muted)

            TextField("Filter calls, people, to-dos…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundColor(HubTheme.text)
                .accessibilityLabel("Filter Call Notes")

            if hasActiveFilter {
                Text(verbatim: "\(filteredNotes.count) / \(taker.notes.count)")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundColor(filteredNotes.isEmpty ? Pace.fail : HubNotesPalette.emerald)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill((filteredNotes.isEmpty ? Pace.fail : HubNotesPalette.emerald).opacity(0.14))
                    )
                    .accessibilityLabel("\(filteredNotes.count) of \(taker.notes.count) calls matched")

                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(HubTheme.muted)
                }
                .buttonStyle(.plain)
                .help("Clear call filter")
                .accessibilityLabel("Clear Call Filter")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 31)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(HubTheme.card))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(hasActiveFilter ? HubNotesPalette.emerald.opacity(0.4) : Pace.line, lineWidth: 1)
        )
    }

    private var emptyFilterCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "No calls match \"\(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))\"")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(HubTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Clear filter") {
                searchQuery = ""
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(HubNotesPalette.emerald)
            .buttonStyle(.plain)
            .accessibilityLabel("Clear Call Filter")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HubTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Pace.line, lineWidth: 1))
        .padding(.top, 8)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5))
                .foregroundColor(Pace.fail)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 12))
                .foregroundColor(Pace.fail)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Pace.fail.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Pace.fail.opacity(0.28), lineWidth: 1))
    }

    private var privacyNoticeCard: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.shield")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(HubNotesPalette.emerald)
                .padding(.top, 1)
            Text("notes.legal")
                .font(.system(size: 11))
                .lineSpacing(2)
                .foregroundColor(HubTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HubTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Pace.line, lineWidth: 1))
    }

    private func isSelected(_ note: Note) -> Bool {
        if let selected { return selected == note.id }
        return note.id == (taker.recording?.id ?? taker.notes.first?.id)
    }

    private var groups: [HubNoteGroup] {
        var out: [HubNoteGroup] = []
        for note in filteredNotes {
            let title = HubHomePage.dayTitle(note.start)
            if let last = out.indices.last, out[last].title == title {
                out[last].notes.append(note)
            } else {
                out.append(HubNoteGroup(title: title, notes: [note]))
            }
        }
        return out
    }
}

private struct HubNoteGroup: Identifiable {
    let title: String
    var notes: [Note]
    var id: String { title }
}

struct HubRecordButton: View {
    var onStart: () -> Void = {}
    @ObservedObject private var taker = NoteTaker.shared
    @ObservedObject private var parakeet = Parakeet.shared
    @State private var hover = false

    private var isDisabled: Bool {
        !parakeet.isReady && !taker.isRecording
    }

    var body: some View {
        Button {
            if taker.isRecording {
                taker.stop()
            } else {
                onStart()
                Task { await taker.start() }
            }
        } label: {
            HStack(spacing: 8) {
                if taker.isRecording {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(Pace.onLive)
                        .frame(width: 9, height: 9)
                    Text("notes.stop")
                        .font(.system(size: 13, weight: .bold))
                } else {
                    Circle()
                        .fill(Pace.live)
                        .frame(width: 8.5, height: 8.5)
                        .shadow(color: Pace.live.opacity(0.45), radius: 3)
                    Text("hub.record-call")
                        .font(.system(size: 13, weight: .bold))
                }
            }
            .foregroundColor(taker.isRecording ? Pace.onLive : HubTheme.onAccent)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(
                Capsule()
                    .fill(taker.isRecording ? Pace.live : HubTheme.accent)
            )
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(taker.isRecording ? 0.22 : 0.12), lineWidth: 0.75)
            )
            .shadow(color: (taker.isRecording ? Pace.live : Color.black).opacity(hover ? 0.22 : 0.12), radius: 8, y: 2)
            .opacity(isDisabled ? 0.45 : (hover ? 0.94 : 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .keyboardShortcut("r", modifiers: [.command, .shift])
        .help(taker.isRecording ? "Stop Call Recording (⌘⇧R)" : "Start Call Recording (⌘⇧R)")
        .accessibilityLabel(taker.isRecording ? "Stop Call Recording" : "Start Call Recording")
        .accessibilityHint("Shortcut Command Shift R")
        .onHover { hover = $0 }
    }
}

private struct HubNoteRow: View {
    let note: Note
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    private var rowFill: Color {
        if selected { return HubTheme.card }
        if hover { return HubTheme.card.opacity(HubTheme.isDarkCanvas ? 0.65 : 0.72) }
        return Color.clear
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                titleRow
                metadataRow
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(rowFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Pace.live.opacity(0.45) : (hover ? Pace.line : Color.clear), lineWidth: 1)
            )
            .shadow(color: selected ? HubNotesPalette.cardShadow : .clear, radius: 7, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(note.title), \(subtitle)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : [.isButton])
        .onHover { hover = $0 }
    }

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 7) {
            if note.status == .recording {
                HubPulsingEmeraldDot(size: 7)
            }
            Text(note.title)
                .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                .foregroundColor(selected ? HubTheme.text : HubTheme.body)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
    }

    private var metadataRow: some View {
        HStack(spacing: 6) {
            Text(subtitle)
                .font(.system(size: 11.5, weight: note.status == .recording ? .semibold : .regular).monospacedDigit())
                .foregroundColor(subtitleColor)
                .lineLimit(1)

            if let app = note.app, !app.isEmpty {
                Text(app)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(HubTheme.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Pace.raised))
                    .overlay(Capsule().strokeBorder(Pace.line, lineWidth: 0.75))
            }

            Spacer(minLength: 4)

            if !note.speakers.isEmpty {
                HStack(spacing: 3) {
                    ForEach(note.speakers.prefix(5)) { speaker in
                        Capsule()
                            .fill(HubTheme.speaker(speaker.color))
                            .frame(width: 9, height: 6)
                    }
                }
            }
        }
    }

    private var subtitleColor: Color {
        switch note.status {
        case .recording:  return HubNotesPalette.emerald
        case .failed:     return Pace.fail
        case .processing: return HubTheme.hold
        case .ready:      return HubTheme.secondary
        }
    }

    private var subtitle: String {
        let time = note.start.formatted(date: .omitted, time: .shortened)
        switch note.status {
        case .recording:
            return String(localized: "notes.recording")
        case .processing:
            return time + " · " + String(localized: "notes.processing-short")
        case .failed:
            return time + " · " + String(localized: "notes.failed-short")
        case .ready:
            let minutes = max(1, Int((note.duration / 60).rounded()))
            return time + " · " + String(format: String(localized: "hub.minutes %lld"), minutes)
        }
    }
}

private struct HubNotesSetup: View {
    @ObservedObject private var parakeet = Parakeet.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HubLiveMochi(color: "#3E8BFF", size: 54, outfit: .roundGlasses)
                .frame(height: 50)

            HubNoteSectionCard {
                Text("notes.setup-title")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(HubTheme.text)
                Text("notes.setup")
                    .font(.system(size: 13.5))
                    .lineSpacing(4)
                    .foregroundColor(HubTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                switch parakeet.state {
                case .unsupported:
                    Text("hub.engine.unsupported")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Pace.hold)
                case .downloading(let fraction):
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear)
                            .frame(maxWidth: 340)
                        Text(verbatim: "\(Int((fraction * 100).rounded()))%")
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .foregroundColor(HubTheme.secondary)
                    }
                default:
                    Button(String(localized: "notes.setup-download")) {
                        parakeet.download()
                    }
                    .buttonStyle(HubButtonStyle(primary: true))
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: 580)
        }
        .padding(.horizontal, 32)
        .padding(.top, 24)
    }
}

private struct HubNotesEmpty: View {
    var body: some View {
        HubEmptyState(text: String(localized: "notes.empty"), state: .idle, color: "#3E8BFF")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HubLiveBadge: View {
    var body: some View {
        HStack(spacing: 6) {
            HubPulsingEmeraldDot(size: 7)
            Text(verbatim: "LIVE")
                .font(.system(size: 10.5, weight: .bold))
                .tracking(0.95)
                .foregroundColor(HubNotesPalette.emerald)
        }
        .padding(.horizontal, 10)
        .frame(height: 25)
        .background(Capsule().fill(HubNotesPalette.emerald.opacity(0.14)))
        .overlay(Capsule().strokeBorder(HubNotesPalette.emerald.opacity(0.36), lineWidth: 1))
    }
}

private struct HubLiveNote: View {
    let note: Note
    @ObservedObject private var taker = NoteTaker.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            liveHeroCard
            liveTranscriptHeader
            liveTranscriptFeed
        }
        .padding(.horizontal, 32)
        .padding(.top, 22)
        .frame(maxWidth: 980, maxHeight: .infinity, alignment: .topLeading)
    }

    private var liveHeroCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                HubLiveBadge()

                TimelineView(.periodic(from: note.start, by: 1)) { context in
                    Text(NoteBuilder.clock(context.date.timeIntervalSince(note.start)))
                        .font(.system(size: 28, weight: .bold).monospacedDigit())
                        .tracking(-0.8)
                        .foregroundColor(HubTheme.text)
                }

                if let app = note.app, !app.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "app.connected.to.app.below.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text(app)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundColor(HubTheme.secondary)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Capsule().fill(Pace.raised))
                    .overlay(Capsule().strokeBorder(Pace.line, lineWidth: 0.75))
                }

                Spacer(minLength: 8)

                Button {
                    taker.stop()
                } label: {
                    HStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(Pace.onLive)
                            .frame(width: 9, height: 9)
                        Text("notes.stop")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundColor(Pace.onLive)
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .background(Capsule().fill(Pace.live))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                    .shadow(color: Pace.live.opacity(0.26), radius: 8, y: 2)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .accessibilityLabel("Stop Live Call Recording")
            }

            Rectangle()
                .fill(HubTheme.line)
                .frame(height: 1)

            HStack(spacing: 14) {
                HubLevel(
                    label: "You",
                    symbol: "mic.fill",
                    level: taker.micLevel,
                    color: HubTheme.speaker(0)
                )
                HubLevel(
                    label: "Call Audio",
                    symbol: "speaker.wave.2.fill",
                    level: taker.systemLevel,
                    color: HubTheme.speaker(1)
                )
            }
        }
        .padding(18)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(HubTheme.card)
                LinearGradient(
                    colors: [
                        Color.white.opacity(HubTheme.isDarkCanvas ? 0.06 : 0.55),
                        Color.clear,
                        HubNotesPalette.emerald.opacity(HubTheme.isDarkCanvas ? 0.05 : 0.035)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        )
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Pace.live.opacity(0.35), lineWidth: 1))
        .shadow(color: HubNotesPalette.cardShadow, radius: 14, y: 5)
    }

    private var liveTranscriptHeader: some View {
        HStack(spacing: 8) {
            HubLabel(String(localized: "notes.live"))
            if !note.lines.isEmpty {
                Text(verbatim: "\(note.lines.count)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundColor(HubTheme.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Pace.raised))
                    .overlay(Capsule().strokeBorder(Pace.line, lineWidth: 0.75))
            }
            Spacer()
        }
    }

    private var liveTranscriptFeed: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if note.lines.isEmpty {
                        liveWaitingState
                    }
                    ForEach(note.lines) { line in
                        let isMe = line.speaker == NoteBuilder.meID
                        HubLineView(
                            name: isMe ? String(localized: "notes.me") : String(localized: "notes.others"),
                            color: HubTheme.speaker(isMe ? 0 : 1),
                            line: line
                        )
                        .id(line.id)
                    }
                }
                .padding(.bottom, 24)
            }
            .onChange(of: note.lines.count) {
                if let last = note.lines.last {
                    withAnimation(.easeOut(duration: 0.24)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }

    private var liveWaitingState: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform.badge.mic")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(HubNotesPalette.emerald)
                .frame(width: 34, height: 34)
                .background(Circle().fill(HubNotesPalette.emerald.opacity(0.12)))
            Text("notes.live-empty")
                .font(.system(size: 13.5))
                .foregroundColor(HubTheme.secondary)
            Spacer()
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HubTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HubTheme.line, lineWidth: 1))
    }
}

private struct HubLevel: View {
    let label: String
    var symbol: String = "waveform"
    let level: Float
    let color: Color

    private var normalized: Double {
        min(1.0, max(0.0, sqrt(Double(max(0, level))) * 3.0))
    }

    private var percentage: Int {
        Int((normalized * 100).rounded())
    }

    private var isActive: Bool {
        normalized > 0.06
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(isActive ? color : HubTheme.secondary)
                Text(verbatim: label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(HubTheme.text)
                Spacer(minLength: 6)
                Circle()
                    .fill(isActive ? color : HubTheme.muted.opacity(0.4))
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: isActive ? color.opacity(0.7) : .clear, radius: 4)
                Text(verbatim: "\(percentage)%")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundColor(isActive ? color : HubTheme.muted)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Pace.line2)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.72), color],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, geo.size.width * CGFloat(normalized)))
                        .shadow(color: color.opacity(isActive ? 0.55 : 0), radius: 6)
                        .animation(.spring(response: 0.26, dampingFraction: 0.82), value: level)
                }
            }
            .frame(height: 7)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(HubTheme.window.opacity(HubTheme.isDarkCanvas ? 0.55 : 0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isActive ? color.opacity(0.32) : HubTheme.line, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) audio level")
        .accessibilityValue("\(percentage) percent")
    }
}

private struct HubLineView: View {
    let name: String
    let color: Color
    let line: NoteLine
    var highlightQuery: String = ""

    private var renderedText: AttributedString {
        var attributed = AttributedString(line.text)
        let tokens = HubNotesSearchFilter.queryTokens(highlightQuery)
        guard !tokens.isEmpty else { return attributed }
        let highlightBg = HubNotesPalette.emerald.opacity(0.24)
        for token in tokens {
            var searchStart = attributed.startIndex
            while searchStart < attributed.endIndex,
                  let range = attributed[searchStart..<attributed.endIndex].range(
                      of: token,
                      options: [.caseInsensitive, .diacriticInsensitive]
                  ) {
                attributed[range].backgroundColor = highlightBg
                attributed[range].foregroundColor = HubTheme.text
                searchStart = range.upperBound
            }
        }
        return attributed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(color)
                        .frame(width: 7, height: 7)
                    Text(name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(color)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(color.opacity(0.13)))
                .overlay(Capsule().strokeBorder(color.opacity(0.26), lineWidth: 0.75))

                Text(NoteBuilder.clock(line.start))
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundColor(HubTheme.muted)

                Spacer(minLength: 28)
            }

            Text(renderedText)
                .font(.system(size: 14))
                .lineSpacing(4)
                .foregroundColor(HubTheme.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(HubTheme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HubTheme.line, lineWidth: 1)
        )
    }
}

private struct HubNoteSectionCard<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(HubTheme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(HubTheme.line, lineWidth: 1)
        )
        .shadow(color: HubNotesPalette.cardShadow, radius: 10, y: 3)
    }
}

private struct HubNoteTabBar: View {
    @Binding var tab: Int
    let lineCount: Int
    @Namespace private var tabNamespace

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                tabButton(index: 0, title: String(localized: "notes.summary"), symbol: "sparkles", badge: nil)
                tabButton(
                    index: 1,
                    title: String(localized: "notes.transcript"),
                    symbol: "text.bubble",
                    badge: lineCount > 0 ? "\(lineCount)" : nil
                )
            }
            .padding(4)
            .background(Capsule().fill(HubTheme.card))
            .overlay(Capsule().strokeBorder(Pace.line, lineWidth: 1))
            .shadow(color: HubNotesPalette.cardShadow, radius: 8, y: 2)
            Spacer(minLength: 0)
        }
    }

    private func tabButton(index: Int, title: String, symbol: String, badge: String?) -> some View {
        let active = tab == index
        return Button {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                tab = index
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                if let badge {
                    Text(verbatim: badge)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundColor(active ? HubTheme.onAccent.opacity(0.85) : HubTheme.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule()
                                .fill(active ? HubTheme.onAccent.opacity(0.16) : Pace.raised)
                        )
                }
            }
            .foregroundColor(active ? HubTheme.onAccent : HubTheme.secondary)
            .padding(.horizontal, 16)
            .frame(height: 30)
            .background {
                if active {
                    Capsule()
                        .fill(HubTheme.accent)
                        .overlay(Capsule().strokeBorder(Pace.line, lineWidth: 0.75))
                        .matchedGeometryEffect(id: "notesDetailTabCapsule", in: tabNamespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(index == 0 ? "1" : "2", modifiers: [.command])
        .accessibilityLabel(badge.map { "\(title), \($0) lines" } ?? title)
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : [.isButton])
    }
}

private struct HubSpeakerSharePill: View {
    let speaker: NoteSpeaker
    let share: Double?
    let action: () -> Void
    @State private var hover = false

    private var tone: Color {
        HubTheme.speaker(speaker.color)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(String(speaker.name.prefix(1)).uppercased())
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(tone))

                Text(speaker.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(HubTheme.text)

                if let share {
                    Text(share.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundColor(tone)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(tone.opacity(0.14)))
                }

                Image(systemName: "pencil")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(tone.opacity(hover ? 0.95 : 0.65))
            }
            .padding(.leading, 6)
            .padding(.trailing, 11)
            .frame(height: 31)
            .background(Capsule().fill(tone.opacity(hover ? 0.16 : 0.10)))
            .overlay(Capsule().strokeBorder(tone.opacity(hover ? 0.42 : 0.28), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(String(localized: "notes.rename-speaker"))
        .accessibilityLabel("\(speaker.name)\(share.map { ", \($0.formatted(.percent.precision(.fractionLength(0)))) of call" } ?? "")")
        .accessibilityHint(String(localized: "notes.rename-speaker"))
        .onHover { hover = $0 }
    }
}

private enum HubNoteCopyFeedback: Equatable {
    case recap
    case todos
    case fullNote
}

private struct HubNoteDetail: View {
    let note: Note
    @ObservedObject private var taker = NoteTaker.shared
    @State private var tab = 0
    @State private var title = ""
    @State private var activeNoteID: UUID?
    @State private var copiedKind: HubNoteCopyFeedback?
    @State private var copyFeedbackTask: Task<Void, Never>?
    @State private var noteSearchQuery = ""
    @State private var speakerFilterID: String?
    @State private var renaming: NoteSpeaker?
    @State private var newName = ""
    @State private var confirmDelete = false
    @State private var editing: NoteLine?
    @State private var editText = ""
    @FocusState private var titleFocused: Bool
    @FocusState private var noteSearchFocused: Bool

    private var hasNoteFilter: Bool {
        !HubNotesSearchFilter.normalize(noteSearchQuery).isEmpty || speakerFilterID != nil
    }

    private var transcriptFilterResult: HubNotesSearchFilter.TranscriptFilterResult {
        HubNotesSearchFilter.filterLines(of: note, query: noteSearchQuery, speakerID: speakerFilterID)
    }

    private var totalMatchCount: Int {
        HubNotesSearchFilter.countMatches(in: note, query: noteSearchQuery, speakerID: speakerFilterID)
    }

    private func commitTitleIfNeeded(for targetID: UUID?) {
        guard let targetID else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let existing = taker.note(targetID), trimmed != existing.title else { return }
        taker.rename(targetID, title: trimmed)
    }

    private func triggerCopy(_ kind: HubNoteCopyFeedback, payload: String) {
        NSPasteboard.copyText(payload)
        copyFeedbackTask?.cancel()
        withAnimation(.easeOut(duration: 0.16)) {
            copiedKind = kind
        }
        copyFeedbackTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.16)) {
                if copiedKind == kind {
                    copiedKind = nil
                }
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                detailBody
            }
            .padding(.horizontal, 32)
            .padding(.top, 22)
            .padding(.bottom, 34)
            .frame(maxWidth: 980, alignment: .leading)
        }
        .onAppear {
            activeNoteID = note.id
            title = note.title
        }
        .onDisappear {
            commitTitleIfNeeded(for: activeNoteID ?? note.id)
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
        }
        .onChange(of: titleFocused) { _, focused in
            if !focused {
                commitTitleIfNeeded(for: activeNoteID ?? note.id)
            }
        }
        .onChange(of: note.id) { oldID, newID in
            commitTitleIfNeeded(for: oldID)
            activeNoteID = newID
            title = note.title
            tab = 0
            noteSearchQuery = ""
            speakerFilterID = nil
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
            copiedKind = nil
        }
        .onChange(of: note.title) { _, updated in
            if !titleFocused {
                title = updated
            }
        }
        .alert(
            String(localized: "notes.rename-speaker"),
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
        ) {
            TextField(String(localized: "notes.rename-placeholder"), text: $newName)
            Button(String(localized: "hub.save")) {
                if let speaker = renaming { taker.rename(note.id, speaker: speaker.id, to: newName) }
                renaming = nil
            }
            Button(String(localized: "hub.cancel"), role: .cancel) { renaming = nil }
        }
        .alert(
            String(localized: "notes.edit-line"),
            isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })
        ) {
            TextField("", text: $editText)
            Button(String(localized: "hub.save")) {
                if let line = editing { taker.edit(note.id, line: line.id, text: editText) }
                editing = nil
            }
            Button(String(localized: "hub.cancel"), role: .cancel) { editing = nil }
        } message: {
            Text("notes.edit-line-detail")
        }
        .alert(String(localized: "notes.delete-confirm"), isPresented: $confirmDelete) {
            Button(String(localized: "hub.delete"), role: .destructive) { taker.delete(note.id) }
            Button(String(localized: "hub.cancel"), role: .cancel) {}
        }
    }

    @ViewBuilder private var detailBody: some View {
        if note.status == .processing || (taker.working.contains(note.id) && note.lines.isEmpty) {
            processingCard
        } else if note.status == .failed {
            failedCard
        } else {
            if !note.speakers.isEmpty {
                speakersBar
            }
            HStack(spacing: 12) {
                HubNoteTabBar(tab: $tab, lineCount: note.lines.count)
                if !note.lines.isEmpty || !note.keyPoints.isEmpty || !note.todos.isEmpty || (note.summary?.isEmpty == false) {
                    noteFilterBar
                }
            }
            .padding(.vertical, 2)
            if tab == 0 {
                summaryStage
            } else {
                transcriptStage
            }
        }
    }

    private var noteFilterBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(hasNoteFilter ? HubNotesPalette.emerald : HubTheme.muted)

            TextField("Filter note & transcript…", text: $noteSearchQuery)
                .textFieldStyle(.plain)
                .focused($noteSearchFocused)
                .font(.system(size: 12.5))
                .foregroundColor(HubTheme.text)
                .frame(minWidth: 150, maxWidth: 230)
                .accessibilityLabel("Filter Note and Transcript")
                .onSubmit {
                    if tab == 0 && !HubNotesSearchFilter.normalize(noteSearchQuery).isEmpty && transcriptFilterResult.matchedLineCount > 0 {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                            tab = 1
                        }
                    }
                }

            if hasNoteFilter {
                let count = tab == 1 ? transcriptFilterResult.totalOccurrences : totalMatchCount
                Text(verbatim: "\(count) \(count == 1 ? "match" : "matches")")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundColor(count == 0 ? Pace.fail : HubNotesPalette.emerald)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill((count == 0 ? Pace.fail : HubNotesPalette.emerald).opacity(0.14))
                    )
                    .accessibilityLabel("\(count) \(count == 1 ? "match" : "matches")")

                Button {
                    noteSearchQuery = ""
                    speakerFilterID = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(HubTheme.muted)
                }
                .buttonStyle(.plain)
                .help("Clear transcript filter")
                .accessibilityLabel("Clear Note and Transcript Filter")
            } else {
                Button {
                    noteSearchFocused = true
                } label: {
                    Text(verbatim: "⌘F")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(HubTheme.muted)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Pace.raised))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("f", modifiers: [.command])
                .accessibilityLabel("Focus Note Search")
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 32)
        .background(Capsule().fill(HubTheme.card))
        .overlay(
            Capsule()
                .strokeBorder(hasNoteFilter ? HubNotesPalette.emerald.opacity(0.42) : Pace.line, lineWidth: 1)
        )
        .shadow(color: HubNotesPalette.cardShadow, radius: 6, y: 2)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("", text: $title)
                    .textFieldStyle(.plain)
                    .focused($titleFocused)
                    .font(.system(size: 24, weight: .bold))
                    .tracking(-0.5)
                    .foregroundColor(HubTheme.text)
                    .accessibilityLabel("Call Note Title")
                    .onSubmit {
                        commitTitleIfNeeded(for: note.id)
                        titleFocused = false
                    }

                HStack(spacing: 8) {
                    Text(dateSpanText)
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundColor(HubTheme.secondary)

                    let minutes = max(1, Int((note.duration / 60).rounded()))
                    Text(String(format: String(localized: "hub.minutes %lld"), minutes))
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundColor(HubTheme.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Pace.raised))
                        .overlay(Capsule().strokeBorder(Pace.line, lineWidth: 0.75))

                    if let app = note.app, !app.isEmpty {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(HubNotesPalette.emerald)
                                .frame(width: 5, height: 5)
                            Text(app)
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundColor(HubTheme.secondary)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(HubTheme.card))
                        .overlay(Capsule().strokeBorder(Pace.line, lineWidth: 0.75))
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                if note.status == .ready {
                    copyToolbarButton(
                        kind: .recap,
                        title: "Copy Markdown Recap",
                        icon: "doc.richtext",
                        helpText: "Copy Markdown Recap (⌘⇧C)"
                    ) {
                        let recap = HubNotesMarkdownFormatter.recapMarkdown(
                            for: note,
                            summaryTitle: String(localized: "notes.summary"),
                            keyPointsTitle: String(localized: "notes.key-points"),
                            todosTitle: String(localized: "notes.todos"),
                            transcriptTitle: String(localized: "notes.transcript")
                        )
                        triggerCopy(.recap, payload: recap)
                    }
                    .keyboardShortcut("c", modifiers: [.command, .shift])

                    if !note.todos.isEmpty {
                        copyToolbarButton(
                            kind: .todos,
                            title: "Copy To-Dos",
                            icon: "checklist",
                            helpText: "Copy Markdown To-Dos (- [ ] …) (⌘⌥C)"
                        ) {
                            triggerCopy(.todos, payload: HubNotesMarkdownFormatter.todosMarkdown(for: note))
                        }
                        .keyboardShortcut("c", modifiers: [.command, .option])
                    }
                }

                overflowMenu
            }
            .background(HubAccessibleContainer(label: "Call Note Actions Toolbar", role: .toolbar))
        }
    }

    private func copyToolbarButton(
        kind: HubNoteCopyFeedback,
        title: String,
        icon: String,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        let isCopied = copiedKind == kind
        return Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: isCopied ? "checkmark.circle.fill" : icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(isCopied ? HubNotesPalette.emerald : HubTheme.text)
                Text(verbatim: isCopied ? "Copied" : title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(isCopied ? HubNotesPalette.emerald : HubTheme.text)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(
                Capsule()
                    .fill(isCopied ? HubNotesPalette.emerald.opacity(0.14) : Pace.sunk)
            )
            .overlay(
                Capsule()
                    .strokeBorder(isCopied ? HubNotesPalette.emerald.opacity(0.45) : Pace.line, lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(isCopied ? "\(title), Copied" : title)
    }

    private var overflowMenu: some View {
        Menu {
            if note.status == .ready {
                Button(String(localized: "notes.copy-markdown")) {
                    triggerCopy(.fullNote, payload: taker.markdown(note))
                }
                Button(String(localized: "notes.export")) { taker.export(note) }
                Button(String(localized: "notes.summarize-again")) { Task { await taker.summarize(note.id) } }
                    .disabled(taker.summaryEngine == .off || note.lines.isEmpty)
                Button(String(localized: "notes.correct-again")) { Task { await taker.correctAgain(note.id) } }
                    .disabled(!taker.canCorrect || note.lines.isEmpty || taker.working.contains(note.id))
                Divider()
            }
            Button(String(localized: "hub.delete"), role: .destructive) { confirmDelete = true }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(HubTheme.text)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 34, height: 34)
        .background(Capsule().fill(Pace.sunk))
        .overlay(Capsule().strokeBorder(Pace.line, lineWidth: 1))
        .help("More note actions")
        .accessibilityLabel("More Call Note Actions")
    }

    private var dateSpanText: String {
        let day = note.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let end = note.end ?? Date()
        let span = note.start.formatted(date: .omitted, time: .shortened) + " → " + end.formatted(date: .omitted, time: .shortened)
        return day + " · " + span
    }

    private var processingCard: some View {
        HubNoteSectionCard {
            HStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                Text("notes.processing")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(HubTheme.secondary)
            }
        }
    }

    private var failedCard: some View {
        HubNoteSectionCard {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(Pace.fail)
                Text("notes.failed")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(HubTheme.text)
            }
            if let error = note.error {
                Text(error)
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundColor(HubTheme.secondary)
            }
            if taker.hasAudio(note.id) {
                Button(String(localized: "hub.engine.retry")) {
                    Task { await taker.process(note.id) }
                }
                .buttonStyle(HubButtonStyle(primary: true))
            }
        }
    }

    private var speakersBar: some View {
        let shares = note.shares
        return HubWrap(spacing: 8) {
            ForEach(note.speakers) { speaker in
                HubSpeakerSharePill(speaker: speaker, share: shares[speaker.id]) {
                    newName = speaker.name
                    renaming = speaker
                }
            }
        }
    }

    @ViewBuilder private var summaryStage: some View {
        let summaryText = (note.summary?.isEmpty == false) ? note.summary : nil
        let hasLeftColumn = summaryText != nil || !note.keyPoints.isEmpty

        if taker.working.contains(note.id) && note.summary == nil {
            HubNoteSectionCard {
                HStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.small)
                    Text("notes.summarizing")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(HubTheme.secondary)
                }
            }
        } else if !hasLeftColumn && note.todos.isEmpty {
            HubNoteSectionCard {
                Text(note.lines.isEmpty ? String(localized: "notes.nothing-heard") : String(localized: "notes.no-summary"))
                    .font(.system(size: 13.5))
                    .lineSpacing(4)
                    .foregroundColor(HubTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !note.lines.isEmpty {
                    HubSummaryEnginePicker()
                    Button(String(localized: "notes.summarize")) {
                        Task { await taker.summarize(note.id) }
                    }
                    .buttonStyle(HubButtonStyle(primary: true))
                    .disabled(taker.summaryEngine == .off)
                }
            }
        } else if !hasLeftColumn {
            HubTodos(note: note, copiedTodos: copiedKind == .todos) {
                triggerCopy(.todos, payload: HubNotesMarkdownFormatter.todosMarkdown(for: note))
            }
        } else {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 16) {
                    if let text = summaryText {
                        summaryProseCard(text)
                    }
                    if !note.keyPoints.isEmpty {
                        keyPointsCard
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !note.todos.isEmpty {
                    HubTodos(note: note, copiedTodos: copiedKind == .todos) {
                        triggerCopy(.todos, payload: HubNotesMarkdownFormatter.todosMarkdown(for: note))
                    }
                    .frame(width: 296)
                }
            }
        }
    }

    private func summaryProseCard(_ text: String) -> some View {
        HubNoteSectionCard {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(HubNotesPalette.emerald)
                HubLabel(String(localized: "notes.summary"))
            }
            Text(text)
                .font(.system(size: 14.5))
                .lineSpacing(4.5)
                .foregroundColor(HubTheme.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var keyPointsCard: some View {
        HubNoteSectionCard {
            HStack(spacing: 7) {
                Image(systemName: "list.bullet.indent")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Pace.act)
                HubLabel(String(localized: "notes.key-points"))
                Spacer()
                Text(verbatim: "\(note.keyPoints.count)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundColor(HubTheme.muted)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Pace.raised))
            }

            VStack(alignment: .leading, spacing: 11) {
                ForEach(note.keyPoints, id: \.self) { point in
                    HStack(alignment: .top, spacing: 11) {
                        Circle()
                            .fill(Pace.act.opacity(0.85))
                            .frame(width: 6, height: 6)
                            .padding(.top, 7)
                        Text(point)
                            .font(.system(size: 14))
                            .lineSpacing(4.5)
                            .foregroundColor(HubTheme.body)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var transcriptStage: some View {
        let filtered = transcriptFilterResult
        return LazyVStack(alignment: .leading, spacing: 10) {
            if note.lines.isEmpty {
                HubNoteSectionCard {
                    Text("notes.nothing-heard")
                        .font(.system(size: 13.5))
                        .foregroundColor(HubTheme.secondary)
                }
            } else {
                if note.speakers.count > 1 {
                    transcriptSpeakerFilterRow
                }

                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(HubTheme.muted)
                    Text("notes.transcript-hint")
                        .font(.system(size: 12))
                        .foregroundColor(HubTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if hasNoteFilter {
                        Spacer(minLength: 8)
                        Text(verbatim: "Showing \(filtered.matchedLineCount) of \(note.lines.count)")
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundColor(HubNotesPalette.emerald)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Pace.raised))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Pace.line, lineWidth: 1))
                .padding(.bottom, 2)

                if filtered.lines.isEmpty {
                    HubNoteSectionCard {
                        HStack {
                            Text(verbatim: "No transcript lines match your filter.")
                                .font(.system(size: 13.5))
                                .foregroundColor(HubTheme.secondary)
                            Spacer()
                            Button("Clear filter") {
                                noteSearchQuery = ""
                                speakerFilterID = nil
                            }
                            .buttonStyle(HubButtonStyle())
                            .accessibilityLabel("Clear Transcript Filter")
                        }
                    }
                } else {
                    ForEach(filtered.lines) { line in
                        let speaker = note.speaker(line.speaker)
                        HubEditableLine(
                            note: note,
                            line: line,
                            name: speaker?.name ?? "?",
                            color: HubTheme.speaker(speaker?.color ?? 1),
                            highlightQuery: noteSearchQuery
                        ) {
                            editText = line.text
                            editing = line
                        }
                    }
                }
            }
        }
    }

    private var transcriptSpeakerFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                speakerFilterChip(title: "All speakers", speakerID: nil, tone: HubNotesPalette.emerald)
                ForEach(note.speakers) { spk in
                    speakerFilterChip(title: spk.name, speakerID: spk.id, tone: HubTheme.speaker(spk.color))
                }
            }
            .padding(.bottom, 2)
        }
    }

    private func speakerFilterChip(title: String, speakerID: String?, tone: Color) -> some View {
        let active = speakerFilterID == speakerID
        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                speakerFilterID = (active && speakerID != nil) ? nil : speakerID
            }
        } label: {
            HStack(spacing: 5) {
                if speakerID != nil {
                    Circle()
                        .fill(tone)
                        .frame(width: 6, height: 6)
                }
                Text(verbatim: title)
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
            }
            .foregroundColor(active ? tone : HubTheme.secondary)
            .padding(.horizontal, 10)
            .frame(height: 25)
            .background(Capsule().fill(active ? tone.opacity(0.14) : HubTheme.card))
            .overlay(Capsule().strokeBorder(active ? tone.opacity(0.45) : Pace.line, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filter transcript by \(title)")
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : [.isButton])
    }
}

private struct HubEditableLine: View {
    let note: Note
    let line: NoteLine
    let name: String
    let color: Color
    var highlightQuery: String = ""
    let onEdit: () -> Void
    @ObservedObject private var taker = NoteTaker.shared
    @State private var hovering = false

    var body: some View {
        HubLineView(name: name, color: color, line: line, highlightQuery: highlightQuery)
            .overlay(alignment: .topTrailing) {
                Menu {
                    actions
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(HubTheme.secondary)
                        .frame(width: 26, height: 24)
                        .background(Capsule().fill(Pace.raised))
                        .overlay(Capsule().strokeBorder(Pace.line, lineWidth: 0.75))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .padding(.top, 10)
                .padding(.trailing, 12)
                .opacity(hovering ? 1 : 0)
                .help(String(localized: "notes.edit-line"))
                .accessibilityLabel(String(localized: "notes.edit-line"))
            }
            .onHover { hovering = $0 }
            .contextMenu { actions }
    }

    @ViewBuilder private var actions: some View {
        Button(String(localized: "notes.edit-line"), action: onEdit)
        Menu(String(localized: "notes.said-by")) {
            ForEach(note.speakers) { other in
                Button(other.name) {
                    taker.assign(note.id, line: line.id, to: other.id)
                }
                .disabled(other.id == line.speaker)
            }
        }
        Divider()
        Button(String(localized: "notes.delete-line"), role: .destructive) {
            taker.deleteLine(note.id, line: line.id)
        }
    }
}

private struct HubTodos: View {
    let note: Note
    var copiedTodos: Bool = false
    var onCopyTodos: (() -> Void)? = nil
    @ObservedObject private var taker = NoteTaker.shared

    private var doneCount: Int {
        note.todos.filter(\.done).count
    }

    private var allCompleted: Bool {
        !note.todos.isEmpty && doneCount == note.todos.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: allCompleted ? "checkmark.circle.fill" : "checklist")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HubNotesPalette.emerald)
                Text("notes.todos")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(HubTheme.text)
                Spacer()
                if let onCopyTodos {
                    Button(action: onCopyTodos) {
                        HStack(spacing: 4) {
                            Image(systemName: copiedTodos ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10, weight: .semibold))
                            Text(verbatim: copiedTodos ? "Copied" : "Copy")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundColor(copiedTodos ? HubNotesPalette.emerald : HubTheme.secondary)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(copiedTodos ? HubNotesPalette.emerald.opacity(0.14) : Pace.raised)
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(copiedTodos ? HubNotesPalette.emerald.opacity(0.42) : Pace.line, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Copy Markdown To-Dos (- [ ] …)")
                    .accessibilityLabel(copiedTodos ? "To-Dos Copied" : "Copy To-Dos")
                }
                Text(verbatim: "\(doneCount) / \(note.todos.count)")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundColor(allCompleted ? HubNotesPalette.emerald : HubTheme.secondary)
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule()
                            .fill(allCompleted ? HubNotesPalette.emerald.opacity(0.14) : Pace.raised)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(allCompleted ? HubNotesPalette.emerald.opacity(0.32) : Pace.line, lineWidth: 0.75)
                    )
            }
            .padding(.bottom, 2)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(note.todos) { todo in
                    HubTodoRow(todo: todo) {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            taker.toggle(note.id, todo: todo.id)
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(HubTheme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(HubTheme.line, lineWidth: 1)
        )
        .shadow(color: HubNotesPalette.cardShadow, radius: 10, y: 3)
    }
}

private struct HubTodoRow: View {
    let todo: NoteTodo
    let onToggle: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: onToggle) {
            HStack(alignment: .top, spacing: 10) {
                checkbox
                    .padding(.top, 1.5)

                VStack(alignment: .leading, spacing: 4) {
                    Text(todo.text)
                        .font(.system(size: 13.5, weight: todo.done ? .regular : .medium))
                        .lineSpacing(3)
                        .strikethrough(todo.done)
                        .foregroundColor(todo.done ? HubTheme.muted : HubTheme.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    metadataChips
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hover ? Pace.raised : (todo.done ? Pace.raised.opacity(0.42) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(hover ? Pace.line : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(todo.text)
        .accessibilityValue(todo.done ? "Completed" : "Incomplete")
        .onHover { hover = $0 }
    }

    private var checkbox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                .fill(todo.done ? HubNotesPalette.emerald : Color.clear)
            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                .strokeBorder(
                    todo.done ? Color.clear : (hover ? HubTheme.text.opacity(0.55) : Pace.lineCtrl),
                    lineWidth: 1.5
                )
            if todo.done {
                Image(systemName: "checkmark")
                    .font(.system(size: 9.5, weight: .heavy))
                    .foregroundColor(.white)
            }
        }
        .frame(width: 17, height: 17)
    }

    @ViewBuilder private var metadataChips: some View {
        let hasOwner = (todo.owner?.isEmpty == false)
        let hasDue = (todo.due?.isEmpty == false)
        if hasOwner || hasDue {
            HStack(spacing: 6) {
                if let owner = todo.owner, !owner.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "person.fill")
                            .font(.system(size: 9))
                        Text(owner)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(HubTheme.secondary)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Pace.raised))
                }
                if let due = todo.due, !due.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                            .font(.system(size: 9))
                        Text(due)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(HubTheme.secondary)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Pace.raised))
                }
            }
        }
    }
}

struct HubSummaryEnginePicker: View {
    @ObservedObject private var taker = NoteTaker.shared

    var body: some View {
        HubRow(title: String(localized: "notes.engine")) {
            Picker("", selection: $taker.summaryEngine) {
                ForEach(NoteSummaryEngine.allCases) { engine in
                    Text(engine.label).tag(engine)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }
}
#endif
#endif
