import Darwin
import Foundation

@main
struct CormacAgentHook {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if let controlIndex = args.firstIndex(of: "--control") {
            let kind = args.indices.contains(controlIndex + 1) ? args[controlIndex + 1] : ""
            let controlArgs = Array(args.dropFirst(controlIndex + 2))
            runControl(kind: kind, args: controlArgs)
            return
        }
        if URL(fileURLWithPath: CommandLine.arguments.first ?? "").lastPathComponent == "cormac-browser" {
            runControl(kind: "browser", args: args)
            return
        }
        if URL(fileURLWithPath: CommandLine.arguments.first ?? "").lastPathComponent == "cormac" {
            runControl(kind: "cormac", args: args)
            return
        }
        if URL(fileURLWithPath: CommandLine.arguments.first ?? "").lastPathComponent == "cedit" {
            runControl(kind: "editor", args: args)
            return
        }
        if URL(fileURLWithPath: CommandLine.arguments.first ?? "").lastPathComponent == "cormac-action" {
            runControl(kind: "action", args: args)
            return
        }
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

    private struct ParsedControlArgs {
        var options: [String: String] = [:]
        var positionals: [String] = []
    }

    private static func runControl(kind: String, args: [String]) {
        if kind == "cormac" {
            runCormacControl(args: args)
            return
        }
        if kind == "editor" {
            runEditorControl(args: args)
            return
        }
        if kind == "action" {
            runActionControl(args: args)
            return
        }

        guard kind == "browser" else {
            printControlFailure("Unsupported Cormac control kind: \(kind)")
            exit(2)
        }

        guard let rawCommand = args.first else {
            print(browserControlHelp)
            return
        }

        if ["help", "--help", "-h"].contains(rawCommand) {
            print(browserControlHelp)
            return
        }
        let command = normalizedControlCommand(rawCommand)

        let parsed = parseControlArgs(Array(args.dropFirst()))
        let timeout = parsed.options["timeout"].flatMap(Double.init) ?? 30

        if handleLocalBrowserCommand(command: command, parsed: parsed) {
            return
        }

        sendControlRequest(
            kind: "browser",
            command: command,
            arguments: browserArguments(command: command, parsed: parsed),
            parsed: parsed,
            timeout: timeout
        )
    }

    private static func runCormacControl(args: [String]) {
        guard let rawFirst = args.first else {
            print(cormacControlHelp)
            return
        }
        if ["help", "--help", "-h"].contains(rawFirst) {
            print(cormacControlHelp)
            return
        }

        let first = normalizedControlCommand(rawFirst)
        switch first {
        case "browser", "web":
            runControl(kind: "browser", args: Array(args.dropFirst()))
        case "edit", "editor", "open_file":
            runEditorControl(args: Array(args.dropFirst()))
        case "action":
            runActionControl(args: Array(args.dropFirst()))
        default:
            runActionControl(args: args)
        }
    }

    private static func runActionControl(args: [String]) {
        guard let rawAction = args.first else {
            print(actionControlHelp)
            return
        }
        if ["help", "--help", "-h"].contains(rawAction) {
            print(actionControlHelp)
            return
        }

        let action = normalizedControlCommand(rawAction)
        let parsed = parseControlArgs(Array(args.dropFirst()))
        let timeout = parsed.options["timeout"].flatMap(Double.init) ?? 30
        sendControlRequest(
            kind: "action",
            command: action,
            arguments: actionArguments(action: action, parsed: parsed),
            parsed: parsed,
            timeout: timeout
        )
    }

    private static func runEditorControl(args: [String]) {
        guard let rawFirst = args.first else {
            print(editorControlHelp)
            return
        }
        if ["help", "--help", "-h"].contains(rawFirst) {
            print(editorControlHelp)
            return
        }

        let firstCommand = normalizedControlCommand(rawFirst)
        let command: String
        let controlArgs: [String]
        if ["open", "edit"].contains(firstCommand) {
            command = firstCommand
            controlArgs = Array(args.dropFirst())
        } else {
            command = "open"
            controlArgs = args
        }

        let parsed = parseControlArgs(controlArgs)
        let timeout = parsed.options["timeout"].flatMap(Double.init) ?? 30
        let arguments = editorArguments(command: command, parsed: parsed)
        sendControlRequest(
            kind: "editor",
            command: command,
            arguments: arguments,
            parsed: parsed,
            timeout: timeout
        )
    }

