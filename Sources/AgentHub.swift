import AppKit
import Darwin
import IOKit.pwr_mgt
import SwiftUI

// MARK: - Local socket
//
// Claude Code / Codex hooks run a small shell script that sends one line of JSON to this
// socket. The socket file lives in the user's Application Support folder and is readable
// only by the user (0600). Nothing is opened to the network.

final class AgentSocketServer: @unchecked Sendable {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Adacik", isDirectory: true)
    }
    static var socketPath: String { folder.appendingPathComponent("agent.sock").path }

    /// Called on the main queue with the message and a one-shot reply (nil closes without an answer).
    var onMessage: (@MainActor ([String: Any], @escaping @Sendable (String?) -> Void) -> Void)?
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?
    private let queue = DispatchQueue(label: "adacik.agent.socket")

    func start() {
        guard fd < 0 else { return }
        Self.makeFolder()
        let path = Self.socketPath
        unlink(path)
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(s); return }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            for (i, b) in bytes.enumerated() { raw[i] = b }
            raw[bytes.count] = 0
        }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
        guard ok, listen(s, 16) == 0 else { close(s); return }
        chmod(path, 0o600)
        fd = s
        let src = DispatchSource.makeReadSource(fileDescriptor: s, queue: queue)
        src.setEventHandler { [weak self] in self?.acceptClient() }
        src.resume()
        source = src
    }

    /// The folder holds the socket, the hook script and clipboard screenshots: only this user may enter it.
    static func makeFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        chmod(folder.path, 0o700)
    }

    func stop() {
        source?.cancel(); source = nil
        if fd >= 0 { close(fd); fd = -1 }
        unlink(Self.socketPath)
    }

    private func acceptClient() {
        let client = accept(fd, nil, nil)
        guard client >= 0 else { return }
        // Talk only to programs run by this same user.
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else { close(client); return }
        var one: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var data = Data()
            var buf = [UInt8](repeating: 0, count: 65536)
            while data.count < 8_000_000 {
                let n = read(client, &buf, buf.count)
                if n <= 0 { break }
                data.append(buf, count: n)
                if buf[n - 1] == 10 { break }
            }
            guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { close(client); return }
            let lock = NSLock()
            nonisolated(unsafe) var answered = false
            let reply: @Sendable (String?) -> Void = { text in
                lock.lock(); defer { lock.unlock() }
                guard !answered else { return }
                answered = true
                if let text, let d = (text + "\n").data(using: .utf8) {
                    d.withUnsafeBytes { _ = write(client, $0.baseAddress, d.count) }
                }
                close(client)
            }
            nonisolated(unsafe) let message = obj
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let handler = self?.onMessage { handler(message, reply) } else { reply(nil) }
                }
            }
        }
    }
}

// MARK: - Sessions and approvals

@MainActor
final class AgentHub: ObservableObject {
    enum State: Equatable { case idle, running, waiting, done }

    struct Session: Identifiable, Equatable {
        let id: String
        var agent: String
        var project: String
        var state: State
        var detail: String
        var startedAt: Date
        var updatedAt: Date
        var pid: Int32
    }

    struct Approval: Identifiable {
        let id = UUID()
        let sessionID: String
        let agent: String
        let project: String
        let tool: String
        let summary: String
        let deadline: Date
        let pid: Int32
        let reply: @Sendable (String?) -> Void
    }

    @Published private(set) var sessions: [Session] = []
    @Published private(set) var approvals: [Approval] = []
    @Published private(set) var now = Date()

    var onDone: ((Session) -> Void)?
    var onWaiting: ((Session) -> Void)?
    var onApproval: (() -> Void)?
    private let server = AgentSocketServer()
    private var ticker: Timer?

    var anyRunning: Bool { sessions.contains { $0.state == .running } }
    var focus: Session? {
        sessions.first { $0.state == .waiting } ?? sessions.filter { $0.state == .running }.max { $0.updatedAt < $1.updatedAt }
    }

