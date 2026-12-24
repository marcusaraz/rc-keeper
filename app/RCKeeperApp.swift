// RC Keeper menu bar app.
// A thin shell: all the work happens in the `rc-keeper` command. The app only reads
// `rc-keeper status --json` and runs a command when the user presses a button.

import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Data

struct SessionRow: Decodable, Identifiable, Hashable {
    let sid: String
    let project: String?
    let title: String?
    let cwd: String?
    let last_activity: Double?
    let pinned: Bool
    let state: String
    let note: String?
    let question: String?
    var id: String { sid }
    var short: String { String(sid.prefix(8)) }
    var name: String { (title?.isEmpty == false ? title : nil) ?? project ?? short }
}

struct Status: Decodable {
    let service_pid: Int?
    let ready: Bool
    let reason: String?
    let last_tick: Double?
    let version: String?
    let max_sessions: Int
    let max_age_days: Int?
    let keep_all: Bool?
    let live: Int?
    let others_live: Int?
    let no_access: [String]?
    let sessions: [SessionRow]
}

enum Group: CaseIterable {
    case waiting, kept, desktop, other
    var title: String {
        switch self {
        case .waiting: return "Needs your answer"
        case .kept: return "Reachable via Remote Control"
        case .desktop: return "Reachable via Remote Control"
        case .other: return "Not opened"
        }
    }
    static func of(_ r: SessionRow) -> Group {
        switch r.state {
        case "needs input": return .waiting
        case "live", "starting", "failed", "no access", "waiting", "": return .kept
        case "open in app": return .desktop
        default: return .other
        }
    }
}

// MARK: - Running commands

enum CLI {
    /// The installed core (the copy on the internal disk); otherwise the link on PATH.
    static var program: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [home + "/Library/Application Support/rc-keeper/rc-keeper",
                          home + "/.local/bin/rc-keeper"]
        return candidates.first { FileManager.default.fileExists(atPath: $0) } ?? candidates[0]
    }

    static func run(_ args: [String]) async -> (Int32, String, String) {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                p.arguments = [program] + args
                let out = Pipe(), err = Pipe()
                p.standardOutput = out
                p.standardError = err
                do {
                    try p.run()
                } catch {
                    cont.resume(returning: (127, "", error.localizedDescription))
                    return
                }
                let o = out.fileHandleForReading.readDataToEndOfFile()
                let e = err.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: (p.terminationStatus,
                                        String(decoding: o, as: UTF8.self),
                                        String(decoding: e, as: UTF8.self)))
            }
        }
    }

    /// Opens `rc-keeper attach` in Terminal for startup questions.
    /// The user gives the answer; the app never answers a question itself.
    static func openInTerminal(_ sid: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rc-keeper", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("attach-\(sid.prefix(8)).command")
        let script = """
        #!/bin/zsh
        clear
        echo "RC Keeper"
        echo
        echo "  1) When the question appears, FIRST press ↓ (down arrow)."
        echo "     The ❯ marker should move to 'Yes, I trust this folder'."
        echo "     Pressing Enter right away picks 'No, exit' and the session closes."
        echo "  2) THEN press Enter."
        echo "  3) When the session opens, press Ctrl+B, then D. You can close the window."
        echo
        sleep 4
        exec /usr/bin/python3 '\(program.replacingOccurrences(of: "'", with: "'\\''"))' attach \(sid.prefix(8))
        """
        do {
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        } catch { return }
        NSWorkspace.shared.open([file], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }
}

// MARK: - Model

@MainActor
final class Model: ObservableObject {
    @Published var status: Status?
    @Published var error: String?
    @Published var busy = false
    @Published var message: String?
    private var timer: Timer?

