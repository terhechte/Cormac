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
        if !shouldEmit(
            eventName: eventName,
            kind: kind,
            hasNotificationBody: [
                message,
                reason,
                lastAssistantMessage,
            ].contains { $0?.nilIfEmpty != nil }
        ) {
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
        let toolInputPrompt = promptText(from: toolInput)
        let toolInputDetail = detailText(from: toolInput)
        let body = [
            toolInputPrompt,
            message,
            payload["prompt"] as? String,
            payload["url"] as? String,
            description,
            commandSummary,
            fileSummary,
            reason,
            lastAssistantMessage,
        ].compactMap { $0?.nilIfEmpty }.first ?? "Waiting for input."
        let eventID = UUID().uuidString
        let mode = responseMode(eventName: eventName, kind: kind, toolName: toolName)
        let responseURL = mode == nil
            ? nil
            : supportURL()
                .appendingPathComponent("responses", isDirectory: true)
                .appendingPathComponent("\(eventID).json")

        let event: [String: Any] = compactDictionary([
            "id": eventID,
            "source": "hook",
            "agent": displayName(for: agent),
            "eventName": eventName,
            "kind": kind,
            "title": title,
            "message": body,
            "detail": [description, reason, toolInputDetail].compactMap { $0?.nilIfEmpty }.joined(separator: "\n").nilIfEmpty,
            "workspaceID": ProcessInfo.processInfo.environment["CORMAC_WORKSPACE_ID"],
            "entryID": ProcessInfo.processInfo.environment["CORMAC_ENTRY_ID"],
            "paneID": ProcessInfo.processInfo.environment["CORMAC_PANE_ID"],
            "cwd": payload["cwd"] as? String ?? ProcessInfo.processInfo.environment["PWD"],
            "sessionID": payload["session_id"] as? String,
            "toolName": toolName ?? payload["mcp_server_name"] as? String,
            "command": command ?? filePath,
            "actions": actions(eventName: eventName, kind: kind, toolName: toolName, toolInput: toolInput),
            "allowsTextResponse": allowsTextResponse(eventName: eventName, kind: kind, toolName: toolName, toolInput: toolInput),
            "textResponsePlaceholder": textResponsePlaceholder(eventName: eventName, kind: kind, toolName: toolName),
            "responseFilePath": responseURL?.path,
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

        guard let responseURL,
              let mode,
              let response = waitForResponse(at: responseURL) else {
            return
        }
        if let output = hookOutput(agent: agent, mode: mode, eventName: eventName, response: response, payload: payload) {
            print(output)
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
            event: "PreToolUse",
            matcher: "AskUserQuestion|ExitPlanMode",
            agent: "claude",
            commandEvent: "PreToolUse",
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
        upsertHook(
            event: "Stop",
            matcher: nil,
            agent: "claude",
            commandEvent: "Stop",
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
                    "timeout": 600,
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

    private static func promptText(from toolInput: [String: Any]) -> String? {
        if let plan = (toolInput["plan"] as? String)?.nilIfEmpty {
            return plan
        }
        if let prompt = (toolInput["prompt"] as? String)?.nilIfEmpty {
            return prompt
        }
        if let question = questionText(from: toolInput)?.nilIfEmpty {
            return question
        }
        return nil
    }

    private static func detailText(from toolInput: [String: Any]) -> String? {
        let knownKeys: Set<String> = [
            "answers",
            "command",
            "description",
            "file_path",
            "plan",
            "prompt",
            "question",
            "questions",
        ]
        let remaining = toolInput.filter { !knownKeys.contains($0.key) }
        guard !remaining.isEmpty else { return nil }
        return prettyJSONString(remaining)
    }

    private static func questionText(from toolInput: [String: Any]) -> String? {
        guard let questions = toolInput["questions"] as? [[String: Any]],
              !questions.isEmpty else {
            return (toolInput["question"] as? String)?.nilIfEmpty
        }
        return questions.compactMap { question in
            guard let text = (question["question"] as? String)?.nilIfEmpty else { return nil }
            let options = (question["options"] as? [[String: Any]])?
                .compactMap { ($0["label"] as? String)?.nilIfEmpty }
                .joined(separator: ", ")
            if let header = (question["header"] as? String)?.nilIfEmpty {
                return "\(header): \(text)\(options.map { "\nOptions: \($0)" } ?? "")"
            }
            return "\(text)\(options.map { "\nOptions: \($0)" } ?? "")"
        }.joined(separator: "\n\n").nilIfEmpty
    }

    private static func firstQuestion(in toolInput: [String: Any]) -> [String: Any]? {
        guard let questions = toolInput["questions"] as? [[String: Any]] else { return nil }
        return questions.first
    }

    private static func isMultiSelectQuestion(_ question: [String: Any]) -> Bool {
        question["multiSelect"] as? Bool == true
    }

    private static func responseMode(eventName: String, kind: String, toolName: String?) -> String? {
        switch eventName {
        case "PermissionRequest":
            return "permission"
        case "Stop" where kind == "question":
            return "continuation"
        case "Elicitation":
            return "elicitation"
        case "PreToolUse" where toolName == "AskUserQuestion":
            return "askUserQuestion"
        case "PreToolUse" where toolName == "ExitPlanMode":
            return "exitPlanMode"
        default:
            return nil
        }
    }

    private static func actions(
        eventName: String,
        kind: String,
        toolName: String?,
        toolInput: [String: Any]
    ) -> [[String: String]]? {
        switch responseMode(eventName: eventName, kind: kind, toolName: toolName) {
        case "permission":
            return [
                ["id": "allow", "label": "Allow", "style": "primary"],
                ["id": "deny", "label": "Deny", "style": "destructive"],
            ]
        case "askUserQuestion":
            guard let question = firstQuestion(in: toolInput),
                  !isMultiSelectQuestion(question),
                  let options = question["options"] as? [[String: Any]] else {
                return nil
            }
            let labels = options.compactMap { ($0["label"] as? String)?.nilIfEmpty }
            guard !labels.isEmpty else { return nil }
            return labels.enumerated().map { index, label in
                [
                    "id": label,
                    "label": label,
                    "style": index == 0 ? "primary" : "secondary",
                ]
            }
        case "exitPlanMode":
            return [
                ["id": "allow", "label": "Approve", "style": "primary"],
                ["id": "deny", "label": "Revise", "style": "destructive"],
            ]
        case "elicitation":
            return [
                ["id": "accept", "label": "Accept", "style": "primary"],
                ["id": "decline", "label": "Decline", "style": "destructive"],
                ["id": "cancel", "label": "Cancel", "style": "secondary"],
            ]
        default:
            return nil
        }
    }

    private static func allowsTextResponse(
        eventName: String,
        kind: String,
        toolName: String?,
        toolInput: [String: Any]
    ) -> Bool? {
        switch responseMode(eventName: eventName, kind: kind, toolName: toolName) {
        case "continuation", "elicitation", "exitPlanMode":
            return true
        case "askUserQuestion":
            guard let question = firstQuestion(in: toolInput),
                  let options = question["options"] as? [[String: Any]] else {
                return true
            }
            return options.isEmpty || isMultiSelectQuestion(question) ? true : nil
        default:
            return nil
        }
    }

    private static func textResponsePlaceholder(eventName: String, kind: String, toolName: String?) -> String? {
        switch responseMode(eventName: eventName, kind: kind, toolName: toolName) {
        case "continuation":
            return "Continue with:"
        case "askUserQuestion":
            return "Answer:"
        case "exitPlanMode":
            return "Revision request:"
        case "elicitation":
            return "Response:"
        default:
            return nil
        }
    }

    private static func waitForResponse(at url: URL) -> [String: Any]? {
        let deadline = Date().addingTimeInterval(600)
        while Date() < deadline {
            if let data = try? Data(contentsOf: url),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                try? FileManager.default.removeItem(at: url)
                return object
            }
            usleep(200_000)
        }
        return nil
    }

    private static func hookOutput(
        agent: String,
        mode: String,
        eventName: String,
        response: [String: Any],
        payload: [String: Any]
    ) -> String? {
        let actionID = response["actionID"] as? String ?? "fallback"
        let text = (response["text"] as? String)?.nilIfEmpty
        guard actionID != "fallback" else { return nil }

        switch mode {
        case "permission":
            return permissionOutput(agent: agent, eventName: eventName, actionID: actionID, text: text)
        case "continuation":
            guard let text else { return nil }
            return continuationOutput(text: text)
        case "askUserQuestion":
            return askUserQuestionOutput(actionID: actionID, text: text, payload: payload)
        case "exitPlanMode":
            return exitPlanModeOutput(actionID: actionID, text: text, payload: payload)
        case "elicitation":
            return elicitationOutput(actionID: actionID, text: text, payload: payload)
        default:
            return nil
        }
    }

    private static func permissionOutput(agent: String, eventName: String, actionID: String, text: String?) -> String? {
        let allow = actionID == "allow"
        if agent.lowercased() == "codex" {
            let decision: [String: Any] = allow
                ? ["behavior": "allow"]
                : ["behavior": "deny", "message": text ?? "Denied in Cormac."]
            return jsonString([
                "hookSpecificOutput": [
                    "hookEventName": "PermissionRequest",
                    "decision": decision,
                ],
            ])
        }

        let decision: [String: Any] = allow
            ? ["behavior": "allow"]
            : ["behavior": "deny", "message": text ?? "Denied in Cormac."]
        return jsonString([
            "hookSpecificOutput": [
                "hookEventName": eventName,
                "decision": decision,
            ],
        ])
    }

    private static func continuationOutput(text: String) -> String? {
        return jsonString([
            "decision": "block",
            "reason": text,
        ])
    }

    private static func askUserQuestionOutput(actionID: String, text: String?, payload: [String: Any]) -> String? {
        guard var updatedInput = payload["tool_input"] as? [String: Any],
              let question = firstQuestion(in: updatedInput),
              let questionText = (question["question"] as? String)?.nilIfEmpty else {
            return nil
        }
        let answer = text ?? (actionID == "submit" ? nil : actionID)
        guard let answer else { return nil }
        updatedInput["answers"] = [questionText: answer]
        return jsonString([
            "hookSpecificOutput": [
                "hookEventName": "PreToolUse",
                "permissionDecision": "allow",
                "updatedInput": updatedInput,
            ],
        ])
    }

    private static func exitPlanModeOutput(actionID: String, text: String?, payload: [String: Any]) -> String? {
        let allow = actionID == "allow"
        var hookOutput: [String: Any] = [
            "hookEventName": "PreToolUse",
            "permissionDecision": allow ? "allow" : "deny",
        ]
        if allow, let toolInput = payload["tool_input"] as? [String: Any] {
            hookOutput["updatedInput"] = toolInput
        }
        if let text {
            hookOutput["permissionDecisionReason"] = text
        } else if !allow {
            hookOutput["permissionDecisionReason"] = "Revise the plan before continuing."
        }
        return jsonString(["hookSpecificOutput": hookOutput])
    }

    private static func elicitationOutput(actionID: String, text: String?, payload: [String: Any]) -> String? {
        let contentKey = firstRequestedSchemaStringKey(in: payload) ?? "response"
        let content: [String: Any] = text.map { [contentKey: $0] } ?? [:]
        return jsonString([
            "hookSpecificOutput": [
                "hookEventName": "Elicitation",
                "action": actionID,
                "content": content,
            ],
        ])
    }

    private static func firstRequestedSchemaStringKey(in payload: [String: Any]) -> String? {
        guard let schema = payload["requested_schema"] as? [String: Any],
              let properties = schema["properties"] as? [String: Any] else {
            return nil
        }
        for (key, value) in properties {
            guard let field = value as? [String: Any] else { continue }
            if (field["type"] as? String) == "string" {
                return key
            }
        }
        return properties.keys.sorted().first
    }

    private static func prettyJSONString(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func jsonString(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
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
        if toolName == "ExitPlanMode" { return "question" }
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

    private static func shouldEmit(eventName: String, kind: String, hasNotificationBody: Bool) -> Bool {
        if eventName == "Stop" {
            return kind == "question" || (kind == "stopped" && hasNotificationBody)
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
            return kind == "stopped" ? "\(name) replied" : "\(name) is waiting"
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
