# Cormac Agent Notes

Snapshot of the current Cormac codebase for future sessions. Read this first — `PLAN.md` tracks in-flight phase work, but this file is the source of truth for what's already landed.

## Project Summary

Cormac is a macOS AppKit application that hosts `libghostty` to drive terminals, wrapped in a workspace-based multiplexer UI (scrollable tiling stack of "entries", each potentially split into panes).

- Executable target: `Cormac` (Swift package, minimum macOS 13)
- Library target: `GridLinked` (AI-session indexer used by the ⌘F search)
- Library target: `CormacACP` (Agent Client Protocol cards and client settings)
- Binary target: `GhosttyKit.xcframework` (vendored at `Vendor/ghostty/macos/`)
- Main app sources: `Sources/Cormac`
- GridLinked sources: `Sources/GridLinked`

## Build / Run

Two parallel build paths sharing the same source tree and `Package.swift`. The Xcode project is the canonical path going forward (App Store, signing, SwiftUI previews); SwiftPM still builds every library and headless tooling.

### Xcode (preferred for development; required for SwiftUI previews)

```bash
./Scripts/build-ghosttykit.sh         # only when the xcframework needs rebuilding
open Cormac.xcodeproj
# build / run / preview from Xcode
```

`Cormac.xcodeproj` is committed to the repo. Edit it through the Xcode UI — there is no longer a regeneration step. The project defines two native targets:

- **Cormac** (macOS app) — sources live at `Sources/Cormac`, depends on the library products from the local `Package.swift`, links `Vendor/ghostty/macos/GhosttyKit.xcframework`. `ENABLE_DEBUG_DYLIB=YES` is set so SwiftUI previews attach to the executable.
- **CormacAgentHook** (command-line tool) — sources at `Sources/CormacAgentHook`. Built first; a Run Script phase copies + re-signs the binary into `Cormac.app/Contents/MacOS/`.

Two Run Script phases on the **Cormac** target after compile:

1. **Embed CormacAgentHook helper** — copies and re-signs the helper into `Contents/MacOS/`.
2. **Build and embed mlx.metallib** — invokes `Scripts/build-mlx-metallib.sh`, which compiles MLX's Metal kernels and drops `mlx.metallib` into `Contents/Resources/`. The script self-skips when no kernel source is newer than the existing output, so incremental builds stay fast.

### Swift Package Manager (libraries + headless)

```bash
./Scripts/build-ghosttykit.sh
swift build                           # builds the libraries + executable products
swift test                            # runs CormacAITests / CormacVimBindingsTests
./Scripts/make-app-bundle.sh          # produces Build/Cormac.app with Ghostty + mlx resources
open Build/Cormac.app
```

`make-app-bundle.sh` is the SwiftPM-side bundler; it produces an equivalent `.app` to the Xcode build (modulo signing identity). Useful for CI / no-Xcode boxes.

Link warnings about `_ImFontConfig_ImFontConfig` / `_ImGuiStyle_ImGuiStyle` are pre-existing in the vendored `libghostty-fat.a` and do not block either build.

### Project file layout

- `Cormac.xcodeproj/` — committed; edit via Xcode UI.
- `App/Cormac-Info.plist`, `App/Cormac.entitlements` — extracted from the inline plist that `make-app-bundle.sh` used to write at build time. Entitlements enable the hardened-runtime exceptions Cormac actually needs (allow-jit / allow-unsigned-executable-memory for MLX, disable-library-validation for the vendored xcframework, etc.) and intentionally leave the App Sandbox **off** — terminal multiplexing isn't compatible with the default sandbox without a privileged helper.
- `Package.swift` — defines every library target plus the `Cormac` / `CormacAgentHook` executable products. The Xcode app target uses the same `Sources/Cormac/` source tree as the SwiftPM target, so both build paths compile the same code (in different derived-data dirs).
- `Scripts/build-mlx-metallib.sh` — works from both an Xcode build phase (writes into `Cormac.app/Contents/Resources/mlx.metallib`) and SwiftPM/CLI (writes into `.build/.../mlx.metallib`). Detects the env via `BUILD_DIR`.

### Sharp edges that bit during the Xcode migration

- `GhosttyKit.xcframework` wraps a static archive (`libghostty-fat.a`). It's link-only. Embedding a `.a` as a "framework" trips codesign with `code object is not signed at all`.
- Anything dropped into `Contents/MacOS/` has to be a signed Mach-O. `mlx.metallib` lives in `Contents/Resources/` only; codesign rejects unsigned metallibs in `MacOS/`.
- `Sources/CormacAgentHook/main.swift` was renamed to `CormacAgentHook.swift`. SwiftPM is happy either way, but Xcode treats `main.swift` as having implicit top-level code and refuses to compile alongside `@main`.

## CLI Flags (UI Screenshot Harness)

`Cormac.app/Contents/MacOS/Cormac` accepts two optional flags, parsed in `Sources/Cormac/App/LaunchOptions.swift`:

- `--state <path>` — load the initial `WorkspaceStore` from the given `state.json` instead of `~/Library/Application Support/Cormac/state.json`. While this flag is set **no persistence writes are attached**, so the fixture file on disk stays byte-identical.
- `--output <path>` — 1.5 seconds after launch, capture the main window to a PNG at the given path (via `CGWindowListCreateImage`) and terminate the app. Errors go to stderr; the app still exits so `--output` is always one-shot.