    init() {
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    func refresh() async {
        let (code, out, err) = await CLI.run(["status", "--json"])
        if code != 0 {
            error = err.isEmpty ? "rc-keeper did not run (code \(code))." : err.trimmingCharacters(in: .whitespacesAndNewlines)
            return
        }
        do {
            status = try JSONDecoder().decode(Status.self, from: Data(out.utf8))
            error = nil
        } catch {
            self.error = "Could not read the status: \(error.localizedDescription)"
        }
    }

    @Published var answering: [String: String] = [:]   // sid -> choice being sent
    @Published var answerError: [String: String] = [:]

    /// Sends the user's own answer to the folder-trust question.
    func answer(_ sid: String, _ choice: String) async {
        answering[sid] = choice
        answerError[sid] = nil
        let (code, _, err) = await CLI.run(["answer", sid, choice])
        if code != 0 {
            answerError[sid] = err.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Keep the spinner until the question is gone from the list (at most ~15 s),
        // so the buttons do not flash back while Claude starts.
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await refresh()
            if code != 0 || !rows(.waiting).contains(where: { $0.sid == sid }) { break }
        }
        answering[sid] = nil
    }

    var blocked: [String] { status?.no_access ?? [] }
    @Published var restarting = false

    /// Closes and reopens all sessions, the cure for lost folder access.
    func restartSessions() async {
        restarting = true
        let (code, _, err) = await CLI.run(["restart", "--sessions"])
        message = code == 0 ? nil : err.trimmingCharacters(in: .whitespacesAndNewlines)
        // Keep the spinner until the service has checked the access again (at most ~45 s).
        for _ in 0..<15 where code == 0 {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await refresh()
            if blocked.isEmpty && (status?.live ?? 0) > 0 { break }
        }
        await refresh()
        restarting = false
    }

    func act(_ args: [String]) {
        busy = true
        Task {
            let (code, out, err) = await CLI.run(args)
            let text = (code == 0 ? out : err).trimmingCharacters(in: .whitespacesAndNewlines)
            message = text.isEmpty ? nil : text
            await refresh()
            busy = false
        }
    }

    var waitingCount: Int { status?.sessions.filter { Group.of($0) == .waiting }.count ?? 0 }
    var serviceRunning: Bool { (status?.service_pid ?? 0) > 0 }

    func rows(_ g: Group) -> [SessionRow] { status?.sessions.filter { Group.of($0) == g } ?? [] }

    /// Sessions reachable over Remote Control: those RC Keeper and Desktop keep open, most recent first.
    var remoteRows: [SessionRow] {
        (status?.sessions.filter { [.kept, .desktop].contains(Group.of($0)) } ?? [])
            .sorted { ($0.last_activity ?? 0) > ($1.last_activity ?? 0) }
    }
}

// MARK: - Start at login

enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

// MARK: - Views

@main
struct RCKeeperApp: App {
    @StateObject private var model = Model()

