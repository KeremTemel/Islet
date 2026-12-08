import AppKit
import Foundation
import Observation

/// Shows what AI coding agents (Claude Code) are doing, right in the notch: working, waiting,
/// done — and lets you answer their permission requests with "İzin ver" / "Reddet".
///
/// Claude Code talks to Islet through its hooks: a tiny shell script (installed on request into
/// `~/.claude/settings.json`) forwards each hook event to a loopback-only HTTP endpoint here.
/// For `PermissionRequest` the script waits for the answer; if Islet doesn't answer (closed,
/// "Terminalde sor", or time-out) the script prints nothing and Claude asks in its own window.
@MainActor @Observable
final class AgentHub {
    enum Phase: Equatable {
        case working, waiting, needsYou, done
    }

    struct Session: Identifiable, Equatable {
        let id: String
        var agent: String
        var project: String
        var phase: Phase
        var detail: String
        var startedAt: Date
        var updatedAt: Date
    }

    struct Request: Identifiable, Equatable {
        enum Risk { case normal, danger }
        let id = UUID()
        let sessionID: String
        let agent: String
        let project: String
        let tool: String
        let summary: String
        let risk: Risk
        let date = Date()
        static func == (a: Request, b: Request) -> Bool { a.id == b.id }
    }

    enum Decision { case allow, deny, ask }

    private(set) var sessions: [Session] = []
    private(set) var requests: [Request] = []
    private(set) var port: UInt16 = 0
    private(set) var errorMessage: String?
    private(set) var claudeHooksInstalled = false

    /// A new permission request arrived (for the notch, sound…).
    @ObservationIgnored var onRequest: ((Request) -> Void)?
    /// A session finished or wants attention (for peeks).
    @ObservationIgnored var onFinished: ((Session) -> Void)?
    @ObservationIgnored var onWaiting: ((Session, String) -> Void)?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let server = PortalHTTPServer()
    @ObservationIgnored private var responders: [UUID: PortalConnection] = [:]
    @ObservationIgnored private var cleanupTimer: Timer?

    init(settings: AppSettings) {
        self.settings = settings
        claudeHooksInstalled = Self.readClaudeHooksInstalled()
    }

    var pending: Request? { requests.first }
    var workingCount: Int { sessions.filter { $0.phase == .working }.count }

    // MARK: Lifecycle

    func apply() {
        if settings.agentsEnabled { start() } else { stop() }
    }

