import Darwin
import Foundation

@main
struct CormacAgentHook {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if let installIndex = args.firstIndex(of: "--install") {
            let agent = args.indices.contains(installIndex + 1) ? args[installIndex + 1] : ""
            installHooks(for: agent)
            return
        }
        if let uninstallIndex = args.firstIndex(of: "--uninstall") {
            let agent = args.indices.contains(uninstallIndex + 1) ? args[uninstallIndex + 1] : ""
            uninstallHooks(for: agent)
            return
        }

        captureHookEvent(args: args)
    }

    private static func captureHookEvent(args: [String]) {
        guard cliNotificationHooksEnabled() else {
            return
        }
        guard let inboxPath = ProcessInfo.processInfo.environment["CORMAC_AGENT_HOOK_INBOX"],
              !inboxPath.isEmpty else {
            return
        }

        let data = FileHandle.standardInput.readDataToEndOfFile()
        let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]

        let agent = value(after: "--agent", in: args)
            ?? payload["agent"] as? String
            ?? "agent"
        let eventName = value(after: "--event", in: args)
            ?? payload["hook_event_name"] as? String
            ?? "hook"
        let toolInput = payload["tool_input"] as? [String: Any] ?? [:]
        let notificationType = payload["notification_type"] as? String
        let command = toolInput["command"] as? String
        let filePath = toolInput["file_path"] as? String
        let description = toolInput["description"] as? String
        let message = payload["message"] as? String
        let reason = payload["reason"] as? String
        let lastAssistantMessage = payload["last_assistant_message"] as? String
        let toolName = payload["tool_name"] as? String

        let kind = kind(
            eventName: eventName,
            notificationType: notificationType,
            toolName: toolName,
            lastAssistantMessage: lastAssistantMessage
        )
        if !shouldEmit(eventName: eventName, kind: kind) {
            return
        }
        let title = title(
            agent: agent,
            eventName: eventName,
            notificationTitle: payload["title"] as? String,
            kind: kind
        )
        let commandSummary = command.map { command in
            if let toolName = toolName?.nilIfEmpty {
                return "\(toolName): \(command)"
            }
            return command
        }
        let fileSummary = filePath.map { path in
            if let toolName = toolName?.nilIfEmpty {
                return "\(toolName): \(path)"
            }
            return path
        }
        let body = [
            message,
            payload["prompt"] as? String,
            payload["url"] as? String,
            description,
            commandSummary,
            fileSummary,
            reason,
            lastAssistantMessage.map { String($0.prefix(180)) },
        ].compactMap { $0?.nilIfEmpty }.first ?? "Waiting for input."

        let event: [String: Any] = compactDictionary([
            "id": UUID().uuidString,
            "source": "hook",
            "agent": displayName(for: agent),
            "eventName": eventName,
            "kind": kind,
            "title": title,
            "message": body,
            "detail": [description, reason].compactMap { $0?.nilIfEmpty }.joined(separator: "\n").nilIfEmpty,
            "workspaceID": ProcessInfo.processInfo.environment["CORMAC_WORKSPACE_ID"],
            "entryID": ProcessInfo.processInfo.environment["CORMAC_ENTRY_ID"],
            "paneID": ProcessInfo.processInfo.environment["CORMAC_PANE_ID"],
            "cwd": payload["cwd"] as? String ?? ProcessInfo.processInfo.environment["PWD"],
            "sessionID": payload["session_id"] as? String,
            "toolName": toolName ?? payload["mcp_server_name"] as? String,
            "command": command ?? filePath,
            "createdAt": ISO8601DateFormatter().string(from: Date()),
        ])

        do {
            let inboxURL = URL(fileURLWithPath: inboxPath, isDirectory: true)
            try FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
            let finalURL = inboxURL.appendingPathComponent("\(UUID().uuidString).json")
            let tempURL = inboxURL.appendingPathComponent(".\(UUID().uuidString).tmp")
            let encoded = try JSONSerialization.data(withJSONObject: event, options: [.prettyPrinted, .sortedKeys])
            try encoded.write(to: tempURL, options: .atomic)
            try FileManager.default.moveItem(at: tempURL, to: finalURL)
        } catch {
            // Hook commands must not interfere with the agent's own prompt.
        }
    }

    private static func installHooks(for rawAgent: String) {
        guard cliNotificationHooksEnabled() else {
            return
        }
        let agent = rawAgent.lowercased()
        switch agent {
        case "claude":
            installClaudeHooks()
        case "codex":
            installCodexHooks()
        default:
            return
        }
    }

    private static func uninstallHooks(for rawAgent: String) {
        let agent = rawAgent.lowercased()
        switch agent {
        case "claude":
            uninstallClaudeHooks()
        case "codex":
            uninstallCodexHooks()
        default:
            return
        }
    }

    private static func installClaudeHooks() {
        let settingsURL = homeURL()
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("settings.json")
        guard var settings = loadJSONObject(at: settingsURL) else {
            return
        }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]

        upsertHook(
            event: "PermissionRequest",
            matcher: "*",
            agent: "claude",
            commandEvent: "PermissionRequest",
            hooks: &hooks
        )
        upsertHook(
            event: "PermissionDenied",
            matcher: "*",
            agent: "claude",
            commandEvent: "PermissionDenied",
            hooks: &hooks
        )
        upsertHook(
            event: "Notification",
            matcher: "permission_prompt|elicitation_dialog|idle_prompt",
            agent: "claude",
            commandEvent: "Notification",
            hooks: &hooks
        )
        upsertHook(
            event: "Elicitation",
            matcher: "*",
            agent: "claude",
            commandEvent: "Elicitation",
            hooks: &hooks
        )

        settings["hooks"] = hooks
        saveJSONObject(settings, to: settingsURL)
    }

    private static func installCodexHooks() {
        let codexDir = homeURL().appendingPathComponent(".codex", isDirectory: true)
        let hooksURL = codexDir.appendingPathComponent("hooks.json")
        guard var settings = loadJSONObject(at: hooksURL) else {
            return
        }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]

        upsertHook(
            event: "PermissionRequest",
            matcher: "*",
            agent: "codex",
            commandEvent: "PermissionRequest",
            hooks: &hooks
        )
        upsertHook(
            event: "Stop",
            matcher: nil,
            agent: "codex",
            commandEvent: "Stop",
            hooks: &hooks
        )

        settings["hooks"] = hooks
        saveJSONObject(settings, to: hooksURL)
        enableCodexHooksFeature(configURL: codexDir.appendingPathComponent("config.toml"))
    }

    private static func uninstallClaudeHooks() {
        let settingsURL = homeURL()
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("settings.json")
        guard var settings = loadJSONObject(at: settingsURL),
              var hooks = settings["hooks"] as? [String: Any] else {
            return
        }
        removeCormacHooks(agent: "claude", hooks: &hooks)
        settings["hooks"] = hooks
        saveJSONObject(settings, to: settingsURL)
    }

    private static func uninstallCodexHooks() {
        let hooksURL = homeURL()
            .appendingPathComponent(".codex", isDirectory: true)
            .appendingPathComponent("hooks.json")
        guard var settings = loadJSONObject(at: hooksURL),
              var hooks = settings["hooks"] as? [String: Any] else {
            return
        }
        removeCormacHooks(agent: "codex", hooks: &hooks)
        settings["hooks"] = hooks
        saveJSONObject(settings, to: hooksURL)
    }

    private static func upsertHook(
        event: String,
        matcher: String?,
        agent: String,
        commandEvent: String,
        hooks: inout [String: Any]
    ) {
        let command = "\(shellQuote(absoluteSelfPath())) --agent \(agent) --event \(commandEvent)"
        let groups = hooks[event] as? [[String: Any]] ?? []
        var cleanedGroups: [[String: Any]] = []

        for group in groups {
            var updatedGroup = group
            let existingHooks = group["hooks"] as? [[String: Any]] ?? []
            let cleanedHooks = existingHooks.filter { hook in
                guard let existing = hook["command"] as? String else { return true }
                return !(existing.contains("CormacAgentHook")
                    && existing.contains("--agent \(agent)")
                    && existing.contains("--event \(commandEvent)"))
            }
            if !cleanedHooks.isEmpty {
                updatedGroup["hooks"] = cleanedHooks
                cleanedGroups.append(updatedGroup)
            }
        }

        var group: [String: Any] = [
            "hooks": [
                [
                    "type": "command",
                    "command": command,
                ],
            ],
        ]
        if let matcher {
            group["matcher"] = matcher
        }
        cleanedGroups.append(group)
        hooks[event] = cleanedGroups
    }

    private static func removeCormacHooks(agent: String, hooks: inout [String: Any]) {
        for (event, value) in Array(hooks) {
            guard let groups = value as? [[String: Any]] else { continue }
            var cleanedGroups: [[String: Any]] = []
            for group in groups {
                var updatedGroup = group
                let existingHooks = group["hooks"] as? [[String: Any]] ?? []
                let cleanedHooks = existingHooks.filter { hook in
                    guard let command = hook["command"] as? String else { return true }
                    return !(command.contains("CormacAgentHook") && command.contains("--agent \(agent)"))
                }
                if !cleanedHooks.isEmpty {
                    updatedGroup["hooks"] = cleanedHooks
                    cleanedGroups.append(updatedGroup)
                }
            }
            if cleanedGroups.isEmpty {
                hooks.removeValue(forKey: event)
            } else {
                hooks[event] = cleanedGroups
            }
        }
    }

    private static func enableCodexHooksFeature(configURL: URL) {
        var text = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        if text.range(of: #"(?m)^\s*codex_hooks\s*=\s*true\s*$"#, options: .regularExpression) != nil {
            return
        }
        if text.range(of: #"(?m)^\s*codex_hooks\s*=\s*false\s*$"#, options: .regularExpression) != nil {
            text = text.replacingOccurrences(
                of: #"(?m)^\s*codex_hooks\s*=\s*false\s*$"#,
                with: "codex_hooks = true",
                options: .regularExpression
            )
        } else {
            var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if let featuresIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "[features]" }) {
                lines.insert("codex_hooks = true", at: featuresIndex + 1)
                text = lines.joined(separator: "\n")
            } else {
                if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
                text += "\n[features]\ncodex_hooks = true\n"
            }
        }

        do {
            try FileManager.default.createDirectory(at: configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: configURL, atomically: true, encoding: .utf8)
        } catch {}
    }

    private static func loadJSONObject(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else {
            return [:]
        }
        if data.allSatisfy({ [9, 10, 11, 12, 13, 32].contains($0) }) {
            return [:]
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    private static func saveJSONObject(_ object: [String: Any], to url: URL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
        } catch {}
    }

    private static func kind(
        eventName: String,
        notificationType: String?,
        toolName: String?,
        lastAssistantMessage: String?
    ) -> String {
        if toolName == "AskUserQuestion" { return "question" }
        switch eventName {
        case "PermissionRequest":
            return "permission"
        case "PermissionDenied":
            return "denied"
        case "Stop":
            if lastAssistantMessage.map(isQuestionLike(_:)) == true {
                return "question"
            }
            return "stopped"
        case "Elicitation":
            return "question"
        case "Notification":
            switch notificationType {
            case "permission_prompt":
                return "permission"
            case "elicitation_dialog":
                return "question"
            case "idle_prompt":
                return "idle"
            default:
                return "unknown"
            }
        default:
            return "unknown"
        }
    }

    private static func shouldEmit(eventName: String, kind: String) -> Bool {
        if eventName == "Stop" {
            return kind == "question"
        }
        return ["permission", "question", "idle", "denied"].contains(kind)
    }

    private static func isQuestionLike(_ message: String) -> Bool {
        let lowercased = message.lowercased()
        if lowercased.contains("?") { return true }
        let cues = [
            "would you like",
            "do you want",
            "should i",
            "can you confirm",
            "please confirm",
            "which option",
            "choose one",
            "let me know",
        ]
        return cues.contains { lowercased.contains($0) }
    }

    private static func title(
        agent: String,
        eventName: String,
        notificationTitle: String?,
        kind: String
    ) -> String {
        if let notificationTitle = notificationTitle?.nilIfEmpty {
            return notificationTitle
        }
        let name = displayName(for: agent)
        switch kind {
        case "permission":
            return "\(name) needs permission"
        case "question":
            return "\(name) has a question"
        case "idle", "stopped":
            return "\(name) is waiting"
        case "denied":
            return "\(name) denied a request"
        default:
            return "\(name) needs attention"
        }
    }

    private static func displayName(for agent: String) -> String {
        switch agent.lowercased() {
        case "claude":
            return "Claude Code"
        case "codex":
            return "Codex"
        default:
            return agent
        }
    }

    private static func value(after flag: String, in args: [String]) -> String? {
        guard let index = args.firstIndex(of: flag),
              args.indices.contains(index + 1) else {
            return nil
        }
        return args[index + 1]
    }

    private static func compactDictionary(_ pairs: [String: Any?]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (key, value) in pairs {
            if let value { out[key] = value }
        }
        return out
    }

    private static func absoluteSelfPath() -> String {
        let raw = CommandLine.arguments.first ?? "CormacAgentHook"
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        if realpath(raw, &buffer) != nil {
            let end = buffer.firstIndex(of: 0) ?? buffer.count
            let bytes = buffer[..<end].map { UInt8(bitPattern: $0) }
            return String(decoding: bytes, as: UTF8.self)
        }
        return URL(fileURLWithPath: raw).standardizedFileURL.path
    }

    private static func shellQuote(_ string: String) -> String {
        "'\(string.replacingOccurrences(of: "'", with: "'\"'\"'"))'"
    }

    private static func homeURL() -> URL {
        if let override = ProcessInfo.processInfo.environment["CORMAC_AGENT_HOOK_HOME"],
           !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }

    private static func cliNotificationHooksEnabled() -> Bool {
        let stateURL = supportURL().appendingPathComponent("state.json")
        if let data = try? Data(contentsOf: stateURL),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let enabled = object["cliAgentNotificationHooksEnabled"] as? Bool {
            return enabled
        }
        if let raw = ProcessInfo.processInfo.environment["CORMAC_AGENT_NOTIFICATION_HOOKS_ENABLED"]?.lowercased() {
            return !["0", "false", "no", "off"].contains(raw)
        }
        return true
    }

    private static func supportURL() -> URL {
        if let override = ProcessInfo.processInfo.environment["CORMAC_AGENT_HOOK_SUPPORT"],
           !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("Cormac", isDirectory: true)
            .appendingPathComponent("AgentHooks", isDirectory: true)
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
