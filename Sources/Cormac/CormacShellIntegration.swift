import Foundation

/// Computes the env vars (and, for bash, the launch command) Cormac
/// passes to every Ghostty surface so that the user's shell sets the
/// terminal title to the currently-running command. The heavy lifting is
/// done by Ghostty's bundled shell integration scripts (under
/// `Resources/ghostty/shell-integration`); we just tell the shell where
/// to find them.
///
/// Per-shell strategies mirror Ghostty's own upstream injection:
///
/// - **zsh** (macOS default): set `ZDOTDIR` to our `shell-integration/zsh`
///   directory, which ships a `.zshenv` that chain-sources the user's
///   own `~/.zshenv` and then autoloads `ghostty-integration`. The
///   integration installs `preexec`/`precmd` hooks that emit OSC 2 with
///   the current command when `GHOSTTY_SHELL_FEATURES` contains `title`.
///
/// - **bash**: launch bash with `--posix`, which forces it to source
///   `$ENV` instead of the usual rc files. We point `ENV` at
///   `bash/ghostty.bash` and flip `GHOSTTY_BASH_INJECT=1`; the script
///   detects the flag, turns `--posix` off, and manually re-plays the
///   normal bash startup sequence (sources `/etc/profile`, `~/.bashrc`,
///   etc.) before installing its own hooks.
///
/// - **fish**: prepend our `shell-integration` path to `XDG_DATA_DIRS`.
///   Fish auto-loads `$XDG_DATA_DIRS/fish/vendor_conf.d/*.fish`, so the
///   bundled `ghostty_shell_integration.fish` kicks in with no other
///   setup. We also expose `GHOSTTY_SHELL_INTEGRATION_XDG_DIR` so fish
///   can remove its own entry once initialization is done.
///
/// Anything else (elvish, nushell, tcsh, custom shells) falls through
/// untouched — we still set the feature flags and resources-dir so the
/// user can opt in manually via their own rc.
final class CormacShellIntegration: @unchecked Sendable {
    static let shared = CormacShellIntegration()

    /// Absolute path to `<bundle-or-dev>/ghostty/shell-integration`.
    /// `nil` if we can't find it (running under `swift run` without the
    /// bundle); in that case we set the feature flags but skip the
    /// shell-specific injection so nothing breaks.
    let shellIntegrationDir: URL?

    /// Absolute path to `<bundle-or-dev>/ghostty`, exported as
    /// `GHOSTTY_RESOURCES_DIR`. Ghostty's own scripts reference it, as
    /// do many user `.zshrc` snippets.
    let resourcesDir: URL?

    /// Env vars to merge into every fresh surface's spawn environment.
    /// Recomputed once, memoized here.
    let environmentVariables: [String: String]

    /// Launch command to use when the caller hasn't set one. Non-nil
    /// only for bash, which requires the `--posix` flag so our `ENV`
    /// injection takes effect. Callers that set their own `command`
    /// (e.g. "run `vim foo.txt`") are left alone.
    let shellCommandOverride: String?

    private init() {
        let resources = Self.locateGhosttyResourcesDir()
        self.resourcesDir = resources
        self.shellIntegrationDir = resources?.appendingPathComponent("shell-integration")

        let (env, command) = Self.computeInjection(resourcesDir: resources)
        self.environmentVariables = env
        self.shellCommandOverride = command
    }