    func start() {
        server.onMessage = { [weak self] msg, reply in self?.handle(msg, reply: reply) }
        server.start()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    func stop() { server.stop(); ticker?.invalidate() }

    private func tick() {
        now = Date()
        // Approvals the user did not answer go back to the terminal.
        for a in approvals where a.deadline <= now { debugLog.notice("approval timed out"); a.reply(nil) }
        approvals.removeAll { $0.deadline <= now }
        // Forget sessions that went quiet (the terminal was closed without SessionEnd).
        sessions.removeAll { now.timeIntervalSince($0.updatedAt) > ($0.state == .running ? 3600 : 1800) }
    }

    private func handle(_ msg: [String: Any], reply: @escaping @Sendable (String?) -> Void) {
        let event = msg["event"] as? String ?? ""
        let data = msg["data"] as? [String: Any] ?? [:]
        let pid = Int32(msg["pid"] as? Int ?? 0)
        debugLog.notice("agent event: \(event, privacy: .public)")

        if event == "codex" {
            reply(nil)
            // Codex `notify`: {"type":"agent-turn-complete","cwd":...,"last-assistant-message":...}
            guard (data["type"] as? String) == "agent-turn-complete" else { return }
            let cwd = data["cwd"] as? String ?? ""
            let id = "codex:" + (data["thread-id"] as? String ?? cwd)
            var s = session(id: id, agent: "Codex", cwd: cwd, pid: pid)
            s.state = .done
            s.detail = "Bitti"
            store(s)
            if Prefs.agentNotices { onDone?(s) }
            return
        }

        let sid = data["session_id"] as? String ?? "claude"
        let cwd = data["cwd"] as? String ?? ""
        var s = session(id: sid, agent: "Claude Code", cwd: cwd, pid: pid)
        let wasRunning = s.state == .running
        switch event {
        case "SessionStart":
            s.state = .idle; s.detail = "Hazır"
        case "UserPromptSubmit":
            s.state = .running; s.detail = "Düşünüyor…"; s.startedAt = Date()
        case "PreToolUse":
            if s.state != .running { s.startedAt = Date() }
            s.state = .running
            s.detail = Self.describe(tool: data["tool_name"] as? String ?? "", input: data["tool_input"] as? [String: Any] ?? [:])
        case "PostToolUse":
            s.state = .running
        case "Notification":
            let type = data["notification_type"] as? String ?? ""
            if type == "permission_prompt" {
                if !approvals.contains(where: { $0.sessionID == sid }) {
                    s.state = .waiting; s.detail = "Terminalde onay bekliyor"
                    store(s)
                    if Prefs.agentNotices { onWaiting?(s) }
                    reply(nil); return
                }
            } else if type == "idle_prompt" {
                s.state = .idle; s.detail = "Yanıtını bekliyor"
            }
        case "PermissionRequest":
            guard Prefs.agentApprovals, approvals.count < 5 else { reply(nil); return }
            let tool = data["tool_name"] as? String ?? "Araç"
            let input = data["tool_input"] as? [String: Any] ?? [:]
            s.state = .waiting
            s.detail = "Onay bekliyor"
            store(s)
            approvals.append(Approval(sessionID: sid, agent: s.agent, project: s.project, tool: tool,
                                      summary: Self.describe(tool: tool, input: input),
                                      deadline: Date().addingTimeInterval(TimeInterval(Prefs.agentApprovalWait)),
                                      pid: pid, reply: reply))
            onApproval?()
            if Prefs.agentNotices { onWaiting?(s) }
            return
        case "Stop":
            s.state = .done; s.detail = "Bitti"
            store(s)
            if wasRunning && Prefs.agentNotices { onDone?(s) }
            reply(nil); return
        case "SessionEnd":
            sessions.removeAll { $0.id == sid }
            approvals.filter { $0.sessionID == sid }.forEach { $0.reply(nil) }
            approvals.removeAll { $0.sessionID == sid }
            reply(nil); return
        default:
            break
        }
        store(s)
        reply(nil)
    }

    private func session(id: String, agent: String, cwd: String, pid: Int32) -> Session {
        if var s = sessions.first(where: { $0.id == id }) {
            if pid > 0 { s.pid = pid }
            if !cwd.isEmpty { s.project = URL(fileURLWithPath: cwd).lastPathComponent }
            return s
        }
        let project = cwd.isEmpty ? agent : URL(fileURLWithPath: cwd).lastPathComponent
        return Session(id: id, agent: agent, project: project, state: .idle, detail: "", startedAt: Date(), updatedAt: Date(), pid: pid)
    }

    private func store(_ session: Session) {
        var s = session
        s.updatedAt = Date()
        if let i = sessions.firstIndex(where: { $0.id == s.id }) { sessions[i] = s } else { sessions.append(s) }
    }

    func answer(_ approval: Approval, allow: Bool?) {
        debugLog.notice("approval answered: \(allow.map { $0 ? "allow" : "deny" } ?? "terminal", privacy: .public)")
        if let allow {
            let decision = allow ? #"{"behavior":"allow"}"# : #"{"behavior":"deny","message":"Adacık'tan reddedildi"}"#
            approval.reply(#"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":"# + decision + "}}")
        } else {
            approval.reply(nil) // the normal prompt appears in the terminal
        }
        approvals.removeAll { $0.id == approval.id }
        if var s = sessions.first(where: { $0.id == approval.sessionID }) {
            s.state = allow == false ? .running : (allow == true ? .running : .waiting)
            s.detail = allow == nil ? "Terminalde onay bekliyor" : (allow! ? "İzin verildi" : "Reddedildi")
            store(s)
        }
        if allow == nil { Self.bringToFront(pid: approval.pid) }
    }

    func dismiss(_ session: Session) { sessions.removeAll { $0.id == session.id } }

    /// Short Turkish description of a tool call ("Komut: npm test").
    static func describe(tool: String, input: [String: Any]) -> String {
        func file(_ k: String) -> String { (input[k] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } ?? "" }
        switch tool {
        case "Bash": return "Komut: " + ((input["command"] as? String) ?? "")
        case "Edit", "MultiEdit": return "Düzenliyor: " + file("file_path")
        case "Write": return "Yazıyor: " + file("file_path")
        case "Read": return "Okuyor: " + file("file_path")
        case "Grep", "Glob": return "Arıyor: " + ((input["pattern"] as? String) ?? "")
        case "WebFetch": return "Web: " + ((input["url"] as? String) ?? "")
        case "WebSearch": return "Web'de arıyor: " + ((input["query"] as? String) ?? "")
        case "Task", "Agent": return "Alt görev: " + ((input["description"] as? String) ?? "")
        default: return tool
        }
    }

    /// Activates the app the agent runs in (Terminal, iTerm, VS Code…) by walking up from the hook's parent process.
    static func bringToFront(pid: Int32) {
        var p = pid
        for _ in 0..<12 where p > 1 {
            if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular {
                app.activate()
                return
            }
            p = parent(of: p)
        }
    }

    private static func parent(of pid: Int32) -> Int32 {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return 0 }
        return info.kp_eproc.e_ppid
    }

    #if SNAPSHOT
    func loadPreview(_ list: [Session], approval: Bool) {
        sessions = list
        now = Date()
        if approval {
            approvals = [Approval(sessionID: "1", agent: "Claude Code", project: "adacik", tool: "Bash",
                                  summary: "Komut: npm run test", deadline: Date().addingTimeInterval(38), pid: 0, reply: { _ in })]
        }
    }
    #endif
}

// MARK: - Hook installation

enum AgentHooks {
    static var scriptURL: URL { AgentSocketServer.folder.appendingPathComponent("adacik-hook") }
    /// ~/.claude/settings.json; if it is a link (dotfiles), the file it points to, so the link is kept.
    static var claudeSettings: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json").resolvingSymlinksInPath()
    }
    private static let marker = "Adacik/adacik-hook"

