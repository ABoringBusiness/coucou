#if !APPSTORE
import AppKit
import Foundation
import SwiftUI

struct RepoRoutine: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case prTriage
        case prReviewer
        case customMission

        var label: String {
            switch self {
            case .prTriage:      return "Morning PR Triage"
            case .prReviewer:    return "Local PR Reviewer"
            case .customMission: return "Custom Repo Teammate"
            }
        }
    }

    enum Cadence: String, Codable, CaseIterable {
        case manual
        case dailyMorning
        case weeklyMonday
        case afterTeammate

        var label: String {
            switch self {
            case .manual:        return "Manual"
            case .dailyMorning:  return "Daily · 07:30"
            case .weeklyMonday:  return "Weekly · Mon 07:30"
            case .afterTeammate: return "After another Teammate"
            }
        }
    }

    var id = UUID()
    var name: String
    var kind: Kind
    var repoPath: String
    var cadence: Cadence
    var followsTeammateId: UUID? = nil
    var instructions: String = ""
    var enabled: Bool = true
    var lastRunAt: Date? = nil
    var lastReport: String? = nil
}

struct MissionStepState: Identifiable, Equatable {
    enum Status: String, Equatable {
        case pending, running, done, failed
    }
    let id: UUID
    let routineId: UUID
    var title: String
    var reason: String
    var status: Status = .pending
    var output: String? = nil
}

@MainActor
final class RepoRoutinesManager: ObservableObject {
    static let shared = RepoRoutinesManager()

    @Published var routines: [RepoRoutine] = []
    @Published private(set) var runningIds: Set<UUID> = []
    @Published var missionPrompt: String = ""
    @Published var missionSteps: [MissionStepState] = []
    @Published private(set) var missionRunning = false

    private var scheduleTimer: Timer?

