import AppKit
import CormacACP
import Foundation

/// Generic remote-control facade for Cormac.
///
/// Existing feature-specific bridges (`browser`, `editor`) still own their
/// deeper behavior. This controller gives MCP/CLI callers one stable
/// action-oriented entry point and delegates to those bridges or the app's
/// normal command dispatch table.
@MainActor
final class RemoteActionController {
    struct AppActions {
        var controller: (CormacControlRequest) -> WorkspaceWindowController?
        var performShortcut: (ShortcutCommand) -> Void
        var showCommandPalette: () -> Void
        var showRecentFolderPicker: () -> Void
        var showWorkspaceSearch: () -> Void
        var showFileSearch: () -> Void
        var showAgentControlCenter: () -> Void
        var showClipboardRing: () -> Void
        var focusAgentAttentionEvent: (AgentAttentionEvent) -> Void
        var quit: () -> Void
    }

    private let appActions: AppActions

    init(appActions: AppActions) {
        self.appActions = appActions
    }

    func handle(_ request: CormacControlRequest) async -> CormacControlResponse {
        let action = Self.normalizedIdentifier(request.command)
        guard !action.isEmpty else {
            return .failure("Remote action requests require an action name.")
        }

        switch action {
        case "help", "list", "list_actions", "actions":
            return listActionsResponse()
        case "quit", "quit_cormac", "terminate":
            appActions.quit()
            return success("Quitting Cormac.", action: action, controller: nil)
        case "settings", "open_settings", "show_settings":
            appActions.performShortcut(.openSettings)
            return success("Opened Settings.", action: action, controller: nil)
        default:
            break
        }

        guard let controller = appActions.controller(request) else {
            return .failure("No Cormac window is available.")
        }

        if let response = await handlePayloadAction(action, request: request, controller: controller) {
            return response
        }

        if let browserCommand = Self.browserCommand(for: action) {
            var bridgedRequest = request
            bridgedRequest.kind = "browser"
            bridgedRequest.command = browserCommand
            bridgedRequest.arguments = Self.browserArgumentsWithFallback(
                bridgedRequest.arguments,
                command: browserCommand
            )
            return await controller.handleBrowserControlRequest(bridgedRequest)
        }

        if let editorCommand = Self.editorCommand(for: action) {
            var bridgedRequest = request
            bridgedRequest.kind = "editor"
            bridgedRequest.command = editorCommand
            bridgedRequest.arguments = Self.argumentsWithValueFallback(
                bridgedRequest.arguments,
                canonicalKey: "path"
            )
            return await controller.handleEditorControlRequest(bridgedRequest)
        }

        if let shortcut = Self.shortcutActions[action] {
            appActions.performShortcut(shortcut)
            return success("Performed \(shortcut.title).", action: action, controller: controller)
        }

        if let cardAction = Self.cardActions[action] {
            guard controller.canPerformCardMenuAction(cardAction) else {
                return .failure("Cannot perform card action `\(cardAction.rawValue)` for the active card.")
            }
            controller.performCardMenuAction(cardAction)
            return success("Performed \(cardAction.title).", action: action, controller: controller)
        }

        return .failure("Unsupported Cormac action: \(request.command). Run `cormac list` to inspect supported actions.")
    }