    private func start() {
        guard port == 0 else { return }
        if settings.agentsToken.isEmpty { settings.agentsToken = Self.randomToken() }
        let token = settings.agentsToken
        let ref = WeakRef(self)
        server.router = { request, connection in
            Self.route(request, connection, token: token, hub: ref)
        }
        do {
            port = try server.start(preferredPorts: 7810...7819, loopbackOnly: true)
            errorMessage = nil
            try writeSupportFiles()
        } catch {
            errorMessage = "Ajan bağlantısı başlatılamadı: \(error.localizedDescription)"
            port = 0
        }
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.cleanup() }
        }
    }

    func stop() {
        for id in Array(responders.keys) { answer(id, with: .ask) }
        server.stop()
        port = 0
        cleanupTimer?.invalidate()
        cleanupTimer = nil
        try? FileManager.default.removeItem(at: Self.endpointURL)
    }

    private func cleanup() {
        let now = Date()
        sessions.removeAll { session in
            switch session.phase {
            case .done: now.timeIntervalSince(session.updatedAt) > 15 * 60
            case .working, .waiting: now.timeIntervalSince(session.updatedAt) > 45 * 60
            case .needsYou: false
            }
        }
    }

    // MARK: Answers

    func decide(_ request: Request, _ decision: Decision) {
        answer(request.id, with: decision)
    }

    private func answer(_ id: UUID, with decision: Decision) {
        guard let index = requests.firstIndex(where: { $0.id == id }) else {
            responders[id] = nil
            return
        }
        let request = requests.remove(at: index)
        if let connection = responders.removeValue(forKey: id) {
            switch decision {
            case .allow:
                connection.respondJSON(["hookSpecificOutput": ["hookEventName": "PermissionRequest",
                                                               "decision": ["behavior": "allow"]]])
            case .deny:
                connection.respondJSON(["hookSpecificOutput": ["hookEventName": "PermissionRequest",
                                                               "decision": ["behavior": "deny",
                                                                            "message": "Islet'ten reddedildi."]]])
            case .ask:
                connection.respond(status: 204)
            }
        }
        if !requests.contains(where: { $0.sessionID == request.sessionID }) {
            update(request.sessionID) { $0.phase = decision == .deny ? .waiting : .working }
        }
    }

    // MARK: Events

    fileprivate func handle(event: String, payload: [String: Any], connection: PortalConnection) {
        let sessionID = payload["session_id"] as? String ?? "claude"
        let cwd = payload["cwd"] as? String ?? ""
        let project = cwd.isEmpty ? "Claude Code" : URL(fileURLWithPath: cwd).lastPathComponent
        let toolName = payload["tool_name"] as? String ?? ""
        let toolInput = payload["tool_input"] as? [String: Any] ?? [:]

        if !sessions.contains(where: { $0.id == sessionID }), event != "SessionEnd" {
            sessions.insert(Session(id: sessionID, agent: "Claude", project: project, phase: .working,
                                    detail: "", startedAt: Date(), updatedAt: Date()), at: 0)
        }

        switch event {
        case "SessionStart":
            update(sessionID) { $0.phase = .waiting; $0.detail = "Oturum açıldı" }
            connection.respond(status: 204)
        case "UserPromptSubmit":
            let prompt = (payload["prompt"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            update(sessionID) {
                $0.phase = .working
                $0.startedAt = Date()
                $0.detail = String(prompt.prefix(120))
            }
            connection.respond(status: 204)
        case "PreToolUse", "PostToolUse":
            let summary = Self.summary(tool: toolName, input: toolInput)
            update(sessionID) {
                if $0.phase != .needsYou { $0.phase = .working }
                $0.detail = summary.isEmpty ? toolName : "\(toolName) · \(summary)"
            }
            connection.respond(status: 204)
        case "PermissionRequest":
            let summary = Self.summary(tool: toolName, input: toolInput)
            let request = Request(sessionID: sessionID, agent: "Claude", project: project, tool: toolName.isEmpty ? "Araç" : toolName,
                                  summary: summary, risk: Self.risk(of: summary, tool: toolName))
            requests.append(request)
            responders[request.id] = connection
            update(sessionID) { $0.phase = .needsYou; $0.detail = "\(request.tool) · \(summary)" }
            // The hook gave up (time-out) or Claude was answered elsewhere: drop the card.
            let id = request.id
            let ref = WeakRef(self)
            connection.watchClose {
                Task { @MainActor in ref.value?.dropAbandoned(id) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 570) { [weak self] in
                self?.answer(id, with: .ask)
            }
            onRequest?(request)
        case "Notification":
            let message = payload["message"] as? String ?? ""
            connection.respond(status: 204)
            // Permission notifications duplicate the request card.
            guard !requests.contains(where: { $0.sessionID == sessionID }),
                  !message.lowercased().contains("permission") else { return }
            update(sessionID) { $0.phase = .waiting; $0.detail = Self.translate(message) }
            if let session = sessions.first(where: { $0.id == sessionID }) { onWaiting?(session, Self.translate(message)) }
        case "Stop", "SubagentStop":
            connection.respond(status: 204)
            guard event == "Stop" else { return }
            for request in requests where request.sessionID == sessionID { answer(request.id, with: .ask) }
            update(sessionID) { $0.phase = .done; $0.detail = "Görev tamamlandı" }
            if let session = sessions.first(where: { $0.id == sessionID }) { onFinished?(session) }
        case "SessionEnd":
            connection.respond(status: 204)
            for request in requests where request.sessionID == sessionID { answer(request.id, with: .ask) }
            sessions.removeAll { $0.id == sessionID }
        default:
            connection.respond(status: 204)
        }
    }

    private func dropAbandoned(_ id: UUID) {
        guard responders[id] != nil, let request = requests.first(where: { $0.id == id }) else { return }
        responders[id] = nil
        requests.removeAll { $0.id == id }
        if !requests.contains(where: { $0.sessionID == request.sessionID }) {
            update(request.sessionID) { $0.phase = .working }
        }
    }

    private func update(_ id: String, _ change: (inout Session) -> Void) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        change(&sessions[index])
        sessions[index].updatedAt = Date()
    }

    func removeSession(_ id: String) {
        for request in requests where request.sessionID == id { answer(request.id, with: .ask) }
        sessions.removeAll { $0.id == id }
    }

    // MARK: Routing (server queue)

    private nonisolated static func route(_ request: PortalRequest, _ connection: PortalConnection, token: String, hub: WeakRef<AgentHub>) {
        guard connection.isLoopback else { connection.respond(status: 403); return }
        guard let key = request.headers["x-islet-key"], constantTimeEqual(key, token) else {
            connection.respond(status: 403)
            return
        }
        let parts = request.path.split(separator: "/")
        guard request.method == "POST", parts.count == 2, parts[0] == "agent" else {
            connection.respond(status: 404)
            return
        }
        let event = String(parts[1])
        let length = min(request.contentLength ?? 0, 2 * 1024 * 1024)
        connection.readBody(length: length) { data in
            let object = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
            let payload = SendableBox(object)
            Task { @MainActor in
                guard let hub = hub.value else { connection.respond(status: 204); return }
                hub.handle(event: event, payload: payload.value, connection: connection)
            }
        }
    }

    private nonisolated static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count, !x.isEmpty else { return false }
        var diff: UInt8 = 0
        for i in 0..<x.count { diff |= x[i] ^ y[i] }
        return diff == 0
    }

    // MARK: Describing a tool call

    static func summary(tool: String, input: [String: Any]) -> String {
        if let command = input["command"] as? String { return command.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let path = input["file_path"] as? String ?? input["notebook_path"] as? String ?? input["path"] as? String {
            return (path as NSString).abbreviatingWithTildeInPath
        }
        if let url = input["url"] as? String { return url }
        if let query = input["query"] as? String ?? input["pattern"] as? String { return query }
        if let description = input["description"] as? String { return description }
        return input.values.compactMap { $0 as? String }.first ?? ""
    }

    static func risk(of summary: String, tool: String) -> Request.Risk {
        let s = summary.lowercased()
        let dangerous = ["rm -rf", "rm -fr", "sudo ", "git push --force", "git push -f", "git reset --hard", "mkfs", "dd if=",
                         "chmod -r 777", "> /dev/", "drop table", "drop database", "git clean -fd", "killall", ":(){"]
        return dangerous.contains { s.contains($0) } ? .danger : .normal
    }

    private static func translate(_ message: String) -> String {
        let lower = message.lowercased()
        if lower.contains("waiting for your input") { return "Senden yanıt bekliyor" }
        if lower.contains("needs your attention") { return "Dikkatini bekliyor" }
        return message
    }

    // MARK: Hook script & Claude Code settings

    static var supportFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Islet", isDirectory: true)
    }
    static var hookScriptURL: URL { supportFolder.appendingPathComponent("islet-agent-hook.sh") }
    static var endpointURL: URL { supportFolder.appendingPathComponent("agent-endpoint") }
    static var claudeSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }
    static let hookedEvents: [(name: String, matcher: Bool, timeout: Int)] = [
        ("SessionStart", false, 5), ("UserPromptSubmit", false, 5), ("PreToolUse", true, 5),
        ("PermissionRequest", true, 600), ("Notification", false, 5), ("Stop", false, 5), ("SessionEnd", false, 5),
    ]

    private static let script = """
    #!/bin/sh
    # Islet ↔ Claude Code. Forwards a hook event to the Islet notch and prints Islet's answer.
    # If Islet isn't running, nothing is printed and Claude Code behaves as usual.
    EP="$HOME/Library/Application Support/Islet/agent-endpoint"
    [ -r "$EP" ] || { cat >/dev/null; exit 0; }
    read PORT TOKEN < "$EP"
    WAIT=3
    [ "$1" = "PermissionRequest" ] && WAIT=590
    curl -s -m "$WAIT" -X POST -H "X-Islet-Key: $TOKEN" -H "Content-Type: application/json" \\
      --data-binary @- "http://127.0.0.1:$PORT/agent/$1" 2>/dev/null
    exit 0
    """

    private func writeSupportFiles() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.supportFolder, withIntermediateDirectories: true)
        try Data(Self.script.utf8).write(to: Self.hookScriptURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.hookScriptURL.path)
        try Data("\(port) \(settings.agentsToken)\n".utf8).write(to: Self.endpointURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.endpointURL.path)
    }

    private static func hookCommand(_ event: String) -> String {
        "\"\(hookScriptURL.path)\" \(event)"
    }

    private static func isOurs(_ entry: Any) -> Bool {
        guard let entry = entry as? [String: Any], let hooks = entry["hooks"] as? [[String: Any]] else { return false }
        return hooks.contains { ($0["command"] as? String)?.contains("islet-agent-hook.sh") == true }
    }

    private static func readClaudeSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: claudeSettingsURL.path) else { return [:] }
        let data = try Data(contentsOf: claudeSettingsURL)
        if data.isEmpty { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return object
    }

    private static func readClaudeHooksInstalled() -> Bool {
        guard let settings = try? readClaudeSettings(), let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { ($0 as? [Any])?.contains(where: isOurs) == true }
    }

    private static func writeClaudeSettings(_ object: [String: Any]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: claudeSettingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: claudeSettingsURL.path) {
            let backup = claudeSettingsURL.appendingPathExtension("islet-backup")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: claudeSettingsURL, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys])
        try data.write(to: claudeSettingsURL, options: .atomic)
    }

    /// Adds Islet's hooks to `~/.claude/settings.json` (keeping everything else; a backup is saved next to it).
    func installClaudeHooks() {
        do {
            try writeSupportFiles()
            var root = try Self.readClaudeSettings()
            var hooks = root["hooks"] as? [String: Any] ?? [:]
            for event in Self.hookedEvents {
                var list = (hooks[event.name] as? [Any] ?? []).filter { !Self.isOurs($0) }
                var entry: [String: Any] = ["hooks": [["type": "command", "command": Self.hookCommand(event.name), "timeout": event.timeout]]]
                if event.matcher { entry["matcher"] = "*" }
                list.append(entry)
                hooks[event.name] = list
            }
            root["hooks"] = hooks
            try Self.writeClaudeSettings(root)
            errorMessage = nil
        } catch {
            errorMessage = "Claude Code ayarları güncellenemedi: \(error.localizedDescription)"
        }
        claudeHooksInstalled = Self.readClaudeHooksInstalled()
    }

    func uninstallClaudeHooks() {
        do {
            var root = try Self.readClaudeSettings()
            var hooks = root["hooks"] as? [String: Any] ?? [:]
            for (name, value) in hooks {
                let list = (value as? [Any] ?? []).filter { !Self.isOurs($0) }
                hooks[name] = list.isEmpty ? nil : list
            }
            root["hooks"] = hooks.isEmpty ? nil : hooks
            try Self.writeClaudeSettings(root)
            errorMessage = nil
        } catch {
            errorMessage = "Claude Code ayarları güncellenemedi: \(error.localizedDescription)"
        }
        claudeHooksInstalled = Self.readClaudeHooksInstalled()
    }

    func refreshInstallState() { claudeHooksInstalled = Self.readClaudeHooksInstalled() }

    private static func randomToken() -> String {
        (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }
}

/// Moves a non-Sendable value (a JSON dictionary we created and no longer touch) across actors.
struct SendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}