    private static func sendControlRequest(
        kind: String,
        command: String,
        arguments: [String: String],
        parsed: ParsedControlArgs,
        timeout: Double
    ) {
        var arguments = arguments
        for key in ["workspace-id", "workspace_id", "entry-id", "entry_id", "pane-id", "pane_id"] {
            if let value = parsed.options[key] {
                arguments[key] = value
            }
        }

        let eventID = UUID().uuidString
        let responseURL = controlResponseURL(for: eventID)
        let request = compactDictionary([
            "id": eventID,
            "kind": kind,
            "command": command,
            "arguments": arguments,
            "workspaceID": parsed.options["workspace-id"] ?? parsed.options["workspace_id"] ?? ProcessInfo.processInfo.environment["CORMAC_WORKSPACE_ID"],
            "entryID": parsed.options["entry-id"] ?? parsed.options["entry_id"] ?? ProcessInfo.processInfo.environment["CORMAC_ENTRY_ID"],
            "paneID": parsed.options["pane-id"] ?? parsed.options["pane_id"] ?? ProcessInfo.processInfo.environment["CORMAC_PANE_ID"],
            "cwd": ProcessInfo.processInfo.environment["PWD"],
            "responseFilePath": responseURL.path,
            "createdAt": ISO8601DateFormatter().string(from: Date()),
        ])

        do {
            let inboxURL = controlInboxURL()
            try FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: responseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let tempURL = inboxURL.appendingPathComponent(".\(eventID).tmp")
            let finalURL = inboxURL.appendingPathComponent("\(eventID).json")
            let encoded = try JSONSerialization.data(withJSONObject: request, options: [.prettyPrinted, .sortedKeys])
            try encoded.write(to: tempURL, options: .atomic)
            try FileManager.default.moveItem(at: tempURL, to: finalURL)
        } catch {
            printControlFailure("Could not send request to Cormac: \(error.localizedDescription)")
            exit(1)
        }

        guard let response = waitForResponse(at: responseURL, timeout: timeout) else {
            printControlFailure("Timed out waiting for Cormac after \(Int(timeout))s.")
            exit(1)
        }

        if let output = prettyJSONString(response) {
            print(output)
        }
        if (response["ok"] as? Bool) == false {
            exit(1)
        }
    }

    private static func handleLocalBrowserCommand(command: String, parsed: ParsedControlArgs) -> Bool {
        switch command {
        case "done":
            let message = parsed.options["message"] ?? parsed.positionals.joined(separator: " ")
            printControlSuccess(["message": message.isEmpty ? "Done" : message])
            return true
        case "read_file":
            guard let path = parsed.options["path"] ?? parsed.positionals.first else {
                printControlFailure("read_file requires a path.")
                exit(2)
            }
            do {
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                let text = try String(contentsOf: url, encoding: .utf8)
                printControlSuccess(["message": "Read file", "text": text, "value": url.path])
            } catch {
                printControlFailure(error.localizedDescription)
                exit(1)
            }
            return true
        case "write_file":
            guard let path = parsed.options["path"] ?? parsed.positionals.first else {
                printControlFailure("write_file requires a path.")
                exit(2)
            }
            let content = parsed.options["content"] ?? Array(parsed.positionals.dropFirst()).joined(separator: " ")
            do {
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try content.write(to: url, atomically: true, encoding: .utf8)
                printControlSuccess(["message": "Wrote file", "value": url.path])
            } catch {
                printControlFailure(error.localizedDescription)
                exit(1)
            }
            return true
        case "replace_file":
            guard let path = parsed.options["path"] ?? parsed.positionals.first else {
                printControlFailure("replace_file requires a path.")
                exit(2)
            }
            guard let oldText = parsed.options["old"] ?? parsed.options["old-text"] ?? parsed.options["old_text"],
                  let newText = parsed.options["new"] ?? parsed.options["new-text"] ?? parsed.options["new_text"] else {
                printControlFailure("replace_file requires --old and --new.")
                exit(2)
            }
            do {
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                var text = try String(contentsOf: url, encoding: .utf8)
                text = text.replacingOccurrences(of: oldText, with: newText)
                try text.write(to: url, atomically: true, encoding: .utf8)
                printControlSuccess(["message": "Replaced file text", "value": url.path])
            } catch {
                printControlFailure(error.localizedDescription)
                exit(1)
            }
            return true
        default:
            return false
        }
    }

