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

Running the bundled app gives Ghostty access to its `terminfo` database and shell-integration resources. The package intentionally starts as a single-window, single-surface terminal so it stays small and easy to customize. The host runtime and surface view live in `Sources/Cormac/GhosttyRuntime.swift` and `Sources/Cormac/GhosttySurfaceView.swift`.