    init() {
        // uninstall.sh calls this flag: remove the login item and quit.
        if CommandLine.arguments.contains("--unregister-login-item") {
            _ = LoginItem.set(false)
            exit(0)
        }
        // Development: draw the panel into a PNG and quit (--snapshot <file>).
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            Snapshot.write(to: CommandLine.arguments[i + 1])
            exit(0)
        }
        // On first launch: show the menu bar icon at login too (can be turned off in Settings).
        let key = "loginItemConfigured"
        if !UserDefaults.standard.bool(forKey: key) {
            _ = LoginItem.set(true)
            UserDefaults.standard.set(true, forKey: key)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView().environmentObject(model)
        } label: {
            // Read the model here, in the App's body: a MenuBarExtra label does not
            // reliably redraw when only a child view observes the model.
            MenuLabel(failed: model.status == nil && model.error != nil,
                      waiting: model.waitingCount,
                      blocked: !model.blocked.isEmpty,
                      stopped: model.status != nil && !model.serviceRunning)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuLabel: View {
    let failed: Bool
    let waiting: Int
    let blocked: Bool
    let stopped: Bool
    var body: some View {
        if failed || blocked {
            Image(systemName: "exclamationmark.triangle")
        } else if waiting > 0 {
            Image(systemName: "antenna.radiowaves.left.and.right")
            Text("\(waiting)!")
        } else if stopped {
            Image(systemName: "antenna.radiowaves.left.and.right.slash")
        } else {
            Image(systemName: "antenna.radiowaves.left.and.right")
        }
    }
}

struct PanelView: View {
    @EnvironmentObject var model: Model
    let expandAll: Bool
    @State private var showOther: Bool
    @State private var showDesktop: Bool
    @State private var showSettings: Bool
    @State private var listHeight: CGFloat = 300

    init(expandAll: Bool = false) {
        self.expandAll = expandAll
        _showOther = State(initialValue: expandAll)
        _showDesktop = State(initialValue: expandAll)
        _showSettings = State(initialValue: expandAll)
    }
    @State private var loginItem = LoginItem.enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let e = model.error {
                Text(e).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if let s = model.status {
                if expandAll {
                    lists  // a scroll view shows no content when drawn into an image
                } else {
                    // A menu bar window gives a scroll view no height of its own (it collapses to 0):
                    // measure the content and set the height explicitly, at most 460 pt.
                    ScrollView {
                        lists.padding(.trailing, 4)
                            .background(GeometryReader { g in
                                Color.clear.preference(key: HeightKey.self, value: g.size.height)
                            })
                    }
                    .frame(height: min(max(listHeight, 40), 460))
                    .onPreferenceChange(HeightKey.self) { listHeight = $0 }
                }
                if showSettings { settings(s) }
            }
            if let m = model.message {
                Text(m).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 400)
        .task { await model.refresh() }
    }

    var lists: some View {
        VStack(alignment: .leading, spacing: 12) {
            accessSection
            waitingSection
            section(.kept, rows: model.remoteRows, empty: "No sessions are reachable right now.")
            collapsible(.other, rows: model.rows(.other), open: $showOther)
        }
    }

    // Header: service status and counts
    var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RC Keeper").font(.headline)
                if let s = model.status {
                    Text(summary(s)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Circle().fill(dotColor).frame(width: 9, height: 9)
            Text(serviceText).font(.caption).foregroundStyle(.secondary)
        }
    }

    func summary(_ s: Status) -> String {
        let kept = s.live ?? 0, desk = s.others_live ?? 0
        let cap = s.keep_all == true ? "all" : String(s.max_sessions)
        var t = "Reachable: \(kept + desk) · \(kept)/\(cap) by RC Keeper, \(desk) by Desktop"
        if !s.ready, let r = s.reason, !r.isEmpty { t += "\nSystem not ready: \(r)" }
        return t
    }

    var dotColor: Color {
        guard let s = model.status else { return .gray }
        if !model.serviceRunning { return .red }
        if !s.ready || model.waitingCount > 0 || !model.blocked.isEmpty { return .orange }
        return .green
    }

    var serviceText: String {
        guard model.status != nil else { return "…" }
        return model.serviceRunning ? "Running" : "Stopped"
    }

    // Folders macOS no longer lets the sessions read. Restarting closes every session
    // for a moment, so it is the user's click, never automatic.
    @ViewBuilder var accessSection: some View {
        if !model.blocked.isEmpty || model.restarting {
            VStack(alignment: .leading, spacing: 6) {
                Label(model.blocked.isEmpty ? "Reopening sessions"
                        : "No access to " + model.blocked.map { ($0 as NSString).lastPathComponent }.joined(separator: ", "),
                      systemImage: "externaldrive.badge.exclamationmark")
                    .font(.subheadline.bold()).foregroundStyle(.red)
                if model.restarting {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Closing and reopening the sessions…").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(height: 22)
                } else {
                    Text("macOS blocks it, so sessions there cannot open. First check that RC Keeper is allowed under Files & Folders. Then restart the sessions: RC Keeper's \(model.status?.live ?? 0) open sessions close and reopen, and any work in progress stops.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Restart sessions") { Task { await model.restartSessions() } }
                            .buttonStyle(.borderedProminent)
                        Button("Files & Folders…") {
                            NSWorkspace.shared.open(URL(string:
                                "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
                        }
                    }
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.08)))
        }
    }

    // Sessions waiting for an answer: at the top, with a clear button
    @ViewBuilder var waitingSection: some View {
        let rows = model.rows(.waiting)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label(Group.waiting.title, systemImage: "exclamationmark.bubble")
                    .font(.subheadline.bold()).foregroundStyle(.orange)
                Text("Claude asks a question while starting. RC Keeper never answers these itself: you make the choice.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(rows) { r in
                    if r.question == "trust" {
                        trustRow(r)
                    } else {
                        HStack {
                            rowText(r)
                            Spacer()
                            Button("Answer…") { CLI.openInTerminal(r.sid) }
                        }
                    }
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
        }
    }

    // The folder-trust question, answered with buttons. The core checks that exactly
    // this question is on screen and that the chosen option is selected before Enter.
    func trustRow(_ r: SessionRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            rowText(r)
            Text("Do you trust this folder? Claude Code will be able to read, edit and run files in it.")
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            Text(r.cwd ?? "").font(.caption.monospaced()).foregroundStyle(.secondary)
                .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            if let err = model.answerError[r.sid] {
                Text(err).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if let choice = model.answering[r.sid] {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(choice == "trust" ? "Trusting folder, Claude is starting…" : "Closing this session…")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(height: 22)
            } else {
                HStack {
                    Button("Trust folder") { Task { await model.answer(r.sid, "trust") } }
                        .buttonStyle(.borderedProminent)
                    Button("Don't trust") { Task { await model.answer(r.sid, "exit") } }
                    Spacer()
                    Button("Terminal…") { CLI.openInTerminal(r.sid) }.buttonStyle(.link).font(.caption)
                }
            }
        }
        .padding(.vertical, 2)
    }

    func section(_ g: Group, rows: [SessionRow], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(g.title).font(.subheadline.bold())
            if rows.isEmpty {
                Text(empty).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(rows) { r in row(r) }
        }
    }

    func collapsible(_ g: Group, rows: [SessionRow], open: Binding<Bool>) -> some View {
        DisclosureGroup(isExpanded: open) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows) { r in row(r) }
            }
            .padding(.top, 4)
        } label: {
            Text("\(g.title) (\(rows.count))").font(.subheadline.bold())
        }
        .disabled(rows.isEmpty)
    }