    private func handlePayloadAction(
        _ action: String,
        request: CormacControlRequest,
        controller: WorkspaceWindowController
    ) async -> CormacControlResponse? {
        let arguments = request.arguments

        switch action {
        case "command_palette", "show_command_palette", "palette":
            appActions.showCommandPalette()
            return success("Opened Command Palette.", action: action, controller: controller)
        case "open_recent_folder_picker", "recent_folders", "show_recent_folder_picker":
            appActions.showRecentFolderPicker()
            return success("Opened recent folder picker.", action: action, controller: controller)
        case "workspace_search", "show_workspace_search":
            appActions.showWorkspaceSearch()
            return success("Opened workspace search.", action: action, controller: controller)
        case "file_search", "show_file_search":
            appActions.showFileSearch()
            return success("Opened file search.", action: action, controller: controller)
        case "agent_control_center", "show_agent_control_center":
            appActions.showAgentControlCenter()
            return success("Opened Agent Control Center.", action: action, controller: controller)
        case "clipboard_history", "clipboard_ring", "show_clipboard_ring":
            appActions.showClipboardRing()
            return success("Opened Clipboard History.", action: action, controller: controller)

        case "new_card", "pick_new_card_kind":
            return performNewCard(arguments: arguments, request: request, controller: controller)
        case "new_terminal_card", "new_terminal", "insert_terminal", "open_terminal_card":
            controller.insertNewTerminalEntry(position: Self.insertPosition(from: arguments))
            return success("Created terminal card.", action: action, controller: controller)
        case "new_web_card", "new_web_view", "new_web_card_open_url", "open_url", "load_url", "open_web_view_entry", "load_url_search_path":
            var bridgedRequest = request
            bridgedRequest.kind = "browser"
            bridgedRequest.command = "open"
            bridgedRequest.arguments = Self.argumentsWithValueFallback(
                bridgedRequest.arguments,
                canonicalKey: "url"
            )
            return await controller.handleBrowserControlRequest(bridgedRequest)
        case "new_editor_card", "open_editor", "edit_file", "editor_open":
            var bridgedRequest = request
            bridgedRequest.kind = "editor"
            bridgedRequest.command = "open"
            bridgedRequest.arguments = Self.argumentsWithValueFallback(
                bridgedRequest.arguments,
                canonicalKey: "path"
            )
            return await controller.handleEditorControlRequest(bridgedRequest)
        case "new_image_card", "new_pdf_card", "new_image_pdf_card", "open_image", "open_pdf", "open_image_pdf":
            let url = Self.urlArgument(in: arguments, cwd: request.cwd)
            controller.insertNewImageEntry(url: url, position: Self.insertPosition(from: arguments))
            return success("Created image/PDF card.", action: action, controller: controller)
        case "new_file_list_card", "open_file_list", "open_folder_as_file_list":
            if let url = Self.urlArgument(in: arguments, cwd: request.cwd) {
                controller.insertNewFileListEntry(url: url, position: Self.insertPosition(from: arguments))
            } else {
                controller.openFileListEntry(nil)
            }
            return success("Created file-list card.", action: action, controller: controller)
        case "new_git_diff_card", "open_git_diff":
            if let url = Self.urlArgument(in: arguments, cwd: request.cwd) {
                controller.insertNewGitDiffEntry(repositoryURL: url, position: Self.insertPosition(from: arguments))
            } else {
                controller.openGitDiffEntry(nil)
            }
            return success("Created Git diff card.", action: action, controller: controller)
        case "new_coding_agent_card", "open_coding_agent", "new_agent_card":
            controller.openCodingAgentEntry(nil)
            return success("Created coding-agent card.", action: action, controller: controller)

        case "activate_workspace", "select_workspace", "activate_workspace_tab":
            guard let workspaceID = Self.workspaceIDArgument(in: arguments, controller: controller) else {
                return .failure("activate_workspace requires --workspace-id, --index, or --title.")
            }
            guard controller.activateWorkspaceForRemote(workspaceID) else {
                return .failure("No workspace matches \(workspaceID.uuidString).")
            }
            return success("Activated workspace.", action: action, controller: controller)
        case "close_workspace", "close_workspace_tab":
            let workspaceID = Self.workspaceIDArgument(in: arguments, controller: controller) ?? controller.workspace?.id
            guard let workspaceID, controller.closeWorkspaceForRemote(workspaceID) else {
                return .failure("No workspace is available to close.")
            }
            return success("Closed workspace.", action: action, controller: controller)
        case "move_workspace", "reorder_workspace_tab":
            guard let workspaceID = Self.workspaceIDArgument(in: arguments, controller: controller) ?? controller.workspace?.id,
                  let targetIndex = Self.zeroBasedIndexArgument(in: arguments) else {
                return .failure("move_workspace requires a workspace selector and --index.")
            }
            guard controller.moveWorkspaceForRemote(workspaceID, to: targetIndex) else {
                return .failure("Could not move workspace.")
            }
            return success("Moved workspace.", action: action, controller: controller)
        case "edit_workspace", "edit_workspace_title_folder_color", "pick_workspace_color", "set_workspace":
            let workspaceID = Self.workspaceIDArgument(in: arguments, controller: controller) ?? controller.workspace?.id
            guard let workspaceID else { return .failure("No workspace is available to update.") }
            let title = Self.stringArgument(["title", "name"], in: arguments)
            let folder = Self.urlArgument(keys: ["folder", "path", "root", "root_folder", "value"], in: arguments, cwd: request.cwd)
            let color = Self.colorArgument(in: arguments)
            guard controller.updateWorkspaceForRemote(workspaceID, title: title, rootFolder: folder, accentColor: color) else {
                return .failure("Could not update workspace.")
            }
            return success("Updated workspace.", action: action, controller: controller)
        case "root_active_workspace", "set_workspace_folder", "set_workspace_root":
            guard let url = Self.urlArgument(in: arguments, cwd: request.cwd) else {
                return .failure("set_workspace_folder requires --path.")
            }
            controller.rootActiveWorkspace(at: url)
            return success("Updated workspace folder.", action: action, controller: controller)

        case "focus_entry", "focus_card", "activate_card", "activate_card_from_minimap":
            guard let target = Self.entryTarget(in: arguments, controller: controller) else {
                return .failure("focus_card requires --entry-id or --index.")
            }
            controller.focusEntry(target.entryID, in: target.workspaceID)
            return success("Focused card.", action: action, controller: controller)
        case "close_entry", "close_card", "close_active_card", "close_workspace_tab_card":
            if let target = Self.entryTarget(in: arguments, controller: controller) {
                controller.closeEntry(target.entryID, in: target.workspaceID)
            } else {
                controller.closeActiveEntry(nil)
            }
            return success("Closed card.", action: action, controller: controller)
        case "resize_card", "set_card_width":
            guard let width = Self.doubleArgument(["width", "value"], in: arguments) else {
                return .failure("resize_card requires --width.")
            }
            guard controller.setActiveEntryWidthForRemote(width) else {
                return .failure("No active card is available to resize.")
            }
            return success("Resized card.", action: action, controller: controller)
        case "focus_pane", "activate_pane":
            guard let target = Self.paneTarget(in: arguments, controller: controller) else {
                return .failure("focus_pane requires --pane-id and an optional --entry-id.")
            }
            controller.focusPane(entryID: target.entryID, paneID: target.paneID, in: target.workspaceID)
            return success("Focused pane.", action: action, controller: controller)
        case "show_card_history", "show_card_history_pane_history", "pane_history":
            guard controller.showActivePaneHistoryForRemote() else {
                return .failure("No active card history is available.")
            }
            return success("Opened pane history.", action: action, controller: controller)
        case "copy_last_command_from_pane_history", "copy_last_history_command":
            guard controller.copyLastHistoryCommandForRemote() else {
                return .failure("No last history command is available.")
            }
            return success("Copied last history command.", action: action, controller: controller)
        case "close_quick_terminal":
            controller.closeQuickTerminal()
            return success("Closed quick terminal.", action: action, controller: controller)
        case "resize_quick_terminal", "set_quick_terminal_height":
            guard let height = Self.doubleArgument(["height", "value"], in: arguments) else {
                return .failure("resize_quick_terminal requires --height.")
            }
            guard controller.setQuickTerminalHeightForRemote(height) else {
                return .failure("No active workspace is available.")
            }
            return success("Resized quick terminal.", action: action, controller: controller)
        case "resize_file_navigator_sidebar":
            guard let width = Self.doubleArgument(["width", "value"], in: arguments) else {
                return .failure("resize_file_navigator_sidebar requires --width.")
            }
            controller.setFileNavigatorSidebarWidthForRemote(width)
            return success("Resized file navigator sidebar.", action: action, controller: controller)
        case "resize_work_notes_sidebar":
            guard let width = Self.doubleArgument(["width", "value"], in: arguments) else {
                return .failure("resize_work_notes_sidebar requires --width.")
            }
            controller.setWorkNotesSidebarWidthForRemote(width)
            return success("Resized work notes sidebar.", action: action, controller: controller)

        case "paste_into_terminal":
            if let text = Self.textArgument(in: arguments), !text.isEmpty {
                guard let terminal = controller.activePaneContent() as? TerminalContent else {
                    return .failure("The active pane is not a terminal.")
                }
                terminal.focusThenInsertText(text)
            } else {
                guard controller.canPerformCardMenuAction(.paste) else {
                    return .failure("Cannot paste into the active pane.")
                }
                controller.performCardMenuAction(.paste)
            }
            return success("Pasted into terminal.", action: action, controller: controller)
        case "type_text_into_terminal", "terminal_type", "terminal_insert_text":
            guard let text = Self.textArgument(in: arguments), !text.isEmpty else {
                return .failure("terminal text actions require --text.")
            }
            guard let terminal = controller.activePaneContent() as? TerminalContent else {
                return .failure("The active pane is not a terminal.")
            }
            terminal.focusThenInsertText(text)
            return success("Inserted terminal text.", action: action, controller: controller)
        case "read_terminal_scrollback_text", "terminal_read_scrollback", "read_active_terminal":
            guard let snapshot = controller.snapshotActiveCard() else {
                return .failure("The active card is not a readable terminal.")
            }
            return .success(CormacBrowserToolResult(
                message: "Read terminal scrollback",
                workspaceID: snapshot.workspaceID.uuidString,
                entryID: snapshot.entryID.uuidString,
                paneID: snapshot.paneID.uuidString,
                title: snapshot.title,
                text: snapshot.text,
                value: action
            ))
        case "insert_editor_text", "paste_editor_text", "mutate_editor_text":
            guard let text = Self.textArgument(in: arguments), !text.isEmpty else {
                return .failure("editor text actions require --text.")
            }
            guard controller.activePaneContent() is EditorContent else {
                return .failure("The active pane is not an editor.")
            }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            controller.performCardMenuAction(.paste)
            return success("Inserted editor text.", action: action, controller: controller)
        case "jump_to_row_column", "editor_jump_to", "jump_editor":
            guard let editor = controller.activePaneContent() as? EditorContent else {
                return .failure("The active pane is not an editor.")
            }
            let row = Self.intArgument(["row", "line"], in: arguments) ?? 1
            let column = Self.intArgument(["column", "col"], in: arguments) ?? 1
            editor.jumpTo(row: UInt64(max(0, row - 1)), column: UInt64(max(0, column - 1)))
            return success("Moved editor cursor.", action: action, controller: controller)
        case "send_agent_prompt", "coding_agent_send_prompt":
            guard let text = Self.textArgument(in: arguments), !text.isEmpty else {
                return .failure("send_agent_prompt requires --text.")
            }
            guard let agent = controller.activePaneContent() as? ACPAgentContent else {
                return .failure("The active pane is not a coding-agent card.")
            }
            agent.sendPrompt(text)
            return success("Sent agent prompt.", action: action, controller: controller)

        case "settings_set", "set_preference", "preference_set":
            return setPreference(arguments: arguments, action: action, controller: controller)
        case "agent_center_run_event_action", "agent_event_action":
            guard let eventID = Self.stringArgument(["event_id", "event-id", "event"], in: arguments),
                  let actionID = Self.stringArgument(["action_id", "action-id", "agent_action", "value"], in: arguments) else {
                return .failure("agent_event_action requires --event-id and --action-id.")
            }
            AgentAttentionCenter.shared.resolve(eventID: eventID, actionID: actionID, text: Self.stringArgument(["text"], in: arguments))
            return success("Resolved agent event.", action: action, controller: controller)
        case "agent_center_dismiss_event", "dismiss_agent_event":
            guard let eventID = Self.stringArgument(["event_id", "event-id", "event", "value"], in: arguments) else {
                return .failure("dismiss_agent_event requires --event-id.")
            }
            AgentAttentionCenter.shared.dismissFloatingWindow(eventID: eventID)
            return success("Dismissed agent event.", action: action, controller: controller)
        case "agent_center_jump_to_event", "open_agent_event":
            guard let eventID = Self.stringArgument(["event_id", "event-id", "event", "value"], in: arguments),
                  let event = AgentAttentionCenter.shared.pendingEvent(id: eventID) else {
                return .failure("No matching agent event is available.")
            }
            appActions.focusAgentAttentionEvent(event)
            return success("Opened agent event.", action: action, controller: controller)
        default:
            return nil
        }
    }

