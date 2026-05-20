import Foundation

final class AgentHookBridge: @unchecked Sendable {
    static let shared = AgentHookBridge()

    let supportURL: URL
    let inboxURL: URL
    let wrapperDirectoryURL: URL
    let stateURL: URL

    private let lock = NSLock()
    private var prepared = false

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        supportURL = base
            .appendingPathComponent("Cormac", isDirectory: true)
            .appendingPathComponent("AgentHooks", isDirectory: true)
        inboxURL = supportURL.appendingPathComponent("inbox", isDirectory: true)
        wrapperDirectoryURL = supportURL.appendingPathComponent("bin", isDirectory: true)
        stateURL = supportURL.appendingPathComponent("state.json")
    }

    var environmentVariables: [String: String] {
        synchronizeEnabledState()
        var env = CormacControlBridge.shared.environmentVariables

        var pathPrefixes: [String] = []
        if CormacControlBridge.shared.helperURL != nil {
            pathPrefixes.append(CormacControlBridge.shared.wrapperDirectoryURL.path)
        }

        if AppPreferences.cliAgentNotificationHooksEnabled() {
            prepareIfNeeded()

            env["CORMAC_AGENT_HOOK_INBOX"] = inboxURL.path
            env["CORMAC_AGENT_WRAPPER_DIR"] = wrapperDirectoryURL.path
            env["CORMAC_AGENT_NOTIFICATION_HOOKS_ENABLED"] = "1"
            if let helperURL {
                env["CORMAC_AGENT_HOOK_HELPER"] = helperURL.path
                pathPrefixes.append(wrapperDirectoryURL.path)
            }
        }

        if !pathPrefixes.isEmpty {
            let currentPath = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            env["PATH"] = Self.pathByPrepending(pathPrefixes, to: currentPath)
        }

        return env
    }

    func synchronizeEnabledState() {
        let enabled = AppPreferences.cliAgentNotificationHooksEnabled()
        let autoInstall = AppPreferences.cliAgentNotificationHooksAutoInstall()
        do {
            try FileManager.default.createDirectory(at: supportURL, withIntermediateDirectories: true)
            let payload: [String: Any] = [
                "cliAgentNotificationHooksEnabled": enabled,
                "cliAgentNotificationHooksAutoInstall": autoInstall,
            ]
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: stateURL, options: .atomic)
        } catch {}
    }

    /// Install the Claude/Codex hook entries directly via the helper.
    /// Idempotent — the helper's upsert collapses repeats. Called on app
    /// launch and whenever a relevant preference flips on, so we don't
    /// depend on the wrapper trampoline (PATH order, shell aliases,
    /// `path_helper` rewriting `$PATH`) to wire things up. Gated on
    /// BOTH the master enable toggle and the auto-install opt-in —
    /// modifying user-global config is invasive enough that the user
    /// has to explicitly opt in.
    func installEnabledHooks() {
        guard AppPreferences.cliAgentNotificationHooksEnabled() else { return }
        guard AppPreferences.cliAgentNotificationHooksAutoInstall() else { return }
        guard let helperURL else { return }
        synchronizeEnabledState()
        for agent in ["claude", "codex"] {
            let process = Process()
            process.executableURL = helperURL
            process.arguments = ["--install", agent]
            do {
                try process.run()
                process.waitUntilExit()
            } catch {}
        }
    }

    func handleEnabledPreferenceChange() {
        synchronizeEnabledState()
        if AppPreferences.cliAgentNotificationHooksEnabled() {
            installEnabledHooks()
        } else {
            removeInstalledHooks()
        }
    }

    /// React to the auto-install opt-in flipping. Turning it on installs
    /// the hooks immediately (assuming the master toggle is also on).
    /// Turning it off uninstalls them — keeping the user's global config
    /// clean if they decide they don't want Cormac touching it anymore.
    func handleAutoInstallPreferenceChange() {
        synchronizeEnabledState()
        if AppPreferences.cliAgentNotificationHooksAutoInstall() {
            installEnabledHooks()
        } else {
            removeInstalledHooks()
        }
    }

    func environmentVariables(
        workspaceID: Workspace.ID?,
        entryID: WorkspaceEntry.ID?,
        paneID: PaneID?,
        terminalRole: String
    ) -> [String: String] {
        var env = environmentVariables
        if let workspaceID { env["CORMAC_WORKSPACE_ID"] = workspaceID.uuidString }
        if let entryID { env["CORMAC_ENTRY_ID"] = entryID.uuidString }
        if let paneID { env["CORMAC_PANE_ID"] = paneID.uuidString }
        env["CORMAC_TERMINAL_ROLE"] = terminalRole
        return env
    }

    private var helperURL: URL? {
        guard let executableDir = Bundle.main.executableURL?.deletingLastPathComponent() else { return nil }
        let candidate = executableDir.appendingPathComponent("CormacAgentHook")
        guard FileManager.default.isExecutableFile(atPath: candidate.path) else { return nil }
        return candidate
    }

    private func prepareIfNeeded() {
        lock.lock()
        defer { lock.unlock() }
        guard !prepared else { return }
        prepared = true

        do {
            try FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: wrapperDirectoryURL, withIntermediateDirectories: true)
            try writeWrapper(named: "claude")
            try writeWrapper(named: "codex")
        } catch {
            // Hook support is opportunistic; terminals should still open
            // normally if the helper path cannot be prepared.
        }
    }

    private func removeInstalledHooks() {
        guard let helperURL else { return }
        for agent in ["claude", "codex"] {
            let process = Process()
            process.executableURL = helperURL
            process.arguments = ["--uninstall", agent]
            do {
                try process.run()
                process.waitUntilExit()
            } catch {}
        }
    }

    private func writeWrapper(named commandName: String) throws {
        let url = wrapperDirectoryURL.appendingPathComponent(commandName)
        let script = """
        #!/bin/sh
        agent="$(basename "$0")"
        helper="${CORMAC_AGENT_HOOK_HELPER:-}"
        wrapper_dir="${CORMAC_AGENT_WRAPPER_DIR:-}"

        if [ -n "$helper" ] && [ -x "$helper" ]; then
          "$helper" --install "$agent" >/dev/null 2>&1 || true
        fi

        clean_path=""
        old_ifs=$IFS
        IFS=:
        for part in $PATH; do
          if [ -n "$wrapper_dir" ] && [ "$part" = "$wrapper_dir" ]; then
            continue
          fi
          if [ -z "$clean_path" ]; then
            clean_path=$part
          else
            clean_path=$clean_path:$part
          fi
        done
        IFS=$old_ifs
        PATH=$clean_path

        real_command=$(command -v "$agent" 2>/dev/null || true)
        if [ -z "$real_command" ]; then
          echo "$agent: real command not found outside Cormac wrapper path" >&2
          exit 127
        fi

        exec "$real_command" "$@"
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: url.path
        )
    }

    private static func pathByPrepending(_ prefixes: [String], to path: String) -> String {
        var parts: [String] = []
        for prefix in prefixes where !prefix.isEmpty && !parts.contains(prefix) {
            parts.append(prefix)
        }
        for rawPart in path.split(separator: ":").map(String.init) where !rawPart.isEmpty && !parts.contains(rawPart) {
            parts.append(rawPart)
        }
        return parts.joined(separator: ":")
    }
}

final class CormacControlBridge: @unchecked Sendable {
    static let shared = CormacControlBridge()

    private struct ToolSkillInstallTarget {
        let name: String
        let configDirectoryURL: URL
        let skillURL: URL
    }

    let supportURL: URL
    let inboxURL: URL
    let responseURL: URL
    let wrapperDirectoryURL: URL
    private let toolSkillInstallTargets: [ToolSkillInstallTarget]

    private let lock = NSLock()
    private var prepared = false

    private init() {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        supportURL = base
            .appendingPathComponent("Cormac", isDirectory: true)
            .appendingPathComponent("AgentTools", isDirectory: true)
        inboxURL = supportURL.appendingPathComponent("inbox", isDirectory: true)
        responseURL = supportURL.appendingPathComponent("responses", isDirectory: true)
        wrapperDirectoryURL = supportURL.appendingPathComponent("bin", isDirectory: true)

        let claudeDirectoryURL = homeURL.appendingPathComponent(".claude", isDirectory: true)
        let codexDirectoryURL = homeURL.appendingPathComponent(".codex", isDirectory: true)
        let openCodeDirectoryURL = homeURL
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("opencode", isDirectory: true)
        toolSkillInstallTargets = [
            Self.toolSkillTarget(name: "Claude Code", configDirectoryURL: claudeDirectoryURL),
            Self.toolSkillTarget(name: "Codex", configDirectoryURL: codexDirectoryURL),
            Self.toolSkillTarget(name: "OpenCode", configDirectoryURL: openCodeDirectoryURL),
        ]
    }

    var environmentVariables: [String: String] {
        prepareIfNeeded()
        var env: [String: String] = [
            "CORMAC_CONTROL_INBOX": inboxURL.path,
            "CORMAC_CONTROL_RESPONSE_DIR": responseURL.path,
            "CORMAC_CONTROL_BIN": wrapperDirectoryURL.path,
        ]
        if let helperURL {
            env["CORMAC_CONTROL_HELPER"] = helperURL.path
        }
        return env
    }

    var helperURL: URL? {
        guard let executableDir = Bundle.main.executableURL?.deletingLastPathComponent() else { return nil }
        let candidate = executableDir.appendingPathComponent("CormacAgentHook")
        guard FileManager.default.isExecutableFile(atPath: candidate.path) else { return nil }
        return candidate
    }

    func prepareIfNeeded() {
        lock.lock()
        defer { lock.unlock() }
        guard !prepared else { return }
        prepared = true

        do {
            try FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: responseURL, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: wrapperDirectoryURL, withIntermediateDirectories: true)
            try writeCormacWrapper()
            try writeBrowserWrapper()
            try writeEditorWrapper()
            try writeActionWrapper()
            try writeToolSkillsIfAllowed()
        } catch {
            // Control tools are opportunistic; terminals should still open
            // normally if the helper wrapper cannot be prepared.
        }
    }

    func handleToolSkillPreferenceChange() {
        guard AppPreferences.agentBrowserSkillAutoInstall() else { return }
        do {
            try writeToolSkillsToExistingAgentDirectories()
        } catch {}
    }

    private func writeCormacWrapper() throws {
        let url = wrapperDirectoryURL.appendingPathComponent("cormac")
        let helper = helperURL?.path ?? ""
        let script = """
        #!/bin/sh
        helper="${CORMAC_CONTROL_HELPER:-\(helper)}"
        if [ -z "$helper" ] || [ ! -x "$helper" ]; then
          echo "cormac: CormacAgentHook helper not found" >&2
          exit 127
        fi
        exec "$helper" --control cormac "$@"
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: url.path
        )
    }

    private func writeBrowserWrapper() throws {
        let url = wrapperDirectoryURL.appendingPathComponent("cormac-browser")
        let helper = helperURL?.path ?? ""
        let script = """
        #!/bin/sh
        helper="${CORMAC_CONTROL_HELPER:-\(helper)}"
        if [ -z "$helper" ] || [ ! -x "$helper" ]; then
          echo "cormac-browser: CormacAgentHook helper not found" >&2
          exit 127
        fi
        exec "$helper" --control cormac browser "$@"
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: url.path
        )
    }

    private func writeEditorWrapper() throws {
        let url = wrapperDirectoryURL.appendingPathComponent("cedit")
        let helper = helperURL?.path ?? ""
        let script = """
        #!/bin/sh
        helper="${CORMAC_CONTROL_HELPER:-\(helper)}"
        if [ -z "$helper" ] || [ ! -x "$helper" ]; then
          echo "cedit: CormacAgentHook helper not found" >&2
          exit 127
        fi
        exec "$helper" --control cormac edit "$@"
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: url.path
        )
    }

    private func writeActionWrapper() throws {
        let url = wrapperDirectoryURL.appendingPathComponent("cormac-action")
        let helper = helperURL?.path ?? ""
        let script = """
        #!/bin/sh
        helper="${CORMAC_CONTROL_HELPER:-\(helper)}"
        if [ -z "$helper" ] || [ ! -x "$helper" ]; then
          echo "cormac-action: CormacAgentHook helper not found" >&2
          exit 127
        fi
        exec "$helper" --control cormac "$@"
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: url.path
        )
    }

    private static func toolSkillTarget(name: String, configDirectoryURL: URL) -> ToolSkillInstallTarget {
        let skillURL = configDirectoryURL
            .appendingPathComponent("skills", isDirectory: true)
            .appendingPathComponent("cormac", isDirectory: true)
            .appendingPathComponent("SKILL.md")
        return ToolSkillInstallTarget(name: name, configDirectoryURL: configDirectoryURL, skillURL: skillURL)
    }

    private func writeToolSkillsIfAllowed() throws {
        guard AppPreferences.agentBrowserSkillAutoInstall() else { return }
        try writeToolSkillsToExistingAgentDirectories()
    }

    private func writeToolSkillsToExistingAgentDirectories() throws {
        for target in toolSkillInstallTargets where directoryExists(at: target.configDirectoryURL) {
            try writeToolSkill(to: target)
        }
    }

    private func writeToolSkill(to target: ToolSkillInstallTarget) throws {
        let text = """
        ---
        name: cormac
        description: Remote-control Cormac. Use when the user asks to control Cormac, open websites or files in Cormac, create/focus/close Cormac cards or workspaces, use browser cards, or send text into Cormac.
        allowed-tools: Bash(cormac *), Bash(cedit *)
        ---

        # Cormac Remote Control

        `cormac` is a shell command available in Cormac-launched terminal sessions. It may not appear as a native \(target.name) tool. Use shell execution to run it.

        Before the first use in a session, check that it is available:

        ```bash
        command -v cormac
        ```

        If it is missing, tell the user to open a new Cormac terminal or coding-agent card so the Cormac environment is refreshed.

        ## Common Commands

        ```bash
        cormac new_workspace
        cormac new_web_card --url https://slashdot.org
        cormac browser state
        cormac browser navigate https://example.com
        cormac browser click 3
        cormac browser input 5 "text"
        cormac terminal_insert_text --text "ls -la"
        cormac settings_set --key terminal_font_size --value 14
        cedit Sources/App.swift
        ```

        The command prints JSON. Inspect `ok`, `error`, and `result`. Report failures plainly instead of claiming the command is not a tool.
        """
        try FileManager.default.createDirectory(at: target.skillURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: target.skillURL, atomically: true, encoding: .utf8)
    }

    private func directoryExists(at url: URL) -> Bool {
        var isDirectory = ObjCBool(false)
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
