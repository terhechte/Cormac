# CormacVimBindings

`CormacVimBindings` is a deterministic vim-style input engine for Cormac cards.
It owns modal state and key parsing, while each card owns the meaning of a
command.

The default mode is `.insert`, so adopting the engine should not change a card's
current behavior until the host maps a non-Escape shortcut to
`VimKeyStroke.modeToggle`.

## Concepts

- `VimEngine` stores mode, pending counts, and pending prefixes such as `g`.
- `VimKeyStroke` is a neutral key representation. AppKit code should translate
  `NSEvent` into this type.
- `VimCommand` is semantic, for example `.move(.down, count: 5)` or
  `.copySelection`. Browser and diff-style hosts can also opt into semantic
  commands such as `.history(.back)`, `.reload`, `.focusPrimaryInput`,
  `.stageSelection`, `.stashSelection`, and `.commentSelection`.
- `VimCapabilities` lets a card advertise only the commands that make sense.
  Unsupported commands are deterministic no-ops.
- `VimCommandHandling` is the protocol a card or card adapter implements.

## Adding Vim Bindings To A Card

1. Import the module from the app target:

   ```swift
   import CormacVimBindings
   ```

2. Add a handler to the card, or make the card conform directly:

   ```swift
   @MainActor
   final class FileListVimHandler: VimCommandHandling {
       var vimCapabilities: VimCapabilities {
           [
               .verticalNavigation,
               .boundaryNavigation,
               .activation,
               .visualSelection,
               .clipboard,
               .deletion,
               .paste,
           ]
       }

       func handleVimCommand(
           _ command: VimCommand,
           context: VimCommandContext
       ) -> VimCommandHandlingResult {
           switch command {
           case .move(.down, let count):
               // Move the table selection down by `count`.
               return .handled
           case .enterVisualMode:
               // Capture the current row as the visual anchor.
               return .handled
           case .copySelection:
               // Write selected file URLs to NSPasteboard.
               return .handled
           default:
               return .ignored
           }
       }

       func vimModeDidChange(to mode: VimMode) {
           // Update any card chrome, such as NORMAL / VISUAL badges.
       }
   }
   ```

3. Keep one `VimEngine` at the window/controller layer. Before normal event
   dispatch, translate the key event and call:

   ```swift
   let result = vimEngine.handle(keyStroke, target: cardVimHandler)
   if result.disposition != .passedThrough {
       return true
   }
   ```

4. Map the user's modal shortcut to `.modeToggle`. Do not use Escape for this
   shortcut. In insert mode every other key returns `.passedThrough`.

5. Reset the engine to `.insert` when focus moves to a different card:

   ```swift
   vimEngine.reset(to: .insert, notifying: cardVimHandler)
   ```

## Suggested Card Capabilities

Web browser:

- `.verticalNavigation`
- `.horizontalNavigation`
- `.boundaryNavigation`
- `.pageNavigation`
- `.historyNavigation`
- `.reload`
- `.primaryInput`

File browser:

- `.verticalNavigation`
- `.boundaryNavigation`
- `.activation`
- `.visualSelection`
- `.clipboard`
- `.deletion`
- `.paste`

Git diff:

- `.verticalNavigation`
- `.horizontalNavigation`
- `.boundaryNavigation`
- `.pageNavigation`
- `.staging`
- `.stash`
- `.deletion`
- `.commenting`
- `.clipboard`
- `.reload`

Default host-level bindings:

- `Ctrl+;`: toggle Insert / Normal mode
- `j` / `k` / `h` / `l`: move or scroll
- `gg` / `G` / `0` / `$`: jump to boundaries
- `d` / `u`: page down / up when the target is navigable; `d` deletes only
  when the target advertises `.deletion`
- Browser-style cards: `H` / `L` navigate history, `r` reloads, `o` focuses
  the primary input
- Git diff cards: `/` filters files by name, `Enter` focuses the selected
  file's diff, `v` toggles line mode inside the diff, `Escape` leaves line
  mode before returning focus to the file list, `Ctrl+D` / `Ctrl+U` page
  through the diff, `s` stages, `S` stashes, `x` or `d` discards, `c`
  comments, `y` copies the prompt summary, and `r` refreshes

Terminal cards should not opt into this engine.

## Deterministic Testing

Tests should construct a before state, feed an explicit list of `VimKeyStroke`
values, and assert the final state. Counts and modal prefixes are engine state,
not card state, which keeps card tests small:

```swift
let engine = VimEngine()
let card = RecordingCard(state: before)
engine.handle([.modeToggle] + VimKeyStroke.characters("5j"), target: card)
XCTAssertEqual(card.state, expected)
```