    static let script = """
    #!/bin/sh
    # Adacık: Claude Code / Codex olaylarını adaya iletir. Adacık çalışmıyorsa sessizce çıkar.
    SOCK="$HOME/Library/Application Support/Adacik/agent.sock"
    [ -S "$SOCK" ] || exit 0
    EVENT="$1"
    if [ "$EVENT" = "codex" ]; then PAYLOAD="$2"; else PAYLOAD=$(cat | tr -d '\\n\\r'); fi
    [ -n "$PAYLOAD" ] || PAYLOAD='{}'
    WAIT=3
    [ "$EVENT" = "PermissionRequest" ] && WAIT=130
    printf '{"event":"%s","pid":%s,"data":%s}\\n' "$EVENT" "$PPID" "$PAYLOAD" | /usr/bin/nc -U -w "$WAIT" "$SOCK" 2>/dev/null
    exit 0
    """

    static func writeScript() throws {
        AgentSocketServer.makeFolder()
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
    }

    static var codexLine: String { "notify = [\"\(scriptURL.path)\", \"codex\"]" }

    static var isInstalled: Bool {
        guard let text = try? String(contentsOf: claudeSettings, encoding: .utf8) else { return false }
        return text.contains(marker)
    }

    /// Adds Adacık's hooks to ~/.claude/settings.json; everything else in the file is kept.
    /// A copy of the original is saved next to it first.
    static func install(approvals: Bool) throws {
        try writeScript()
        var root = try readSettings()
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        removeOurs(&hooks)
        let cmd = "\"\(scriptURL.path)\""
        var events: [(String, String?, Int)] = [
            ("SessionStart", nil, 5), ("UserPromptSubmit", nil, 5), ("PreToolUse", "*", 5),
            ("Notification", nil, 5), ("Stop", nil, 5), ("SessionEnd", nil, 5),
        ]
        if approvals { events.append(("PermissionRequest", "*", 130)) }
        for (event, matcher, timeout) in events {
            var group: [String: Any] = ["hooks": [["type": "command", "command": "\(cmd) \(event)", "timeout": timeout]]]
            if let matcher { group["matcher"] = matcher }
            var list = hooks[event] as? [Any] ?? []
            list.append(group)
            hooks[event] = list
        }
        root["hooks"] = hooks
        try writeSettings(root)
    }

