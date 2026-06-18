import AppKit
import Foundation

/// UserDefaults-backed singleton for global user preferences.
/// Per-workspace state still lives in `Workspace` / `WorkspaceStore`;
/// this is for knobs that apply app-wide.
///
/// Every mutator posts `AppPreferences.didChange` with the
/// `AppPreferences.changedKeyInfoKey` entry in `userInfo` set to the
/// key that changed, so observers can react selectively.
@MainActor
final class AppPreferences {
    static let shared = AppPreferences()

    nonisolated static let didChange = Notification.Name("Cormac.AppPreferences.didChange")
    nonisolated static let changedKeyInfoKey = "changedKey"

    nonisolated static func cliAgentNotificationHooksEnabled(in defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: Key.cliAgentNotificationHooksEnabled.rawValue) == nil {
            return true
        }
        return defaults.bool(forKey: Key.cliAgentNotificationHooksEnabled.rawValue)
    }

    /// Whether Cormac is allowed to write hook entries into the user's
    /// global Claude Code (`~/.claude/settings.json`) and Codex
    /// (`~/.codex/hooks.json`) configs at app launch. Defaults to `false`
    /// — modifying user-global config is invasive enough to warrant
    /// explicit opt-in. When disabled, the user can still install the
    /// hooks manually; the inbox watcher and floating-window UI work
    /// regardless.
    nonisolated static func cliAgentNotificationHooksAutoInstall(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.cliAgentNotificationHooksAutoInstall.rawValue)
    }

    /// Whether Cormac is allowed to write remote-control discovery skills into
    /// existing local agent config directories, such as `~/.claude`,
    /// `~/.codex`, and `~/.config/opencode`. Defaults to `false`; ACP
    /// coding-agent cards receive the Cormac control environment directly
    /// and do not need this filesystem write.
    nonisolated static func agentBrowserSkillAutoInstall(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.agentBrowserSkillAutoInstall.rawValue)
    }

    nonisolated static func agentNotificationDeliveryMode(in defaults: UserDefaults = .standard) -> AgentNotificationDeliveryMode {
        if let raw = defaults.string(forKey: Key.agentNotificationDeliveryMode.rawValue),
           let mode = AgentNotificationDeliveryMode(rawValue: raw) {
            return mode
        }
        if defaults.bool(forKey: Key.agentCustomNotificationsEnabled.rawValue) {
            return .cormacFloatingWindows
        }
        return .macOSBanners
    }

    /// Compatibility shim for callers that still talk in terms of the old
    /// boolean preference.
    nonisolated static func agentCustomNotificationsEnabled(in defaults: UserDefaults = .standard) -> Bool {
        agentNotificationDeliveryMode(in: defaults) == .cormacFloatingWindows
    }

    nonisolated static func showGitBranchInWorkspaceTabs(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.showGitBranchInWorkspaceTabs.rawValue)
    }

    enum Key: String {
        case onboardingCompleted = "Cormac.preferences.onboardingCompleted"
        case entryDefaultWidth = "Cormac.preferences.entryDefaultWidth"
        case quickTerminalDefaultHeight = "Cormac.preferences.quickTerminalDefaultHeight"
        case folderWorkspaceInitialCard = "Cormac.preferences.folderWorkspaceInitialCard"
        case terminalFontSize = "Cormac.preferences.terminalFontSize"
        case useDefaultGhostyConfig = "Cormac.preferences.useDefaultGhostyConfig"
        case ghostyConfigOverridePath = "Cormac.preferences.ghostyConfigOverridePath"
        case shortcutOverrides = "Cormac.preferences.shortcutOverrides"
        case skipCloseConfirmation = "Cormac.preferences.skipCloseConfirmation"
        case vimBindingsEnabled = "Cormac.preferences.vimBindingsEnabled"
        case cliAgentNotificationHooksEnabled = "Cormac.preferences.cliAgentNotificationHooksEnabled"
        case cliAgentNotificationHooksAutoInstall = "Cormac.preferences.cliAgentNotificationHooksAutoInstall"
        case agentBrowserSkillAutoInstall = "Cormac.preferences.agentBrowserSkillAutoInstall"
        case agentNotificationDeliveryMode = "Cormac.preferences.agentNotificationDeliveryMode"
        case agentCustomNotificationsEnabled = "Cormac.preferences.agentCustomNotificationsEnabled"
        case showGitBranchInWorkspaceTabs = "Cormac.preferences.showGitBranchInWorkspaceTabs"
        case globalCLIInstallDirectory = "Cormac.preferences.globalCLIInstallDirectory"
        case globalCLIInstallDate = "Cormac.preferences.globalCLIInstallDate"
    }

    enum AgentNotificationDeliveryMode: String, CaseIterable {
        case macOSBanners
        case cormacFloatingWindows

        var title: String {
            switch self {
            case .macOSBanners: return "macOS Banners"
            case .cormacFloatingWindows: return "Cormac Floating Windows"
            }
        }
    }

    enum FolderWorkspaceInitialCard: String, CaseIterable {
        case terminal
        case codingAgent
        case fileList

        var title: String {
            switch self {
            case .terminal: return "Terminal"
            case .codingAgent: return "Coding Agent (ACP)"
            case .fileList: return "File Browser"
            }
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Onboarding

    nonisolated static func defaultGlobalCLIInstallDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
    }

    var onboardingCompleted: Bool {
        get { defaults.bool(forKey: Key.onboardingCompleted.rawValue) }
        set {
            defaults.set(newValue, forKey: Key.onboardingCompleted.rawValue)
            post(.onboardingCompleted)
        }
    }

    var globalCLIInstallDirectory: URL {
        get {
            guard let path = defaults.string(forKey: Key.globalCLIInstallDirectory.rawValue),
                  !path.isEmpty else {
                return Self.defaultGlobalCLIInstallDirectory()
            }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set {
            defaults.set(newValue.path, forKey: Key.globalCLIInstallDirectory.rawValue)
            post(.globalCLIInstallDirectory)
        }
    }

    var globalCLIInstallDate: Date? {
        get { defaults.object(forKey: Key.globalCLIInstallDate.rawValue) as? Date }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Key.globalCLIInstallDate.rawValue)
            } else {
                defaults.removeObject(forKey: Key.globalCLIInstallDate.rawValue)
            }
            post(.globalCLIInstallDate)
        }
    }

    // MARK: - Entry default width

    var entryDefaultWidth: Double {
        get {
            let raw = defaults.double(forKey: Key.entryDefaultWidth.rawValue)
            return raw > 0 ? raw : WorkspaceEntry.defaultWidth
        }
        set {
            let clamped = min(max(newValue, WorkspaceEntry.minimumWidth), WorkspaceEntry.maximumWidth)
            defaults.set(clamped, forKey: Key.entryDefaultWidth.rawValue)
            post(.entryDefaultWidth)
        }
    }

    // MARK: - Quick terminal default height

    var quickTerminalDefaultHeight: Double {
        get {
            let raw = defaults.double(forKey: Key.quickTerminalDefaultHeight.rawValue)
            return raw > 0 ? raw : QuickTerminalState.defaultHeight
        }
        set {
            let clamped = min(max(newValue, QuickTerminalState.minimumHeight), QuickTerminalState.maximumHeight)
            defaults.set(clamped, forKey: Key.quickTerminalDefaultHeight.rawValue)
            post(.quickTerminalDefaultHeight)
        }
    }

    // MARK: - Folder workspace initial card

    var folderWorkspaceInitialCard: FolderWorkspaceInitialCard {
        get {
            guard let raw = defaults.string(forKey: Key.folderWorkspaceInitialCard.rawValue),
                  let value = FolderWorkspaceInitialCard(rawValue: raw) else {
                return .terminal
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.folderWorkspaceInitialCard.rawValue)
            post(.folderWorkspaceInitialCard)
        }
    }

    // MARK: - Terminal font size

    /// 0 means "use Ghostty's default" — matches the config's sentinel.
    static let minimumFontSize: Float = 6
    static let maximumFontSize: Float = 36

    var terminalFontSize: Float {
        get {
            let raw = defaults.float(forKey: Key.terminalFontSize.rawValue)
            return raw > 0 ? raw : 0
        }
        set {
            if newValue <= 0 {
                defaults.removeObject(forKey: Key.terminalFontSize.rawValue)
            } else {
                let clamped = min(max(newValue, Self.minimumFontSize), Self.maximumFontSize)
                defaults.set(clamped, forKey: Key.terminalFontSize.rawValue)
            }
            post(.terminalFontSize)
        }
    }

    // MARK: - Ghostty config loading

    var useDefaultGhostyConfig: Bool {
        get {
            if defaults.object(forKey: Key.useDefaultGhostyConfig.rawValue) == nil {
                return true
            }
            return defaults.bool(forKey: Key.useDefaultGhostyConfig.rawValue)
        }
        set {
            defaults.set(newValue, forKey: Key.useDefaultGhostyConfig.rawValue)
            post(.useDefaultGhostyConfig)
        }
    }

    var ghostyConfigOverridePath: URL? {
        get {
            guard let path = defaults.string(forKey: Key.ghostyConfigOverridePath.rawValue), !path.isEmpty else {
                return nil
            }
            return URL(fileURLWithPath: path)
        }
        set {
            if let newValue {
                defaults.set(newValue.path, forKey: Key.ghostyConfigOverridePath.rawValue)
            } else {
                defaults.removeObject(forKey: Key.ghostyConfigOverridePath.rawValue)
            }
            post(.ghostyConfigOverridePath)
        }
    }

    // MARK: - Skip close confirmation

    /// When true, closing an entry, pane, or workspace with a running
    /// process skips the `Close X?` confirmation alert and closes
    /// immediately. Default `false` — users who want the keyboard-fast
    /// path opt in explicitly so accidents during onboarding don't nuke
    /// their running shells.
    var skipCloseConfirmation: Bool {
        get { defaults.bool(forKey: Key.skipCloseConfirmation.rawValue) }
        set {
            defaults.set(newValue, forKey: Key.skipCloseConfirmation.rawValue)
            post(.skipCloseConfirmation)
        }
    }

    // MARK: - Vim bindings

    var vimBindingsEnabled: Bool {
        get { defaults.bool(forKey: Key.vimBindingsEnabled.rawValue) }
        set {
            defaults.set(newValue, forKey: Key.vimBindingsEnabled.rawValue)
            post(.vimBindingsEnabled)
        }
    }

    // MARK: - Agent notification hooks

    var cliAgentNotificationHooksEnabled: Bool {
        get {
            Self.cliAgentNotificationHooksEnabled(in: defaults)
        }
        set {
            defaults.set(newValue, forKey: Key.cliAgentNotificationHooksEnabled.rawValue)
            post(.cliAgentNotificationHooksEnabled)
        }
    }

    var cliAgentNotificationHooksAutoInstall: Bool {
        get {
            Self.cliAgentNotificationHooksAutoInstall(in: defaults)
        }
        set {
            defaults.set(newValue, forKey: Key.cliAgentNotificationHooksAutoInstall.rawValue)
            post(.cliAgentNotificationHooksAutoInstall)
        }
    }

    var agentBrowserSkillAutoInstall: Bool {
        get {
            Self.agentBrowserSkillAutoInstall(in: defaults)
        }
        set {
            defaults.set(newValue, forKey: Key.agentBrowserSkillAutoInstall.rawValue)
            post(.agentBrowserSkillAutoInstall)
        }
    }

    var agentNotificationDeliveryMode: AgentNotificationDeliveryMode {
        get {
            Self.agentNotificationDeliveryMode(in: defaults)
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.agentNotificationDeliveryMode.rawValue)
            defaults.set(newValue == .cormacFloatingWindows, forKey: Key.agentCustomNotificationsEnabled.rawValue)
            // Both stored keys changed, so observers of either name get
            // exactly one notification each.
            post(.agentNotificationDeliveryMode)
            post(.agentCustomNotificationsEnabled)
        }
    }

    var agentCustomNotificationsEnabled: Bool {
        get {
            Self.agentCustomNotificationsEnabled(in: defaults)
        }
        set {
            agentNotificationDeliveryMode = newValue ? .cormacFloatingWindows : .macOSBanners
        }
    }

    // MARK: - Workspace tab branch labels

    var showGitBranchInWorkspaceTabs: Bool {
        get {
            Self.showGitBranchInWorkspaceTabs(in: defaults)
        }
        set {
            defaults.set(newValue, forKey: Key.showGitBranchInWorkspaceTabs.rawValue)
            post(.showGitBranchInWorkspaceTabs)
        }
    }

    // MARK: - Shortcut overrides

    /// Raw dictionary keyed by `ShortcutCommand.rawValue`; values are
    /// serialised `ShortcutBindingRecord`s. ShortcutManager owns the
    /// translation to/from `ShortcutBinding`.
    var shortcutOverrides: [String: ShortcutBindingRecord] {
        get {
            guard let data = defaults.data(forKey: Key.shortcutOverrides.rawValue) else { return [:] }
            return (try? JSONDecoder().decode([String: ShortcutBindingRecord].self, from: data)) ?? [:]
        }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: Key.shortcutOverrides.rawValue)
            } else if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Key.shortcutOverrides.rawValue)
            }
            post(.shortcutOverrides)
        }
    }

    // MARK: -

    private func post(_ key: Key) {
        NotificationCenter.default.post(
            name: Self.didChange,
            object: self,
            userInfo: [Self.changedKeyInfoKey: key.rawValue]
        )
    }
}

/// Codable mirror of `ShortcutBinding` so we can persist shortcut
/// overrides without making `NSEvent.ModifierFlags` Codable.
struct ShortcutBindingRecord: Codable, Sendable, Equatable {
    var keyEquivalent: String
    var modifiersRawValue: UInt
}