    private static func locateGhosttyResourcesDir() -> URL? {
        // 1. Bundled app: Contents/Resources/ghostty
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("ghostty"),
           FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }
        // 2. Dev fallback: <repo-root>/Vendor/ghostty/zig-out/share/ghostty,
        //    walking up from the executable. Handy for `swift run`.
        var cursor = Bundle.main.executableURL?.deletingLastPathComponent()
        for _ in 0..<6 {
            guard let current = cursor else { break }
            let candidate = current.appendingPathComponent(
                "Vendor/ghostty/zig-out/share/ghostty",
                isDirectory: true
            )
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            cursor = current.deletingLastPathComponent()
        }
        return nil
    }

    private static func computeInjection(
        resourcesDir: URL?
    ) -> (env: [String: String], command: String?) {
        var env: [String: String] = [:]
        // Feature flags are benign to set even without a resources dir —
        // the integration scripts only consume them when loaded.
        env["GHOSTTY_SHELL_FEATURES"] = "title,cursor"
        if let resourcesDir {
            env["GHOSTTY_RESOURCES_DIR"] = resourcesDir.path
        }

        guard let resourcesDir else { return (env, nil) }
        let integrationDir = resourcesDir.appendingPathComponent("shell-integration")
        guard FileManager.default.fileExists(atPath: integrationDir.path) else {
            return (env, nil)
        }

        let shellPath = Self.detectLoginShell()
        let shellName = (shellPath as NSString?)?.lastPathComponent.lowercased()
        var command: String? = nil

        switch shellName {
        case "zsh":
            applyZshInjection(integrationDir: integrationDir, into: &env)
        case "bash":
            command = applyBashInjection(
                shellPath: shellPath,
                integrationDir: integrationDir,
                into: &env
            )
        case "fish":
            applyFishInjection(integrationDir: integrationDir, into: &env)
        default:
            break
        }

        return (env, command)
    }

    // MARK: - zsh

    private static func applyZshInjection(
        integrationDir: URL,
        into env: inout [String: String]
    ) {
        let zshDir = integrationDir.appendingPathComponent("zsh")
        guard FileManager.default.fileExists(atPath: zshDir.path) else { return }
        // Preserve the user's existing ZDOTDIR so the bundled `.zshenv`
        // can chain-source it.
        if let existing = ProcessInfo.processInfo.environment["ZDOTDIR"], !existing.isEmpty {
            env["GHOSTTY_ZSH_ZDOTDIR"] = existing
        }
        env["ZDOTDIR"] = zshDir.path
    }

    // MARK: - bash

    /// Returns the command string Cormac should hand to Ghostty when
    /// launching bash with our integration — e.g. `"/bin/bash --posix"`.
    /// Returns `nil` if we can't find `bash/ghostty.bash` in the
    /// bundled resources; callers then fall back to the default shell
    /// with no integration.
    private static func applyBashInjection(
        shellPath: String?,
        integrationDir: URL,
        into env: inout [String: String]
    ) -> String? {
        let script = integrationDir
            .appendingPathComponent("bash")
            .appendingPathComponent("ghostty.bash")
        guard FileManager.default.fileExists(atPath: script.path) else { return nil }

        // Preserve an existing ENV (some users set it for POSIX shells).
        // `ghostty.bash` restores it after re-entering its shell startup.
        if let existingEnv = ProcessInfo.processInfo.environment["ENV"], !existingEnv.isEmpty {
            env["GHOSTTY_BASH_ENV"] = existingEnv
        }
        env["ENV"] = script.path
        env["GHOSTTY_BASH_INJECT"] = "1"

        // Bash in `--posix` mode defaults HISTFILE to `~/.sh_history`.
        // Ghostty's script toggles POSIX off right away, but HISTFILE
        // is captured at launch, so pre-seed the expected bash default
        // unless the user already set their own.
        if ProcessInfo.processInfo.environment["HISTFILE"] == nil {
            let home = NSHomeDirectory()
            env["HISTFILE"] = (home as NSString).appendingPathComponent(".bash_history")
            env["GHOSTTY_BASH_UNEXPORT_HISTFILE"] = "1"
        }

        // Build the launch command. We need an absolute bash path so
        // Ghostty doesn't go search `$PATH` and pick a different bash.
        let resolvedShell: String
        if let shellPath, !shellPath.isEmpty {
            resolvedShell = shellPath
        } else {
            resolvedShell = "/bin/bash"
        }
        return "\(resolvedShell) --posix"
    }

    // MARK: - fish

    private static func applyFishInjection(
        integrationDir: URL,
        into env: inout [String: String]
    ) {
        // Fish auto-loads `$XDG_DATA_DIRS/fish/vendor_conf.d/*.fish` on
        // every startup, so the only thing we have to do is prepend
        // the integration path.
        env["GHOSTTY_SHELL_INTEGRATION_XDG_DIR"] = integrationDir.path

        let existing = ProcessInfo.processInfo.environment["XDG_DATA_DIRS"] ?? "/usr/local/share:/usr/share"
        // If the integration dir is already first, don't duplicate it —
        // matters when a child shell inherits the env from a parent
        // Cormac surface.
        if existing.split(separator: ":").first == Substring(integrationDir.path) {
            env["XDG_DATA_DIRS"] = existing
        } else {
            env["XDG_DATA_DIRS"] = "\(integrationDir.path):\(existing)"
        }
    }

    // MARK: - Shell detection

    private static func detectLoginShell() -> String? {
        if let shell = ProcessInfo.processInfo.environment["SHELL"], !shell.isEmpty {
            return shell
        }
        guard let pw = getpwuid(getuid()), let shellCString = pw.pointee.pw_shell else {
            return nil
        }
        return String(cString: shellCString)
    }
}