    func row(_ r: SessionRow) -> some View {
        HStack(alignment: .center, spacing: 8) {
            stateIcon(r)
            rowText(r)
            Spacer(minLength: 4)
            Menu {
                rowActions(r)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    func rowText(_ r: SessionRow) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text((r.pinned ? "📌 " : "") + r.name).lineLimit(1).truncationMode(.tail)
            Text(detail(r)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
        }
        .help(r.cwd ?? "")
    }

    func detail(_ r: SessionRow) -> String {
        var parts: [String] = []
        if let p = r.project, p != r.name { parts.append(p) }
        if Group.of(r) == .desktop {
            parts.append("in Desktop")
        } else {
            parts.append(r.state.isEmpty ? "queued" : r.state)
        }
        if let t = r.last_activity { parts.append(relative(t)) }
        if let n = r.note, !n.isEmpty, ![.waiting, .desktop].contains(Group.of(r)) { parts.append(n) }
        return parts.joined(separator: " · ")
    }

    func relative(_ t: Double) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "en_US")
        f.unitsStyle = .short
        let now = Date()
        return f.localizedString(for: min(Date(timeIntervalSince1970: t), now), relativeTo: now)
    }

    func stateIcon(_ r: SessionRow) -> some View {
        let (name, color): (String, Color) = {
            switch r.state {
            case "live": return ("checkmark.circle.fill", .green)
            case "starting", "": return ("arrow.triangle.2.circlepath", .blue)
            case "failed": return ("xmark.octagon.fill", .red)
            case "no access": return ("lock.fill", .red)
            case "waiting": return ("hourglass", .orange)
            case "open in app": return ("macwindow", .green)
            case "automated": return ("gearshape", .secondary)
            case "stopped": return ("pause.circle", .secondary)
            case "excluded": return ("nosign", .secondary)
            default: return ("circle.dotted", .secondary)
            }
        }()
        return Image(systemName: name).foregroundStyle(color).frame(width: 16)
    }

