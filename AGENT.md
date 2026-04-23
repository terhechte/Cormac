# Cormac Agent Notes

Snapshot of the current Cormac codebase for future sessions. Read this first — `PLAN.md` tracks in-flight phase work, but this file is the source of truth for what's already landed.

## Project Summary

Cormac is a macOS AppKit application that hosts `libghostty` to drive terminals, wrapped in a workspace-based multiplexer UI (scrollable tiling stack of "entries", each potentially split into panes).

- Executable target: `Cormac` (Swift package, minimum macOS 13)
- Library target: `GridLinked` (AI-session indexer used by the ⌘F search)
- Binary target: `GhosttyKit.xcframework` (vendored at `Vendor/ghostty/macos/`)
- Main app sources: `Sources/Cormac`
- GridLinked sources: `Sources/GridLinked`

## Build / Run

```bash
./Scripts/build-ghosttykit.sh   # only when the xcframework needs rebuilding
swift build                     # build the executable
swift run                       # run without bundling (no terminfo/shell-integration)
./Scripts/make-app-bundle.sh    # produces Build/Cormac.app with Ghostty resources
open Build/Cormac.app
```

Link warnings about `_ImFontConfig_ImFontConfig` / `_ImGuiStyle_ImGuiStyle` are pre-existing in the vendored `libghostty-fat.a` and do not block the build.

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
    ShortcutManager              (user key bindings, menu item generation)
    CommandPaletteController     (⌘K palette)
    WorkspaceSearchController    (⌘F content search)
    WorkspaceStatePersistence    (debounced state.json writes)
    [WorkspaceWindowController]  (one per window)
      WorkspaceStore             (workspaces, active id, observer list)
      WorkspaceTabBarView        (top tab strip)
      WorkspaceContentHostView   (the workspace-specific viewport)
        EntryStripView           (horizontal NSScrollView of EntryContainerViews)
          EntryContainerView     (one per WorkspaceEntry: header + SplitTreeView)
            SplitTreeView        (renders a SplitTree; one leaf = one pane)
              <WorkspaceEntryContent>
                 TerminalContent / WebViewContent / ImageContent / FileListContent
      QuickTerminalPanel         (slide-up ⌘` drawer, per workspace)
      MinimapOverlayView         (bottom hover / pinned minimap)
```

Conceptual rules:

- **One** Ghostty runtime per app, many surfaces. Never allocate a second runtime.
- **One** window controller per window. The window can display any of its `WorkspaceStore`'s workspaces.
- **Many** entries per workspace, arranged left-to-right in a scrollable strip.
- **Many** panes per entry, arranged by a `SplitTree` (split rectangles, no tabs inside a pane).
- Content type per leaf can be terminal, web view, image, or file list — terminals are just one kind.

## Ghostty Runtime Layer

Relevant files:

- `Sources/Cormac/GhosttyRuntime.swift` — wraps `ghostty_init`, `ghostty_config_new`/`_finalize`, `ghostty_app_new`, app-tick scheduling, clipboard callbacks, surface registry, active-surface tracking, and dispatches Ghostty actions as `NotificationCenter` messages.
- `Sources/Cormac/GhosttySurfaceView.swift` — one `NSView` per `ghostty_surface_t`. Handles focus handoff, mouse, keyboard, paste/copy, display ID sync, backing scale, resize. Constructed with a `GhosttySurfaceConfiguration` (font size, working dir, command, env, initial input, wait-after-command, inherited Ghostty surface context).
- `Sources/Cormac/GhosttyEventSupport.swift` — shared helpers used by the surface view.

Focus model (do not regress):

- A surface becomes active when it becomes first responder.
- Mouse-down makes a surface first responder.
- `GhosttyRuntime` ensures only the active surface receives `ghostty_surface_set_focus(..., true)`.
- App activation and key-window changes are forwarded into Ghostty.

Host notifications emitted by the runtime (all declared in `GhosttyRuntime.swift`):

`ghosttyNewWindow`, `ghosttyNewTab`, `ghosttyNewSplit`, `ghosttyCloseWindow`, `ghosttyCloseTab`, `ghosttyCloseSurface`. User-info keys: `surfaceConfiguration`, `splitDirection`, `processAlive`.

`AppDelegate.installGhosttyActionObservers()` is the single consumer of these notifications today — it routes them into `WorkspaceWindowController` methods (new tab → insert a terminal entry, new split → split the active pane, close → close entry / window / quick terminal as appropriate).

## Model Layer (`Sources/Cormac/Model`)

All model types are `Codable` and (where possible) `Sendable` value types so `WorkspaceStateSnapshot` can round-trip cleanly.

- `Workspace.swift` — `Workspace { id, title, rootFolder, accentColor, entries, activeEntryID, activePaneID, quickTerminal, paneHistories }`. Custom `Decodable` tolerates missing `paneHistories` on older snapshots.
- `WorkspaceEntry.swift` — `WorkspaceEntry { id, title, kind, splitTree, width }`. `kind` is `.terminal | .webView(URL) | .image(URL) | .fileList(URL)`.
- `SplitTree.swift` — indirect enum `leaf(PaneID) | split(axis, [Child{tree, ratio}])`. Contains navigation helpers (`nextPaneID(after:)`, `splitLeaf`, flattening, ratio math).
- `WorkspaceAccentColor.swift` — preset palette + custom hex colors used by tab pills and strip accents.
- `PaneHistory.swift` — captured scrollback for a pane, surfaced as a "Session History" button until the entry closes.
- `WorkspaceStore.swift` — `@MainActor` store holding `[Workspace]` + `activeWorkspaceID`. Exposes `addObserver` / `removeObserver` (UUID tokens) and mutation methods that call `notify()` once per mutation. `replaceAll` exists so File → Reset State doesn't fan out N notifications.
- `WorkspaceStatePersistence.swift` — atomic write (temp file + `replaceItemAt`) with a 0.5 s debounce. Snapshot schema has a `version` integer; unknown versions are rejected so load returns nil. Default path: `~/Library/Application Support/Cormac/state.json`. Constructor accepts a custom `fileURL` — that is how `--state` redirects the load/write.
  - Current schema version: **2**. `WorkspaceStateSnapshot { version, workspaces, activeWorkspaceID, ui: UIState }` where `UIState` bundles every ephemeral UI surface worth surviving a relaunch:
    - `windowFrame: CGRect?` — encoded as `[[x,y],[w,h]]` (the default `CGRect` Codable shape, not a dict). Tracked via `NSWindow.didMove/didResize` observers in `AppDelegate.presentController`.
    - `minimapPinned: Bool` — sourced from `WorkspaceWindowController.isMinimapPinned`; restored via `restoreMinimapPinned` without firing the save callback.
    - `stripScrollOffsets: [StripScrollOffset]` — one per workspace whose strip has been materialized (`EntryStripView.horizontalScrollOffset`). Restored via `setHorizontalScrollOffset` which clamps to the live content size.
    - `searchModal: SearchModalState?` / `commandPalette: CommandPaletteState?` / `settingsWindow: SettingsWindowState?` — each is non-nil only when its window/panel is visible at snapshot time. Each controller exposes a `persistedState` computed property and an `onStateChanged` callback that `AppDelegate.installUIStateObservers` wires into `scheduleStateSave`.
  - Restore runs in two passes inside `AppDelegate.applyUIState(_:)`: **sync** (window frame + minimap) immediately after `presentController`, then **async** on the main queue (strip scroll, search modal, command palette, settings window) so the first layout has settled before floating panels are summoned.
  - Backwards compatibility: **none**. v1 files are rejected on load. This was a deliberate choice when extending the schema.

## Window Controller Layer (`Sources/Cormac/App`)

- `WorkspaceWindow.swift` — `NSWindow` subclass that reports first-responder changes via a closure (used to drive active-surface tracking).
- `WorkspaceWindowController.swift` — the workhorse. Owns the tab bar, the per-workspace host views, pane content instances, quick terminal panels, history windows, and the minimap overlay. Responsibilities:
  - Subscribe to `WorkspaceStore` changes and diff into the UI.
  - Public entry points for `perform*` shortcuts (new entry, close, split, focus-next, move, activate-workspace-N, quick terminal toggle, search scope snapshots, …).
  - Build and reuse `WorkspaceEntryContent` instances per pane; tear them down when the pane leaves the model.
  - Capture pane histories on quit, restore them on launch.
  - Snapshot providers for the ⌘F search (`snapshotActiveCard`, `snapshotActiveWorkspaceTerminals`, `snapshotAllWorkspaceWebViews`, etc.).
  - Minimap lifecycle (hover edge, auto-hide, pinned mode, refresh timer).
- `AppPreferences.swift` — typed wrapper around `UserDefaults` with a `didChange` notification; holds quick-terminal default height, terminal font size, minimap behavior, etc.
- `IndexingStatus.swift` — observable singleton the window renders as a spinner while GridLinked scans.
- `RecentFolders.swift` — recent rootFolder picker backing ⌘R.
- `ShortcutManager.swift` — persists user-overridden key bindings in `shortcuts.json`, generates `NSMenuItem` instances with the right key equivalents, and resolves `NSEvent` → `ShortcutCommand`. `SharedShortcutManagerAccessor.register(_:)` exposes it to UI layers that can't see `AppDelegate` directly.

## UI Layer (`Sources/Cormac/UI`)

Each subfolder is a self-contained feature; files mostly correspond 1:1 to types.

- `TabBar/WorkspaceTabBar.swift` + `WorkspaceEditorPopover.swift` — top strip of workspace pills with drag-reorder, title/accent/rootFolder editor popover, add-workspace button.
- `Workspace/WorkspaceEmptyStateView.swift` — shown when a workspace has zero entries.
- `Strip/EntryStripView.swift` / `EntryStripContentView.swift` — horizontal `NSScrollView` whose documentView lays out `EntryContainerView`s with resize handles between them.
- `Strip/EntryContainerView.swift` — per-entry chrome (title, kind badge, pane count, close, history button) around a `SplitTreeView`.
- `Strip/EntryResizeHandle.swift` — drag handle that updates the entry's `width`.
- `Strip/PaneHistoryWindowController.swift` — separate NSWindow showing captured scrollback.
- `Splits/SplitTreeView.swift` / `SplitDividerView.swift` — renders a `SplitTree`, including drag-to-resize dividers that mutate the model's `ratio` values.
- `Content/WorkspaceEntryContent.swift` — protocol for anything that can live in a pane (lifecycle, focus, snapshot support).
  - `Content/TerminalContent.swift` — wraps `GhosttySurfaceView` with a per-pane `GhosttySurfaceConfiguration`.
  - `Content/WebViewContent.swift` — `WKWebView`; supports `scrollToMatch(_:)` used by `focusWebView`.
  - `Content/ImageContent.swift` — `NSImageView` / PDF view pane.
  - `Content/FileListContent.swift` — `NSTableView` listing files in a directory.
- `QuickTerminal/QuickTerminalPanel.swift` — slide-up drawer hosting a `GhosttySurfaceView`; state lives on `Workspace.quickTerminal` so per-workspace height/open state persists.
- `Palette/CommandPaletteController.swift` — ⌘K palette. Fed by `Commands/CommandRouter`, which merges static commands, recent folders, workspace actions, and shortcut-addressable commands into a single filtered list. Also reusable in a pre-filtered mode for ⌘R (recent folders).
- `Search/WorkspaceSearchController.swift` — ⌘F search UI. Queries three sources:
  1. Live terminal snapshots (scope: card / workspace / all workspaces).
  2. Live WebView text snapshots (same scope options).
  3. GridLinked cached AI-coding-agent sessions.
- `Minimap/MinimapOverlayView.swift` — bottom hover / pinned minimap of the strip; refresh timer cadence set in `WorkspaceWindowController`.
- `Settings/SettingsWindowController.swift` + `GeneralSettingsViewController` / `TerminalSettingsViewController` / `ShortcutsSettingsViewController` + `KeyRecorderView.swift` — segmented settings window with live key-recording.

## Commands & Shortcuts (`Sources/Cormac/Commands`)

- `Command.swift` — `ShortcutCommand` enum (string-raw-valued for persistence + menu `representedObject` round-trip). Every addressable action in the app corresponds to one case.
- `CommandRouter.swift` — builds the palette source list, including dynamic sections (recent folders, workspaces, shortcut-bearing commands).

Adding a new command: add a case to `ShortcutCommand`, give it a default in `ShortcutManager`, handle it in `AppDelegate.performShortcut`, and expose it through the menu/palette as needed.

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
| UI state (window frame, minimap pinned, strip scroll, open palette/search/settings) | `ui` field of the same `state.json` | Any of: store mutation, window move/resize, minimap toggle, strip scroll, palette/search/settings show/dismiss/change |
| User shortcut overrides              | `ShortcutManager` via UserDefaults (`shortcuts.json` key)  | Settings → Shortcuts edits                           |
| Typed preferences (font size, etc.)  | `AppPreferences` over `UserDefaults`                       | Settings panes                                       |
| GridLinked conversation cache        | Disk cache file managed by `SessionDiskCache`              | Launch scan + prune                                  |
| Pane scrollback (last session)       | Inline under `Workspace.paneHistories` in `state.json`     | `captureAllPaneHistories` on terminate               |

`--state` overrides only the first two rows (they share the same file). It does not rebind shortcuts, preferences, or the GridLinked cache — those stay in their normal locations.

## Where To Start For Common Tasks

- Add a new pane content type → new file in `UI/Content/`, conforming to `WorkspaceEntryContent`, plus a new `EntryKind` case and wiring in `WorkspaceWindowController`.
- Add a new shortcut → new `ShortcutCommand` case, default in `ShortcutManager`, handler in `AppDelegate.performShortcut`, menu entry in `configureMenus`.
- Add a new search scope → extend `WorkspaceSearchController` scope enum and the snapshot providers in `WorkspaceWindowController`.
- Change state schema → bump `WorkspaceStateSnapshot.currentVersion` and decide whether old files should be rejected or migrated (today they're rejected).
- Persist a new UI surface in the snapshot → add a field to `UIState` with a tolerant `init(from decoder:)`, expose `persistedState` + `onStateChanged` on the controller, wire it in `AppDelegate.installUIStateObservers` + `currentUIState` + `applyUIState`. Choose sync vs async restore based on whether it's a window-chrome property (sync) or a floating panel / scroll-dependent call (async).
- Screenshot a UI state → check in a `state.json` fixture, run the app with `--state` + `--output` as described above. `CGRect` fields encode as `[[x,y],[w,h]]`, not a dict — get this wrong and the field silently decodes as nil.

## Do Not Assume

- Do not assume Cormac is single-surface. It has been a multiplexer for several phases now.
- Do not add a second `GhosttyRuntime` to get more terminals — create more `GhosttySurfaceView`s under the shared runtime.
- Do not mutate workspace data outside `WorkspaceStore` methods; observers rely on `notify()` to see changes.
- Do not write to `state.json` when `--state` is in play — persistence attach is intentionally skipped in that mode.
- Do not take captures before the 1.5 s delay without testing; Ghostty's first render is not synchronous with `makeKeyAndOrderFront`.
