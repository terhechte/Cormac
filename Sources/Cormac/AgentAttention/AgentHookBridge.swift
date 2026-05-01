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
        guard AppPreferences.cliAgentNotificationHooksEnabled() else {
            return [:]
        }
        prepareIfNeeded()

        var env: [String: String] = [
            "CORMAC_AGENT_HOOK_INBOX": inboxURL.path,
            "CORMAC_AGENT_WRAPPER_DIR": wrapperDirectoryURL.path,
            "CORMAC_AGENT_NOTIFICATION_HOOKS_ENABLED": "1",
        ]
        if let helperURL {
            env["CORMAC_AGENT_HOOK_HELPER"] = helperURL.path
        }

        if helperURL != nil {
            let currentPath = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            if currentPath.split(separator: ":").first == Substring(wrapperDirectoryURL.path) {
                env["PATH"] = currentPath
            } else {
                env["PATH"] = "\(wrapperDirectoryURL.path):\(currentPath)"
            }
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
}
