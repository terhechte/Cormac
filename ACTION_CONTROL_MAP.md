# Cormac User Action Control Map

This maps user-visible actions to the current code entry point that handles them.
For global shortcuts, the dispatch path is `CormacApp.performShortcut(_:)` in
`Sources/Cormac/CormacApp.swift`; the table lists the concrete method it calls.
Many entries are `private` today, so an MCP remote-control layer would either
need to live in the same type/file or introduce a public command facade.

## Remote Action Controller

The generic facade is named `RemoteActionController`
(`Sources/Cormac/Commands/RemoteActionController.swift`). It receives the
existing `CormacControlRequest` with `kind: "action"`, treats `command` as the
action name, and treats `arguments` as the optional string payload. The primary
CLI entry point is `cormac`; `cedit` remains as a quick editor alias.

Examples:

```bash
cormac new_workspace
cormac new_web_card --url https://example.com
cormac new_card --kind terminal --position end
cormac terminal_insert_text --text "ls -la"
cormac browser state
cormac settings_set --key terminal_font_size --value 14
cedit Sources/App.swift
```

## Global Workspace, Card, and View Commands

| Action | Default shortcut / invocation | Code entry point |
| --- | --- | --- |
| New Workspace | `Option+Cmd+N`, File menu, palette, tab-bar `+` | `Sources/Cormac/App/WorkspaceWindowController.swift` - `newWorkspace(_:)` |
| Close Workspace | `Shift+Cmd+W`, File menu, palette, tab close button | `WorkspaceWindowController.closeActiveWorkspace(_:)`; lower-level `closeWorkspace(_:)` |
| Reset Workspaces | File menu, palette | `WorkspaceWindowController.resetState(_:)` |
| Open Recent Folder picker | `Cmd+R`, File menu, palette | `Sources/Cormac/CormacApp.swift` - `showRecentFolderPicker()` |
| Settings | `Cmd+,`, app menu, palette | `Sources/Cormac/UI/Settings/SettingsWindowController.swift` - `SettingsWindowController.shared.toggle()` / `present(tab:)` |
| Quit | `Cmd+Q`, app menu | AppKit `NSApp.terminate(_:)` |
| Next Workspace | `Shift+Cmd+]`, Navigate menu, palette | `WorkspaceWindowController.nextWorkspace(_:)` |
| Previous Workspace | `Shift+Cmd+[`, Navigate menu, palette | `WorkspaceWindowController.previousWorkspace(_:)` |
| Go to Workspace 1-9 | `Cmd+1` ... `Cmd+9`, Navigate menu, palette | `WorkspaceWindowController.activateWorkspace(at:)` |
| Activate workspace tab | Mouse click tab | `WorkspaceWindowController.activateWorkspace(_:)` via `WorkspaceTabBar.onSelect` |
| Reorder workspace tab | Drag tab | `WorkspaceWindowController.moveWorkspace(...)` via `WorkspaceTabBar.onMove` |
| Edit workspace title/folder/color | Double-click tab | `Sources/Cormac/UI/TabBar/WorkspaceEditorPopover.swift` - `commitTitle()`, `chooseFolder()`, swatch callback |
| Pick workspace color | Click color swatch in editor popover | `WorkspaceEditorPopover.swift` - `ColorSwatchView.mouseDown(with:)` -> `setColor(_:)` |
| Close workspace tab | Click tab close button | `WorkspaceTabBar.WorkspaceTabView.handleClose()` -> `onClose` -> `WorkspaceWindowController.closeWorkspace(_:)` |
| New Card after active | `Cmd+N`, File menu, palette | `WorkspaceWindowController.newEntryAfterActive(_:)` |
| New Card at end | `Shift+Cmd+N`, File menu, palette | `WorkspaceWindowController.newEntryAtEnd(_:)` |
| Pick new card kind | New Card picker rows, digits `1...7`, Return | `WorkspaceWindowController.createNewCard(_:position:)` |
| New Terminal card | New Card picker/menu | `WorkspaceWindowController.insertNewTerminalEntry(position:inheritedConfiguration:)` |
| New Editor card | New Card picker/menu | `WorkspaceWindowController.promptForEditorFile(position:)` then `insertNewEditorEntry(...)` |
| New Web card / Open URL | `Shift+Cmd+L`, File menu, palette | `WorkspaceWindowController.openWebViewEntry(_:)` / `insertNewWebViewEntry(url:position:)` |
| New Image/PDF card | `Shift+Cmd+I`, File menu, palette | `WorkspaceWindowController.openImageEntry(_:)` / `insertNewImageEntry(url:position:)` |
| New File List card | `Shift+Cmd+F`, File menu, palette | `WorkspaceWindowController.openFileListEntry(_:)` / `insertNewFileListEntry(url:position:)` |
| New Git Diff card | `Shift+Cmd+G`, File menu, palette | `WorkspaceWindowController.openGitDiffEntry(_:)` / `resolveGitRepositoryAndInsert(...)` |
| New Coding Agent card | `Shift+Cmd+C`, File menu, palette | `WorkspaceWindowController.openCodingAgentEntry(_:)` / `insertNewCodingAgentEntry(...)` |
| Close Card | `Cmd+W`, File menu, palette, card close button | `WorkspaceWindowController.closeActiveEntry(_:)`; lower-level `closeEntry(_:in:)` |
| Focus Next Card | `Cmd+]`, Navigate menu, palette | `WorkspaceWindowController.focusNextEntry(_:)` |
| Focus Previous Card | `Cmd+[`, Navigate menu, palette | `WorkspaceWindowController.focusPreviousEntry(_:)` |
| Move Card Right | `Ctrl+Cmd+Right`, Navigate menu, palette | `WorkspaceWindowController.moveActiveEntryRight(_:)` |
| Move Card Left | `Ctrl+Cmd+Left`, Navigate menu, palette | `WorkspaceWindowController.moveActiveEntryLeft(_:)` |
| Resize Card | Drag right-edge card handle | `Sources/Cormac/UI/Strip/EntryContainerView.swift` - `handleCardPan(_:)` and controller resize callback |
| Show Card History (Pane History) | Card header history symbol button | `Sources/Cormac/UI/Strip/EntryHeaderView.swift` - `onHistory` -> `EntryContainerView.onHistoryRequest` -> `Sources/Cormac/UI/Strip/PaneHistoryWindowController.swift` show |
| Copy last command from Pane History | Copy button in Pane History window | `PaneHistoryWindowController.copyLastCommand(_:)` |
| New Card menu from toolbar | Toolbar `+` button | `WorkspaceWindowController.showNewCardMenuFromToolbar(_:)` -> `handleNewCardMenuItem(_:)` |
| Split Pane Top/Bottom | `Cmd+D`, Navigate menu, palette, header split button | `WorkspaceWindowController.splitActivePaneVertical(_:)` |
| Split Pane Left/Right | `Shift+Cmd+D`, Navigate menu, palette | `WorkspaceWindowController.splitActivePaneHorizontal(_:)` |
| Close Pane | `Ctrl+Cmd+W`, Navigate menu, palette | `WorkspaceWindowController.closeActivePane(_:)` / `closeActivePaneIfSplit()` |
| Focus Next Pane | `Option+Tab`, Navigate menu, palette | `WorkspaceWindowController.focusNextPane(_:)` |
| Focus Previous Pane | `Shift+Option+Tab`, Navigate menu, palette | `WorkspaceWindowController.focusPreviousPane(_:)` |
| Resize split panes | Drag split divider | `Sources/Cormac/UI/Splits/SplitDividerView.swift` callbacks into `SplitTreeView` / controller split update |
| Toggle Quick Terminal | `Cmd+\``, View menu, palette | `WorkspaceWindowController.toggleQuickTerminal(_:)` |
| Resize Quick Terminal | Drag quick-terminal handle | `Sources/Cormac/UI/QuickTerminal/QuickTerminalPanel.swift` - resize handler callbacks |
| Close Quick Terminal | Close button on quick-terminal panel | `QuickTerminalPanel.closeButtonPressed(_:)` |
| Toggle Quick Terminal from status bar | Click trailing Terminal status item | `WorkspaceStatusBarView.onTerminalClick` -> `WorkspaceWindowController.toggleQuickTerminal(_:)` |
| Status bar path Finder menu | Click status bar path | `WorkspaceStatusBarView.onPathClick` -> `WorkspaceWindowController.showStatusBarPathMenu(anchor:)` -> `openStatusBarPathInFinder(_:)` |
| Status bar branch Git menu | Click status bar branch | `WorkspaceStatusBarView.onBranchClick` -> `WorkspaceWindowController.showStatusBarBranchMenu(anchor:)`; switch branch, commit, and push present in-window Git action dialogs |
| Status bar changes diff | Click status bar changes or branch menu Changes | `WorkspaceStatusBarView.onChangesClick` / `openStatusBarChangesFromMenu(_:)` -> `insertNewGitDiffEntry(repositoryURL:position:)` |
| Command Palette | `Cmd+K`, View menu | `CormacApp.showCommandPalette()` |
| Shortcut Overview | `Cmd+?`, View menu, toolbar `?` | `WorkspaceWindowController.showShortcutOverview()` / `toggleShortcutOverview()` |
| Workspace Search | `Cmd+F`, View menu, palette | `CormacApp.showWorkspaceSearch()` |
| File Search | `Cmd+P`, View menu, palette | `CormacApp.showFileSearch()` |
| Toggle File Navigator | `Shift+Cmd+0`, View menu, toolbar | `WorkspaceWindowController.toggleFileNavigatorSidebar(_:)` |
| Show File Navigator Files | `Option+Cmd+1`, View menu | `WorkspaceWindowController.showFileNavigatorFiles(_:)` |
| Show File Navigator AI Interactions | `Option+Cmd+2`, View menu | `WorkspaceWindowController.showFileNavigatorInteractions(_:)` |
| Resize File Navigator sidebar | Drag right-edge sidebar handle | `Sources/CormacDesignSystem/WorkspaceChrome.swift` - `CormacSidebarResizeHandle.mouseDown/mouseDragged` -> `WorkspaceWindowController.setFileNavigatorSidebarWidth(_:)` |
| Toggle Work Notes | `Option+Cmd+0`, View menu, toolbar | `WorkspaceWindowController.toggleWorkNotesSidebar(_:)` |
| Resize Work Notes sidebar | Drag left-edge sidebar handle | `CormacSidebarResizeHandle` -> `WorkspaceWindowController.setWorkNotesSidebarWidth(_:)` |
| Toggle Minimap | `Cmd+.`, View menu | `WorkspaceWindowController.toggleMinimap()` |
| Toggle Workspace Minimap | `Shift+Cmd+.`, View menu | `WorkspaceWindowController.toggleWorkspaceMinimap()` |
| Toggle Maximize Card | `Ctrl+Space`, View menu, palette | `WorkspaceWindowController.toggleMaximizeActiveEntry()` |
| Agent Control Center | `Shift+Cmd+A`, View menu, palette | `CormacApp.showAgentControlCenter()` |
| Clipboard History | `Shift+Cmd+V`, View menu, palette | `CormacApp.showClipboardRing()` |