    private func performNewCard(
        arguments: [String: String],
        request: CormacControlRequest,
        controller: WorkspaceWindowController
    ) -> CormacControlResponse {
        let kind = Self.normalizedIdentifier(Self.stringArgument(["kind", "type", "value"], in: arguments) ?? "")
        switch kind {
        case "terminal":
            controller.insertNewTerminalEntry(position: Self.insertPosition(from: arguments))
        case "web", "web_view", "browser":
            let url = Self.urlArgument(keys: ["url", "path", "value"], in: arguments, cwd: request.cwd)
            _ = controller.insertNewWebViewEntry(url: url, position: Self.insertPosition(from: arguments))
        case "editor":
            guard let url = Self.urlArgument(keys: ["path", "file", "url", "value"], in: arguments, cwd: request.cwd) else {
                return .failure("new_card kind=editor requires --path.")
            }
            _ = controller.insertNewEditorEntry(url: url, position: Self.insertPosition(from: arguments))
        case "image", "pdf", "image_pdf":
            controller.insertNewImageEntry(
                url: Self.urlArgument(in: arguments, cwd: request.cwd),
                position: Self.insertPosition(from: arguments)
            )
        case "file_list", "files", "folder":
            if let url = Self.urlArgument(in: arguments, cwd: request.cwd) {
                controller.insertNewFileListEntry(url: url, position: Self.insertPosition(from: arguments))
            } else {
                controller.openFileListEntry(nil)
            }
        case "git_diff", "diff":
            if let url = Self.urlArgument(in: arguments, cwd: request.cwd) {
                controller.insertNewGitDiffEntry(repositoryURL: url, position: Self.insertPosition(from: arguments))
            } else {
                controller.openGitDiffEntry(nil)
            }
        case "coding_agent", "agent":
            controller.openCodingAgentEntry(nil)
        default:
            return .failure("new_card requires --kind terminal|web|editor|image|file-list|git-diff|coding-agent.")
        }
        return success("Created \(kind) card.", action: "new_card", controller: controller)
    }