    private static func browserArguments(command: String, parsed: ParsedControlArgs) -> [String: String] {
        var out = parsed.options
        switch command {
        case "open", "open_browser", "new", "new_browser", "navigate", "open_url":
            if out["url"] == nil, let first = parsed.positionals.first {
                out["url"] = first
            }
        case "search":
            if out["query"] == nil {
                out["query"] = parsed.positionals.joined(separator: " ")
            }
        case "wait":
            if out["seconds"] == nil, let first = parsed.positionals.first {
                out["seconds"] = first
            }
        case "click", "dropdown_options":
            if out["index"] == nil, let first = parsed.positionals.first {
                out["index"] = first
            }
        case "input", "type":
            if out["index"] == nil, let first = parsed.positionals.first {
                out["index"] = first
            }
            if out["text"] == nil {
                out["text"] = Array(parsed.positionals.dropFirst()).joined(separator: " ")
            }
        case "upload_file":
            if out["index"] == nil, let first = parsed.positionals.first {
                out["index"] = first
            }
            if out["path"] == nil, parsed.positionals.count > 1 {
                out["path"] = parsed.positionals[1]
            }
        case "scroll":
            if out["direction"] == nil, let first = parsed.positionals.first {
                out["direction"] = first
            }
            if out["amount"] == nil, parsed.positionals.count > 1 {
                out["amount"] = parsed.positionals[1]
            }
        case "find_text":
            if out["text"] == nil {
                out["text"] = parsed.positionals.joined(separator: " ")
            }
        case "send_keys":
            if out["keys"] == nil {
                out["keys"] = parsed.positionals.joined(separator: " ")
            }
        case "evaluate":
            if out["script"] == nil {
                if let path = out["file"] {
                    out["script"] = try? String(contentsOfFile: (path as NSString).expandingTildeInPath, encoding: .utf8)
                } else {
                    out["script"] = parsed.positionals.joined(separator: " ")
                }
            }
        case "switch", "switch_browser", "switch_tab":
            if out["target"] == nil, let first = parsed.positionals.first {
                out["target"] = first
            }
        case "extract":
            if out["selector"] == nil, let first = parsed.positionals.first {
                out["selector"] = first
            }
        case "screenshot":
            if out["path"] == nil, let first = parsed.positionals.first {
                out["path"] = first
            }
        case "select_dropdown":
            if out["index"] == nil, let first = parsed.positionals.first {
                out["index"] = first
            }
            if out["value"] == nil, parsed.positionals.count > 1 {
                out["value"] = Array(parsed.positionals.dropFirst()).joined(separator: " ")
            }
        case "done":
            if out["message"] == nil {
                out["message"] = parsed.positionals.joined(separator: " ")
            }
        default:
            break
        }
        out.removeValue(forKey: "timeout")
        return out
    }

    private static func editorArguments(command: String, parsed: ParsedControlArgs) -> [String: String] {
        var out = parsed.options
        switch command {
        case "open", "edit":
            var positionals = parsed.positionals
            if out["line"] == nil,
               let first = positionals.first,
               first.hasPrefix("+"),
               let line = Int(first.dropFirst()) {
                out["line"] = String(line)
                positionals.removeFirst()
            }
            if out["path"] == nil, let first = positionals.first {
                out["path"] = first
            }
        default:
            break
        }
        out.removeValue(forKey: "timeout")
        return out
    }

    private static func actionArguments(action: String, parsed: ParsedControlArgs) -> [String: String] {
        var out = parsed.options

        if let payloadJSON = out.removeValue(forKey: "payload-json") ?? out.removeValue(forKey: "payload_json"),
           let data = payloadJSON.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (key, value) in object {
                out[key] = stringPayloadValue(value)
            }
        }