## Card Menu and Active-Pane Actions

| Action | Default shortcut / invocation | Code entry point |
| --- | --- | --- |
| Copy active terminal/web selection | `Cmd+C`, Edit/Card menu | `CormacApp.handleCardMenuItem(_:)` -> `WorkspaceWindowController.performCardMenuAction(.copy)` -> responder `copy:` |
| Paste into active terminal/web/editor | `Cmd+V`, Edit/Card menu | `WorkspaceWindowController.performCardMenuAction(.paste)` -> responder `paste:` |
| Command Composer | `Cmd+J`, View/Card menu | `WorkspaceWindowController.showTerminalCommandComposer()` |
| Mark Scrollback Position | `Ctrl+Cmd+B`, View/Card menu | `WorkspaceWindowController.markScrollbackPosition()` |
| Next Scrollback Bookmark | `Option+Cmd+]`, View/Card menu | `WorkspaceWindowController.stepScrollbackBookmark(by: 1)` |
| Previous Scrollback Bookmark | `Option+Cmd+[`, View/Card menu | `WorkspaceWindowController.stepScrollbackBookmark(by: -1)` |
| Web Back | Card menu, toolbar | `Sources/Cormac/UI/Content/WebViewContent.swift` - `goBack()` |
| Web Forward | Card menu, toolbar | `WebViewContent.goForward()` |
| Web Reload | Card menu, toolbar | `WebViewContent.reload()` |
| Web Focus Address Bar | Card menu, Vim `o`/Return | `WebViewContent.focusAddressBar()` |
| Editor Save | `Cmd+S`, Card menu, toolbar | `EditorContent.save()` -> `VikerEditorComponent.save()` |
| File List Go Up | Card menu, toolbar | `Sources/Cormac/UI/Content/FileListContent.swift` - `goUp()` |
| File List Open Selected | Card menu, double-click row | `FileListContent.openSelectedRow()` |
| File List Copy Selected Paths | Card menu, Vim `y` | `FileListContent.copySelectedPaths()` |
| File List Terminal Here | Card menu, toolbar | `FileListContent.openTerminalHere()` |
| File List Refresh | Card menu | `FileListContent.reload()` |
| Git Diff Refresh | Card menu, toolbar, Vim `r` | `Sources/Cormac/UI/Content/GitDiffContent.swift` - `reload()` |
| Git Diff Copy Prompt Summary | Card menu, toolbar, Vim `y` | `GitDiffContent.copyPromptSummary()` |
| Git Diff Stage Selection | Card menu, Vim `s` | `GitDiffContent.stageSelection()` |
| Git Diff Stash Selection | Card menu, Vim `S` | `GitDiffContent.stashSelection()` |
| Git Diff Discard Selection | Card menu, Vim `x`/`d` | `GitDiffContent.discardSelection()` |
| Git Diff Comment Selection | Card menu, Vim `c` | `GitDiffContent.commentSelection()` |
| Image Zoom In | `Cmd+=`, Card/View menu, toolbar `+` | `WorkspaceWindowController.zoomActiveImage(.zoomIn)` / `ImageContent.zoomIn()` |
| Image Zoom Out | `Cmd+-`, Card/View menu, toolbar `-` | `WorkspaceWindowController.zoomActiveImage(.zoomOut)` / `ImageContent.zoomOut()` |
| Image Actual Size | `Cmd+0`, Card/View menu, toolbar `1:1` | `WorkspaceWindowController.zoomActiveImage(.reset)` / `ImageContent.zoomReset()` |
| Coding Agent Focus Composer | Card menu, Vim activate | `WorkspaceWindowController.performCardMenuAction(.codingAgentFocusComposer)` -> `ACPAgentContent.makeFirstResponder()` |

