# Cormac Agent Notes

This file describes the current state of the Cormac app so future work can start from the actual code, not the older single-surface assumptions in the README.

> **Where we're going:** `PLAN.md` tracks the multi-phase transformation of Cormac into a workspace-based terminal multiplexer (scrollable tiling stack, workspace tabs, splits, quick terminal, non-terminal entries, search, palette, minimap). Read it alongside this file and update it after each working session.

## Project Summary

Cormac is a small AppKit terminal host around `libghostty`, exposed through the vendored `GhosttyKit.xcframework`.

- Swift package executable target: `Cormac`
- Minimum platform: macOS 13
- Main app sources: `Sources/Cormac`
- Vendored Ghostty sources: `Vendor/ghostty`
- Binary dependency used by the app: `Vendor/ghostty/macos/GhosttyKit.xcframework`

## Current Runtime Model

Cormac now has a shared-runtime / multiple-surface architecture.

- `GhosttyRuntime.shared` owns a single `ghostty_app_t` and global Ghostty config.
- Each `GhosttySurfaceView` owns one `ghostty_surface_t`.
- Multiple surfaces are expected to share the same runtime.
- Focus is runtime-managed, not self-managed by each surface view.

Relevant files:

- `Sources/Cormac/GhosttyRuntime.swift`
- `Sources/Cormac/GhosttySurfaceView.swift`
- `Sources/Cormac/CormacApp.swift`

## What Is Implemented

### App Startup

`CormacApp.swift` creates a normal AppKit app with an `AppDelegate`.

- On launch it creates one window.
- If Ghostty initializes successfully, the window content is a `GhosttySurfaceView`.
- If runtime init fails, the window shows a label with the error message.

### Ghostty Runtime

`GhosttyRuntime.swift` currently handles:

- `ghostty_init`
- `ghostty_config_new` / `ghostty_config_finalize`
- `ghostty_app_new`
- app tick scheduling via the Ghostty wakeup callback
- clipboard read/write callbacks
- app activation/deactivation forwarding to Ghostty
- surface registry and active-surface tracking
- dispatch of Ghostty actions into host-level notifications

The runtime no longer assumes there is only one surface view. It stores weak surface references keyed by object identity and tracks the active surface separately.

### Surface Views

`GhosttySurfaceView.swift` currently handles:

- creation of a `ghostty_surface_t`
- focus handoff to the runtime
- mouse input
- keyboard input
- paste / copy
- display ID syncing
- backing scale updates
- resize propagation into Ghostty

Each surface view is initialized with a `GhosttySurfaceConfiguration`, which is now the reusable abstraction for creating new surfaces from scratch or from inherited Ghostty surface config.

### Host Notifications

Ghostty actions are surfaced to the host app through `NotificationCenter`.

Implemented notification names:

- `ghosttyNewWindow`
- `ghosttyNewTab`
- `ghosttyNewSplit`
- `ghosttyCloseWindow`
- `ghosttyCloseTab`
- `ghosttyCloseSurface`

User info keys:

- `surfaceConfiguration`
- `splitDirection`
- `processAlive`

These are defined in `GhosttyRuntime.swift`.

### Temporary Host Behavior

`CormacApp.swift` currently acts as a minimal host for those notifications.

- `ghosttyNewWindow`: creates a new native window with a new `GhosttySurfaceView`, using inherited Ghostty surface configuration when available.
- `ghosttyCloseWindow`, `ghosttyCloseTab`, `ghosttyCloseSurface`: currently close the owning window.
- `ghosttyNewTab` and `ghosttyNewSplit`: currently just `NSSound.beep()`.

This means the runtime layer is ready for multi-surface work, but the actual in-window split/grid UI has not been built yet.

## Important Current Limitation

Cormac is no longer conceptually single-surface, but it is still visually single-surface per window.

Today:

- one window contains one `GhosttySurfaceView`
- multiple windows work
- multiple surfaces in one window are not implemented yet

So if you are adding a 2x2 grid or split UI, you should not rework the runtime model first. The next step should be host/container UI work.

## Recommended Next Step For Multi-Surface UI

Build a host container that can own multiple `GhosttySurfaceView` instances in one window.

Likely options:

- nested `NSSplitView`
- custom grid/container view
- model-driven split tree with one `GhosttySurfaceView` per leaf

The current runtime API is already prepared for that direction:

- create new surfaces with `GhosttySurfaceView(runtime:configuration:)`
- consume `ghosttyNewSplit` notifications
- use the inherited `GhosttySurfaceConfiguration` from notification `userInfo`
- let AppKit first responder changes drive which surface is active

## Focus Model

Focus behavior is important and already partially solved:

- a surface becomes active when it becomes first responder
- mouse down makes the clicked surface first responder
- `GhosttyRuntime` ensures only the active surface gets `ghostty_surface_set_focus(..., true)`
- app activation and key-window changes are reflected back into Ghostty focus

If a future multi-surface container changes first responder behavior, it should preserve this model rather than reintroducing per-view independent focus toggles.

## Surface Configuration

`GhosttySurfaceConfiguration` is the current abstraction for surface creation.

It supports:

- font size
- working directory
- command
- environment variables
- initial input
- wait-after-command
- Ghostty surface context

It can also be initialized from `ghostty_surface_inherited_config(...)`, which is how new-window / future split flows should inherit shell state and related settings from an existing surface.

## Build / Run

Useful commands:

```bash
swift build
swift run
./Scripts/make-app-bundle.sh
open Build/Cormac.app
```

If the Ghostty xcframework needs rebuilding:

```bash
./Scripts/build-ghosttykit.sh
```

## Notes On Current Warnings

`swift build` currently succeeds, but the final link step may still print warnings from the vendored Ghostty static library about missing ImGui-related symbols in `libghostty-fat.a(ext.o)`. Those warnings are pre-existing at the vendored binary level and did not block the Cormac build in the current state.

## Do Not Assume

- Do not assume Cormac is still intentionally single-surface at the runtime level.
- Do not assume splits are handled automatically inside one `GhosttySurfaceView`.
- Do not assume `ghosttyNewSplit` is implemented in the UI; it is only exposed to the host today.
- Do not add a second Ghostty runtime just to add more visible terminals.

## Practical Mental Model

Use this model when changing the app:

- one app runtime
- many surfaces
- host app decides layout
- Ghostty provides terminal behavior and action callbacks
- Cormac is responsible for windowing, split/grid layout, and host action handling