    static func uninstall() throws {
        var root = try readSettings()
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        removeOurs(&hooks)
        if hooks.isEmpty { root["hooks"] = nil } else { root["hooks"] = hooks }
        try writeSettings(root)
    }

    private static func removeOurs(_ hooks: inout [String: Any]) {
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let kept = groups.compactMap { group -> [String: Any]? in
                var g = group
                let list = (g["hooks"] as? [[String: Any]] ?? []).filter { !((($0["command"] as? String) ?? "").contains(marker)) }
                if list.isEmpty && !(g["hooks"] as? [[String: Any]] ?? []).isEmpty { return nil }
                g["hooks"] = list
                return g
            }
            hooks[event] = kept.isEmpty ? nil : kept
        }
    }

    private static func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: claudeSettings.path) else { return [:] }
        let data = try Data(contentsOf: claudeSettings)
        if data.isEmpty { return [:] }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "Adacik", code: 1, userInfo: [NSLocalizedDescriptionKey: "settings.json okunamadı"])
        }
        return obj
    }

    private static func writeSettings(_ root: [String: Any]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: claudeSettings.path) {
            let backup = claudeSettings.deletingLastPathComponent().appendingPathComponent("settings.json.adacik-yedek")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: claudeSettings, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: claudeSettings, options: .atomic)
    }
}

// MARK: - Keep awake

@MainActor
final class KeepAwake: ObservableObject {
    @Published var manual = false { didSet { update() } }
    @Published private(set) var active = false
    private var agentsRunning = false
    private var assertion: IOPMAssertionID = 0

    func agents(running: Bool) {
        guard running != agentsRunning else { return }
        agentsRunning = running
        update()
    }