Flags are independent. The common use is combining both to screenshot the UI against a known state:

```bash
Build/Cormac.app/Contents/MacOS/Cormac \
    --state  /tmp/fixture-state.json \
    --output /tmp/shot.png
```

Wiring lives in `Sources/Cormac/CormacApp.swift`:

- `CormacApp.main` parses args and threads them into `AppDelegate(options:)`.
- `AppDelegate.init` points `statePersistence` at the override path when `--state` is set and flips `shouldPersistState = false`.
- `openInitialWindow()` calls `attachPersistence(to:)` only when `shouldPersistState` is true.
- `scheduleScreenshotCapture(to:)` runs the capture + `NSApp.terminate` after a 1.5 s delay (bump if captures ever come back blank — that value is enough for a cold Ghostty render in the current code).

`WindowScreenshot.capture(_:to:)` is `@MainActor` because `NSWindow.windowNumber` is main-actor isolated. It picks `NSApp.keyWindow ?? controllers.values.first?.window`.

## Top-Level Architecture

```
CormacApp                        (main entry, parses CLI flags)
  AppDelegate                    (owns runtime, global managers, window controllers)
    GhosttyRuntime.shared        (single ghostty_app_t, surface registry)
    CormacShellIntegration.shared(spawn-env for shell title OSC 2)
    ShortcutManager              (user key bindings, menu item generation)
    CommandPaletteController     (⌘K palette — in-window overlay)
    WorkspaceSearchController    (⌘F content search — in-window overlay)
    AgentAttentionCenter.shared  (agent notifications, highlights, hook inbox)
    WorkspaceStatePersistence    (debounced state.json writes)
    [WorkspaceWindowController]  (one per window)
      WorkspaceStore             (workspaces, active id, observer list)
      WorkspaceTabBarView        (top tab strip)
      WorkspaceContentHostView   (the workspace-specific viewport)
        EntryStripView           (horizontal NSScrollView of EntryContainerViews)
          EntryContainerView     (one per WorkspaceEntry: header + SplitTreeView)
            SplitTreeView        (renders a SplitTree; one leaf = one pane)
              <WorkspaceEntryContent>
                 TerminalContent / WebViewContent / ImageContent / FileListContent / ACPAgentContent
      QuickTerminalPanel         (slide-up ⌘` drawer, per workspace, with ✕ close)
      MinimapOverlayView         (bottom hover / pinned minimap, keyboard nav)
      MaximizedEntryOverlay      (⌃Space: single-card full-viewport mode)
      WorkspaceOverlayHost       (dim-scrim container for palette/search)