## Terminal and Command Composer

| Action | Shortcut / invocation | Code entry point |
| --- | --- | --- |
| Type text into terminal | Keyboard, paste, remote insertion | `Sources/Cormac/GhosttySurfaceView.swift` - `insertText(_:)` / `focusThenInsertText(_:)` |
| Paste into terminal | `Cmd+V`, Edit/Card menu | `GhosttySurfaceView.paste(_:)` |
| Copy terminal selection | `Cmd+C`, Edit/Card menu | `GhosttySurfaceView.copy(_:)` |
| Send terminal key event | Any key press/release/modifier | `GhosttySurfaceView.keyDown(with:)`, `keyUp(with:)`, `flagsChanged(with:)`; lower-level `sendKeyEvent(action:event:)` |
| Send terminal mouse click | Mouse click/right click | `GhosttySurfaceView.mouseDown(with:)`, `mouseUp(with:)`, `rightMouseDown(with:)`, `rightMouseUp(with:)` |
| Send terminal mouse move/drag | Mouse move/drag | `GhosttySurfaceView.mouseMoved(with:)`, `mouseDragged(with:)`, `rightMouseDragged(with:)`; lower-level `sendMousePosition(_:)` |
| Send terminal scroll | Scroll wheel | `GhosttySurfaceView.scrollWheel(with:)` |
| Read terminal scrollback text | Search / future remote read | `GhosttySurfaceView.readFullScreenText()` |
| Open command composer | `Cmd+J`, View/Card menu | `Sources/Cormac/UI/Composer/TerminalCommandComposerController.swift` - `show(attachedTo:modelConfiguration:terminalContext:baseDirectory:onAccept:)` |
| Submit composer prompt | Return inside composer | `TerminalCommandComposerController.submitPrompt()` |
| Accept generated command | Return in result, Accept button | `TerminalCommandComposerController.accept()` |
| Revise generated command | Revise button | `TerminalCommandComposerController.revise()` |
| Close composer | Escape, close button | `TerminalCommandComposerController.dismiss()` / `interceptKeyDown(_:)` |
| Composer path completion | Type `@...` | `TerminalCommandPromptTextView.completions(forPartialWordRange:indexOfSelectedItem:)` |

