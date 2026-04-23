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
swift run
```

3. Create a macOS app bundle with Ghostty resources:

```bash
./Scripts/make-app-bundle.sh
open Build/Cormac.app
```

Running the bundled app gives Ghostty access to its `terminfo` database and shell-integration resources. The host runtime and surface view live in `Sources/Cormac/GhosttyRuntime.swift` and `Sources/Cormac/GhosttySurfaceView.swift`; everything above that layer is a workspace-based multiplexer UI (see `AGENT.md` for the full architecture).

## CLI Flags

The bundled binary accepts two optional flags for scripted UI verification:

- `--state <path>` — load the initial workspace snapshot from the given JSON file instead of `~/Library/Application Support/Cormac/state.json`. No writes go back to the fixture.
- `--output <path>` — 1.5 s after launch, capture the main window to a PNG at the given path and terminate.

```bash
Build/Cormac.app/Contents/MacOS/Cormac \
    --state  /tmp/fixture-state.json \
    --output /tmp/shot.png
```

## State Persistence

On normal launches the app writes `~/Library/Application Support/Cormac/state.json` (schema version 2, atomic write, 0.5 s debounce). The snapshot covers the full workspace model *and* ephemeral UI state — window frame, minimap pinned flag, per-workspace strip scroll offsets, and the query/selection of any open command palette / search modal / settings window. Relaunching restores all of it. v1 files from earlier builds are rejected; delete the file to start fresh.
