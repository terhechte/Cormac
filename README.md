# Cormac

`Cormac` is a Swift package AppKit terminal host that embeds `libghostty` via a locally built `GhosttyKit.xcframework`.

## Project Layout

- `Vendor/ghostty`: source checkout of [ghostty-org/ghostty](https://github.com/ghostty-org/ghostty)
- `Vendor/ghostty/macos/GhosttyKit.xcframework`: native macOS Ghostty binary built from that source
- `Sources/Cormac`: the minimal AppKit host application
- `Sources/CormacACP`: Agent Client Protocol card support
- `Sources/CormacAgentHook`: helper used by terminal-agent notification hooks
- `Scripts/build-ghosttykit.sh`: helper to rebuild the local Ghostty xcframework
- `Scripts/make-app-bundle.sh`: packages the SwiftPM executable as `Build/Cormac.app` with Ghostty resources

## Build

After cloning, fetch the vendored Ghostty source (tracked as a git submodule):

```bash
git submodule update --init --recursive
```

If you forgot `--recurse-submodules` on the original clone, the command above populates `Vendor/ghostty` in place.

1. Build `GhosttyKit.xcframework`:

```bash
./Scripts/build-ghosttykit.sh
```

2. Build or run the app package:

```bash
swift build
SHELL=fish swift run Cormac
```

3. Create a macOS app bundle with Ghostty resources:

```bash
./Scripts/make-app-bundle.sh
open Build/Cormac.app
```

Running the bundled app gives Ghostty access to its `terminfo` database and shell-integration resources. The package intentionally starts as a single-window, single-surface terminal so it stays small and easy to customize. The host runtime and surface view live in `Sources/Cormac/GhosttyRuntime.swift` and `Sources/Cormac/GhosttySurfaceView.swift`.

## Agent Integration

Cormac supports two different ways to work with AI coding agents.

### Terminal Agent Hooks

Terminal cards can run any CLI tool, but Cormac's notification hook integration is currently implemented for `claude` and `codex` when they are launched by command name from a Cormac terminal. Enable it in `Settings > Agent Alerts > Enable CLI notification hooks`, then open a new terminal card and run:

```bash
claude
codex
```

New terminal cards get Cormac-specific environment variables and wrapper directories prepended to `PATH`. The agent wrapper installs Cormac hooks into the agent's normal config, then launches the real CLI outside the wrapper path. Existing terminal cards keep their old environment, so open a fresh terminal after changing the setting.

Cormac also installs `cormac` and `cedit` wrappers inside Cormac's Application Support directory and exposes them to new terminal/ACP agent sessions through their environment. The commands are shell executables, so agents should invoke them through Bash:

```bash
cormac browser open https://slashdot.org
cormac browser state
cormac new_web_card --url https://example.com
cormac terminal_insert_text --text "ls -la"
cedit Sources/App.swift
```

`cormac-browser` and `cormac-action` remain available as legacy aliases. ACP coding-agent cards receive this environment directly and do not require personal skill files. Terminal-launched CLI agents can optionally discover the command through `cormac` skills; that write is disabled by default and must be enabled in `Settings > Agent Alerts > Cormac Tool Discovery`. When enabled, Cormac writes only under agent config directories that already exist: `~/.claude/skills/cormac/SKILL.md`, `~/.codex/skills/cormac/SKILL.md`, and `~/.config/opencode/skills/cormac/SKILL.md`.

The helper can surface permission prompts, questions, idle/replied events, denied requests, and stop events as notifications and in-app attention highlights. By default Cormac uses macOS banners; enable `Settings > Agent Alerts > Use Cormac floating notifications instead of macOS banners` to show Cormac's own floating windows for both terminal hooks and ACP cards. Informational floating notifications offer `OK` to dismiss or `Open` to bring Cormac forward, select the originating workspace/card/pane, and scroll the card strip to it. Use `Settings > Agent Alerts > Show Test Prompt` to verify the floating prompt UI.

Current limits:

- Only `claude` and `codex` have built-in wrappers.
- Running an agent through an absolute path, alias, script, `npx`, or another wrapper can bypass Cormac's wrapper.
- Other CLI agents still run normally, but they will not produce Cormac agent notifications until Cormac has hook support for them.

### ACP Coding Agent Cards

ACP cards run agents through the Agent Client Protocol instead of a terminal shell.

1. Open `Settings > Coding Agents`.
2. Click `Refresh Registry` to install from the ACP registry, or `Add Existing...` to point at an ACP executable.
3. Create a card with `File > New Coding Agent...` or the command palette entry `New Coding Agent...`.
4. Pick the configured client.

The card launches the ACP client over stdio, creates or loads an ACP session, and renders the transcript natively. Permission requests appear both inside the card and through Cormac's agent attention system. Agent replies can produce a notification/highlight when the turn completes, using either macOS banners or Cormac floating notifications depending on the Agent Alerts delivery setting.

## Vim Bindings

Vim bindings are optional. Enable them in `Settings > General > Enable Vim bindings for non-terminal cards`. Terminal cards are never intercepted.

Use `Ctrl+;` to toggle between Insert and Normal mode. In Insert mode, keys pass through to the active card. In Normal mode:

- Common navigation: `j` / `k` / `h` / `l` move or scroll; counts work, such as `5j`.
- Boundaries: `gg` jumps to the top, `G` to the bottom, `0` to the left/start, and `$` to the right/end.
- Paging: `d` pages down on navigable cards, and `u` pages up.
- Activation/input: `Enter` activates the current item, `i` returns to Insert mode, and `o` focuses a card's primary input when it has one.
- Visual/copy: `v` enters Visual mode on cards that support selection, and `y` copies the selected content.

Card-specific bindings:

- Browser: Vimperator-style `H` / `L` go back/forward, `r` reloads, and `o` focuses the address bar.
- Git Diff: Vimagit-style `j` / `k` moves the current file/hunk/line selection, `s` stages, `S` stashes, `x` or `d` discards with confirmation, `c` comments, `y` copies the prompt summary, and `r` refreshes.
- File List: `h` goes up a directory, `l` or `Enter` opens the selected item, Visual mode selects multiple rows, and `y` copies selected paths.
- Image/PDF: navigation scrolls or changes pages; `Enter` resets zoom.
- Coding Agent: navigation scrolls the transcript; `o` or `Enter` focuses the composer.