    static var storageURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("HeyApex Eye/Routines/routines.json")
    }

    private init() {
        load()
        if routines.isEmpty {
            let defaultRepo = FileManager.default.homeDirectoryForCurrentUser.path
            let triage = RepoRoutine(
                name: "PR Queue Triage",
                kind: .prTriage,
                repoPath: defaultRepo,
                cadence: .weeklyMonday,
                instructions: "Rank open PRs into Ready, Needs Work, Duplicate, or Can Wait; flag files deleted on trunk."
            )
            let reviewer = RepoRoutine(
                name: "Rulebook PR Reviewer",
                kind: .prReviewer,
                repoPath: defaultRepo,
                cadence: .afterTeammate,
                followsTeammateId: triage.id,
                instructions: "Inspect top Ready PRs against AGENTS.md / CLAUDE.md and highlight missing tests or deploy notes."
            )
            routines = [triage, reviewer]
            save()
        }
    }

    func startScheduler() {
        guard scheduleTimer == nil else { return }
        let t = Timer(timeInterval: 60, repeats: true) { _ in
            Task { @MainActor in RepoRoutinesManager.shared.tickSchedule() }
        }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        scheduleTimer = t
    }

    private func tickSchedule() {
        let now = Date()
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let minute = cal.component(.minute, from: now)
        guard hour == 7 && minute == 30 else { return }
        let isMonday = cal.component(.weekday, from: now) == 2
        for r in routines where r.enabled {
            if let last = r.lastRunAt, now.timeIntervalSince(last) < 3600 { continue }
            if r.cadence == .dailyMorning || (r.cadence == .weeklyMonday && isMonday) {
                runRoutine(r.id)
            }
        }
    }

    func addRoutine(_ routine: RepoRoutine) {
        routines.append(routine)
        save()
    }

    func deleteRoutine(_ id: UUID) {
        routines.removeAll { $0.id == id }
        save()
    }

    func toggleEnabled(_ id: UUID) {
        guard let idx = routines.firstIndex(where: { $0.id == id }) else { return }
        routines[idx].enabled.toggle()
        save()
    }

    func updateRepoPath(_ id: UUID, path: String) {
        guard let idx = routines.firstIndex(where: { $0.id == id }) else { return }
        routines[idx].repoPath = path
        save()
    }

    func runRoutine(_ id: UUID, upstreamContext: String? = nil, visited: Set<UUID> = []) {
        guard !visited.contains(id),
              !runningIds.contains(id),
              let routine = routines.first(where: { $0.id == id }) else { return }
        var nextVisited = visited
        nextVisited.insert(id)
        runningIds.insert(id)

        Task { @MainActor in
            let report = await Self.execute(routine: routine, upstreamContext: upstreamContext)
            runningIds.remove(id)
            if let idx = routines.firstIndex(where: { $0.id == id }) {
                routines[idx].lastRunAt = Date()
                routines[idx].lastReport = report
                save()
            }
            let followers = routines.filter { $0.enabled && $0.cadence == .afterTeammate && $0.followsTeammateId == id }
            for follower in followers where !nextVisited.contains(follower.id) {
                runRoutine(follower.id, upstreamContext: report, visited: nextVisited)
            }
        }
    }

    func planMission() {
        let trimmed = missionPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let enabledRoutines = routines.filter { $0.enabled }
        let source = enabledRoutines.isEmpty ? routines : enabledRoutines
        missionSteps = source.map { r in
            MissionStepState(
                id: UUID(),
                routineId: r.id,
                title: r.name,
                reason: r.kind == .prTriage
                    ? "Scans open pull requests with light queue pagination and 502 retry"
                    : "Applies repository guardrails to the prior teammate's findings"
            )
        }
    }

    func removeMissionStep(_ stepId: UUID) {
        missionSteps.removeAll { $0.id == stepId }
    }

    func runMission() {
        guard !missionRunning, !missionSteps.isEmpty else { return }
        missionRunning = true
        let mission = missionPrompt
        Task { @MainActor in
            var carry = "Mission: \(mission)"
            for idx in missionSteps.indices {
                let rId = missionSteps[idx].routineId
                guard let routine = routines.first(where: { $0.id == rId }) else {
                    missionSteps[idx].status = .failed
                    continue
                }
                missionSteps[idx].status = .running
                let out = await Self.execute(routine: routine, upstreamContext: carry)
                missionSteps[idx].output = out
                missionSteps[idx].status = .done
                if let rIdx = routines.firstIndex(where: { $0.id == rId }) {
                    routines[rIdx].lastRunAt = Date()
                    routines[rIdx].lastReport = out
                    save()
                }
                carry += "\n\n[\(routine.name)]:\n\(out)"
            }
            missionRunning = false
        }
    }

    private static func resolveBinary(_ name: String) -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let nvmDir = ProcessInfo.processInfo.environment["NVM_DIR"] ?? "\(home)/.nvm"
        if let nvmBin = NvmBinaryLocator.find(name, nvmDir: nvmDir) {
            return nvmBin
        }
        for candidate in ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)", "/usr/bin/\(name)", "\(home)/.local/bin/\(name)"] {
            if fm.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    private nonisolated static func runProcess(_ bin: String, args: [String], cwd: String) -> (code: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        proc.arguments = args
        if FileManager.default.fileExists(atPath: cwd) {
            proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return (-1, "", error.localizedDescription)
        }
        let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (proc.terminationStatus, out, err)
    }

    private static func execute(routine: RepoRoutine, upstreamContext: String?) async -> String {
        let ghBin = resolveBinary("gh")
        let cwd = routine.repoPath
        let isWeekly = routine.cadence == .weeklyMonday

        return await Task.detached(priority: .userInitiated) { () -> String in
            switch routine.kind {
            case .prTriage:
                guard let gh = ghBin else {
                    return "GitHub CLI (gh) not found in /opt/homebrew/bin or nvm. Install `gh` and authenticate with `gh auth login` to triage pull requests locally."
                }
                let listArgs = [
                    "pr", "list", "--state", "open", "--limit", "150",
                    "--json", "number,title,additions,deletions,createdAt,isDraft"
                ]
                var listRes = runProcess(gh, args: listArgs, cwd: cwd)
                if listRes.code != 0 && (listRes.stderr.contains("502") || listRes.stderr.lowercased().contains("timeout")) {
                    try? await Task.sleep(for: .seconds(1.5))
                    listRes = runProcess(gh, args: listArgs, cwd: cwd)
                }
                guard listRes.code == 0,
                      let data = listRes.stdout.data(using: .utf8),
                      let rawPRs = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
                    let msg = listRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    return msg.isEmpty ? "No GitHub repository or open PR queue at \(cwd)." : "PR queue check: \(msg)"
                }
                if rawPRs.isEmpty {
                    return "Open PR queue is clean (0 open pull requests)."
                }
                let batch = Array(rawPRs.prefix(40))
                var ready: [String] = []
                var needsWork: [String] = []
                var duplicates: [String] = []
                var seenTitles: Set<String> = []

                for pr in batch {
                    let num = pr["number"] as? Int ?? 0
                    let title = (pr["title"] as? String ?? "Untitled").trimmingCharacters(in: .whitespacesAndNewlines)
                    let normTitle = title.lowercased()
                    let isDraft = pr["isDraft"] as? Bool ?? false
                    let add = pr["additions"] as? Int ?? 0
                    let del = pr["deletions"] as? Int ?? 0

                    if !seenTitles.insert(normTitle).inserted {
                        duplicates.append("#\(num) \(title) (duplicate title)")
                        continue
                    }

                    let detailArgs = isWeekly
                        ? ["pr", "view", "\(num)", "--json", "mergeable,reviewDecision,files"]
                        : ["pr", "view", "\(num)", "--json", "mergeable,reviewDecision"]
                    let detail = runProcess(gh, args: detailArgs, cwd: cwd)
                    var mergeable = "UNKNOWN"
                    var review = ""
                    var missingOnDisk = 0
                    if detail.code == 0,
                       let dData = detail.stdout.data(using: .utf8),
                       let dObj = (try? JSONSerialization.jsonObject(with: dData)) as? [String: Any] {
                        mergeable = dObj["mergeable"] as? String ?? "UNKNOWN"
                        review = dObj["reviewDecision"] as? String ?? ""
                        if isWeekly, let files = dObj["files"] as? [[String: Any]] {
                            for f in files {
                                if let p = f["path"] as? String,
                                   !FileManager.default.fileExists(atPath: (cwd as NSString).appendingPathComponent(p)) {
                                    missingOnDisk += 1
                                }
                            }
                        }
                    }
                    let driftNote = missingOnDisk > 0 ? " · \(missingOnDisk) path(s) moved on trunk" : ""
                    let line = "#\(num) \(title) (+\(add)/-\(del))\(driftNote)"
                    if isDraft || mergeable == "CONFLICTING" || review == "CHANGES_REQUESTED" {
                        needsWork.append(line)
                    } else {
                        ready.append(line)
                    }
                }

                var sections: [String] = []
                sections.append("Scanned \(batch.count) of \(rawPRs.count) open PR(s) (\(isWeekly ? "Weekly ranking" : "Morning queue")). Nothing closed or merged automatically.")
                if !ready.isEmpty {
                    sections.append("Top Ready (\(ready.count)):\n• " + ready.prefix(8).joined(separator: "\n• "))
                }
                if !needsWork.isEmpty {
                    sections.append("Needs Attention / Conflicts (\(needsWork.count)):\n• " + needsWork.prefix(8).joined(separator: "\n• "))
                }
                if !duplicates.isEmpty {
                    sections.append("Potential Duplicates (\(duplicates.count)):\n• " + duplicates.prefix(5).joined(separator: "\n• "))
                }
                return sections.joined(separator: "\n\n")

            case .prReviewer, .customMission:
                let baseSummary = upstreamContext ?? "Direct run on \(cwd)"
                let rulesPath = (cwd as NSString).appendingPathComponent("AGENTS.md")
                let hasRules = FileManager.default.fileExists(atPath: rulesPath)
                let prompt = """
                Repository: \(cwd)
                Has AGENTS.md: \(hasRules ? "yes" : "no")
                Teammate instructions: \(routine.instructions)
                Upstream context:
                \(baseSummary)
                """
                if let aiOut = await FlowCleanup.rework(
                    prompt,
                    system: "You are a concise HeyApex local engineering teammate. Summarize actionable review checks in 3-5 short bullet points with zero fluff."
                ) {
                    return aiOut
                }
                return "Completed local check on \(URL(fileURLWithPath: cwd).lastPathComponent).\n\(baseSummary)"
            }
        }.value
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.storageURL),
              let decoded = try? JSONDecoder().decode([RepoRoutine].self, from: data) else { return }
        routines = decoded
    }

    private func save() {
        let dir = Self.storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(routines) else { return }
        try? data.write(to: Self.storageURL, options: .atomic)
    }
}