    private func setPreference(
        arguments: [String: String],
        action: String,
        controller: WorkspaceWindowController
    ) -> CormacControlResponse {
        guard let rawKey = Self.stringArgument(["key", "name"], in: arguments) else {
            return .failure("settings_set requires --key and --value.")
        }
        let key = Self.normalizedIdentifier(rawKey)
        let value = Self.stringArgument(["value"], in: arguments)
        let preferences = AppPreferences.shared

        switch key {
        case "entry_default_width", "entry_width":
            guard let value = value.flatMap(Double.init) else { return .failure("entry_default_width requires a numeric value.") }
            preferences.entryDefaultWidth = value
        case "quick_terminal_default_height", "quick_terminal_height":
            guard let value = value.flatMap(Double.init) else { return .failure("quick_terminal_default_height requires a numeric value.") }
            preferences.quickTerminalDefaultHeight = value
        case "terminal_font_size", "font_size":
            guard let value = value.flatMap(Float.init) else { return .failure("terminal_font_size requires a numeric value.") }
            preferences.terminalFontSize = value
        case "use_default_ghosty_config", "default_ghostty_config":
            guard let value = value.flatMap(Self.boolValue) else { return .failure("use_default_ghosty_config requires a boolean value.") }
            preferences.useDefaultGhostyConfig = value
        case "ghosty_config_override_path", "ghostty_config_override_path":
            preferences.ghostyConfigOverridePath = value?.isEmpty == false ? URL(fileURLWithPath: (value! as NSString).expandingTildeInPath) : nil
        case "skip_close_confirmation", "skip_close_confirmations":
            guard let value = value.flatMap(Self.boolValue) else { return .failure("skip_close_confirmation requires a boolean value.") }
            preferences.skipCloseConfirmation = value
        case "vim_bindings_enabled", "vim_bindings":
            guard let value = value.flatMap(Self.boolValue) else { return .failure("vim_bindings_enabled requires a boolean value.") }
            preferences.vimBindingsEnabled = value
        case "cli_agent_notification_hooks_enabled", "agent_hooks_enabled":
            guard let value = value.flatMap(Self.boolValue) else { return .failure("cli_agent_notification_hooks_enabled requires a boolean value.") }
            preferences.cliAgentNotificationHooksEnabled = value
        case "cli_agent_notification_hooks_auto_install", "agent_hooks_auto_install":
            guard let value = value.flatMap(Self.boolValue) else { return .failure("cli_agent_notification_hooks_auto_install requires a boolean value.") }
            preferences.cliAgentNotificationHooksAutoInstall = value
        case "agent_tool_skill_auto_install", "tool_skill_auto_install", "agent_browser_skill_auto_install", "browser_skill_auto_install":
            guard let value = value.flatMap(Self.boolValue) else { return .failure("agent_tool_skill_auto_install requires a boolean value.") }
            preferences.agentBrowserSkillAutoInstall = value
        case "agent_custom_notifications_enabled", "custom_agent_notifications":
            guard let value = value.flatMap(Self.boolValue) else { return .failure("agent_custom_notifications_enabled requires a boolean value.") }
            preferences.agentCustomNotificationsEnabled = value
        case "agent_notification_delivery_mode", "notification_delivery_mode":
            guard let value,
                  let mode = AppPreferences.AgentNotificationDeliveryMode.allCases.first(where: {
                      $0.rawValue.caseInsensitiveCompare(value) == .orderedSame
                          || $0.title.caseInsensitiveCompare(value) == .orderedSame
                  }) else {
                return .failure("agent_notification_delivery_mode requires macOSBanners or cormacFloatingWindows.")
            }
            preferences.agentNotificationDeliveryMode = mode
        case "show_git_branch_in_workspace_tabs", "workspace_tab_branch_names":
            guard let value = value.flatMap(Self.boolValue) else { return .failure("show_git_branch_in_workspace_tabs requires a boolean value.") }
            preferences.showGitBranchInWorkspaceTabs = value
        default:
            return .failure("Unsupported preference key: \(rawKey).")
        }

        return success("Updated preference \(rawKey).", action: action, controller: controller)
    }

