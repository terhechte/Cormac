import AppKit
import CormacACP
import CormacAI
import CormacDesignSystem

/// Singleton settings window driven by an `NSToolbar`. Opens / focuses on `⌘,`;
/// closing the window keeps the controller alive so the next open is
/// cheap and reuses existing form state.
@MainActor
final class SettingsWindowController: NSWindowController, NSToolbarDelegate, NSWindowDelegate {
    static let shared = SettingsWindowController()

    enum Tab: String, CaseIterable {
        case general
        case terminal
        case ai
        case agentAlerts
        case agents
        case shortcuts
        case theming

        var label: String {
            switch self {
            case .general: return "General"
            case .terminal: return "Terminal"
            case .ai: return "AI Models"
            case .agentAlerts: return "Agent Alerts"
            case .agents: return "Coding Agents"
            case .shortcuts: return "Shortcuts"
            case .theming: return "Theming"
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .terminal: return "terminal"
            case .ai: return "brain"
            case .agentAlerts: return "bell.badge"
            case .agents: return "sparkles.rectangle.stack"
            case .shortcuts: return "keyboard"
            case .theming: return "paintpalette"
            }
        }
    }

    private let toolbar: NSToolbar
    private var contentView: NSView!
    private var generalVC: GeneralSettingsViewController?
    private var terminalVC: TerminalSettingsViewController?
    private var aiVC: AISettingsViewController?
    private var agentAlertsVC: AgentAlertsSettingsViewController?
    private var agentsVC: ACPClientsSettingsViewController?
    private var shortcutsVC: ShortcutsSettingsViewController?
    private var themingVC: ThemingSettingsViewController?
    private var currentVC: NSViewController?
    private var currentTab: Tab = .general
    private var pendingAIMessage: String?

    init() {
        let contentRect = NSRect(x: 0, y: 0, width: 720, height: 560)
        let window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        window.center()

        toolbar = NSToolbar(identifier: "Cormac.SettingsToolbar")
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false

        super.init(window: window)
        window.delegate = self
        // Delegate must be wired BEFORE the toolbar is attached to the
        // window — otherwise the first render happens with no delegate to
        // ask for items and the toolbar stays empty on subsequent shows.
        toolbar.delegate = self
        window.toolbar = toolbar
        window.toolbarStyle = .preference
        toolbar.selectedItemIdentifier = NSToolbarItem.Identifier(Tab.general.rawValue)

        let container = NSView(frame: contentRect)
        container.autoresizingMask = [.width, .height]
        window.contentView = container
        contentView = container

        select(.general)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present(tab: Tab? = nil) {
        if let tab {
            select(tab)
        }
        if window?.isVisible == true {
            window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func presentAISetup(message: String) {
        pendingAIMessage = message
        if let aiVC {
            aiVC.attentionMessage = message
        }
        present(tab: .ai)
    }

    func toggle() {
        if window?.isVisible == true, window?.isKeyWindow == true {
            window?.close()
        } else {
            present()
        }
    }

    // MARK: - Tab switching

    private func select(_ tab: Tab) {
        currentTab = tab
        toolbar.selectedItemIdentifier = NSToolbarItem.Identifier(tab.rawValue)

        currentVC?.view.removeFromSuperview()

        let vc: NSViewController
        switch tab {
        case .general:
            if generalVC == nil { generalVC = GeneralSettingsViewController() }
            vc = generalVC!
        case .terminal:
            if terminalVC == nil { terminalVC = TerminalSettingsViewController() }
            vc = terminalVC!
        case .ai:
            if aiVC == nil { aiVC = AISettingsViewController(settings: .shared) }
            aiVC?.attentionMessage = pendingAIMessage
            vc = aiVC!
        case .agentAlerts:
            if agentAlertsVC == nil { agentAlertsVC = AgentAlertsSettingsViewController() }
            vc = agentAlertsVC!
        case .agents:
            if agentsVC == nil { agentsVC = ACPClientsSettingsViewController(store: .shared) }
            vc = agentsVC!
        case .shortcuts:
            if shortcutsVC == nil { shortcutsVC = ShortcutsSettingsViewController() }
            vc = shortcutsVC!
        case .theming:
            if themingVC == nil { themingVC = ThemingSettingsViewController() }
            vc = themingVC!
        }

        vc.view.frame = contentView.bounds
        vc.view.autoresizingMask = [.width, .height]
        contentView.addSubview(vc.view)
        currentVC = vc

        if let title = window?.title.components(separatedBy: " — ").first {
            window?.title = "\(title) — \(tab.label)"
        } else {
            window?.title = "Settings — \(tab.label)"
        }
    }

    // MARK: - NSToolbarDelegate

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Tab.allCases.map { NSToolbarItem.Identifier($0.rawValue) }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let tab = Tab(rawValue: itemIdentifier.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = tab.label
        item.paletteLabel = tab.label
        if let image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.label) {
            item.image = image
        }
        item.target = self
        item.action = #selector(toolbarItemClicked(_:))
        return item
    }

    @objc private func toolbarItemClicked(_ sender: NSToolbarItem) {
        guard let tab = Tab(rawValue: sender.itemIdentifier.rawValue) else { return }
        select(tab)
    }
}