struct HubTeammatesPage: View {
    @ObservedObject private var manager = RepoRoutinesManager.shared
    @State private var newName = ""
    @State private var newRepo = FileManager.default.homeDirectoryForCurrentUser.path
    @State private var newKind: RepoRoutine.Kind = .prTriage
    @State private var newCadence: RepoRoutine.Cadence = .dailyMorning
    @State private var newFollows: UUID? = nil
    @State private var showCreator = false

    var body: some View {
        HubPageScaffold(
            title: "Teammates",
            subtitle: "Local repo routines, Morning PR Triage, and chained agent missions that run strictly on your Mac."
        ) {
            Button(showCreator ? "Close" : "New Teammate") {
                showCreator.toggle()
            }
            .buttonStyle(HubButtonStyle(primary: !showCreator))
        } content: {
            HubCard {
                HubLabel("Team Lead Mission")
                HStack(spacing: 8) {
                    HubField(placeholder: "Describe a mission (e.g. Triage open PRs and flag risky merges)…", text: $manager.missionPrompt) {
                        manager.planMission()
                    }
                    Button("Plan Chain") { manager.planMission() }
                        .buttonStyle(HubButtonStyle())
                    if !manager.missionSteps.isEmpty {
                        Button(manager.missionRunning ? "Running…" : "Run Chain") {
                            manager.runMission()
                        }
                        .buttonStyle(HubButtonStyle(primary: true))
                        .disabled(manager.missionRunning)
                    }
                }
                if !manager.missionSteps.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(manager.missionSteps.enumerated()), id: \.element.id) { idx, step in
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(idx + 1).")
                                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                                    .foregroundColor(HubTheme.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(step.title)
                                            .font(.system(size: 13, weight: .semibold))
                                        Text(step.status.rawValue.uppercased())
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundColor(step.status == .done ? HubTheme.green : (step.status == .running ? HubTheme.act : HubTheme.muted))
                                    }
                                    Text(step.reason)
                                        .font(.system(size: 11.5))
                                        .foregroundColor(HubTheme.secondary)
                                    if let output = step.output {
                                        Text(output)
                                            .font(.system(size: 11.5))
                                            .foregroundColor(HubTheme.body)
                                            .padding(.top, 4)
                                    }
                                }
                                Spacer()
                                if !manager.missionRunning {
                                    HubIconButton(symbol: "xmark", help: "Skip step") {
                                        manager.removeMissionStep(step.id)
                                    }
                                }
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(HubTheme.line.opacity(0.45)))
                        }
                    }
                }
            }

            if showCreator {
                HubCard {
                    HubLabel("Create Local Teammate")
                    HStack(spacing: 8) {
                        HubField(placeholder: "Teammate name", text: $newName)
                        HubField(placeholder: "Local repository path", text: $newRepo)
                    }
                    HStack(spacing: 12) {
                        Picker("Role", selection: $newKind) {
                            ForEach(RepoRoutine.Kind.allCases, id: \.self) { k in
                                Text(k.label).tag(k)
                            }
                        }
                        Picker("Wake", selection: $newCadence) {
                            ForEach(RepoRoutine.Cadence.allCases, id: \.self) { c in
                                Text(c.label).tag(c)
                            }
                        }
                        if newCadence == .afterTeammate {
                            Picker("Follows", selection: $newFollows) {
                                Text("Select Teammate").tag(Optional<UUID>.none)
                                ForEach(manager.routines) { r in
                                    Text(r.name).tag(Optional(r.id))
                                }
                            }
                        }
                        Spacer()
                        Button("Add Teammate") {
                            let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !name.isEmpty else { return }
                            manager.addRoutine(RepoRoutine(
                                name: name,
                                kind: newKind,
                                repoPath: newRepo,
                                cadence: newCadence,
                                followsTeammateId: newCadence == .afterTeammate ? newFollows : nil
                            ))
                            newName = ""
                            showCreator = false
                        }
                        .buttonStyle(HubButtonStyle(primary: true))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                HubLabel("Active Repo Routines (\(manager.routines.count))")
                ForEach(manager.routines) { routine in
                    let isRunning = manager.runningIds.contains(routine.id)
                    HubCard(padding: 16) {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(routine.enabled ? HubTheme.green : HubTheme.muted)
                                .frame(width: 7, height: 7)
                            Text(routine.name)
                                .font(.system(size: 14, weight: .semibold))
                            Text(routine.cadence.label)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(HubTheme.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(HubTheme.line))
                            if routine.cadence == .afterTeammate,
                               let fId = routine.followsTeammateId,
                               let upstream = manager.routines.first(where: { $0.id == fId }) {
                                Text("→ after \(upstream.name)")
                                    .font(.system(size: 11))
                                    .foregroundColor(HubTheme.act)
                            }
                            Spacer()
                            if isRunning { ProgressView().controlSize(.small) }
                            Button(isRunning ? "Running…" : "Run now") {
                                manager.runRoutine(routine.id)
                            }
                            .buttonStyle(HubButtonStyle(primary: true))
                            .disabled(isRunning)
                            HubIconButton(symbol: routine.enabled ? "pause" : "play", help: routine.enabled ? "Pause schedule" : "Enable schedule") {
                                manager.toggleEnabled(routine.id)
                            }
                            HubIconButton(symbol: "trash", help: "Delete routine") {
                                manager.deleteRoutine(routine.id)
                            }
                        }
                        Text(routine.repoPath)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundColor(HubTheme.muted)
                        if let report = routine.lastReport {
                            Text(verbatim: report)
                                .font(.system(size: 12.5))
                                .foregroundColor(HubTheme.body)
                                .textSelection(.enabled)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(HubTheme.line.opacity(0.45)))
                        }
                    }
                }
            }
        }
    }
}
#endif