    private func success(
        _ message: String,
        action: String,
        controller: WorkspaceWindowController?
    ) -> CormacControlResponse {
        .success(CormacBrowserToolResult(
            message: message,
            workspaceID: controller?.workspace?.id.uuidString,
            entryID: controller?.activeEntryID()?.uuidString,
            value: action
        ))
    }

    private func listActionsResponse() -> CormacControlResponse {
        let shortcutList = ShortcutCommand.allCases
            .map { Self.normalizedIdentifier($0.rawValue) }
            .sorted()
            .joined(separator: "\n")
        let cardList = CardMenuAction.allCases
            .map { Self.normalizedIdentifier($0.rawValue) }
            .sorted()
            .joined(separator: "\n")
        let text = """
        RemoteActionController actions are invoked as `cormac <action> [--key value]`.

        Generic action groups:
        new_card, new_terminal_card, new_web_card, new_editor_card, new_image_pdf_card, new_file_list_card, new_git_diff_card, new_coding_agent_card
        activate_workspace, close_workspace, move_workspace, set_workspace, root_active_workspace
        focus_card, close_card, resize_card, focus_pane
        terminal_insert_text, terminal_read_scrollback, insert_editor_text, editor_jump_to
        browser_<command>, editor_open, settings_set, agent_event_action

        Shortcut actions:
        \(shortcutList)

        Card actions:
        \(cardList)
        """
        return .success(CormacBrowserToolResult(message: "Supported actions", text: text))
    }
}

private extension RemoteActionController {
    struct EntryTarget {
        var workspaceID: Workspace.ID
        var entryID: WorkspaceEntry.ID
    }

    struct PaneTarget {
        var workspaceID: Workspace.ID
        var entryID: WorkspaceEntry.ID
        var paneID: PaneID
    }