## Editor Card

| Action | Shortcut / invocation | Code entry point |
| --- | --- | --- |
| Insert/mutate editor text | Typing or paste | `VikerKit.VikerEditorComponent` handles key events and forwards mutations to `VikerEditor.processKey(event:)`; paste uses `VikerEditor.inputText(text:)` |
| Paste editor text | `Cmd+V` | `VikerEditorComponent` paste handling -> `VikerEditor.inputText(text:)` |
| Save editor | `Cmd+S`, toolbar, Card menu | `EditorContent.save()` -> `VikerEditorComponent.save()` |
| Set editor cursor by click | Mouse click | `VikerEditorComponent` mouse handling -> `VikerEditor.setCursor(row:column:)` |
| Extend selection | Shift-click / drag | `VikerEditorComponent` mouse handling -> `VikerEditor.extendSelection(...)` |
| Block selection | Option-click drag | `VikerEditorComponent` mouse handling with `.block` selection mode |
| Select word | Double-click | `VikerEditorComponent` mouse handling |
| Select line | Triple-click | `VikerEditorComponent` mouse handling |
| Jump to row/column | File search result, control request | `EditorContent.jumpTo(row:column:)` |
| Open workspace symbols | Toolbar symbol button | `VikerEditorComponent` workspace-symbols action |
| Jump/open symbol result | Symbol menu item | `VikerEditorComponent` symbol navigation callback |
| Show LSP menu | Toolbar LSP button | `VikerEditorComponent` LSP menu |
| Start LSP | LSP menu | `VikerEditorComponent` LSP start action |
| Restart LSP | LSP menu | `VikerEditorComponent` LSP restart action |
| Turn off LSP | LSP menu | `VikerEditorComponent` LSP stop action |
| Copy LSP install hint | LSP menu Install item | `VikerEditorComponent` LSP install hint action |
| Copy editor error | Error bar copy button | `VikerEditorComponent` error copy action |
| Work Notes edit | Work Notes sidebar | `WorkspaceNotesSidebarView.configure(workspace:)` creates autosaving `EditorContent`; editing uses the same editor entry points |

## Web Card and Existing Browser Control Bridge

