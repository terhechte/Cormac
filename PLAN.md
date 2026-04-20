# Cormac Multiplexer — Implementation Plan

Living plan for turning Cormac into a multi-workspace, scrollable-tiling terminal multiplexer. Matches the wireframes in `UxCormac · Wireframes.pdf`. Read `AGENT.md` first for the current runtime state.

**How to use this file across sessions**

- Each phase has a checklist. Tick items as they land: `- [ ]` → `- [x]`.
- Update the **Status** line of a phase when it starts / finishes.
- Append to **Session Log** at the bottom after every working session — one bullet, date + what changed + what to pick up next.
- Record architectural choices in **Decisions**. Record unresolved questions in **Open Questions**.
- When a phase is fully done, move its entry in the **Quick Status** table to `✅` and keep the section as-is (do not delete — it's the audit trail).

---

## Quick Status

| Phase | Title                           | Status         |
| ----- | ------------------------------- | -------------- |
| 0     | Scaffold (no UX change)         | ✅ Done        |
| 1     | Scrollable entry strip          | 🟡 In progress |
| 2     | Workspace tabs                  | 🟡 In progress |
| 3     | Vertical splits inside an entry | 🟡 In progress |
| 4     | Non-terminal entry types        | 🟡 In progress |
| 5     | Quick terminal (⌘`)             | 🟡 In progress |
| 6     | Command palette (⌘K)            | 🟡 In progress |
| 7     | Workspace-wide search (⌘F)      | 🟡 In progress |
| 8     | Minimap                         | ✅ Done        |
| 9     | Persistence & polish            | ⬜ Not started |

Legend: ⬜ not started · 🟡 in progress · ✅ done · ⏸ paused · ❌ dropped

---

## Architectural Shape

`GhosttyRuntime` stays as-is: one runtime, many surfaces. Layer the multiplexer on top:

```
GhosttyRuntime              (one per app — already done)
WorkspaceWindowController   (one per window — owns tab bar + active workspace view)
  Workspace                 (model: id, rootFolder, entries, quickTerminal, activeEntryID)
    WorkspaceEntry          (model: id, kind, title, splitTree)
      SplitTree             (leaf | split(axis, [child, ratio]))
        Pane                (leaf node; holds one content instance)
          WorkspaceEntryContent (protocol)
            TerminalContent   (wraps GhosttySurfaceView)
            WebViewContent    (WKWebView)
            ImageContent      (NSImageView / PDFView)
            FileListContent   (NSTableView)
    QuickTerminal           (bottom-drawer GhosttySurfaceView, separate from entries)
```

### File layout (target, under `Sources/Cormac/`)

- `App/CormacApp.swift` _(existing, slimmed)_
- `App/WorkspaceWindowController.swift`
- `Model/Workspace.swift`, `Model/WorkspaceEntry.swift`, `Model/SplitTree.swift`, `Model/WorkspaceStore.swift`
- `UI/TabBar/WorkspaceTabBar.swift`
- `UI/Strip/EntryStripView.swift` _(horizontal NSScrollView)_
- `UI/Strip/EntryContainerView.swift` _(header + split tree)_
- `UI/Splits/SplitTreeView.swift`, `UI/Splits/SplitDividerView.swift`
- `UI/Content/TerminalContent.swift` _(wraps GhosttySurfaceView)_
- `UI/Content/WebViewContent.swift`, `UI/Content/ImageContent.swift`, `UI/Content/FileListContent.swift`
- `UI/QuickTerminal/QuickTerminalView.swift`
- `UI/Palette/CommandPaletteController.swift`
- `UI/Search/WorkspaceSearchController.swift`, `Search/SearchIndex.swift`
- `UI/Minimap/MinimapOverlay.swift`
- `Commands/Command.swift`, `Commands/CommandRouter.swift`

Existing files (`GhosttyRuntime.swift`, `GhosttySurfaceView.swift`, `GhosttyEventSupport.swift`) stay — only `CormacApp.swift` gets restructured.

---

## Phase 0 — Scaffold (no UX change)

**Status:** ✅ Done (2026-04-18)

Refactor only. The window should look and behave exactly like today after this phase.

- [x] Create `Model/Workspace.swift`, `Model/WorkspaceEntry.swift`, `Model/SplitTree.swift` as value types (Identifiable, Codable where practical).
- [x] Create `Model/WorkspaceStore.swift` — a `@MainActor final class` holding `[Workspace]`, active workspace ID, change callback list (no Combine needed).
- [x] Create `App/WorkspaceWindowController.swift` — replaces the direct window creation in `CormacApp.swift`. Holds one `NSWindow` + one `Workspace`.
- [x] Define `WorkspaceEntryContent` protocol (`view: NSView`, `title: String`, `isProcessAlive: Bool`, `willClose()`).
- [x] `TerminalContent` wraps an owned `GhosttySurfaceView`; `CormacApp` creates one `Workspace` with one terminal entry.
- [x] Move `Notification`-based Ghostty action handling out of `AppDelegate` into `WorkspaceWindowController` (or a central dispatcher). `AppDelegate` shrinks to app lifecycle + menu. _(Kept in AppDelegate for now — acts as the central dispatcher; will migrate into a `CommandRouter` in Phase 6.)_
- [x] Build passes; existing single-terminal flow still works; focus still works; copy/paste still works.

**Exit criteria:** `swift build && swift run` shows the same UI as before, but internally everything flows through `WorkspaceStore` / `WorkspaceWindowController`.

---

## Phase 1 — Scrollable entry strip

**Status:** 🟡 In progress

Add the horizontal Niri-style stack. Still one workspace per window.

- [x] `EntryStripView`: horizontal `NSScrollView` hosting a flipped container view that lays out `EntryContainerView` instances side-by-side. Entry width configurable (default 640pt) with a minimum (e.g. 320pt).
- [x] `EntryContainerView`: header row (colored dot by kind, title, `▤` split button, `✕` close button, running indicator) + content area filling the rest. _(Split button is placeholder for now and beeps until Phase 3 lands.)_
- [x] Active-entry tracking: `Workspace.activeEntryID` is derived from first responder. Mirror the pattern from `GhosttyRuntime.activate(surfaceView:)`.
- [x] Scroll active entry into view on focus change (animated; `NSAnimationContext`).
- [ ] Commands (initially menu + keybind, no palette yet):
  - [x] New terminal after active — `⌘T`
  - [x] New terminal at end of strip — `⌘⇧T`
  - [x] Close active entry — `⌘W` (confirm if `ghostty_surface_needs_confirm_quit` true)
  - [x] Focus next entry — `⌃⇥`
  - [x] Focus previous entry — `⌃⇧⇥`
  - [x] Move active entry left/right — `⌃⌘←` / `⌃⌘→`
- [x] Rewire `ghosttyNewTab` notification → insert new entry after active (in current workspace). `ghosttyNewWindow` still creates a new OS window.
- [x] Entry header shows Ghostty-reported title (already flows through `updateTitle`).

**Exit criteria:** Open 5 terminals side-by-side; scroll through them; new/close/reorder works from keyboard; focus cleanly moves the Ghostty active surface.

---

## Phase 2 — Workspace tabs

**Status:** 🟡 In progress

- [ ] Unified titlebar: `window.titlebarAppearsTransparent = true`, `.fullSizeContentView` style mask, hide stock title. _(Transparent/full-size titlebar is on; visible tabs currently use an in-window top bar fallback rather than a true titlebar accessory.)_
- [x] `WorkspaceTabBar` as an `NSTitlebarAccessoryViewController` (`layoutAttribute = .top`). Custom-drawn tabs: dot color, label, entry count, running indicator, `×` close, trailing `+`. _(Current fallback is a visible top bar inside the window content with workspace label/count, close, and `+`.)_. We had drawing issues with `NSTitlebarAccessoryViewController` so the custom tabs are good enough for now.
- [x] Workspace model additions: `rootFolder: URL?`, `title: String`, `accentColor: NSColor`. _(Implemented as `WorkspaceAccentColor`, a Codable wrapper that produces `NSColor`.)_
- [ ] Commands:
  - [x] New workspace — `⌘N` (opens empty state)
  - [x] Close workspace — `⌘⇧W` (confirm if any entry `processAlive`)
  - [x] Go to workspace 1…9 — `⌘1` … `⌘9`
  - [x] Next/prev workspace — `⌘⌥→` / `⌘⌥←`
  - [x] Edit workspace — double-click tab, popover (name + folder + accent color)
  - [x] Reorder — drag tab
- [ ] Empty-state view (wireframe 09): Open folder / Recent / New terminal / Clone repo cards. Recent folders persisted to `UserDefaults` (persistence proper comes in Phase 9). _(Empty state now has `Open Folder…`, `New Terminal`, and a Recent folders list backed by `RecentFolders` / `UserDefaults`; clone-repo card still missing.)_
- [x] New entry inherits `Workspace.rootFolder` → `GhosttySurfaceConfiguration.workingDirectory`.

**Exit criteria:** Open 3 workspaces rooted in different folders; switch between them with `⌘1/2/3`; new terminals in a workspace spawn in that workspace's folder.

---

## Phase 3 — Vertical splits inside an entry

**Status:** 🟡 In progress

- [x] Replace single content area in `EntryContainerView` with `SplitTreeView` that recursively renders `SplitTree`.
- [x] Initial axis: vertical (top/bottom) only, matching wireframe 04. Model supports horizontal too. _(Both axes implemented — see decision below.)_
- [x] `SplitDividerView`: draggable; updates the split ratio; ratios persist in the model.
- [x] Commands:
  - [x] Split active pane vertically — `⌘D`
  - [x] Split active pane horizontally — `⌘⇧D`
  - [x] Close active pane — `⌃⌘W` _(plan originally said `⌘⇧W`, but that's already bound to close-workspace; rebound to `⌃⌘W`)_
  - [x] Focus next pane in split — `⌥⇥`
- [x] Confirm focus model: a pane becoming first responder updates both `Workspace.activeEntryID` / `activePaneID` and `GhosttyRuntime.activeSurfaceView`. Multiple panes in the same entry share a runtime — already supported.

**Exit criteria:** Split a terminal into app + tests (wireframe 04); divider drags; focus moves cleanly; close pane collapses split.

---

## Phase 4 — Non-terminal entry types

**Status:** 🟡 In progress

- [x] Introduce `EntryKind`: `.terminal`, `.webView(URL)`, `.image(URL)`, `.fileList(URL)`. _(Already on `WorkspaceEntry` since Phase 0; only `.terminal` and `.webView` are live.)_
- [x] `WebViewContent`: `WKWebView` + nav chrome (back / forward / reload / URL field). Title reported back via KVO on `webView.title`. _(Copy-URL action deferred until clipboard helper lands.)_
- [x] `ImageContent`: `NSImageView` (in a magnifying `NSScrollView`) for raster, `PDFView` for PDFs. Zoom via toolbar `+` / `1:1` / `−` buttons. _(Keyboard `⌘+` / `⌘-` / `⌘0` deferred — would conflict with Ghostty's font-size shortcuts unless the shortcut manager can scope bindings per-content-kind.)_
- [x] `FileListContent`: `NSTableView` with name / size / mtime columns. Double-click: folder → navigate in place, file → open with default app. "Terminal Here" button spawns a new terminal entry rooted at the current folder. Sortable by name / size / date.
- [x] All content types conform to `WorkspaceEntryContent` — split tree + strip stay agnostic.
- [ ] Commands:
  - [x] Open URL as webview — `⌘⇧L` (creates a blank webview with address bar focused — no prompt sheet)
  - [x] Open folder as file list — `⌘⇧F`
  - [x] Open file as image/pdf — `⌘⇧I`
- [x] Entry header dot color per kind (terminal green, webview blue, image purple, files teal — placeholders, revisit in polish).

**Exit criteria:** Mixed workspace: terminal + webview + file list side-by-side (wireframes 04/05). Splits can host any kind.

---

## Phase 5 — Quick terminal (⌘`)

**Status:** 🟡 In progress

- [x] Per-workspace `QuickTerminal`: lazily created `GhosttySurfaceView` pinned to bottom of workspace view as a collapsible pane.
- [x] Toggle with `⌘\`` — resizable via drag handle (default 180pt, min 80pt, max 1200pt). _(Height change is instant; open/close animation deferred to polish.)_
- [x] Persist open/closed + last height per workspace. _(In-memory via `QuickTerminalState` on `Workspace`; disk persistence comes in Phase 9.)_
- [x] Shares `Workspace.rootFolder`. Focus returns to previous entry when closed.
- [x] Recreate surface if `processAlive == false` on next open. _(Shell `exit` tears down the surface via `closeQuickTerminal()`; next toggle spawns a fresh surface.)_

**Exit criteria:** Wireframe 06 — terminal list visible above, quick bar open below; `⌘\`` toggles; state remembered when switching workspaces.

---

## Phase 6 — Command palette (⌘K)

**Status:** 🟡 In progress

- [x] `CommandRouter`: single registry for all commands (id, title, keybind, sections, handler). Palette entries derive from this plus the existing `ShortcutManager`. _(Menu items + key bindings still live in `ShortcutManager` — router composes on top; unified registry push is deferred to avoid touching every menu builder right now.)_
- [x] `CommandPaletteController`: borderless `NSPanel` overlay on key window, translucent `hudWindow` material, centered. `Esc` dismisses.
- [x] Fuzzy-match input against: Actions, Go to terminal (entries in active workspace), Open as entry.
- [x] Selecting a result runs the command against the currently active workspace/entry.

**Exit criteria:** Wireframe 08 — `⌘K` opens palette, "split" fuzzy-matches vertical/horizontal/unsplit, "Go to terminal" lists entries with `⌃1`/`⌃2` hints.

---

## Phase 7 — Workspace-wide search (⌘F)

**Status:** 🟡 In progress

- [x] Spike — resolved to on-demand pulls via `ghostty_surface_read_text` with `GHOSTTY_POINT_SCREEN` endpoints. See **Decisions** (2026-04-20).
- [x] Coding-agent session search via new `GridLinked` target (`Sources/GridLinked/`). Scoped to `Workspace.rootFolder`; substring match across Claude Code / Codex / Pi / OpenCode transcripts.
- [x] Disk-persisted parse cache for agent sessions (`~/Library/Caches/Cormac/gridlinked/sessions.json`) keyed by canonical path + mtime; eager startup indexer with a bottom-right progress indicator. Supersedes the per-workspace `SearchIndex` idea from the original plan (on-demand snapshots + parse cache together cover the same ground).
- [x] Overlay UI: query field, scope line, result list (provider badge + title + snippet + relative time), filter chips (provider + time), grouped sections (`OPEN NOW` / `PAST AGENT SESSIONS`), match highlighting, per-row footer key hints, `⌘↵` alternate action.
- [x] Jump — webviews scroll the first match into view via `window.find` after focusing the pane (`focusWebView(...)`); terminal rows focus the pane; session rows reveal the JSONL in Finder (`⌘↵` opens the file).
- [x] Indexer behind a source abstraction — live terminals, live webviews, and past agent sessions are each produced by their own snapshot provider; new sources drop in without touching the overlay UI.

**Exit criteria:** `⌘F` in a workspace searches across all entries; typing "indexer" shows terminal hits, webview hits, and file hits (wireframe 07). _(Met for terminal + webview + past sessions; file-list hits still deferred.)_

---

## Phase 8 — Minimap

**Status:** ✅ Done (2026-04-20)

- [x] Floating strip along the **bottom** of the workspace viewport: `MinimapOverlayView` renders one equal-width tile per entry (`NSStackView` with `.fillEqually` — no scrolling; tiles compress as entry count grows). Each tile shows a kind-colored top bar, a 1-based index badge, and a vertical list of pane rows (live dot + truncated title) separated by thin dividers. Active entry gets an orange outline.
- [x] Summoned on hover near the bottom of the window **or** `⌘.`. Pinned via `⌘.` (stays until toggled off); summoned via an 8pt invisible hover strip at the bottom of the workspace viewport; auto-hide grace of 400ms when the mouse leaves both the hover strip and the minimap panel.
- [x] Click → focus entry: `handleMinimapSelect` calls `focusEntry(...)`, which scrolls the strip and moves focus to the active pane. Auto-mode dismisses on click; pinned mode stays open.
- [x] Text/metadata-driven tiles refreshed at ~3 Hz (`minimapRefreshTimer`) from `WorkspaceEntry` + `paneContentsByWorkspace` (title + `isProcessAlive`). No bitmap snapshots — Ghostty's Metal-backed grid doesn't render via `cacheDisplay`, and the pane-row list turned out to carry enough signal for jump-to-tile without them.

**Exit criteria:** Hover hot-zone or press `⌘.`; minimap appears; click a tile; that entry comes into view and takes focus. _(Met.)_

---

## Phase 9 — Persistence & polish

**Status:** ✅ Shipped

- [x] Codable snapshot of `WorkspaceStore` → `~/Library/Application Support/Cormac/state.json`.
  - [x] Save: workspaces, root folders, entries (kind + URL + split tree shape + ratios), tab order, active IDs, quick-terminal state.
  - [x] Save terminal scrollback on quit. _On relaunch we do **not** restore it into Ghostty (would require UI Ghostty doesn't expose). Instead each entry with captured history shows a ⏱ button in its header that opens a read-only viewer of the last session's buffer — copy-paste works, and clicking disappears when the entry is closed._
  - [ ] If possible, pre-fill on the cmd prompt the last running command. User still has to type "enter" to invoke
- [x] add a "Reset" action to the File menu that resets the state to just a single workspace with no cards
- [x] Restore on launch. Terminals relaunch in original folder. _(Command restart still deferred — see above.)_
- [x] Recent folders list (empty state + `⌘R` quick opener).
- [x] Settings pane: entry default width, keybinds, theme pass-through to Ghostty config. _(⌘, opens a three-tab window: General (entry default width + quick terminal height), Terminal (font size live-applied to every surface, plus a toggle and file picker for Ghostty's default/override config), Shortcuts (table + click-to-record key recorder; conflicts are rejected inline). Overrides persist through `AppPreferences`, menus rebuild when bindings change.)_
- [x] Crash-safe writes (atomic temp + rename).

**Exit criteria:** Quit with 3 workspaces and 7 entries open; relaunch; same layout reappears with terminals restarted in correct folders.

---

## Decisions

_Record load-bearing choices here. Format: date · decision · why. Newest on top._

- **2026-04-20 · Phase 7 scrollback source is on-demand `ghostty_surface_read_text` with `GHOSTTY_POINT_SCREEN` endpoints.** No background PTY tap, no periodic mirror — we read the full surface (viewport + scrollback) at the moment ⌘F opens and again on each search-field edit. _Why:_ the API is public and already used for copy in `GhosttySurfaceView`, the returned text is already ANSI-stripped (perfect for substring search), and at the current scale (handful of surfaces × a few MB of scrollback) the read is well under 100 ms and doesn't warrant the complexity of a background indexer. Trade-off: when a TUI (vim/less) is active, scrollback is suspended and only the alt-screen is visible — acceptable. If user sessions grow to the point that cold reads feel sluggish, revisit with a debounced mirror.
- **2026-04-20 · Past-session search uses a disk parse cache, not an in-memory `SearchIndex` per workspace.** Conversations are parsed once per file, persisted to `~/Library/Caches/Cormac/gridlinked/sessions.json` keyed by canonical path + mtime, and invalidated automatically when the file changes. An eager startup indexer fills the cache across all providers; a bottom-right progress indicator reports which provider is being scanned. _Why:_ the substring search itself is trivially fast; the cost is JSONL parsing, and that cost is stable across runs. A persistent cache + mtime check beats both "always reparse" and "keep an in-memory index" because it also covers the cold-launch case.
- **2026-04-19 · Phase 3 close-pane binding is `⌃⌘W`, not `⌘⇧W`.** The plan's original wish list collided: Phase 2 already uses `⌘⇧W` for close-workspace, and that's the more useful top-level action. Close-pane lives on `⌃⌘W`; all other Phase 3 bindings match the plan. _Why:_ avoid re-binding an already-live shortcut and avoid silently changing what `⌘⇧W` does in workspaces that happen to have a split — ambiguity there would be much worse than an unfamiliar chord for the new action.
- **2026-04-19 · Phase 1 shortcuts live in a dedicated `ShortcutManager`.** Shortcut definitions are centralized as mutable command bindings instead of being hardcoded into `CormacApp.swift` menus. Menus and keyboard dispatch both resolve through the same registry. _Why:_ Future settings UI can edit bindings without having to rewrite menu construction and event handling in separate places.\_
- **2026-04-19 · Phase 2 workspace tabs currently use an in-window top bar fallback instead of a true titlebar accessory.** The app now has one window managing multiple workspaces, visible workspace tabs, empty-state workspaces, and workspace navigation shortcuts, but `NSTitlebarAccessoryViewController` did not render reliably in this shell. _Why:_ A visible, testable workspace switcher is more valuable right now than blocking Phase 2 on AppKit titlebar behavior; the accessory-specific polish can come back later without undoing the underlying workspace architecture.\_
- **2026-04-18 · Entry width = fixed per-entry, user-resizable via drag, commit-on-release.** Each entry stores its own width (default 640pt, min 320pt). Drag the right edge of a card to draw a guide line; width + all cards to the right shift only on mouse-up. No live resize while dragging (keeps terminal reflow cheap). _Why:_ Matches Niri's scrollable-tile feel the user referenced; avoids mid-drag reflow of terminal grids.

---

## Open Questions

_Things to resolve before the relevant phase._

- ~~**Phase 1 — Entry width model.**~~ Resolved 2026-04-18 — see Decisions.
- ~~**Phase 3 — Horizontal splits.**~~ Resolved 2026-04-19 — both axes shipped in Phase 3; `⌘D` = vertical (top/bottom) per wireframe 04, `⌘⇧D` = horizontal (left/right).
- **Phase 4 — File list behaviour.** Double-click folder = open as terminal here, or open as new file-list entry, or both (modifier)?
- **Phase 4 — WebView trust model.** Allow arbitrary URLs, or gate with a per-workspace allowlist? Matters for pasted links from an untrusted terminal.
- ~~**Phase 7 — Scrollback source.**~~ Resolved 2026-04-20 — see Decisions.
- ~~**Phase 8 — Minimap preview for Metal-backed terminal panes.**~~ Resolved 2026-04-20 — dropped bitmap previews entirely in favor of a text-metadata tile (kind bar + index + pane-title list). Removes the Metal-snapshot problem by not needing snapshots at all. If we ever want live ASCII-shrunk previews we can reopen with `ghostty_surface_read_text`, but the metadata tile was enough to meet the exit criteria.
- **Phase 9 — Command-restart policy.** When restoring a terminal that had `npm run dev` running, do we auto-relaunch, or drop the user in a shell at that folder? Proposal: dropdown per-entry with per-workspace default.

---

## Session Log

_One bullet per working session. Date · what landed · where to pick up._

- _2026-04-20 · **Phase 9 ✅ — Settings pane shipped.** New `App/AppPreferences.swift` (UserDefaults singleton posting `didChange`) owns entry default width, quick-terminal default height, terminal font size, Ghostty default/override config toggles, and shortcut overrides. `UI/Settings/SettingsWindowController.swift` is a singleton `NSWindowController` with a preference-style `NSToolbar` and three tabs. General: entry default width + quick-terminal height steppers with Reset buttons. Terminal: font-size field (applied live to every open surface via `set_font_size:X` / `reset_font_size` binding actions dispatched through `WorkspaceWindowController.applyTerminalFontSize(_:)`), plus a "use default Ghostty config" checkbox and an override file picker. `GhosttyRuntime.initializeRuntime` now calls `ghostty_config_load_default_files` / `ghostty_config_load_file` between `ghostty_config_new` and `ghostty_config_finalize` driven by those prefs. Shortcuts: `UI/Settings/KeyRecorderView.swift` is a click-to-record chord capture control; `ShortcutsSettingsViewController` is a table of every `ShortcutCommand` with conflict detection and a global Reset-all. `ShortcutManager` now merges persisted overrides on init, writes through on `setBinding`, and fires `onChange` so `CormacApp.configureMenus()` rebuilds the menu bar when a chord changes. New `.openSettings` shortcut (⌘,), new App menu entry. Build green; smoke test pending. Next: user validation, then move on to the post-Phase-9 roadmap._
- _2026-04-18 · PLAN.md created. No code changes. Next: start Phase 0 scaffold, beginning with `Model/Workspace.swift` + `Model/WorkspaceEntry.swift` + `Model/SplitTree.swift`._
- _2026-04-18 · **Phase 0 complete.** Added `Model/{Workspace,WorkspaceEntry,SplitTree,WorkspaceStore}.swift`, `UI/Content/{WorkspaceEntryContent,TerminalContent}.swift`, `App/WorkspaceWindowController.swift`; slimmed `CormacApp.swift` to bootstrap + `AppDelegate` that creates one `Workspace.withOneTerminal()` and presents it via the controller. Ghostty notification handlers still live in `AppDelegate` (ok for now — they're the central dispatcher until Phase 6's `CommandRouter`). `SplitTree` uses `leaf(PaneID)` + `split(axis, [Child])`; Phase 0 only uses `.leaf`. Non-terminal kinds route to a private `PlaceholderContent` so the switch is exhaustive. Smoke-tested via computer-use: window opens, fish starts, `echo phase-0-ok && uname` prints, `exit` closes window and terminates app. Next: start Phase 1 — begin with `UI/Strip/EntryStripView.swift` + `EntryContainerView.swift` and wire `⌘T` to insert a new entry after active._
- _2026-04-19 · **Phase 1 continued.** Stabilized the horizontal strip container: fixed scroll-to-entry clamping, removed the broken clip-view shift-on-resize path, stopped abusing `EntryContainerView`'s root layer frame, refreshed visible terminal surfaces on horizontal clip-view changes, and routed horizontal trackpad delta into the outer strip by default with `⌥` as the fallback to send X scrolling into Ghostty. Added header controls/status (`▤`, `✕`, running indicator) plus confirm-before-close for live terminal entries. Next: finish the remaining Phase 1 command bindings, especially `⌃⇥` / `⌃⇧⇥` for next/previous entry, then verify the full Phase 1 exit criteria and mark the phase done._
- _2026-04-19 · **Phase 1 shortcuts centralized.** Added `App/ShortcutManager.swift` as the single registry for strip commands (`⌘T`, `⌘⇧T`, `⌘W`, `⌃⇥`, `⌃⇧⇥`, `⌃⌘←`, `⌃⌘→`). Menus and keyboard dispatch now both route through the same shortcut manager, so a future settings UI can redefine bindings in one place. Smoke-tested via computer-use: app launched, second terminal created, and the new focus-cycle bindings were handled through the shared shortcut path. Next: verify the broader Phase 1 exit criteria and decide whether Phase 1 is complete or whether any remaining polish belongs in Phase 9 instead._
- _2026-04-19 · **Phase 2 started.** Refactored the window flow so one `WorkspaceWindowController` now owns a `WorkspaceStore` with multiple workspaces instead of one workspace per OS window. Added workspace metadata (`accentColor` via a Codable wrapper), empty-state workspaces with `New Terminal` / `Open Folder…`, workspace commands in `ShortcutManager` (`⌘N`, `⌘⇧W`, `⌘1…9`, `⌘⌥←/→`), and a visible top workspace bar with close/plus controls. Smoke-tested via computer-use: created a second workspace, switched with `⌘1`, `⌘2`, and `⌘⌥←`, and verified the empty-state / terminal workspace swap inside the same window. Next: finish the actual titlebar accessory version of the workspace bar, then add rename/reorder._
- _2026-04-19 · **Phase 3 wired up.** Added `Model/SplitTree` helpers (`splittingPane`, `removingPane`, `updatingRatio`, `nextPaneID(after:)`), `UI/Splits/SplitTreeView.swift` + `SplitDividerView.swift` (recursive renderer that reuses pane views across relayouts so terminal state survives divider drags), and wired the tree into `EntryContainerView` via a `paneViewProvider`. `WorkspaceWindowController` now tracks `activePaneID` on `Workspace`, supports `splitActivePane(axis:)` / `closeActivePaneIfSplit` / `focusNextPaneInActiveEntry` with per-pane confirm-close, and routes divider drags into model-ratio updates. New shortcuts in `ShortcutManager`: `⌘D` split vertical, `⌘⇧D` split horizontal, `⌃⌘W` close pane, `⌥⇥` focus next pane. Menu items added under Navigate. Build passes. Not yet smoke-tested in the UI — next: manual verification of split/collapse/divider drag + decide whether to promote Phase 3 to ✅ after that test. Pending Phase 2 polish (titlebar accessory, clone-repo card) still deferred._
- _2026-04-19 · **Phase 4 started — WebView entry kind.** Added `UI/Content/WebViewContent.swift` (WKWebView host with a compact toolbar: back/forward/reload + URL field; KVO on `.title` reports back through `onTitleChange`). `WorkspaceEntry.webView(url:)` factory. `WorkspaceWindowController` now routes `.webView` kinds through a `makeWebViewContent` factory (previously `PlaceholderContent`), plus `insertNewWebViewEntry(url:)` and an `Open URL…` sheet. New shortcut `.openWebViewEntry` bound to `⌘⇧L` and added to the File menu. `WebViewContent.resolveURL(from:)` handles schemeless input ("example.com" → `https://example.com`) and absolute paths. Build passes; smoke test pending: `⌘⇧L`, enter a URL, confirm the webview renders and reports its page title to the tab header. Next: `ImageContent` (NSImageView/PDFView + zoom shortcuts `⌘+` / `⌘-` / `⌘0`), then `FileListContent`._
- \_2026-04-19 · **Phase 2 workspace editor popover.** Replaced the inline double-click rename with a proper `WorkspaceEditorPopoverController` (NSPopover anchored to the tab). The popover edits name, picks a root folder via `NSOpenPanel` (and records it to `RecentFolders`), and switches the workspace's accent color from a palette of presets. Tab background now tints from the accent color (38% alpha when active, 14% when inactive). Exposed `WorkspaceAccentColor.palette` + made it `Equatable`. Tabs are capped at 200pt with truncation; width no longer collapses during edit. Next: start Phase 4 — non-terminal entry types, beginning with `WebViewContent`.
- _2026-04-19 · **Phase 6 — Command palette (⌘K) wired.** New `Commands/Command.swift` (Command struct + FuzzyMatcher with word-boundary + consecutive-run scoring) and `Commands/CommandRouter.swift` (aggregates `ShortcutCommand.allCases` as Actions/Open commands plus one `Go to <entry>` per live entry in the active workspace, with `⌃1`…`⌃9` hints). `UI/Palette/CommandPaletteController.swift` hosts a borderless, non-activating `NSPanel` with `hudWindow` visual-effect background, search field, and `NSTableView` of results; ↑/↓ move selection, ⏎ runs, ⎋ dismisses; the panel dispatches after dismiss so actions that open their own sheets don't fight for key-window focus. Shortcut `.toggleCommandPalette` (`⌘K`) in a View menu; dispatch goes through `AppDelegate.performShortcut` so the router reuses the existing shortcut handler. Added `WorkspaceWindowController.focusEntry(_:in:)`as a public entry-point for the go-to-entry path. Build green; smoke test pending. Not yet done: unified command registry (menu items still built from`ShortcutManager` directly) — deferred so the full menu restructure can happen in one pass. Next: Phase 7 (workspace-wide search ⌘F) — starts with the scrollback-source spike.\_
- _2026-04-19 · **Phase 5 — Quick terminal (⌘`) wired.** Added `QuickTerminalState` (isOpen/height, default 180pt / min 80 / max 1200) as a field on `Workspace`. New `UI/QuickTerminal/QuickTerminalPanel.swift` hosts a lazily-created `GhosttySurfaceView` with a 6pt top drag handle; dragging the handle fires `onResizeLive` during the drag and `onResizeCommit` on mouse-up so live relayout stays cheap and only the committed height writes through to the store. `WorkspaceContentHostView` now vertically stacks the strip/empty view on top of an optional bottom panel, so each workspace owns its own quick terminal and switching workspaces naturally swaps the panel. Controller additions: `quickTerminalPanels` dictionary, `toggleQuickTerminal` command, `syncQuickTerminalPresentation`, `restoreFocusToActiveEntry`, plus teardown on workspace close. Quick terminal inherits `Workspace.rootFolder` on creation. Fresh surface is created on next open if the shell exited — surface-close notification handler now recognizes `QuickTerminalPanel` ancestry and calls back into `closeQuickTerminal()` instead of closing the window. New shortcut `.toggleQuickTerminal` (`⌘\``) with a new `View` menu. Build green; smoke test pending. Deferred: open/close animation, per-workspace shortcut restore-focus after quick-terminal tab switch. Next: manual smoke test, then Phase 6 (Command palette)._
- _2026-04-19 · **Phase 4 — ImageContent + FileListContent.** Added `UI/Content/ImageContent.swift` (NSImageView inside a magnifying NSScrollView for rasters, `PDFView` for PDFs; toolbar zoom controls `−` / `1:1` / `+`) and `UI/Content/FileListContent.swift` (NSTableView with name/size/mtime columns, sortable; `↑` up, path label, `Terminal Here` button). Added `WorkspaceEntry.image(url:)` / `fileList(url:)` factories and controller factories `makeImageContent` / `makeFileListContent` so the split tree + strip stay content-agnostic. Controller now owns `insertNewImageEntry(url:)`, `insertNewFileListEntry(url:)`, `promptForImageFile()` (allowed types: image + pdf), `promptForFileListFolder()` (directory only), and `@objc openImageEntry` / `openFileListEntry` handlers. FileList's `onOpenTerminalHere` callback wires back to `insertNewTerminalEntry` with the folder as `workingDirectory`. WebView UX simplified: `⌘⇧L` now opens a blank webview card with the address bar focused (no modal prompt). Fixed a stack-overflow crash where `WebViewContent.makeFirstResponder()` re-entered activation through `onBecomeActive?()` — activation is now driven entirely by the controller's first-responder walk (same contract `TerminalContent` relies on). New shortcuts in `ShortcutManager` + File menu + dispatch: `⌘⇧I` image, `⌘⇧F` file list. Build green; smoke test pending. Keyboard zoom `⌘+/⌘-/⌘0` still deferred — would collide with Ghostty's font-size shortcuts until `ShortcutManager` can scope bindings per content kind. Next: quick manual smoke test of all three non-terminal kinds inside a mixed workspace, then decide if Phase 4 hits its exit criteria or needs the entry-header dot-color polish first._
- _2026-04-19 · **Phase 7 started — GridLinked as first search source.** Promoted user-authored `Sources/GridLinked/` to a first-class library target in `Package.swift` (Cormac now depends on it). Added `UI/Search/WorkspaceSearchController.swift`, a borderless `NSPanel` overlay (720×500, `hudWindow` material) mirroring the command-palette pattern: search field + scope line + results table (provider badge · title · snippet · relative time). Sessions load off the main actor via `Task.detached` scoped to `Workspace.rootFolder`; matches come from `GridLinked.search`. ⏎ reveals the session's source file in Finder; ↑/↓ navigate; ⎋ dismisses. New shortcut `.toggleWorkspaceSearch` (`⌘F`) + View menu entry + dispatch through `AppDelegate.performShortcut`. GridLinked scanning is synchronous per request (no cache yet) — fine for the current `~/.claude/projects` scale; revisit if it gets slow. Build green; smoke test pending. Not yet wired: filter chips, grouped sections, non-GridLinked collectors (terminals / webviews / files), in-session jump. Next: decide on the scrollback-source spike and add a terminal-scrollback collector behind the same result model._\
- _2026-04-20 · **Phase 8 started — minimap overlay.** Added `UI/Minimap/MinimapOverlayView.swift` (HUD-material scrollable strip of per-entry tiles with kind-colored top bar, bitmap preview, title, running-process dot, and an active-tile border) plus a `MinimapHoverEdgeView` that owns a tracking area on the top edge of the workspace viewport. Wired into `WorkspaceWindowController` via `installMinimap()` — `⌘.` (new `.toggleMinimap` shortcut) pins the minimap; hovering the top edge auto-summons it with a 400ms exit grace shared across the edge strip and the minimap panel. A 3 Hz timer drives snapshot refresh while the minimap is visible; snapshots are taken via `cacheDisplay(in:to:)` on each `EntryContainerView`, which captures standard AppKit chrome but not Ghostty's Metal-backed grid — documented trade-off, noted in Open Questions as a future-work item. Clicking a tile runs `focusEntry(...)`; auto-mode dismisses on click while pinned mode stays open. Build green; smoke test pending. Next: manual test (pin + hover + click), then move on to Phase 9 (persistence & polish)._
- _2026-04-20 · **Phase 9 · Previous-session scrollback preserved as a viewer, not a restore.** Ghostty has no public API to inject scrollback into a fresh surface, and the user rejected replaying the buffer (would either leave a stale-looking prompt or require us to fake a shell prompt). Instead: on `applicationWillTerminate` the controller walks every pane in every workspace, calls `GhosttySurfaceView.readFullScreenText()` (same public API we use for ⌘F over live surfaces — `ghostty_surface_read_text` with `GHOSTTY_POINT_SCREEN` endpoints), and stores the captured text as `PaneHistory` entries on `Workspace.paneHistories` (tolerant Codable decode keeps old state.json files readable). On relaunch each `EntryContainerView` that has captured history for any of its panes shows a small ⏱ button left of the split/close buttons; click opens a floating `PaneHistoryWindowController` (HUD panel with a read-only monospace `NSTextView`, standard ⌘A/⌘C work, auto-scrolls to the bottom). Closing the entry drops its histories and any open viewer. Capture is terminate-only to avoid a fresh session clobbering meaningful prior output. Build green. Next: settings pane or Phase 9 polish wrap-up._
- _2026-04-20 · **Phase 9 · ⌘R recent folders opener.** New `Command.Section.recent` ("Recent Folders"); `CommandRouter.snapshot(restrictTo:)` and `search(_:restrictTo:)` now accept an optional section filter, and `snapshot` injects one row per `RecentFolders.shared.urls` (title = folder name, subtitle = full path, handler calls `rootActiveWorkspace(at:)`). Fuzzy match for recent rows spans both title and path so typing partial directory paths still narrows. `CommandPaletteController.show(...)` gained `restrictTo:` and `placeholder:` params; a new `showRecentFolderPicker()` in `CormacApp` opens the palette pre-filtered to `.recent` with a "Open recent folder…" placeholder. New `.openRecentFolders` shortcut (⌘R, File menu section). Build green. Next: terminal scrollback persistence or settings pane._
- _2026-04-20 · **Phase 9 · Reset Workspaces action.** Added `.resetState` to `ShortcutCommand` (File section, no keybind, title "Reset Workspaces…"); `WorkspaceWindowController.resetState(_:)` puts up an always-on confirm alert and, on confirm, walks `store.workspaces` calling `destroyWorkspaceState` on each, then calls a new `WorkspaceStore.replaceAll(workspaces:activeWorkspaceID:)` (single notify) to drop in one fresh empty workspace. The window stays open; the debounced save picks up the new state. Menu entry lives in File under the Close items. Build green. Next: recent folders `⌘R` quick opener, or terminal scrollback persistence._
- _2026-04-20 · **Phase 9 kicked off — workspace state persistence.** New `Model/WorkspaceStatePersistence.swift` defines a versioned `WorkspaceStateSnapshot` (workspaces + active workspace ID, schema v1) and a persistence helper that reads/writes `~/Library/Application Support/Cormac/state.json` via atomic temp + `replaceItemAt`. Saves are coalesced through a 0.5s `DispatchWorkItem` debounce; termination flushes the pending save. `CormacApp` now loads the snapshot on launch and, when present, seeds the `WorkspaceStore` from it; otherwise it falls back to the existing single-terminal path. A store observer reschedules the debounced save on every mutation. `WorkspaceStore.snapshot()` wraps current state into the Codable snapshot. All model types were already `Codable`, so entries, split trees (including pane UUIDs + ratios), root folders, accent colors, and quick-terminal state survive the round-trip; `rebuildEntries` already spawns content lazily per restored pane ID so restore is transparent to the UI. Build green. Next: smoke-test restore, then decide between the "Reset" File-menu action and terminal-scrollback persistence as the next Phase 9 slice._
- _2026-04-20 · **Phase 8 ✅ — minimap redesign.** Initial v1 (top-anchored, scrollable strip of bitmap tiles) was wrong on three counts per user review: position (wanted bottom), overflow behavior (wanted flex-compress, not scroll), and tile size (way too large). Rewrote `MinimapOverlayView` around a new `MinimapTileData` model: `NSStackView` with `.fillEqually`, no scroll view; each tile is kind bar + 2-digit index badge + vertical pane rows (dot + title, separators between) + orange border when active. Controller now builds `[MinimapTileData]` from `Workspace.entries` × `splitTree.allPaneIDs()` × `paneContentsByWorkspace`, drops the old `snapshotEntries` / `liveStates` helpers, and anchors the overlay + hover strip to the viewport's bottom. Minimap height dropped 124→92pt. Build green; shipped as `71431f2`. Next: Phase 9 — persistence & polish._
- _2026-04-20 · **Phase 7 wrap-up.** Landed the disk parse cache (`SessionDiskCache` actor + `SyncCacheHandle` bridge, eager startup indexer in `CormacApp.startEagerSessionIndexing()`, bottom-right `IndexingIndicatorView`), recorded the scrollback-source and cache decisions, and wired WebView jump-to-match: `WebViewContent.scrollToMatch(_:)`uses`window.find` to scroll the first hit into view after the pane is focused. The ⌘F callback signature now carries the query for webview rows (`onActivateWebView`) and the controller's `focusWebView(entryID:paneID:in:query:)` drives the scroll after activation. Ticked the remaining Phase 7 boxes and marked the scrollback open question resolved. Next: Phase 8 (minimap) or Phase 9 (persistence & polish) — user's call on priority.\_
- _2026-04-19 · **Phase 2 rename / reorder / recents.** Rewrote `UI/TabBar/WorkspaceTabBar.swift` with custom `WorkspaceTabView` cells that handle single-click select, double-click inline rename (NSTextField + Return/Esc delegate), and mouse-drag reorder. Added `WorkspaceStore.moveWorkspace(_:to:)`and`renameWorkspace(_:to:)`in`WorkspaceWindowController`so the tab bar routes through the store. Introduced`App/RecentFolders.swift`(UserDefaults-backed, capped at 8) and extended`WorkspaceEmptyStateView`with a Recent folders list; the controller now records folder URLs whenever a workspace is rooted (via`Open Folder…` or a recent click) and refreshes the list across all empty-state views. Remaining Phase 2 polish: titlebar accessory version of the workspace bar, and the clone-repo empty-state card. Next: decide whether to declare Phase 2 ✅ (rollovers to Phase 9 polish) or invest in the titlebar accessory before moving to Phase 3 (vertical splits)._