    static var shortcutActions: [String: ShortcutCommand] = {
        var out: [String: ShortcutCommand] = [:]
        func add(_ alias: String, _ command: ShortcutCommand) {
            out[normalizedIdentifier(alias)] = command
        }
        for command in ShortcutCommand.allCases {
            add(command.rawValue, command)
            add(command.title, command)
        }

        add("New Card", .newEntryAfterActive)
        add("New Card after active", .newEntryAfterActive)
        add("New Card at end", .newEntryAtEnd)
        add("Close Card", .closeActiveEntry)
        add("Next Workspace", .activateNextWorkspace)
        add("Previous Workspace", .activatePreviousWorkspace)
        add("Command Palette", .toggleCommandPalette)
        add("Shortcut Overview", .showShortcutOverview)
        add("Workspace Search", .toggleWorkspaceSearch)
        add("File Search", .showFileSearch)
        add("Toggle File Navigator", .toggleFileNavigatorSidebar)
        add("Show File Navigator Files", .showFileNavigatorFiles)
        add("Show File Navigator AI Interactions", .showFileNavigatorInteractions)
        add("Toggle Work Notes", .toggleWorkNotesSidebar)
        add("Toggle Minimap", .toggleMinimap)
        add("Toggle Workspace Minimap", .toggleWorkspaceMinimap)
        add("Toggle Maximize Card", .toggleMaximizeActiveEntry)
        add("Agent Control Center", .openAgentControlCenter)
        add("Clipboard History", .openClipboardRing)
        add("Settings", .openSettings)
        add("Reset Workspaces", .resetState)
        add("Open Recent Folder picker", .openRecentFolders)
        return out
    }()

    static var cardActions: [String: CardMenuAction] = {
        var out: [String: CardMenuAction] = [:]
        func add(_ alias: String, _ action: CardMenuAction) {
            out[normalizedIdentifier(alias)] = action
        }
        for action in CardMenuAction.allCases {
            add(action.rawValue, action)
            add(action.title, action)
        }

        add("Copy active terminal/web selection", .copy)
        add("Copy terminal selection", .copy)
        add("Copy active terminal selection", .copy)
        add("Copy terminal web selection", .copy)
        add("Paste into active terminal/web/editor", .paste)
        add("Paste editor text", .paste)
        add("Open command composer", .terminalCommandComposer)
        add("Command Composer", .terminalCommandComposer)
        add("Save editor", .editorSave)
        add("Editor Save", .editorSave)
        add("Back / Forward / Reload", .webReload)
        add("Web Back", .webBack)
        add("Web Forward", .webForward)
        add("Web Reload", .webReload)
        add("Back", .webBack)
        add("Forward", .webForward)
        add("Reload", .webReload)
        add("Focus address bar", .webFocusAddressBar)
        add("Web Focus Address Bar", .webFocusAddressBar)
        add("File List Go Up", .fileListGoUp)
        add("Navigate up", .fileListGoUp)
        add("File List Open Selected", .fileListOpenSelected)
        add("Open selected file/folder", .fileListOpenSelected)
        add("File List Copy Selected Paths", .fileListCopySelectedPaths)
        add("Copy selected paths", .fileListCopySelectedPaths)
        add("File List Terminal Here", .fileListOpenTerminalHere)
        add("Open terminal here", .fileListOpenTerminalHere)
        add("File List Refresh", .fileListReload)
        add("Refresh file list", .fileListReload)
        add("Git Diff Refresh", .gitDiffRefresh)
        add("Refresh diff", .gitDiffRefresh)
        add("Git Diff Copy Prompt Summary", .gitDiffCopyPromptSummary)
        add("Copy diff prompt summary", .gitDiffCopyPromptSummary)
        add("Git Diff Stage Selection", .gitDiffStageSelection)
        add("Stage file/hunk/line", .gitDiffStageSelection)
        add("Git Diff Stash Selection", .gitDiffStashSelection)
        add("Stash file/hunk/line", .gitDiffStashSelection)
        add("Git Diff Discard Selection", .gitDiffDiscardSelection)
        add("Reset file / drop hunk/line", .gitDiffDiscardSelection)
        add("Git Diff Comment Selection", .gitDiffCommentSelection)
        add("Comment file/hunk/line", .gitDiffCommentSelection)
        add("Image Zoom In", .imageZoomIn)
        add("Image Zoom Out", .imageZoomOut)
        add("Image Actual Size", .imageActualSize)
        add("Coding Agent Focus Composer", .codingAgentFocusComposer)
        return out
    }()