    func update() {
        let want = manual || (Prefs.keepAwakeForAgents && agentsRunning)
        guard want != active else { return }
        if want {
            let reason = (manual ? "Adacık: Uyanık kal açık" : "Adacık: yapay zekâ ajanı çalışıyor") as CFString
            if IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &assertion) == kIOReturnSuccess {
                active = true
            }
        } else {
            IOPMAssertionRelease(assertion)
            assertion = 0
            active = false
        }
    }
}

// MARK: - Claude Code usage (read from its local logs)

struct UsageTotals: Equatable, Sendable {
    var replies = 0
    var input = 0
    var output = 0
    var cacheWrite = 0
    var cacheRead = 0
    var total: Int { input + output + cacheWrite + cacheRead }
}

/// Adds up today's token usage from ~/.claude/projects/**/*.jsonl. Only new bytes are read on each pass.
final class UsageScanner: @unchecked Sendable {
    private var day = Calendar.current.startOfDay(for: Date())
    private var offsets: [String: UInt64] = [:]
    private var seen: Set<String> = []
    private var totals = UsageTotals()
    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    func scan() -> UsageTotals {
        let today = Calendar.current.startOfDay(for: Date())
        if today != day { day = today; offsets = [:]; seen = []; totals = UsageTotals() }
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { return totals }
        for case let url as URL in walker where url.pathExtension == "jsonl" {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            guard let mod = values?.contentModificationDate, mod >= day else { continue }
            read(url, size: UInt64(values?.fileSize ?? 0))
        }
        return totals
    }

    private func read(_ url: URL, size: UInt64) {
        let start = offsets[url.path] ?? 0
        guard size > start, let h = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? h.close() }
        try? h.seek(toOffset: start)
        guard let data = try? h.readToEnd(), let lastNewline = data.lastIndex(of: 10) else { return }
        let chunk = data[data.startIndex...lastNewline]
        offsets[url.path] = start + UInt64(chunk.count)
        let needle = Data("\"usage\"".utf8)
        for line in chunk.split(separator: 10) where line.range(of: needle) != nil {
            guard let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  (obj["type"] as? String) == "assistant",
                  let msg = obj["message"] as? [String: Any],
                  let usage = msg["usage"] as? [String: Any] else { continue }
            if let ts = obj["timestamp"] as? String, let d = iso.date(from: ts), d < day { continue }
            let key = (msg["id"] as? String ?? "") + "|" + (obj["requestId"] as? String ?? "")
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            totals.replies += 1
            totals.input += usage["input_tokens"] as? Int ?? 0
            totals.output += usage["output_tokens"] as? Int ?? 0
            totals.cacheWrite += usage["cache_creation_input_tokens"] as? Int ?? 0
            totals.cacheRead += usage["cache_read_input_tokens"] as? Int ?? 0
        }
    }
}

@MainActor
final class UsageModel: ObservableObject {
    @Published private(set) var today = UsageTotals()
    @Published private(set) var available = false
    private let scanner = UsageScanner()
    private let queue = DispatchQueue(label: "adacik.usage", qos: .utility)
    private var timer: Timer?
    private var busy = false

    func start() {
        refresh()
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() { timer?.invalidate(); timer = nil }

    func refresh() {
        guard Prefs.aiUsage, !busy else { return }
        busy = true
        let scanner = scanner
        queue.async { [weak self] in
            let exists = FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".claude/projects").path)
            let totals = exists ? scanner.scan() : UsageTotals()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.busy = false
                    self?.available = exists
                    if self?.today != totals { self?.today = totals }
                }
            }
        }
    }

    static func compact(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1f M", Double(n) / 1_000_000).replacingOccurrences(of: ".", with: ",") }
        if n >= 1_000 { return "\(n / 1_000) B" }
        return "\(n)"
    }

    #if SNAPSHOT
    func loadPreview(_ t: UsageTotals) { today = t; available = true }
    #endif
}