```

Conceptual rules:

- **One** Ghostty runtime per app, many surfaces. Never allocate a second runtime.
- **One** window controller per window. The window can display any of its `WorkspaceStore`'s workspaces.
- **Many** entries per workspace, arranged left-to-right in a scrollable strip.
- **Many** panes per entry, arranged by a `SplitTree` (split rectangles, no tabs inside a pane).
- Content type per leaf can be terminal, web view, image, or file list — terminals are just one kind.
- Coding-agent entries are native ACP cards; terminal cards can also run CLI agents with optional notification hooks.
- **One** pane content view exists per pane; maximized mode **reparents** it rather than copying (see Maximize below).

## Ghostty Runtime Layer

Relevant files:

- `Sources/Cormac/GhosttyRuntime.swift` — wraps `ghostty_init`, `ghostty_config_new`/`_finalize`, `ghostty_app_new`, app-tick scheduling, clipboard callbacks, surface registry, active-surface tracking, and dispatches Ghostty actions as `NotificationCenter` messages.
  - `decodeGhosttyTitle(_:)` is the single entry point for every `SET_TITLE` / `SET_TAB_TITLE` action. It runs `String(cString:)`, rejects "mostly garbage" (>30% replacement / control chars via `String.isMostlyGarbage`), and otherwise passes the string through `String.sanitizedForAppKit`. Anything that still makes it past is safe for NSStringMeasurementCache hashing.
  - `GhosttySurfaceConfiguration.init()` seeds `environmentVariables` from `CormacShellIntegration.shared.environmentVariables` and, if that helper returned a `shellCommandOverride` (bash needs `--posix`), sets `command` to it when no caller has set one.
- `Sources/Cormac/GhosttySurfaceView.swift` — one `NSView` per `ghostty_surface_t`. Handles focus handoff, mouse, keyboard, paste/copy, display ID sync, backing scale, resize. Constructed with a `GhosttySurfaceConfiguration` (font size, working dir, command, env, initial input, wait-after-command, inherited Ghostty surface context). `updateTitle` keeps the previous title when the runtime rejected the incoming one as garbage, so the card header never flickers to "Terminal" mid-session.
- `Sources/Cormac/GhosttyEventSupport.swift` — shared helpers used by the surface view.
- `Sources/Cormac/CormacShellIntegration.swift` — locates `Contents/Resources/ghostty` (bundle first, dev `Vendor/ghostty/zig-out/share/ghostty` fallback), sets `GHOSTTY_RESOURCES_DIR` + `GHOSTTY_SHELL_FEATURES=title,cursor`, and per-shell injection:
  - **zsh**: sets `ZDOTDIR` → `<resources>/shell-integration/zsh`; bundled `.zshenv` chain-sources the user's own `~/.zshenv` via `GHOSTTY_ZSH_ZDOTDIR`, then autoloads `ghostty-integration`. `preexec` fires OSC 2 with the current command.
  - **bash**: returns a `shellCommandOverride` of `<shell> --posix`, sets `ENV` → `bash/ghostty.bash`, `GHOSTTY_BASH_INJECT=1`. Preserves existing `$ENV` in `GHOSTTY_BASH_ENV`. Seeds `HISTFILE` back to `~/.bash_history` because `--posix` defaults it to `~/.sh_history`.
  - **fish**: prepends `<resources>/shell-integration` to `XDG_DATA_DIRS` and sets `GHOSTTY_SHELL_INTEGRATION_XDG_DIR`. Fish auto-loads `vendor_conf.d/*.fish` from there.
  - Non-zsh/bash/fish shells fall through with just the feature flags — they launch normally, no integration.

Focus model (do not regress):

- A surface becomes active when it becomes first responder.
- Mouse-down makes a surface first responder; `GhosttySurfaceView.becomeFirstResponder` then calls `onBecomeActive` → `activateEntry(entryID, paneID:)` which is how `workspace.activePaneID` keeps pace with clicks.
- `GhosttyRuntime` ensures only the active surface receives `ghostty_surface_set_focus(..., true)`.
- App activation and key-window changes are forwarded into Ghostty.

Host notifications emitted by the runtime (all declared in `GhosttyRuntime.swift`):

`ghosttyNewWindow`, `ghosttyNewTab`, `ghosttyNewSplit`, `ghosttyCloseWindow`, `ghosttyCloseTab`, `ghosttyCloseSurface`. User-info keys: `surfaceConfiguration`, `splitDirection`, `processAlive`.

`AppDelegate.installGhosttyActionObservers()` is the single consumer of these notifications today — it routes them into `WorkspaceWindowController` methods (new tab → insert a terminal entry, new split → split the active pane, close → close entry / window / quick terminal as appropriate).

## Agent Integration / Attention

Cormac has two agent surfaces that share the same attention/notification system:

1. **Terminal agent hooks** — a normal Ghostty terminal card running a CLI agent such as Claude Code or Codex.
2. **ACP coding-agent cards** — native cards backed by Agent Client Protocol sessions.

Shared attention infrastructure lives in `Sources/Cormac/AgentAttention`:

- `AgentAttentionCenter.swift` — the central `@MainActor` event bus. It stores active events, posts `AgentAttentionCenter.didChange`, sends `UNUserNotificationCenter` notifications unless custom delivery is enabled, opens floating windows when appropriate, routes activation through `onActivate`, and clears highlights when a card/pane is focused.
- `AgentAttentionFloatingWindow.swift` — non-activating floating prompt/window used for actionable permission/question events, custom non-actionable notifications, and the Settings test prompt.
- `AgentHookBridge.swift` — prepares the terminal hook environment, wrapper binaries, `cormac-browser` control wrapper, optional browser discovery skills, inbox paths, and persisted hook-enabled state.
- `Sources/CormacAgentHook/CormacAgentHook.swift` — bundled command-line helper invoked by Claude/Codex hook configs. It converts hook JSON on stdin into `AgentAttentionEvent` JSON files in the inbox and waits for response files when the hook is actionable.

`AppDelegate.installAgentAttentionHandling()` starts the center at launch and sets `onActivate` so notification clicks focus the matching workspace/card/pane. `WorkspaceWindowController` observes `AgentAttentionCenter.didChange` and applies highlights to workspace tabs, cards, panes, maximized overlays, and minimaps.

Delivery mode is controlled by `AppPreferences.agentCustomNotificationsEnabled` (`Settings > Agent Alerts > Use Cormac floating notifications instead of macOS banners`). When false, informational events use macOS banners and actionable events may also open the floating response window. When true, both terminal-hook and ACP attention events skip `UNUserNotificationCenter` and open Cormac floating windows instead. Informational custom windows show the agent's best available message (`detail` for ACP replies, `message` for hook events), include the working path when available, and provide `OK` / `Open`: `OK` only clears the notification, while `Open` activates Cormac, selects the originating workspace/card/pane, scrolls the strip to that card, clears the attention event, and closes the prompt.

### Terminal CLI Hooks

`GhosttySurfaceConfiguration.init()` seeds every new terminal surface with Ghostty shell-integration env plus `AgentHookBridge.shared.environmentVariables`. `WorkspaceWindowController.makeTerminalContent(...)` then merges per-pane IDs:

- `CORMAC_WORKSPACE_ID`
- `CORMAC_ENTRY_ID`
- `CORMAC_PANE_ID`
- `CORMAC_TERMINAL_ROLE=entry`

Quick terminals get the workspace ID and `CORMAC_TERMINAL_ROLE=quick-terminal`, but no entry/pane ID.

`CormacControlBridge` is always prepared for new terminal/ACP agent sessions, independent of the notification-hooks setting:

- Creates `~/Library/Application Support/Cormac/AgentTools/inbox`.
- Creates `~/Library/Application Support/Cormac/AgentTools/responses`.
- Creates `~/Library/Application Support/Cormac/AgentTools/bin/cormac-browser`.
- Prepends that control bin directory to `PATH`.
- Sets `CORMAC_CONTROL_INBOX`, `CORMAC_CONTROL_RESPONSE_DIR`, `CORMAC_CONTROL_BIN`, and `CORMAC_CONTROL_HELPER`.

ACP coding-agent cards get the control environment directly and do not need a filesystem skill. Terminal-launched CLI agents can optionally use personal skills for discovery; `Settings > Agent Alerts > Browser Tool Discovery` controls whether Cormac may write `cormac-browser` skills, and the default is off. When enabled, Cormac writes only under agent config directories that already exist: `~/.claude/skills/cormac-browser/SKILL.md`, `~/.codex/skills/cormac-browser/SKILL.md`, and `~/.config/opencode/skills/cormac-browser/SKILL.md`. If an agent says "I don't see a tool called cormac-browser", the session either predates the env install, was not launched from Cormac, or does not have the optional skill loaded. Start a new Cormac terminal/coding-agent card and retry `command -v cormac-browser`.

When `Settings > Agent Alerts > Enable CLI notification hooks` is on, `AgentHookBridge`:

- Creates `~/Library/Application Support/Cormac/AgentHooks/inbox`.
- Creates `~/Library/Application Support/Cormac/AgentHooks/bin`.
- Writes wrapper scripts named `claude` and `codex`.
- Prepends that wrapper directory to `PATH`.
- Sets `CORMAC_AGENT_HOOK_INBOX`, `CORMAC_AGENT_WRAPPER_DIR`, `CORMAC_AGENT_NOTIFICATION_HOOKS_ENABLED=1`, and `CORMAC_AGENT_HOOK_HELPER` when the bundled helper exists.

The wrappers install hooks opportunistically on first run, then remove the wrapper directory from `PATH` and `exec` the real CLI. Built-in hook support is currently limited to:

- Claude Code: `PermissionRequest`, `PermissionDenied`, `PreToolUse` for `AskUserQuestion` / `ExitPlanMode`, `Notification` for permission/elicitation/idle prompts, `Elicitation`, and `Stop`.
- Codex: `PermissionRequest` and `Stop`, plus enabling `codex_hooks = true` in `~/.codex/config.toml`.

Important limitations:

- Existing terminal surfaces do not receive new hook env after the setting changes; users need a new terminal card.
- Launching an agent by absolute path, alias, shell function, package runner, or nested wrapper can bypass Cormac's `PATH` wrapper.
- Other terminal agents run normally but will not produce Cormac notifications until a wrapper/config mapping is added.
- Many hook-install and inbox failures are currently swallowed to avoid breaking shells; add diagnostics before changing behavior that could block terminal startup.

### ACP Coding-Agent Cards

ACP support lives in `Sources/CormacACP` and is documented separately in `ACP.md`.

- `ACPClientStore` persists configured clients at `~/Library/Application Support/Cormac/acp-clients.json`.
- `ACPClientsSettingsViewController` backs `Settings > Coding Agents`, including registry refresh and manually added executables.
- `ACPAgentSessionController` launches the selected client over stdio, initializes ACP, creates/loads a session, listens for `session/update`, and reduces ACP protocol updates into `ACPAgentEvent` values.
- `ACPAgentContent` renders the native transcript and exposes `onPermissionRequest` / `onAgentResponse` callbacks.
- `WorkspaceWindowController.makeCodingAgentContent(...)` converts those callbacks into `AgentAttentionEvent` values with workspace/card context.

Permission flow:

1. ACP client calls `session/request_permission`.
2. `ACPHostDelegate.handlePermissionRequest` forwards it to `ACPPermissionBroker`.
3. The broker emits `.permissionRequest`.
4. `ACPAgentContent.presentPermissionRequest` shows the in-card approval UI and calls `onPermissionRequest`.
5. `WorkspaceWindowController` submits an `.acp` `AgentAttentionEvent` with one button per ACP permission option.
6. Resolving the Cormac attention event calls back into `ACPAgentContent.resolvePermissionRequest(...)`, then resumes the broker continuation.

Reply/done notifications are currently inferred in `ACPAgentContent`: assistant chunks received while the session is marked busy are buffered, and `onAgentResponse` emits an `.idle` attention event when busy flips back to false. If you need stronger semantics, prefer extending `ACPAgentSessionController` to emit an explicit event based on `SessionPromptResponse.stopReason`.

## Model Layer (`Sources/Cormac/Model`)

All model types are `Codable` and (where possible) `Sendable` value types so `WorkspaceStateSnapshot` can round-trip cleanly.

- `Workspace.swift` — `Workspace { id, title, rootFolder, accentColor, entries, activeEntryID, activePaneID, quickTerminal, paneHistories }`. Custom `Decodable` tolerates missing `paneHistories` on older snapshots.
- `WorkspaceEntry.swift` — `WorkspaceEntry { id, title, kind, splitTree, width }`. `kind` includes terminal, web view, image, file list, git diff, and ACP coding-agent cards.
- `SplitTree.swift` — indirect enum `leaf(PaneID) | split(axis, [Child{tree, ratio}])`. Contains navigation helpers (`nextPaneID(after:)`, `splitLeaf`, flattening, ratio math).
- `WorkspaceAccentColor.swift` — preset palette + custom hex colors used by tab pills and strip accents.
- `PaneHistory.swift` — captured scrollback for a pane, surfaced as a "Session History" button until the entry closes.
- `WorkspaceStore.swift` — `@MainActor` store holding `[Workspace]` + `activeWorkspaceID`. Exposes `addObserver` / `removeObserver` (UUID tokens) and mutation methods that call `notify()` once per mutation. `replaceAll` exists so File → Reset State doesn't fan out N notifications.
- `WorkspaceStatePersistence.swift` — atomic write (temp file + `replaceItemAt`) with a 0.5 s debounce. Snapshot schema has a `version` integer; unknown versions are rejected so load returns nil. Default path: `~/Library/Application Support/Cormac/state.json`. Constructor accepts a custom `fileURL` — that is how `--state` redirects the load/write.

## Window Controller Layer (`Sources/Cormac/App`)

- `WorkspaceWindow.swift` — `NSWindow` subclass that reports first-responder changes via a closure (used to drive active-surface tracking) **and** exposes an `overlayKeyInterceptor` closure that `sendEvent(_:)` consults on every keyDown. The controller uses that hook to swallow Escape while the overlay host is presenting (menu key-equivalents like ⌘W bypass this path and are handled via `validateMenuItem` instead).
- `WorkspaceWindowController.swift` — the workhorse. Owns the tab bar, the per-workspace host views, pane content instances, quick terminal panels, history windows, the minimap overlay, the overlay host, and the maximized-entry overlay. Conforms to `NSMenuItemValidation`. Responsibilities:
  - Subscribe to `WorkspaceStore` changes and diff into the UI.
  - Public entry points for `perform*` shortcuts (new entry, close, split, focus-next, focus-prev, move, activate-workspace-N, quick terminal toggle, minimap toggle, **maximize toggle**, search scope snapshots, …).
  - Build and reuse `WorkspaceEntryContent` instances per pane; tear them down when the pane leaves the model.
  - Capture pane histories on quit, restore them on launch.
  - Snapshot providers for the ⌘F search (`snapshotActiveCard`, `snapshotActiveWorkspaceTerminals`, `snapshotAllWorkspaceWebViews`, etc.).
  - Minimap lifecycle (hover edge, auto-hide, pinned mode, pinned-mode first-responder, key dispatch for letter/digit jumps, refresh timer).
  - Maximized-entry lifecycle (see § Maximize below).
  - `validateMenuItem(_:)` disables entry-dependent actions (⌘W, split, focus-next/prev, move-entry, …) when `activeEntryID == nil`, and disables everything while an overlay is presenting so ⌘W does not leak to Close Entry.
- `AppPreferences.swift` — typed wrapper around `UserDefaults` with a `didChange` notification; holds entry default width, quick-terminal default height, terminal font size, Ghostty config override path, **`skipCloseConfirmation`** (default off), etc.
- `IndexingStatus.swift` — observable singleton the window renders as a spinner while GridLinked scans.
- `RecentFolders.swift` — recent rootFolder picker backing ⌘R.
- `ShortcutManager.swift` — persists user-overridden key bindings in `shortcuts.json`, generates `NSMenuItem` instances with the right key equivalents, and resolves `NSEvent` → `ShortcutCommand`. `SharedShortcutManagerAccessor.register(_:)` exposes it to UI layers that can't see `AppDelegate` directly.

## UI Layer (`Sources/Cormac/UI`)

Each subfolder is a self-contained feature; files mostly correspond 1:1 to types.

- `TabBar/WorkspaceTabBar.swift` + `WorkspaceEditorPopover.swift` — top strip of workspace pills with drag-reorder, title/accent/rootFolder editor popover, add-workspace button.
- `Workspace/WorkspaceEmptyStateView.swift` — shown when a workspace has zero entries.
- `Strip/EntryStripView.swift` / `EntryStripContentView.swift` — horizontal `NSScrollView` whose documentView lays out `EntryContainerView`s with resize handles between them.
- `Strip/EntryContainerView.swift` — per-entry chrome (title, kind badge, pane count, close, history button) around a `SplitTreeView`. `sanitizedForDisplay` is now a thin forwarder to the shared `String.sanitizedForAppKit` free function.
- `Strip/EntryResizeHandle.swift` — drag handle that updates the entry's `width`.
- `Strip/PaneHistoryWindowController.swift` — separate NSWindow showing captured scrollback.
- `Splits/SplitTreeView.swift` / `SplitDividerView.swift` — renders a `SplitTree`, including drag-to-resize dividers that mutate the model's `ratio` values. Takes a `paneViewProvider` closure — leaves ask it for their pane view on each recursive layout, and will `removeFromSuperview() + addSubview()` the returned view if it currently lives elsewhere. That single-owner reparent is what makes maximized mode work (see Maximize below).
- `Splits/MaximizedEntryOverlay.swift` — full-viewport overlay that owns a `SplitTreeView` and nothing else. Used by the maximize-card mode.
- `Content/WorkspaceEntryContent.swift` — protocol for anything that can live in a pane (lifecycle, focus, snapshot support).
  - `Content/TerminalContent.swift` — wraps `GhosttySurfaceView` with a per-pane `GhosttySurfaceConfiguration`.
  - `Content/WebViewContent.swift` — `WKWebView`; supports `scrollToMatch(_:)` used by `focusWebView`.
  - `Content/ImageContent.swift` — `NSImageView` / PDF view pane.
  - `Content/FileListContent.swift` — `NSTableView` listing files in a directory.
- `QuickTerminal/QuickTerminalPanel.swift` — slide-up drawer hosting a `GhosttySurfaceView`; state lives on `Workspace.quickTerminal` so per-workspace height/open state persists. Includes a visible ✕ close button in the top-right of the resize handle that calls `onClose` → `WorkspaceWindowController.closeQuickTerminal(for:)`.
- `Overlay/WorkspaceOverlayHost.swift` — in-window dim-scrim container used by both the palette and search. Scrim click dismisses; owns cornered content container that holds whichever overlay is presented. Escape is routed via `WorkspaceWindow.sendEvent` → `interceptOverlayKey`. The host lives in `rootContentView` above everything else so it dims the whole workspace.
- `Palette/CommandPaletteController.swift` — ⌘K palette. Fed by `Commands/CommandRouter`, which merges static commands, recent folders, workspace actions, and shortcut-addressable commands into a single filtered list. Also reusable in a pre-filtered mode for ⌘R (recent folders). Presents through `WorkspaceOverlayHost` — no longer an `NSPanel`.
- `Search/WorkspaceSearchController.swift` — ⌘F search UI. Queries three sources:
  1. Live terminal snapshots (scope: card / workspace / all workspaces).
  2. Live WebView text snapshots (same scope options).
  3. GridLinked cached AI-coding-agent sessions.
  Also presents through `WorkspaceOverlayHost`.
- `Minimap/MinimapOverlayView.swift` — bottom hover / pinned minimap. See § Minimap below.
- `Settings/SettingsWindowController.swift` + `GeneralSettingsViewController` / `TerminalSettingsViewController` / `AgentAlertsSettingsViewController` / `ACPClientsSettingsViewController` / `ShortcutsSettingsViewController` + `KeyRecorderView.swift` — segmented settings window with live key-recording, CLI hook toggles, and ACP client management. **Toolbar delegate is wired before `window.toolbar = toolbar` is assigned** — reversing that order leaves the toolbar empty on first show.

## Overlay Host (Palette & Search)

`WorkspaceOverlayHost` (installed once per `WorkspaceWindowController`, anchored to `rootContentView`) is the single presentation surface for `CommandPaletteController` and `WorkspaceSearchController`. Both controllers used to be separate `NSPanel`s; they're now plain `NSView` subtrees that the host reparents when `present(_:width:height:)` is called.

- The scrim is a semi-transparent black `NSView` that fills the window. Clicking it calls `dismiss()`.
- Esc and ⌘W are caught by `WorkspaceWindow.sendEvent` → `WorkspaceWindowController.interceptOverlayKey` when the overlay is presenting, so the focused search field cannot eat Escape (NSSearchField's default clears text) and ⌘W never reaches `File → Close Entry`.
- `WorkspaceWindowController.validateMenuItem(_:)` returns false for everything routed through the controller while the overlay is presenting — another belt on the ⌘W braces.

## Minimap

`MinimapOverlayView.swift` has grown well past "compact nav widget". Its tiles mirror each entry's actual split layout; its keyboard mode is a first-class card/pane jump feature.

- **Sizing**: target tile width 210 pt, overlay height 112 pt, tile spacing 10 pt, horizontal inset 10 pt. `idealWidth` (controller) caps to `rootContentView.bounds.width - 32`. The overlay is centered horizontally, bottom-pinned 6 pt above the viewport bottom. `updateMinimapWidth()` fires on `windowDidResize` and on every `updateMinimapContent()` call.
- **Tile anatomy**:
  - Floating letter pill (dark oval, bold monospace) centered above the card body. Letter assignments come from `letterLabel(for:)` in `WorkspaceWindowController` (`a..z`, then `A..Z`; `nil` past 52 entries).
  - 3 pt kind-color bar at the top of the card body.
  - Recursive `SplitTreeView`-like rendering of the entry's real split tree (horizontal splits side-by-side, vertical splits stacked), with 1 pt divider lines drawn via `SplitBorderedContainer`. Leaves are `PaneLabelView`s.
  - Each pane label shows a compacted title (see `MinimapTitleFormatter`) and an optional cyan digit badge on the right (`1..9`, `0`). Digits are shown only for the active / pending card when it has >1 pane.
- **Title compaction** (`MinimapTitleFormatter.compact(_:)`): strips command paths (`/usr/local/bin/node` → `node`), shortens path arguments to `…basename`, handles bare cwd titles (`~/Developer/Cormac` → `Cormac`), and truncates at 28 scalars with a trailing `…`.
- **State colors**:
  - Active card → green `cardBody.layer.borderColor` + yellow letter in the pill.
  - Pending card (after user typed a letter for a multi-pane card) → cyan border + cyan letter.
  - Active pane (inside the active card) → `.systemYellow` semibold title. The priority is `isActivePane > !isAlive > default`, because Ghostty's `needs_confirm_quit` (our "alive" proxy) is only true while a foreground command runs, not while the shell idles at a prompt.
- **Presentation modes**:
  - **Hover**: `MinimapHoverEdgeView` (an 8 pt invisible strip at the viewport bottom) summons the minimap with a 0.4 s auto-hide grace on mouse-exit. Hover mode does **not** take first responder.
  - **Pinned** (⌘.): `toggleMinimap()` calls `activateMinimapKeyInput()` → sets `keyInputEnabled=true`, installs the key handler via `onKey`, and makes the overlay first responder (remembers the previous responder in `minimapPreviousResponder` so Escape can hand focus back).
- **Keyboard jumps** (pinned mode only): `handleMinimapKeyDown` dispatches:
  - Escape → `dismissPinnedMinimap(restoreFocus: true)`.
  - Digit (`1..9`, `0`) → select that pane in the pending entry (or the active entry if no pending), then dismiss.
  - Letter (`a..Z`) → if the target card has exactly one pane, jump + dismiss; otherwise mark it `minimapPendingEntryID` and refresh so its pane rows show digits.

## Maximize Card Mode (⌃Space)

`MaximizedEntryOverlay.swift` + `WorkspaceWindowController.toggleMaximizeActiveEntry()` give the active entry the full workspace viewport, no card chrome, other cards hidden behind it. Ctrl+Space (default binding; macOS' input-source shortcut may conflict — user can rebind via Settings → Shortcuts) toggles in and out.

Mechanics (important — there are sharp edges):

- The overlay is installed into `rootContentView`, positioned below the minimap overlay so ⌘./⌘K/⌘F still work while maximized.
- The overlay's `SplitTreeView` uses the same pane provider shape the originating container does — it looks up `paneContentsByWorkspace[workspaceID][paneID].view`.
- `setTree(entry.splitTree)` on the overlay triggers the recursive layout, which `removeFromSuperview()`s the pane view from the originating `SplitTreeView` and `addSubview()`s it to the overlay. Pane content is **moved, not copied** — the Ghostty surface keeps running because its backing pointer lives in the runtime registry, not the view hierarchy.
- Because `SplitTreeView.recursiveLayout` will happily steal a pane view back on *its* next layout pass (window resize, etc.), `enterMaximized` sets the originating `EntryContainerView.paneViewProvider = nil`. `exitMaximized` restores the provider before calling `setTree` so panes migrate back cleanly. **If you change the provider setup, remember this suspend/restore pair.**
- `refreshMaximizedOverlayIfNeeded()` is called from `handleStoreChanged` and bails out of maximized mode if the user switched workspace, switched cards, or the entry was closed. If the split tree shape changed, it re-sets the tree on the overlay.
- Animation: 180 ms ease-out alpha fade on enter, 140 ms ease-in on exit. The exit completion callback hops back to `MainActor` explicitly via `MainActor.assumeIsolated` because `NSAnimationContext.runAnimationGroup`'s completion handler is non-isolated-Sendable under Swift 6 concurrency.

## String Sanitization (`Sources/Cormac/Util/StringSanitization.swift`)

Every time a terminal-origin string touches AppKit (window title, tab label, minimap labels, search rows, …) it has to pass through `String.sanitizedForAppKit(_:maxScalars:)`. Without this, malformed UTF-8 / C0 controls / unpaired surrogates hash through `NSStringMeasurementCache` and crash the app with `Fatal error: String index is out of bounds in Swift/StringUTF16View.swift:147`.

The sanitizer drops:
- C0 controls (0x00–0x1F) except TAB, DEL (0x7F), C1 controls (0x80–0x9F).
- Unpaired surrogates (0xD800–0xDFFF) — defensive; `Unicode.Scalar` shouldn't contain them.
- `U+FFFD REPLACEMENT CHARACTER` — emitted by `String(cString:)` when it encounters invalid UTF-8; rendering them as black diamonds is worse than dropping them.
- Unicode non-characters (U+FDD0–U+FDEF, U+xxFFFE, U+xxFFFF).
- Truncates to `maxScalars` (default 256).

Companion: `String.isMostlyGarbage(_:threshold:)` — used by `GhosttyRuntime.decodeGhosttyTitle` to drop titles with >30% bad scalars so the previous-good title is preserved instead of flickering to replacement-char mojibake.

`EntryContainerView.sanitizedForDisplay(_:)` is kept as a forwarder to the free function so existing call sites compile unchanged.

## Commands & Shortcuts (`Sources/Cormac/Commands`)

- `Command.swift` — `ShortcutCommand` enum (string-raw-valued for persistence + menu `representedObject` round-trip). Every addressable action corresponds to one case. Includes split-name labels that use the Top/Bottom / Left/Right convention instead of the ambiguous "Split Vertically".
- `CommandRouter.swift` — builds the palette source list, including dynamic sections (recent folders, workspaces, shortcut-bearing commands). `workspaceShortcutIndex(_:)` clamps `Go to Workspace N` to the current workspace count. `FuzzyMatcher.score` has a gap-penalty + contiguous-substring bonus so `"new"` ranks `New Terminal` above `Next Workspace`.

Main menu's `Go to Workspace 1..9` items stay registered (so the ⌘1..⌘9 key equivalents remain bound) but `AppDelegate.menuNeedsUpdate(_:)` hides the ones past the current workspace count when the Navigate menu opens. `AppDelegate.validateMenuItem` also greys the shortcut even when the main menu bypasses open/close (e.g. keyEquivalent invocation), as a safety net.

Adding a new command: add a case to `ShortcutCommand`, give it a title + section + default binding in `ShortcutManager`, handle it in `AppDelegate.performShortcut`, and expose it through the menu/palette as needed.

## Settings (`Sources/Cormac/UI/Settings`)

`SettingsWindowController` owns the window and an `NSToolbar` with three sections:

- **General** (`GeneralSettingsViewController`) — entry default width, quick-terminal default height, `skipCloseConfirmation` checkbox. When the checkbox is on, `closeWorkspace` / `closeEntry` / `closeActivePaneIfSplit` all bypass the "Close X? This pane still has a running terminal process." alert and close immediately.
- **Terminal** (`TerminalSettingsViewController`) — font size + Ghostty config override path.
- **Shortcuts** (`ShortcutsSettingsViewController`) — live key recorder for every `ShortcutCommand`.

**Ordering matters in `init()`**: `toolbar.delegate = self` must be assigned *before* `window.toolbar = toolbar`; reverse order leaves the toolbar empty on first show.

## GridLinked (`Sources/GridLinked`)

Separate library target that scans local AI-coding-agent session logs and feeds ⌘F's "All sessions" scope.

- `GridLinked.swift` — public entry points (`sessions(forWorkspace:providers:cache:)`).
- `Connectors/` — per-provider parsers: `ClaudeCodeConnector`, `CodexConnector`, `OpenCodeConnector`, `PiAgentConnector`. Each conforms to `SessionConnector`.
- `Models/` — `Conversation`, `JSONValue`, `ScanContext`.
- `Search/Search.swift` — in-memory search over parsed conversations.
- `Cache/SessionDiskCache.swift` — disk-backed cache keyed by canonicalized source path; `AppDelegate.startEagerSessionIndexing` warms it at launch and prunes missing entries, then seeds `WorkspaceSessionCache.shared`.

## Persistence Summary

| What                                 | Where                                                      | Triggered by                                         |
| ------------------------------------ | ---------------------------------------------------------- | ---------------------------------------------------- |
| Full workspace/store snapshot        | `~/Library/Application Support/Cormac/state.json`          | `WorkspaceStore.notify` → debounced + terminate flush |
| User shortcut overrides              | `ShortcutManager` via UserDefaults (`shortcuts.json` key)  | Settings → Shortcuts edits                           |
| Typed preferences (font size, etc.)  | `AppPreferences` over `UserDefaults`                       | Settings panes                                       |
| GridLinked conversation cache        | Disk cache file managed by `SessionDiskCache`              | Launch scan + prune                                  |
| Pane scrollback (last session)       | Inline under `Workspace.paneHistories` in `state.json`     | `captureAllPaneHistories` on terminate               |

`--state` overrides only the first row. It does not rebind shortcuts, preferences, or the GridLinked cache — those stay in their normal locations.

## Where To Start For Common Tasks

- **Add a new pane content type** → new file in `UI/Content/`, conforming to `WorkspaceEntryContent`, plus a new `EntryKind` case and wiring in `WorkspaceWindowController`.
- **Add a new shortcut** → new `ShortcutCommand` case, default in `ShortcutManager`, handler in `AppDelegate.performShortcut`, menu entry in `configureMenus`.
- **Add a new search scope** → extend `WorkspaceSearchController` scope enum and the snapshot providers in `WorkspaceWindowController`.
- **Change state schema** → bump `WorkspaceStateSnapshot.currentVersion` and decide whether old files should be rejected or migrated (today they're rejected).
- **Screenshot a UI state** → check in a `state.json` fixture, run the app with `--state` + `--output` as described above.
- **Add a setting** → add a `Key` case + getter/setter in `AppPreferences`, read it at the consumer site, wire a UI control in the appropriate `*SettingsViewController`.
- **Expose a new terminal-origin string to AppKit** → always route it through `String.sanitizedForAppKit(_:)`. Add a `MinimapTitleFormatter` caller as well if it will appear in a tile row.
- **Add shell-integration support for another shell** → extend `CormacShellIntegration.computeInjection` with a new case; mirror Ghostty's upstream `setup<Shell>` behavior under `Vendor/ghostty/src/termio/shell_integration.zig`.

## Do Not Assume

- Do not assume Cormac is single-surface. It has been a multiplexer for several phases now.
- Do not add a second `GhosttyRuntime` to get more terminals — create more `GhosttySurfaceView`s under the shared runtime.
- Do not mutate workspace data outside `WorkspaceStore` methods; observers rely on `notify()` to see changes.
- Do not write to `state.json` when `--state` is in play — persistence attach is intentionally skipped in that mode.
- Do not take captures before the 1.5 s delay without testing; Ghostty's first render is not synchronous with `makeKeyAndOrderFront`.
- Do not bypass `String.sanitizedForAppKit` when assigning a terminal-origin title to any `NSWindow.title` / `NSTextField.stringValue` / label. Malformed UTF-8 crashes `NSStringMeasurementCache`.
- Do not present anything through `NSPanel` for the palette / search. Use `WorkspaceOverlayHost`; otherwise Escape, ⌘W interception, and the outside-click dismiss won't work.
- Do not move pane content views manually without clearing the losing side's `paneViewProvider`. `SplitTreeView.recursiveLayout` will aggressively steal subviews back otherwise — `MaximizedEntryOverlay`'s enter/exit is the canonical reference for how to do it safely.
- Do not assume `needs_confirm_quit` means "shell alive". It's true only while a foreground command runs; a zsh prompt reads as "not alive". The minimap prioritizes `isActivePane` above the alive branch so active panes don't render as dim.