| Action | Shortcut / invocation | Code entry point |
| --- | --- | --- |
| Load URL/search/path | Address field Return, Open URL command | `Sources/Cormac/UI/Content/WebViewContent.swift` - `commitURL()` / `load(_:)` / `resolveURL(from:)` |
| Focus address bar | Card menu, Vim `o`/Return | `WebViewContent.focusAddressBar()` |
| Back / Forward / Reload | Toolbar, Card menu, Vim `H`/`L`/`r` | `WebViewContent.goBack()`, `goForward()`, `reload()` |
| Click web element remotely | Browser control command `click` | `WorkspaceWindowController.performBrowserCommand(_:request:target:)` -> `WebViewContent.browserClick(index:)` |
| Type into web element remotely | Browser control `input` / `type` | `WebViewContent.browserInput(index:text:)` |
| Scroll web page remotely | Browser control `scroll` | `WebViewContent.browserScroll(direction:amount:)` |
| Send keys to page remotely | Browser control `send_keys` | `WebViewContent.browserSendKeys(_:)` |
| Evaluate JavaScript | Browser control `evaluate` | `WebViewContent.browserEvaluate(_:)` |
| Extract page content | Browser control `extract` | `WebViewContent.browserExtract(selector:includeHTML:maxTextLength:)` |
| Browser screenshot | Browser control `screenshot` | `WebViewContent.browserScreenshot(to:)` |
| Browser state/list elements | Browser control `state` / `status` | `WebViewContent.browserState(maxElements:maxTextLength:)` |
| Find text in page | Browser control `find_text`, workspace search activation | `WebViewContent.browserFindText(_:)` / `scrollToText(_:)` |
| Select dropdown | Browser control `dropdown_options`, `select_dropdown` | `WebViewContent.browserDropdownOptions(index:)`, `browserSelectDropdown(index:value:)` |
| Navigate to URL remotely | Browser control `navigate` | `WebViewContent.browserNavigate(to:)` |
| Search via search engine remotely | Browser control `search` | `WebViewContent.browserSearch(query:engine:)` |
| Wait/delay in browser script | Browser control `wait` | `WebViewContent.browserWait(seconds:)` |
| Upload file to web form remotely | Browser control `upload_file` | `WebViewContent.browserUploadFile(index:path:)` |
| Browser tab/card open/close/switch/list | Browser control `open`, `close`, `switch`, `list` | `WorkspaceWindowController.handleBrowserControlRequest(_:)` |
| Editor open via control bridge | Control request `open` / `edit` | `WorkspaceWindowController.handleEditorControlRequest(_:)` |

## Image/PDF Card

| Action | Shortcut / invocation | Code entry point |
| --- | --- | --- |
| Choose image/PDF | Open button, `Shift+Cmd+I` empty card | `Sources/Cormac/UI/Content/ImageContent.swift` - `chooseDocument()` -> `WorkspaceWindowController.promptForImageFile(...)` |
| Open recent image/PDF | Recent button | `ImageContent.openRecent(_:)` -> `WorkspaceWindowController.handleImageDocumentSelected(...)` |
| Drop image/PDF | Drag file onto card | `DocumentDropView.onDocumentDropped` -> `WorkspaceWindowController.handleImageDocumentSelected(...)` |
| Display selected document | File panel/recent/drop | `ImageContent.displayDocument(_:recentURLs:)` / `loadDocument(_:)` |
| Zoom in/out/reset | `Cmd+=`, `Cmd+-`, `Cmd+0`, toolbar | `ImageContent.zoomIn()`, `zoomOut()`, `zoomReset()` |
| Scroll image/PDF | Mouse/trackpad, Vim commands | Native `NSScrollView`/`PDFView`; Vim uses `ImageContent.handleVimCommand(_:context:)` |
| PDF next/previous page | Vim `J`/`K` (page navigation) | `ImageContent.handleVimCommand` -> `pdfView.goToNextPage(_:)` / `goToPreviousPage(_:)` |
| PDF first/last page | Vim `gg`/`G` (jump first/last) | `ImageContent.handleVimCommand` -> `pdfView.goToFirstPage(_:)` / `goToLastPage(_:)` |

## File List and File Navigator

| Action | Shortcut / invocation | Code entry point |
| --- | --- | --- |
| Open folder as file list | `Shift+Cmd+F` | `WorkspaceWindowController.openFileListEntry(_:)` / `insertNewFileListEntry(url:position:)` |
| Navigate up | Toolbar, Card menu, Vim `h`/`0` | `FileListContent.goUp()` |
| Open selected file/folder | Double-click row, Card menu, Vim `l`/Return | `FileListContent.openSelectedRow()` / private `open(row:)` |
| Copy selected paths | Card menu, Vim `y` | `FileListContent.copySelectedPaths()` |
| Open terminal here | Toolbar/Card menu | `FileListContent.openTerminalHere()` -> controller `insertNewTerminalEntry(...)` |
| Refresh file list | Card menu | `FileListContent.reload()` |
| Sort file list | Click table column | `FileListContent.tableView(_:sortDescriptorsDidChange:)` |
| Right-click file context menu | Right-click file row/sidebar row | `WorkspaceWindowController.showFileContextMenu(for:baseDirectory:in:at:)` |
| Context Open in Editor | Context menu | `WorkspaceWindowController.openFileContextItemInEditor(_:)` |
| Context Open in Terminal | Context menu | `WorkspaceWindowController.openFileContextItemInTerminal(_:)` |
| Context Show in Finder | Context menu | `WorkspaceWindowController.showFileContextItemInFinder(_:)` |
| Context Delete | Context menu + confirmation | `WorkspaceWindowController.deleteFileContextItem(_:)` |
| Context Duplicate | Context menu + name prompt | `WorkspaceWindowController.duplicateFileContextItem(_:)` |
| Context Rename | Context menu + name prompt | `WorkspaceWindowController.renameFileContextItem(_:)` |
| Sidebar switch Files/AI | Segmented control or `Option+Cmd+1/2` | `WorkspaceFileNavigatorSidebarView.showFiles()`, `showInteractions()` |
| Sidebar search/filter files | Search field, modified/recent buttons | `WorkspaceFileNavigatorSidebarView.controlTextDidChange(_:)`, `toggleModifiedFilter(_:)`, `toggleRecentFilter(_:)` |
| Sidebar refresh files | Refresh button | `WorkspaceFileNavigatorSidebarView.refreshFiles(_:)` |
| Sidebar open file/folder | Double-click row | `WorkspaceFileNavigatorSidebarView.outlineDoubleClicked(_:)` |
| Sidebar AI open in CLI | Double-click interaction, context menu | `WorkspaceFileNavigatorSidebarView.openInteractionInCLI(_:)` -> controller `resumeAgentSession(_:)` |
| Sidebar AI open in AI Card | Context menu | `WorkspaceFileNavigatorSidebarView.openInteractionInAICard(_:)` |
| Sidebar AI open JSON in Editor | Context menu | `WorkspaceFileNavigatorSidebarView.openInteractionInEditor(_:)` |