    static func browserCommand(for action: String) -> String? {
        let map: [String: String] = [
            "browser_open": "open",
            "open_browser": "open",
            "browser_close": "close",
            "close_browser": "close",
            "browser_switch": "switch",
            "switch_browser": "switch",
            "browser_list": "list",
            "list_browsers": "list",
            "browser_state": "state",
            "browser_status": "state",
            "browser_search": "search",
            "browser_navigate": "navigate",
            "navigate_to_url_remotely": "navigate",
            "search_via_search_engine_remotely": "search",
            "click_web_element_remotely": "click",
            "browser_click": "click",
            "type_into_web_element_remotely": "input",
            "browser_input": "input",
            "browser_type": "type",
            "scroll_web_page_remotely": "scroll",
            "browser_scroll": "scroll",
            "send_keys_to_page_remotely": "send_keys",
            "browser_send_keys": "send_keys",
            "evaluate_javascript": "evaluate",
            "browser_evaluate": "evaluate",
            "extract_page_content": "extract",
            "browser_extract": "extract",
            "browser_screenshot": "screenshot",
            "browser_state_list_elements": "state",
            "find_text_in_page": "find_text",
            "browser_find_text": "find_text",
            "dropdown_options": "dropdown_options",
            "browser_dropdown_options": "dropdown_options",
            "select_dropdown": "select_dropdown",
            "browser_select_dropdown": "select_dropdown",
            "wait_delay_in_browser_script": "wait",
            "browser_wait": "wait",
            "upload_file_to_web_form_remotely": "upload_file",
            "browser_upload_file": "upload_file",
            "browser_done": "done",
        ]
        if let mapped = map[action] { return mapped }
        guard action.hasPrefix("browser_") else { return nil }
        let command = String(action.dropFirst("browser_".count))
        return command.isEmpty ? nil : command
    }

    static func browserArgumentsWithFallback(
        _ arguments: [String: String],
        command: String
    ) -> [String: String] {
        var out = arguments
        let first = out["arg1"] ?? out["value"] ?? out["payload"]
        let second = out["arg2"]
        let tail = out["args_tail"]

        switch command {
        case "open", "open_browser", "new", "new_browser", "navigate", "open_url":
            if out["url"] == nil {
                out["url"] = first ?? out["text"]
            }
        case "search":
            if out["query"] == nil {
                out["query"] = tail ?? out["text"] ?? first
            }
        case "wait":
            if out["seconds"] == nil {
                out["seconds"] = first
            }
        case "click", "dropdown_options":
            if out["index"] == nil {
                out["index"] = first
            }
        case "input", "type":
            if out["index"] == nil {
                out["index"] = first
            }
            if tail != nil || out["text"] == nil || out["text"] == first {
                out["text"] = tail ?? second ?? out["text"]
            }
        case "upload_file":
            if out["index"] == nil {
                out["index"] = first
            }
            if out["path"] == nil {
                out["path"] = second
            }
        case "scroll":
            if out["direction"] == nil {
                out["direction"] = first
            }
            if out["amount"] == nil {
                out["amount"] = second
            }
        case "find_text":
            if out["text"] == nil || out["text"] == first {
                out["text"] = tail ?? first
            }
        case "send_keys":
            if out["keys"] == nil {
                out["keys"] = out["text"] ?? tail ?? first
            }
        case "evaluate":
            if out["script"] == nil {
                out["script"] = out["text"] ?? tail ?? first
            }
        case "switch", "switch_browser", "switch_tab":
            if out["target"] == nil {
                out["target"] = first
            }
        case "extract":
            if out["selector"] == nil {
                out["selector"] = first
            }
        case "screenshot":
            if out["path"] == nil {
                out["path"] = first
            }
        case "select_dropdown":
            if out["index"] == nil {
                out["index"] = first
            }
            if tail != nil || out["value"] == nil || out["value"] == first {
                out["value"] = tail ?? second ?? out["value"]
            }
        case "done":
            if out["message"] == nil {
                out["message"] = out["text"] ?? tail ?? first
            }
        default:
            break
        }

        return out
    }

    static func editorCommand(for action: String) -> String? {
        switch action {
        case "editor_open", "editor_edit", "open_file_in_editor", "editor_open_via_control_bridge":
            return "open"
        default:
            return nil
        }
    }

    static func insertPosition(from arguments: [String: String]) -> WorkspaceWindowController.InsertPosition {
        let raw = stringArgument(["position", "where"], in: arguments).map(normalizedIdentifier) ?? ""
        switch raw {
        case "end", "at_end", "tail":
            return .atEnd
        default:
            return .afterActive
        }
    }

    nonisolated static func normalizedIdentifier(_ raw: String) -> String {
        var expanded = ""
        var previousWasLowercaseOrDigit = false
        for scalar in raw.unicodeScalars {
            if CharacterSet.uppercaseLetters.contains(scalar), previousWasLowercaseOrDigit {
                expanded.append("_")
            }
            expanded.unicodeScalars.append(scalar)
            previousWasLowercaseOrDigit = CharacterSet.lowercaseLetters.contains(scalar)
                || CharacterSet.decimalDigits.contains(scalar)
        }

        var out = ""
        var lastWasSeparator = false
        for scalar in expanded.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
                lastWasSeparator = false
            } else if !lastWasSeparator {
                out.append("_")
                lastWasSeparator = true
            }
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    static func argumentsWithValueFallback(
        _ arguments: [String: String],
        canonicalKey: String
    ) -> [String: String] {
        var out = arguments
        if out[canonicalKey] == nil {
            out[canonicalKey] = out["value"] ?? out["text"] ?? out["payload"]
        }
        return out
    }