    @ViewBuilder func rowActions(_ r: SessionRow) -> some View {
        let g = Group.of(r)
        if r.pinned {
            Button("Unpin") { model.act(["unpin", r.sid]) }
        } else {
            Button("Pin (always keep open)") { model.act(["pin", r.sid]) }
        }
        if g == .kept {
            Button("Stop this session") { model.act(["stop", r.sid]) }
            Button("Restart") { model.act(["restart", r.sid]) }
            Button("Show in Terminal") { CLI.openInTerminal(r.sid) }
        }
        if r.state == "stopped" {
            Button("Reopen") { model.act(["start", r.sid]) }
        }
        if r.state == "excluded" {
            Button("Allow opening again") { model.act(["include", r.sid]) }
        } else {
            Button("Never open") { model.act(["exclude", r.sid]) }
        }
        Divider()
        if let cwd = r.cwd {
            Button("Show folder in Finder") { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: cwd) }
        }
        Button("Copy session ID") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(r.sid, forType: .string)
        }
    }

    func settings(_ s: Status) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Toggle("Keep all recent sessions open", isOn: Binding(
                get: { s.keep_all == true },
                set: { model.act(["config", "keep_all", $0 ? "true" : "false"]) }))
            Stepper(value: Binding(get: { s.max_sessions },
                                   set: { model.act(["config", "max_sessions", String($0)]) }),
                    in: 1...50) {
                Text("Keep at most \(s.max_sessions) sessions open")
            }
            .disabled(s.keep_all == true)
            Text("Each session uses about 100–150 MB of memory.").font(.caption).foregroundStyle(.secondary)
            if let d = s.max_age_days {
                Stepper(value: Binding(get: { d },
                                       set: { model.act(["config", "max_age_days", String($0)]) }),
                        in: 1...365) {
                    Text("Open sessions active in the last \(d) days")
                }
            }
            Toggle("Show the menu bar icon at login", isOn: Binding(
                get: { loginItem },
                set: { on in
                    if let e = LoginItem.set(on) { model.message = "Could not change it: \(e)" }
                    loginItem = LoginItem.enabled
                }))
            Text("The background service always starts, whatever this setting.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    var footer: some View {
        HStack(spacing: 10) {
            if model.serviceRunning {
                Button("Stop service") { model.act(["stop"]) }
                    .help("Stops the service and every session it keeps open. It starts again when the Mac restarts.")
            } else {
                Button("Start service") { model.act(["start"]) }
            }
            Button {
                showSettings.toggle()
            } label: {
                Image(systemName: "gearshape")
            }
            .help("Settings")
            Button {
                let log = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Logs/rc-keeper/rc-keeper.log")
                NSWorkspace.shared.open(log)
            } label: {
                Image(systemName: "doc.text.magnifyingglass")
            }
            .help("Open the log")
            Button {
                Task { await model.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh")
            if model.busy { ProgressView().controlSize(.small) }
            Spacer()
            Button("Quit icon") { NSApp.terminate(nil) }
                .help("Closes the menu bar icon; the background service keeps running.")
        }
        .buttonStyle(.borderless)
    }
}

// MARK: - Development helper

enum Snapshot {
    @MainActor static func write(to path: String) {
        let model = Model()
        let deadline = Date().addingTimeInterval(10)
        while model.status == nil && model.error == nil && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        let view = PanelView(expandAll: true).environmentObject(model)
            .background(Color(nsColor: .windowBackgroundColor))
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}

struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