        for (index, value) in parsed.positionals.enumerated() {
            out["arg\(index + 1)"] = value
        }
        if parsed.positionals.count > 1 {
            out["args_tail"] = parsed.positionals.dropFirst().joined(separator: " ")
        }
        if out["value"] == nil, let first = parsed.positionals.first {
            out["value"] = first
        }
        if out["text"] == nil, !parsed.positionals.isEmpty {
            out["text"] = parsed.positionals.joined(separator: " ")
        }
        if out["kind"] == nil, action == "new_card", let first = parsed.positionals.first {
            out["kind"] = first
        }
        if ["settings_set", "set_preference", "preference_set"].contains(action) {
            if out["key"] == nil, let first = parsed.positionals.first {
                out["key"] = first
            }
            if parsed.positionals.count > 1, out["value"] == parsed.positionals.first {
                out["value"] = parsed.positionals[1]
            }
        }
        out.removeValue(forKey: "timeout")
        return out
    }

    private static func stringPayloadValue(_ value: Any) -> String {
        switch value {
        case let string as String:
            return string
        case let bool as Bool:
            return bool ? "true" : "false"
        case let number as NSNumber:
            return number.stringValue
        default:
            if JSONSerialization.isValidJSONObject([value]),
               let data = try? JSONSerialization.data(withJSONObject: value),
               let string = String(data: data, encoding: .utf8) {
                return string
            }
            return String(describing: value)
        }
    }

    private static func parseControlArgs(_ args: [String]) -> ParsedControlArgs {
        var parsed = ParsedControlArgs()
        var index = 0
        while index < args.count {
            let arg = args[index]
            if arg.hasPrefix("--") {
                let key = String(arg.dropFirst(2))
                if index + 1 < args.count, !args[index + 1].hasPrefix("--") {
                    parsed.options[key] = args[index + 1]
                    index += 2
                } else {
                    parsed.options[key] = "true"
                    index += 1
                }
            } else {
                parsed.positionals.append(arg)
                index += 1
            }
        }
        return parsed
    }

    private static func normalizedControlCommand(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")
    }

    private static var browserControlHelp: String {
        """
        cormac browser: control Cormac browser cards from an agent terminal.

        Card commands:
          cormac browser open [url]                 Open a browser card next to the current card
          cormac browser close                      Close the current/nearest browser card
          cormac browser list                       List browser cards
          cormac browser switch <index|entry-id>    Focus a browser card

        Browser-use commands:
          state, search, navigate, go_back, wait, click, input, upload_file,
          scroll, find_text, send_keys, evaluate, extract, screenshot,
          dropdown_options, select_dropdown, read_file, write_file,
          replace_file, done

        Examples:
          cormac browser open https://example.com
          cormac browser state
          cormac browser click 3
          cormac browser input 5 "hello"
          cormac browser evaluate "document.title"

        Legacy alias:
          cormac-browser <command> [...]
        """
    }

    private static var editorControlHelp: String {
        """
        cormac edit: open files in Cormac's internal editor.

        Usage:
          cormac edit <path>
          cormac edit +<line> <path>
          cormac edit open <path>
          cedit <path>
          cedit +<line> <path>
          cedit open <path>

        Quick alias:
          cedit <path>

        Options:
          --line <n>       Move the editor cursor to line n
          --column <n>     Move the editor cursor to column n
          --timeout <sec>  Wait time for Cormac to respond
        """
    }

    private static var actionControlHelp: String {
        """
        cormac: run a Cormac remote action.

        Usage:
          cormac <action> [--key value ...]
          cormac action <action> [--key value ...]
          cormac browser <command> [...]
          cormac edit <path>
          cormac list

        Examples:
          cormac new_workspace
          cormac new_web_card --url https://example.com
          cormac new_card --kind terminal --position end
          cormac terminal_insert_text --text "ls -la"
          cormac browser state
          cormac settings_set --key terminal_font_size --value 14

        Options:
          --workspace-id <uuid>   Target workspace
          --entry-id <uuid>       Target card
          --pane-id <uuid>        Target pane
          --payload-json <json>   Merge a flat JSON object into the payload
          --timeout <sec>         Wait time for Cormac to respond
        """
    }

    private static var cormacControlHelp: String {
        """
        cormac: remote-control Cormac.

        Usage:
          cormac <action> [--key value ...]
          cormac action <action> [--key value ...]
          cormac browser <command> [...]
          cormac edit <path>
          cormac list

        Quick aliases:
          cedit <path>                 Open a file in Cormac's editor
          cormac-browser <command>     Legacy browser-control alias
          cormac-action <action>       Legacy action alias

        Examples:
          cormac new_workspace
          cormac new_web_card --url https://example.com
          cormac browser state
          cormac edit +42 Sources/App.swift
          cormac terminal_insert_text --text "ls -la"
        """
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
        let responseURL = responseModeBlocks(mode)
            ? supportURL()
                .appendingPathComponent("responses", isDirectory: true)
                .appendingPathComponent("\(eventID).json")
            : nil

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
        guard autoInstallEnabled() else {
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
            event: "PreToolUse",
            matcher: "AskUserQuestion|ExitPlanMode",
            agent: "claude",
            commandEvent: "PreToolUse",
            hooks: &hooks
        )
        upsertHook(
            event: "Notification",
            matcher: nil,
            agent: "claude",
            commandEvent: "Notification",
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

    /// Controls what kind of decision flow the helper participates in.
    /// `nil` means the helper doesn't block on a response file (the event
    /// is informational only — Cormac may still surface a floating window
    /// via a non-decision-bearing action). `notification` is the
    /// informational variant for Claude Code's Notification hook, where
    /// the actual permission decision happens inside Claude's TUI.
    private static func responseMode(eventName: String, kind: String, toolName: String?) -> String? {
        switch eventName {
        case "PermissionRequest":
            return "permission"
        case "Stop" where kind == "question":
            return "continuation"
        case "Notification" where kind == "permission" || kind == "question" || kind == "idle":
            return "notification"
        case "PreToolUse" where toolName == "AskUserQuestion":
            return "askUserQuestion"
        case "PreToolUse" where toolName == "ExitPlanMode":
            return "exitPlanMode"
        default:
            return nil
        }
    }

    /// Whether this response mode requires a file-based response from
    /// Cormac. Non-blocking modes (today: `notification`) still surface a
    /// Cormac action button for UX, but the helper doesn't poll for a
    /// reply — Claude's own TUI handles the decision.
    private static func responseModeBlocks(_ mode: String?) -> Bool {
        switch mode {
        case "permission", "continuation", "askUserQuestion", "exitPlanMode":
            return true
        default:
            return false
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
        case "notification":
            // Claude's TUI owns the actual decision for Notification hooks
            // (the hook output schema can't approve/deny a tool call). We
            // surface local-only actions for either clearing the prompt or
            // jumping back to the originating terminal card.
            return [
                ["id": "ok", "label": "OK", "style": "secondary"],
                ["id": "open", "label": "Open", "style": "primary"],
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
        case "continuation", "exitPlanMode":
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
        default:
            return nil
        }
    }

    private static func waitForResponse(at url: URL, timeout: TimeInterval = 600) -> [String: Any]? {
        let deadline = Date().addingTimeInterval(timeout)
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

    private static func controlInboxURL() -> URL {
        if let raw = ProcessInfo.processInfo.environment["CORMAC_CONTROL_INBOX"], !raw.isEmpty {
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        return controlSupportURL().appendingPathComponent("inbox", isDirectory: true)
    }

    private static func controlResponseURL(for id: String) -> URL {
        if let raw = ProcessInfo.processInfo.environment["CORMAC_CONTROL_RESPONSE_DIR"], !raw.isEmpty {
            return URL(fileURLWithPath: raw, isDirectory: true).appendingPathComponent("\(id).json")
        }
        return controlSupportURL()
            .appendingPathComponent("responses", isDirectory: true)
            .appendingPathComponent("\(id).json")
    }

    private static func controlSupportURL() -> URL {
        if let override = ProcessInfo.processInfo.environment["CORMAC_CONTROL_SUPPORT"],
           !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("Cormac", isDirectory: true)
            .appendingPathComponent("AgentTools", isDirectory: true)
    }

    private static func printControlSuccess(_ result: [String: Any]) {
        let payload: [String: Any] = ["ok": true, "result": result]
        print(jsonString(payload) ?? #"{"ok":true}"#)
    }

    private static func printControlFailure(_ message: String) {
        let payload: [String: Any] = ["ok": false, "error": message]
        print(jsonString(payload) ?? #"{"ok":false}"#)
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
        let originalText = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        var lines = originalText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        // Strip every existing hooks/codex_hooks assignment so we never leave
        // duplicate keys behind (legacy `codex_hooks`, or repeated `hooks`
        // lines from earlier runs). We re-add a single canonical line below.
        let featureKeyPattern = #"^\s*(codex_)?hooks\s*=.*$"#
        lines.removeAll { $0.range(of: featureKeyPattern, options: .regularExpression) != nil }

        // Ensure a single `hooks = true` under the `[features]` table.
        if let featuresIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "[features]" }) {
            lines.insert("hooks = true", at: featuresIndex + 1)
        } else {
            if !lines.isEmpty, !(lines.last?.isEmpty ?? true) { lines.append("") }
            lines.append("[features]")
            lines.append("hooks = true")
        }

        let text = lines.joined(separator: "\n")
        guard text != originalText else { return }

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

    /// Whether the user has opted in to Cormac modifying their global
    /// Claude/Codex config files. Gates the `--install` path even when
    /// the master toggle is on. Defaults to `false` if unset.
    private static func autoInstallEnabled() -> Bool {
        let stateURL = supportURL().appendingPathComponent("state.json")
        if let data = try? Data(contentsOf: stateURL),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let enabled = object["cliAgentNotificationHooksAutoInstall"] as? Bool {
            return enabled
        }
        return false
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