    static func stringArgument(_ keys: [String], in arguments: [String: String]) -> String? {
        for key in keys {
            if let value = arguments[key], !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return value
            }
        }
        return nil
    }

    static func textArgument(in arguments: [String: String]) -> String? {
        stringArgument(["text", "input", "content", "value", "payload"], in: arguments)
    }

    static func intArgument(_ keys: [String], in arguments: [String: String]) -> Int? {
        stringArgument(keys, in: arguments).flatMap(Int.init)
    }

    static func doubleArgument(_ keys: [String], in arguments: [String: String]) -> Double? {
        stringArgument(keys, in: arguments).flatMap(Double.init)
    }

    static func boolValue(_ raw: String) -> Bool? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes", "on":
            return true
        case "0", "false", "no", "off":
            return false
        default:
            return nil
        }
    }

    static func urlArgument(in arguments: [String: String], cwd: String?) -> URL? {
        urlArgument(keys: ["path", "file", "url", "folder", "value"], in: arguments, cwd: cwd)
    }

    static func urlArgument(keys: [String], in arguments: [String: String], cwd: String?) -> URL? {
        guard let raw = stringArgument(keys, in: arguments) else { return nil }
        if let url = URL(string: raw), let scheme = url.scheme, !scheme.isEmpty {
            return url
        }

        let expanded = (raw as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded).standardizedFileURL
        }

        let base = cwd?.isEmpty == false
            ? URL(fileURLWithPath: (cwd! as NSString).expandingTildeInPath, isDirectory: true)
            : URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        return base.appendingPathComponent(expanded).standardizedFileURL
    }

    static func colorArgument(in arguments: [String: String]) -> WorkspaceAccentColor? {
        if let preset = intArgument(["color", "color_preset", "preset"], in: arguments) {
            return .preset(max(0, preset))
        }
        guard let raw = stringArgument(["hex", "color_hex"], in: arguments) else { return nil }
        let hex = raw.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
        return WorkspaceAccentColor(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }

    static func workspaceIDArgument(
        in arguments: [String: String],
        controller: WorkspaceWindowController
    ) -> Workspace.ID? {
        if let raw = stringArgument(["workspace_id", "workspace-id", "workspace", "value"], in: arguments),
           let id = UUID(uuidString: raw),
           controller.containsWorkspace(id) {
            return id
        }
        if let index = zeroBasedIndexArgument(in: arguments),
           let workspace = controller.workspaceForRemote(index: index) {
            return workspace.id
        }
        if let title = stringArgument(["title", "name", "value"], in: arguments),
           let workspace = controller.workspaceForRemote(title: title) {
            return workspace.id
        }
        return nil
    }

    static func zeroBasedIndexArgument(in arguments: [String: String]) -> Int? {
        guard let raw = intArgument(["index", "workspace_index", "workspace-index", "number", "value"], in: arguments) else {
            return nil
        }
        return max(0, raw - 1)
    }

    static func entryTarget(
        in arguments: [String: String],
        controller: WorkspaceWindowController
    ) -> EntryTarget? {
        let workspaceID = workspaceIDArgument(in: arguments, controller: controller) ?? controller.workspace?.id
        guard let workspaceID else { return nil }
        if let raw = stringArgument(["entry_id", "entry-id", "card_id", "card-id", "entry", "card", "value"], in: arguments),
           let entryID = UUID(uuidString: raw),
           controller.entryExistsForRemote(entryID, in: workspaceID) {
            return EntryTarget(workspaceID: workspaceID, entryID: entryID)
        }
        if let index = intArgument(["entry_index", "entry-index", "card_index", "card-index", "index", "value"], in: arguments),
           let entryID = controller.entryIDForRemote(index: max(0, index - 1), in: workspaceID) {
            return EntryTarget(workspaceID: workspaceID, entryID: entryID)
        }
        if let activeEntryID = controller.workspace?.activeEntryID, controller.workspace?.id == workspaceID {
            return EntryTarget(workspaceID: workspaceID, entryID: activeEntryID)
        }
        return nil
    }

    static func paneTarget(
        in arguments: [String: String],
        controller: WorkspaceWindowController
    ) -> PaneTarget? {
        guard let entry = entryTarget(in: arguments, controller: controller) else { return nil }
        guard let rawPaneID = stringArgument(["pane_id", "pane-id", "pane", "value"], in: arguments),
              let paneID = UUID(uuidString: rawPaneID),
              controller.paneExistsForRemote(paneID, entryID: entry.entryID, in: entry.workspaceID) else {
            return nil
        }
        return PaneTarget(workspaceID: entry.workspaceID, entryID: entry.entryID, paneID: paneID)
    }
}