## Git Diff Card

| Action | Shortcut / invocation | Code entry point |
| --- | --- | --- |
| Refresh diff | Toolbar, Card menu, Vim `r` | `Sources/CormacGitDiff/GitDiffView.swift` - `reload()` / `refreshPressed(_:)` |
| Filter by filename/folder/extensions | Toolbar fields | `GitDiffView.filtersChanged(_:)`; filename Return uses `filenameFilterCommitted(_:)` |
| Toggle tree/flat list | Tree toggle button | `GitDiffView.treeTogglePressed(_:)` |
| Select file | Click file row, Vim navigation | `GitDiffView.selectFile(...)` through file row callbacks |
| Enter diff from file list | Return, click file | `GitDiffView.enterDiffFocus()` |
| Back to file list | Back button, Escape | `GitDiffView.backPressed(_:)` / `focusFileList()` |
| Copy diff prompt summary | Toolbar, Card menu, Vim `y` | `GitDiffView.copyPromptSummary()` / `copyPromptPressed(_:)` |
| Stage file/hunk/line | Buttons, Card menu, Vim `s` | `GitDiffView.stageFilePressed(_:)`, `stageHunkPressed(_:)`, `stageSelectedItem()` |
| Stash file/hunk/line | Buttons, Card menu, Vim `S` | `GitDiffView.stashFilePressed(_:)`, `stashHunkPressed(_:)`, `stashSelectedItem()` |
| Reset file / drop hunk/line | Buttons, Card menu, Vim `x`/`d` | `GitDiffView.resetFilePressed(_:)`, `dropHunkPressed(_:)`, `deleteSelectedItem()` |
| Comment file/hunk/line | Buttons, Card menu, Vim `c` | `GitDiffView.commentHunkPressed(_:)`, `commentSelectedItem()`, `editComment(location:code:)` |
| Direct Git Diff keys | Return, Escape, `/` | `GitDiffView.handleDirectKey(_:)` |
| Git Diff Vim navigation/actions | Vim keys | `GitDiffView.handleVimCommand(_:context:)` |

## Coding Agent, Agent Alerts, and Agent Center

