# Cormac

`Cormac` is a Swift package AppKit terminal host that embeds `libghostty` via a locally built `GhosttyKit.xcframework`.

## Project Layout

- `Vendor/ghostty`: source checkout of [ghostty-org/ghostty](https://github.com/ghostty-org/ghostty)
- `Vendor/ghostty/macos/GhosttyKit.xcframework`: native macOS Ghostty binary built from that source
- `Sources/Cormac`: the minimal AppKit host application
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