| Action | Shortcut / invocation | Code entry point |
| --- | --- | --- |
| Send agent prompt | Composer Return / `Cmd+Return` / send button | `Sources/CormacACP/ACPAgentContent.swift` - `submitPrompt()` / `sendPrompt(_:)` |
| Attach files/images | Paperclip button, drop onto composer | `ACPAgentContent.presentAttachmentPicker()` / `addAttachments(_:)` |
| Remove attachment | Attachment chip `x` | `ACPAgentContent.removeAttachment(_:)` |
| Change model/custom model | Composer model menu | `ACPAgentContent.setModel(_:)` |
| Change reasoning effort | Composer reasoning menu | `ACPAgentContent.setReasoningEffort(_:)` |
| Change web search mode | Thread controls popover | `ACPAgentContent.setWebSearchMode(_:)` |
| Change memory/safety settings | Thread controls popover | `ConversationViewActions.setMemoryMode`, `setSafetySettings` backed by `ACPAgentContent.makeActions()` |
| Toggle skills/extensions rail | Button / composer controls | `ACPAgentContent.toggleExtensionRail(forceVisible:)` |
| Select extension/mode/command/config | Extension rail row | `ACPAgentContent.selectExtensionItem(_:)` |
| Insert runtime slash command | Extension command row | `ACPAgentContent.insertCommand(_:)` |
| Approve agent permission once | Inline approval button | `ACPAgentContent.resolveApproval(_:decision: .approveOnce)` |
| Approve permission for session | Inline approval button | `ACPAgentContent.resolveApproval(_:decision: .approveForSession)` |
| Decline permission | Inline approval button | `ACPAgentContent.resolveApproval(_:decision: .decline)` |
| Review changes summary | Extension rail Review changes | `ACPAgentContent.showReviewSummary()` |
| Accept/revert/close review changes | Review sheet buttons | `ConversationViewActions.acceptReviewChanges`, `revertReviewChanges`, `closeReviewChanges` in `ACPAgentContent.makeActions()` |
| Reveal transcript | Extension rail button | `ConversationViewActions.revealTranscript` in `ACPAgentContent.makeActions()` |
| Resume past ACP conversation | Header past-conversation button | `WorkspaceWindowController.showPastAgentConversationPicker(...)` / `insertNewCodingAgentEntry(... resumeSessionID:)` |
| Switch ACP client | Header client menu | `EntryHeaderView` client menu callback -> `WorkspaceWindowController.changeCodingAgentClient(...)` |
| Floating notification action | Floating window button | `Sources/Cormac/AgentAttention/AgentAttentionFloatingWindow.swift` - `actionButtonPressed(_:)` |
| Floating notification open | Open button | `AgentAttentionCenter.openNotification(eventID:)` through floating window manager callback |
| Agent Center jump to event | Return/double-click/Jump | `Sources/Cormac/UI/AgentCenter/AgentControlCenterController.swift` - `AgentControlCenterViewModel.runSelected()` |
| Agent Center run event action | Row action button | `AgentControlCenterViewModel.performAction(eventID:actionID:)` |
| Agent Center dismiss event | Dismiss button | `AgentControlCenterViewModel.dismissEvent(eventID:)` |

## Overlays and Search Panels

| Action | Shortcut / invocation | Code entry point |
| --- | --- | --- |
| Palette filter/select/run | Type, arrows, `Ctrl+P/N`, Return, double-click | `Sources/Cormac/Commands/CommandPaletteController.swift` - view model selection/run methods |
| Palette execute command | Return/double-click | `Sources/Cormac/Commands/CommandRouter.swift` dispatch closure -> `CormacApp.performShortcut(_:)` |
| Workspace search activate terminal hit | Return/double-click | `CormacApp.showWorkspaceSearch()` `onActivateTerminal` -> `WorkspaceWindowController.focusPane(...)` |
| Workspace search activate web hit | Return/double-click | `onActivateWebView` -> `WorkspaceWindowController.focusWebView(...)` |
| Workspace search resume session | Context menu | `onResumeSession` -> `WorkspaceWindowController.resumeAgentSession(_:)` |
| Workspace search change scope | Scope picker (This card / This workspace / All workspaces) | `Sources/Cormac/UI/Search/WorkspaceSearchView.swift` - scope `Picker` binding on `model.scope` |
| Workspace search toggle sources | Live terminals / Web views / Past agent sessions toggles | `WorkspaceSearchView` - `Toggle`s bound to `model.sources.liveTerminals`, `webViews`, `pastSessions` |
| Workspace search filter by provider | Providers picker | `WorkspaceSearchView` - provider `Picker` bound to `model.providerFilter` |
| Workspace search filter by time | Time picker | `WorkspaceSearchView` - time `Picker` bound to `model.timeFilter` |
| File search open result | Return/double-click | `CormacApp.showFileSearch()` `onOpen` -> `WorkspaceWindowController.openFileSearchResult(_:)` |
| Clipboard ring pick entry | Return/double-click | `Sources/Cormac/UI/ClipboardRing/ClipboardRingController.swift` - `ClipboardRingViewModel.runSelected()` |
| Clipboard ring filter/navigate | Type, arrows, `Ctrl+P/N` | `ClipboardRingViewModel.refresh()` / `moveSelection(by:)` |
| New Card picker select/navigate | Click, digits, arrows, Return | `WorkspaceWindowController.createNewCard(_:position:)`; picker `choose(_:)`, `moveSelection(by:)` |

## Minimap and Bookmark HUD

| Action | Shortcut / invocation | Code entry point |
| --- | --- | --- |
| Activate card from minimap | Click tile | `Sources/Cormac/UI/Minimap/MinimapView.swift` - tile `.onTapGesture` -> `model.onSelect` -> `WorkspaceWindowController` focus entry |
| Activate workspace from workspace minimap | Click workspace header in row | `MinimapView.swift` - workspace row `.onTapGesture` -> `onSelectWorkspace` -> `WorkspaceWindowController.activateWorkspace(...)` |
| Activate card from workspace minimap | Click tile in workspace row | `MinimapView.swift` - tile `.onTapGesture` -> `onSelectEntry` -> `WorkspaceWindowController` activate + focus entry |
| Pinned minimap letter selection | Press letter key (a-z) while pinned | `MinimapOverlayView.swift` - `keyDown(with:)` -> `onKey(_:)` callback |
| Pinned minimap digit selection | Press digit key (1-9, 0) while pinned | `MinimapOverlayView.swift` - `keyDown(with:)` -> `onKey(_:)` callback |
| Dismiss pinned minimap | Escape | `MinimapOverlayView.swift` - `cancelOperation(_:)` / `keyDown(with:)` Escape handling |
| Dismiss bookmark HUD | Click HUD | `Sources/Cormac/UI/Bookmarks/BookmarkHUDView.swift` - `mouseDown(with:)` -> `dismiss()` |
| Auto-dismiss bookmark HUD | Timer | `BookmarkHUDView.scheduleDismiss()` |

## Settings

| Action | Shortcut / invocation | Code entry point |
| --- | --- | --- |
| Switch settings tab | Toolbar item | `SettingsWindowController.toolbarItemClicked(_:)` -> `select(_:)` |
| General: change entry width | Field/stepper | `Sources/Cormac/UI/Settings/GeneralSettingsViewController.swift` - `widthChanged(_:)` |
| General: reset entry width | Reset button | `GeneralSettingsViewController.resetWidth(_:)` |
| General: change quick-terminal height | Field/stepper | `GeneralSettingsViewController.heightChanged(_:)` |
| General: reset quick-terminal height | Reset button | `GeneralSettingsViewController.resetHeight(_:)` |
| General: skip close confirmations | Checkbox | `GeneralSettingsViewController.skipConfirmChanged(_:)` |
| General: enable Vim bindings | Checkbox | `GeneralSettingsViewController.vimBindingsChanged(_:)` |
| Terminal: font size | Field/stepper | `Sources/Cormac/UI/Settings/TerminalSettingsViewController.swift` - `fontSizeChanged(_:)` |
| Terminal: reset font size | Use Ghostty default button | `TerminalSettingsViewController.resetFontSize(_:)` |
| Terminal: default Ghostty config | Checkbox | `TerminalSettingsViewController.defaultConfigToggled(_:)` |
| Terminal: choose/clear config override | Buttons | `TerminalSettingsViewController.chooseOverride(_:)`, `clearOverride(_:)` |
| AI: provider/model/preset | Popups | `Sources/Cormac/UI/Settings/AISettingsViewController.swift` - `providerChanged(_:)`, `modelChanged(_:)`, `apiPresetChanged(_:)` |
| AI: API host/key/model text | Text fields | `AISettingsViewController.controlTextDidEndEditing(_:)` |
| AI: choose/reset storage folder | Buttons | `AISettingsViewController.chooseStorageFolder(_:)`, `resetStorageFolder(_:)` |
| AI: choose/clear existing model folder | Buttons | `AISettingsViewController.chooseExternalFolder(_:)`, `clearExternalFolder(_:)` |
| AI: download/cancel model | Buttons | `AISettingsViewController.downloadSelectedModel(_:)`, `cancelDownload(_:)` |
| Agent Alerts: hook/tool/banner toggles | Checkboxes | `Sources/Cormac/UI/Settings/AgentAlertsSettingsViewController.swift` - `hooksCheckboxChanged(_:)`, `autoInstallCheckboxChanged(_:)`, `agentBrowserSkillCheckboxChanged(_:)`, `customNotificationsCheckboxChanged(_:)` |
| Agent Alerts: open system notification settings | Button | `AgentAlertsSettingsViewController.openSystemNotificationSettings(_:)` |
| Agent Alerts: show test prompt | Button | `AgentAlertsSettingsViewController.showTestPrompt(_:)` |
| Coding Agents: add existing client | Button | `Sources/CormacACP/ACPClientsSettingsViewController.swift` - `addExisting(_:)` |
| Coding Agents: remove selected client | Button | `ACPClientsSettingsViewController.removeSelected(_:)` |
| Coding Agents: refresh registry | Button | `ACPClientsSettingsViewController.refreshRegistry(_:)` |
| Coding Agents: install selected registry client | Button | `ACPClientsSettingsViewController.installSelected(_:)` |
| Shortcuts: record shortcut | Click key recorder, press chord | `Sources/Cormac/UI/Settings/KeyRecorderView.swift` - `beginRecording()`, `keyDown(with:)`; committed by `ShortcutsSettingsViewController.commit(binding:for:recorder:)` |
| Shortcuts: reset all | Button + confirmation | `Sources/Cormac/UI/Settings/ShortcutsSettingsViewController.swift` - `resetAll(_:)` |
| Theming: choose preset | Popup | `Sources/Cormac/UI/Settings/ThemingSettingsViewController.swift` - `presetChanged(_:)` |
| Theming: import/export JSON | Buttons | `ThemingSettingsViewController.importTheme(_:)`, `exportTheme(_:)` |
| Theming: reset all/token | Buttons | `ThemingSettingsViewController.resetAll(_:)`, `resetToken(_:)` |
| Theming: edit color token | Color well / hex field | `ThemingSettingsViewController.colorChanged(_:)`, `hexFieldChanged(_:)` |
| Theming: edit numeric token | Slider / field | `ThemingSettingsViewController.numberSliderChanged(_:)`, `numberFieldChanged(_:)` |
