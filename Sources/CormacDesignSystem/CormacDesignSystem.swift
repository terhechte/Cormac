import AppKit

public struct CormacLayoutInsets: Hashable, Sendable {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat

    public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    public static func all(_ value: CGFloat) -> CormacLayoutInsets {
        CormacLayoutInsets(top: value, left: value, bottom: value, right: value)
    }

    public static func horizontal(_ horizontal: CGFloat, vertical: CGFloat) -> CormacLayoutInsets {
        CormacLayoutInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
    }

    public var nsEdgeInsets: NSEdgeInsets {
        NSEdgeInsets(top: top, left: left, bottom: bottom, right: right)
    }
}

public enum CormacDesign {
    static func themeColor(_ id: String, default defaultColor: NSColor) -> NSColor {
        CormacThemeManager.shared.color(id: id, default: defaultColor)
    }

    static func themeNumber(_ id: String, default defaultValue: CGFloat) -> CGFloat {
        CormacThemeManager.shared.number(id: id, default: defaultValue)
    }

    public enum Color {
        public static var appBackground: NSColor {
            CormacDesign.themeColor("color.appBackground", default: CormacThemeDefaults.Color.appBackground)
        }

        public static var stripBackground: NSColor {
            CormacDesign.themeColor("color.stripBackground", default: CormacThemeDefaults.Color.stripBackground)
        }

        public static var cardBackground: NSColor {
            CormacDesign.themeColor("color.cardBackground", default: CormacThemeDefaults.Color.cardBackground)
        }

        public static var headerBackground: NSColor {
            inactiveCardHeaderBackground
        }

        public static var inactiveCardHeaderBackground: NSColor {
            CormacDesign.themeColor("color.inactiveCardHeaderBackground", default: CormacThemeDefaults.Color.inactiveCardHeaderBackground)
        }

        public static var activeCardHeaderBackground: NSColor {
            CormacDesign.themeColor("color.activeCardHeaderBackground", default: CormacThemeDefaults.Color.activeCardHeaderBackground)
        }

        public static var inactiveCardHeaderText: NSColor {
            CormacDesign.themeColor("color.inactiveCardHeaderText", default: CormacThemeDefaults.Color.inactiveCardHeaderText)
        }

        public static var activeCardHeaderText: NSColor {
            CormacDesign.themeColor("color.activeCardHeaderText", default: CormacThemeDefaults.Color.activeCardHeaderText)
        }

        public static var toolbarBackground: NSColor {
            CormacDesign.themeColor("color.toolbarBackground", default: CormacThemeDefaults.Color.toolbarBackground)
        }

        public static var floatingChromeBackground: NSColor {
            CormacDesign.themeColor("color.floatingChromeBackground", default: CormacThemeDefaults.Color.floatingChromeBackground)
        }

        public static var sidebarBorder: NSColor {
            CormacDesign.themeColor("color.sidebarBorder", default: CormacThemeDefaults.Color.sidebarBorder)
        }

        public static var sidebarIcon: NSColor {
            CormacDesign.themeColor("color.sidebarIcon", default: CormacThemeDefaults.Color.sidebarIcon)
        }

        public static var sidebarFolderIcon: NSColor {
            CormacDesign.themeColor("color.sidebarFolderIcon", default: CormacThemeDefaults.Color.sidebarFolderIcon)
        }

        public static var sidebarSecondaryText: NSColor {
            CormacDesign.themeColor("color.sidebarSecondaryText", default: CormacThemeDefaults.Color.sidebarSecondaryText)
        }

        public static var sidebarControlInactive: NSColor {
            CormacDesign.themeColor("color.sidebarControlInactive", default: CormacThemeDefaults.Color.sidebarControlInactive)
        }

        public static var sidebarControlActive: NSColor {
            CormacDesign.themeColor("color.sidebarControlActive", default: CormacThemeDefaults.Color.sidebarControlActive)
        }

        public static var statusBarBorder: NSColor {
            CormacDesign.themeColor("color.statusBarBorder", default: CormacThemeDefaults.Color.statusBarBorder)
        }

        public static var statusBarText: NSColor {
            CormacDesign.themeColor("color.statusBarText", default: CormacThemeDefaults.Color.statusBarText)
        }

        public static var overlayScrim: NSColor {
            CormacDesign.themeColor("color.overlayScrim", default: CormacThemeDefaults.Color.overlayScrim)
        }

        public static var activeBorder: NSColor {
            CormacDesign.themeColor("color.activeBorder", default: CormacThemeDefaults.Color.activeBorder)
        }

        public static var inactiveBorder: NSColor {
            CormacDesign.themeColor("color.inactiveBorder", default: CormacThemeDefaults.Color.inactiveBorder)
        }

        public static var elevatedBorder: NSColor {
            CormacDesign.themeColor("color.elevatedBorder", default: CormacThemeDefaults.Color.elevatedBorder)
        }

        public static var helpBackground: NSColor {
            CormacDesign.themeColor("color.helpBackground", default: CormacThemeDefaults.Color.helpBackground)
        }

        // MARK: - Diff palette

        public static var diffFileBackground: NSColor {
            CormacDesign.themeColor("color.diffFileBackground", default: CormacThemeDefaults.Color.diffFileBackground)
        }

        public static var diffFileHeaderBackground: NSColor {
            CormacDesign.themeColor("color.diffFileHeaderBackground", default: CormacThemeDefaults.Color.diffFileHeaderBackground)
        }

        public static var diffHunkHeaderBackground: NSColor {
            CormacDesign.themeColor("color.diffHunkHeaderBackground", default: CormacThemeDefaults.Color.diffHunkHeaderBackground)
        }

        public static var diffContextLineBackground: NSColor {
            CormacDesign.themeColor("color.diffContextLineBackground", default: CormacThemeDefaults.Color.diffContextLineBackground)
        }

        public static var diffAddedLineBackground: NSColor {
            CormacDesign.themeColor("color.diffAddedLineBackground", default: CormacThemeDefaults.Color.diffAddedLineBackground)
        }

        public static var diffAddedLineForeground: NSColor {
            CormacDesign.themeColor("color.diffAddedLineForeground", default: CormacThemeDefaults.Color.diffAddedLineForeground)
        }

        public static var diffRemovedLineBackground: NSColor {
            CormacDesign.themeColor("color.diffRemovedLineBackground", default: CormacThemeDefaults.Color.diffRemovedLineBackground)
        }

        public static var diffRemovedLineForeground: NSColor {
            CormacDesign.themeColor("color.diffRemovedLineForeground", default: CormacThemeDefaults.Color.diffRemovedLineForeground)
        }

        public static var diffLineNumberBackground: NSColor {
            CormacDesign.themeColor("color.diffLineNumberBackground", default: CormacThemeDefaults.Color.diffLineNumberBackground)
        }

        public static var diffCommentIndicator: NSColor {
            CormacDesign.themeColor("color.diffCommentIndicator", default: CormacThemeDefaults.Color.diffCommentIndicator)
        }

        // MARK: - Strip / split chrome

        public static var splitDividerBackground: NSColor {
            CormacDesign.themeColor("color.splitDividerBackground", default: CormacThemeDefaults.Color.splitDividerBackground)
        }

        public static var quickTerminalBorder: NSColor {
            CormacDesign.themeColor("color.quickTerminalBorder", default: CormacThemeDefaults.Color.quickTerminalBorder)
        }

        // MARK: - Minimap palette

        public static var minimapTileBackground: NSColor {
            CormacDesign.themeColor("color.minimapTileBackground", default: CormacThemeDefaults.Color.minimapTileBackground)
        }

        public static var minimapTileBorder: NSColor {
            CormacDesign.themeColor("color.minimapTileBorder", default: CormacThemeDefaults.Color.minimapTileBorder)
        }

        public static var minimapLetterPillBackground: NSColor {
            CormacDesign.themeColor("color.minimapLetterPillBackground", default: CormacThemeDefaults.Color.minimapLetterPillBackground)
        }

        public static var minimapInternalDivider: NSColor {
            CormacDesign.themeColor("color.minimapInternalDivider", default: CormacThemeDefaults.Color.minimapInternalDivider)
        }

        public static var minimapPaneIdleText: NSColor {
            CormacDesign.themeColor("color.minimapPaneIdleText", default: CormacThemeDefaults.Color.minimapPaneIdleText)
        }

        public static var pendingBorder: NSColor {
            CormacDesign.themeColor("color.pendingBorder", default: CormacThemeDefaults.Color.pendingBorder)
        }

        // MARK: - Agent attention

        public static var agentAttentionBorder: NSColor {
            CormacDesign.themeColor("color.agentAttentionBorder", default: CormacThemeDefaults.Color.agentAttentionBorder)
        }

        public static var agentAttentionBackground: NSColor {
            agentAttentionBorder.withAlphaComponent(0.18)
        }

        public static var agentAttentionPaneBackground: NSColor {
            agentAttentionBorder.withAlphaComponent(0.14)
        }

        public static var agentAttentionIcon: NSColor {
            CormacDesign.themeColor("color.agentAttentionIcon", default: CormacThemeDefaults.Color.agentAttentionIcon)
        }

        public static var agentAttentionWindowBackground: NSColor {
            CormacDesign.themeColor("color.agentAttentionWindowBackground", default: CormacThemeDefaults.Color.agentAttentionWindowBackground)
        }

        public static var agentAttentionPanelBackground: NSColor {
            CormacDesign.themeColor("color.agentAttentionPanelBackground", default: CormacThemeDefaults.Color.agentAttentionPanelBackground)
        }

        public static var agentAttentionPanelBorder: NSColor {
            CormacDesign.themeColor("color.agentAttentionPanelBorder", default: CormacThemeDefaults.Color.agentAttentionPanelBorder)
        }

        public static var agentAttentionTitleText: NSColor {
            CormacDesign.themeColor("color.agentAttentionTitleText", default: CormacThemeDefaults.Color.agentAttentionTitleText)
        }

        public static var agentAttentionSecondaryText: NSColor {
            CormacDesign.themeColor("color.agentAttentionSecondaryText", default: CormacThemeDefaults.Color.agentAttentionSecondaryText)
        }

        public static var agentAttentionPrimaryActionBackground: NSColor {
            CormacDesign.themeColor("color.agentAttentionPrimaryActionBackground", default: CormacThemeDefaults.Color.agentAttentionPrimaryActionBackground)
        }

        public static var agentAttentionPrimaryActionForeground: NSColor {
            CormacDesign.themeColor("color.agentAttentionPrimaryActionForeground", default: CormacThemeDefaults.Color.agentAttentionPrimaryActionForeground)
        }

        public static var agentAttentionDestructiveActionBackground: NSColor {
            CormacDesign.themeColor("color.agentAttentionDestructiveActionBackground", default: CormacThemeDefaults.Color.agentAttentionDestructiveActionBackground)
        }

        public static var agentAttentionDestructiveActionForeground: NSColor {
            CormacDesign.themeColor("color.agentAttentionDestructiveActionForeground", default: CormacThemeDefaults.Color.agentAttentionDestructiveActionForeground)
        }

        // MARK: - Status / running indicators

        public static var runningIndicator: NSColor {
            CormacDesign.themeColor("color.runningIndicator", default: CormacThemeDefaults.Color.runningIndicator)
        }

        public static var vimModeAccent: NSColor {
            CormacDesign.themeColor("color.vimModeAccent", default: CormacThemeDefaults.Color.vimModeAccent)
        }

        // MARK: - Composer chrome

        public static var composerBorder: NSColor {
            CormacDesign.themeColor("color.composerBorder", default: CormacThemeDefaults.Color.composerBorder)
        }

        public static var composerBackground: NSColor {
            CormacDesign.themeColor("color.composerBackground", default: CormacThemeDefaults.Color.composerBackground)
        }

        public static var composerPromptBackground: NSColor {
            CormacDesign.themeColor("color.composerPromptBackground", default: CormacThemeDefaults.Color.composerPromptBackground)
        }

        public static var composerPromptBorder: NSColor {
            CormacDesign.themeColor("color.composerPromptBorder", default: CormacThemeDefaults.Color.composerPromptBorder)
        }

        public static var composerResponseBackground: NSColor {
            CormacDesign.themeColor("color.composerResponseBackground", default: CormacThemeDefaults.Color.composerResponseBackground)
        }

        public static var composerPrimaryText: NSColor {
            CormacDesign.themeColor("color.composerPrimaryText", default: CormacThemeDefaults.Color.composerPrimaryText)
        }

        public static var composerSecondaryText: NSColor {
            CormacDesign.themeColor("color.composerSecondaryText", default: CormacThemeDefaults.Color.composerSecondaryText)
        }

        public static var composerCursor: NSColor {
            CormacDesign.themeColor("color.composerCursor", default: CormacThemeDefaults.Color.composerCursor)
        }

        public static var composerShadow: NSColor {
            CormacDesign.themeColor("color.composerShadow", default: CormacThemeDefaults.Color.composerShadow)
        }

        public static var composerButtonBackground: NSColor {
            CormacDesign.themeColor("color.composerButtonBackground", default: CormacThemeDefaults.Color.composerButtonBackground)
        }

        public static var composerButtonForeground: NSColor {
            CormacDesign.themeColor("color.composerButtonForeground", default: CormacThemeDefaults.Color.composerButtonForeground)
        }

        public static var composerButtonBorder: NSColor {
            CormacDesign.themeColor("color.composerButtonBorder", default: CormacThemeDefaults.Color.composerButtonBorder)
        }

        public static var composerPrimaryButtonBackground: NSColor {
            CormacDesign.themeColor("color.composerPrimaryButtonBackground", default: CormacThemeDefaults.Color.composerPrimaryButtonBackground)
        }

        public static var composerPrimaryButtonForeground: NSColor {
            CormacDesign.themeColor("color.composerPrimaryButtonForeground", default: CormacThemeDefaults.Color.composerPrimaryButtonForeground)
        }

        public static var composerPrimaryButtonBorder: NSColor {
            CormacDesign.themeColor("color.composerPrimaryButtonBorder", default: CormacThemeDefaults.Color.composerPrimaryButtonBorder)
        }

        // MARK: - Key recorder

        public static var keyRecorderRecordingBackground: NSColor {
            CormacDesign.themeColor("color.keyRecorderRecordingBackground", default: CormacThemeDefaults.Color.keyRecorderRecordingBackground)
        }

        public static var keyRecorderIdleBackground: NSColor {
            CormacDesign.themeColor("color.keyRecorderIdleBackground", default: CormacThemeDefaults.Color.keyRecorderIdleBackground)
        }

        // MARK: - File list card

        public static var fileListToolbarBackground: NSColor {
            CormacDesign.themeColor("color.fileListToolbarBackground", default: CormacThemeDefaults.Color.fileListToolbarBackground)
        }

        public static var fileListBackground: NSColor {
            CormacDesign.themeColor("color.fileListBackground", default: CormacThemeDefaults.Color.fileListBackground)
        }

        public static var fileListHeaderBackground: NSColor {
            CormacDesign.themeColor("color.fileListHeaderBackground", default: CormacThemeDefaults.Color.fileListHeaderBackground)
        }

        public static var fileListHeaderText: NSColor {
            CormacDesign.themeColor("color.fileListHeaderText", default: CormacThemeDefaults.Color.fileListHeaderText)
        }

        public static var fileListRowBackground: NSColor {
            CormacDesign.themeColor("color.fileListRowBackground", default: CormacThemeDefaults.Color.fileListRowBackground)
        }

        public static var fileListAlternateRowBackground: NSColor {
            CormacDesign.themeColor("color.fileListAlternateRowBackground", default: CormacThemeDefaults.Color.fileListAlternateRowBackground)
        }

        public static var fileListSelectedRowBackground: NSColor {
            CormacDesign.themeColor("color.fileListSelectedRowBackground", default: CormacThemeDefaults.Color.fileListSelectedRowBackground)
        }

        public static var fileListSelectedRowText: NSColor {
            CormacDesign.themeColor("color.fileListSelectedRowText", default: CormacThemeDefaults.Color.fileListSelectedRowText)
        }

        public static var fileListText: NSColor {
            CormacDesign.themeColor("color.fileListText", default: CormacThemeDefaults.Color.fileListText)
        }

        public static var fileListSecondaryText: NSColor {
            CormacDesign.themeColor("color.fileListSecondaryText", default: CormacThemeDefaults.Color.fileListSecondaryText)
        }

        public static var fileListIcon: NSColor {
            CormacDesign.themeColor("color.fileListIcon", default: CormacThemeDefaults.Color.fileListIcon)
        }

        public static var fileListFolderIcon: NSColor {
            CormacDesign.themeColor("color.fileListFolderIcon", default: CormacThemeDefaults.Color.fileListFolderIcon)
        }

        public static var fileListGrid: NSColor {
            CormacDesign.themeColor("color.fileListGrid", default: CormacThemeDefaults.Color.fileListGrid)
        }

        // MARK: - Editor palette

        public static var editorBackground: NSColor {
            CormacDesign.themeColor("color.editorBackground", default: CormacThemeDefaults.Color.editorBackground)
        }

        public static var editorForeground: NSColor {
            CormacDesign.themeColor("color.editorForeground", default: CormacThemeDefaults.Color.editorForeground)
        }

        public static var editorGutterBackground: NSColor {
            CormacDesign.themeColor("color.editorGutterBackground", default: CormacThemeDefaults.Color.editorGutterBackground)
        }

        public static var editorLineNumber: NSColor {
            CormacDesign.themeColor("color.editorLineNumber", default: CormacThemeDefaults.Color.editorLineNumber)
        }

        public static var editorActiveLineBackground: NSColor {
            CormacDesign.themeColor("color.editorActiveLineBackground", default: CormacThemeDefaults.Color.editorActiveLineBackground)
        }

        public static var editorSelectionBackground: NSColor {
            CormacDesign.themeColor("color.editorSelectionBackground", default: CormacThemeDefaults.Color.editorSelectionBackground)
        }

        public static var editorCursor: NSColor {
            CormacDesign.themeColor("color.editorCursor", default: CormacThemeDefaults.Color.editorCursor)
        }

        public static var editorToolbarText: NSColor {
            CormacDesign.themeColor("color.editorToolbarText", default: CormacThemeDefaults.Color.editorToolbarText)
        }

        public static var editorModeBackground: NSColor {
            CormacDesign.themeColor("color.editorModeBackground", default: CormacThemeDefaults.Color.editorModeBackground)
        }

        public static var editorModeText: NSColor {
            CormacDesign.themeColor("color.editorModeText", default: CormacThemeDefaults.Color.editorModeText)
        }

        public static var editorCommandLineBackground: NSColor {
            CormacDesign.themeColor("color.editorCommandLineBackground", default: CormacThemeDefaults.Color.editorCommandLineBackground)
        }

        public static var editorErrorBackground: NSColor {
            CormacDesign.themeColor("color.editorErrorBackground", default: CormacThemeDefaults.Color.editorErrorBackground)
        }

        public static var editorErrorForeground: NSColor {
            CormacDesign.themeColor("color.editorErrorForeground", default: CormacThemeDefaults.Color.editorErrorForeground)
        }

        // MARK: - Ghostty terminal palette

        public static var terminalBackground: NSColor {
            CormacDesign.themeColor("color.terminalBackground", default: CormacThemeDefaults.Color.terminalBackground)
        }

        public static var terminalForeground: NSColor {
            CormacDesign.themeColor("color.terminalForeground", default: CormacThemeDefaults.Color.terminalForeground)
        }

        public static var terminalCursor: NSColor {
            CormacDesign.themeColor("color.terminalCursor", default: CormacThemeDefaults.Color.terminalCursor)
        }

        public static var terminalCursorText: NSColor {
            CormacDesign.themeColor("color.terminalCursorText", default: CormacThemeDefaults.Color.terminalCursorText)
        }

        public static var terminalSelectionBackground: NSColor {
            CormacDesign.themeColor("color.terminalSelectionBackground", default: CormacThemeDefaults.Color.terminalSelectionBackground)
        }

        public static var terminalSelectionForeground: NSColor {
            CormacDesign.themeColor("color.terminalSelectionForeground", default: CormacThemeDefaults.Color.terminalSelectionForeground)
        }

        public static var terminalSearchBackground: NSColor {
            CormacDesign.themeColor("color.terminalSearchBackground", default: CormacThemeDefaults.Color.terminalSearchBackground)
        }

        public static var terminalSearchForeground: NSColor {
            CormacDesign.themeColor("color.terminalSearchForeground", default: CormacThemeDefaults.Color.terminalSearchForeground)
        }

        public static var terminalSearchSelectedBackground: NSColor {
            CormacDesign.themeColor("color.terminalSearchSelectedBackground", default: CormacThemeDefaults.Color.terminalSearchSelectedBackground)
        }

        public static var terminalSearchSelectedForeground: NSColor {
            CormacDesign.themeColor("color.terminalSearchSelectedForeground", default: CormacThemeDefaults.Color.terminalSearchSelectedForeground)
        }

        public static var terminalSplitDivider: NSColor {
            CormacDesign.themeColor("color.terminalSplitDivider", default: CormacThemeDefaults.Color.terminalSplitDivider)
        }

        public static var terminalUnfocusedSplitFill: NSColor {
            CormacDesign.themeColor("color.terminalUnfocusedSplitFill", default: CormacThemeDefaults.Color.terminalUnfocusedSplitFill)
        }

        public static var terminalAnsiBlack: NSColor {
            CormacDesign.themeColor("color.terminalAnsiBlack", default: CormacThemeDefaults.Color.terminalAnsiBlack)
        }

        public static var terminalAnsiRed: NSColor {
            CormacDesign.themeColor("color.terminalAnsiRed", default: CormacThemeDefaults.Color.terminalAnsiRed)
        }

        public static var terminalAnsiGreen: NSColor {
            CormacDesign.themeColor("color.terminalAnsiGreen", default: CormacThemeDefaults.Color.terminalAnsiGreen)
        }

        public static var terminalAnsiYellow: NSColor {
            CormacDesign.themeColor("color.terminalAnsiYellow", default: CormacThemeDefaults.Color.terminalAnsiYellow)
        }

        public static var terminalAnsiBlue: NSColor {
            CormacDesign.themeColor("color.terminalAnsiBlue", default: CormacThemeDefaults.Color.terminalAnsiBlue)
        }

        public static var terminalAnsiMagenta: NSColor {
            CormacDesign.themeColor("color.terminalAnsiMagenta", default: CormacThemeDefaults.Color.terminalAnsiMagenta)
        }

        public static var terminalAnsiCyan: NSColor {
            CormacDesign.themeColor("color.terminalAnsiCyan", default: CormacThemeDefaults.Color.terminalAnsiCyan)
        }

        public static var terminalAnsiWhite: NSColor {
            CormacDesign.themeColor("color.terminalAnsiWhite", default: CormacThemeDefaults.Color.terminalAnsiWhite)
        }

        public static var terminalAnsiBrightBlack: NSColor {
            CormacDesign.themeColor("color.terminalAnsiBrightBlack", default: CormacThemeDefaults.Color.terminalAnsiBrightBlack)
        }

        public static var terminalAnsiBrightRed: NSColor {
            CormacDesign.themeColor("color.terminalAnsiBrightRed", default: CormacThemeDefaults.Color.terminalAnsiBrightRed)
        }

        public static var terminalAnsiBrightGreen: NSColor {
            CormacDesign.themeColor("color.terminalAnsiBrightGreen", default: CormacThemeDefaults.Color.terminalAnsiBrightGreen)
        }

        public static var terminalAnsiBrightYellow: NSColor {
            CormacDesign.themeColor("color.terminalAnsiBrightYellow", default: CormacThemeDefaults.Color.terminalAnsiBrightYellow)
        }

        public static var terminalAnsiBrightBlue: NSColor {
            CormacDesign.themeColor("color.terminalAnsiBrightBlue", default: CormacThemeDefaults.Color.terminalAnsiBrightBlue)
        }

        public static var terminalAnsiBrightMagenta: NSColor {
            CormacDesign.themeColor("color.terminalAnsiBrightMagenta", default: CormacThemeDefaults.Color.terminalAnsiBrightMagenta)
        }

        public static var terminalAnsiBrightCyan: NSColor {
            CormacDesign.themeColor("color.terminalAnsiBrightCyan", default: CormacThemeDefaults.Color.terminalAnsiBrightCyan)
        }

        public static var terminalAnsiBrightWhite: NSColor {
            CormacDesign.themeColor("color.terminalAnsiBrightWhite", default: CormacThemeDefaults.Color.terminalAnsiBrightWhite)
        }
    }

    public enum Opacity {
        public static let hairline: Double = 0.10
    }

    public enum Duration {
        public static let transition: Double = 0.22
    }

    public enum Typography {
        public static var largeTitle: CGFloat { CormacDesign.themeNumber("typography.largeTitle", default: 24) }
        public static var title: CGFloat { CormacDesign.themeNumber("typography.title", default: 15) }
        public static var titleSmall: CGFloat { CormacDesign.themeNumber("typography.titleSmall", default: 14) }
        public static var body: CGFloat { CormacDesign.themeNumber("typography.body", default: 13) }
        public static var caption: CGFloat { CormacDesign.themeNumber("typography.caption", default: 12) }
        public static var captionSmall: CGFloat { CormacDesign.themeNumber("typography.captionSmall", default: 11) }
        public static var monospaceCaption: CGFloat { CormacDesign.themeNumber("typography.monospaceCaption", default: 10) }
        public static var monospaceSmall: CGFloat { CormacDesign.themeNumber("typography.monospaceSmall", default: 11) }
        public static var monospaceBody: CGFloat { CormacDesign.themeNumber("typography.monospaceBody", default: 12) }
    }

    public enum Radius {
        public static var control: CGFloat { CormacDesign.themeNumber("radius.control", default: 5) }
        public static var small: CGFloat { CormacDesign.themeNumber("radius.small", default: 6) }
        public static var medium: CGFloat { CormacDesign.themeNumber("radius.medium", default: 10) }
        public static var overlay: CGFloat { CormacDesign.themeNumber("radius.overlay", default: 12) }
        public static var composer: CGFloat { CormacDesign.themeNumber("radius.composer", default: 18) }
        public static var pill: CGFloat { CormacDesign.themeNumber("radius.pill", default: 9) }
        public static var tile: CGFloat { CormacDesign.themeNumber("radius.tile", default: 7) }
        public static var bubble: CGFloat { CormacDesign.themeNumber("radius.bubble", default: 14) }
        public static var largeBubble: CGFloat { CormacDesign.themeNumber("radius.largeBubble", default: 22) }
    }

    public enum CornerRadius {
        public static var control: CGFloat { CormacDesign.themeNumber("cornerRadius.control", default: Radius.control) }
        public static var card: CGFloat { CormacDesign.themeNumber("cornerRadius.card", default: Radius.small) }
        public static var cardHeader: CGFloat { CormacDesign.themeNumber("cornerRadius.cardHeader", default: Radius.small) }
        public static var workspaceTab: CGFloat { CormacDesign.themeNumber("cornerRadius.workspaceTab", default: Radius.small) }
        public static var sidebarRow: CGFloat { CormacDesign.themeNumber("cornerRadius.sidebarRow", default: Radius.small) }
        public static var statusPill: CGFloat { CormacDesign.themeNumber("cornerRadius.statusPill", default: Radius.medium) }
        public static var overlay: CGFloat { CormacDesign.themeNumber("cornerRadius.overlay", default: Radius.overlay) }
        public static var composer: CGFloat { CormacDesign.themeNumber("cornerRadius.composer", default: Radius.composer) }
        public static var pill: CGFloat { CormacDesign.themeNumber("cornerRadius.pill", default: Radius.pill) }
        public static var tile: CGFloat { CormacDesign.themeNumber("cornerRadius.tile", default: Radius.tile) }
        public static var bubble: CGFloat { CormacDesign.themeNumber("cornerRadius.bubble", default: Radius.bubble) }
        public static var largeBubble: CGFloat { CormacDesign.themeNumber("cornerRadius.largeBubble", default: Radius.largeBubble) }
    }

    public enum Spacing {
        public static var xsmall: CGFloat { CormacDesign.themeNumber("spacing.xsmall", default: 4) }
        public static var small: CGFloat { CormacDesign.themeNumber("spacing.small", default: 6) }
        public static var medium: CGFloat { CormacDesign.themeNumber("spacing.medium", default: 8) }
        public static var large: CGFloat { CormacDesign.themeNumber("spacing.large", default: 10) }
        public static var xlarge: CGFloat { CormacDesign.themeNumber("spacing.xlarge", default: 12) }
        public static var panelInset: CGFloat { CormacDesign.themeNumber("spacing.panelInset", default: 16) }
        public static var settingsInset: CGFloat { CormacDesign.themeNumber("spacing.settingsInset", default: 24) }
    }

    public enum Padding {
        public static var xsmall: CGFloat { Spacing.xsmall }
        public static var small: CGFloat { Spacing.small }
        public static var medium: CGFloat { Spacing.medium }
        public static var large: CGFloat { Spacing.large }
        public static var xlarge: CGFloat { Spacing.xlarge }
        public static var panel: CGFloat { Spacing.panelInset }
        public static var settings: CGFloat { Spacing.settingsInset }

        public enum CardHeader {
            public static var horizontal: CGFloat { CormacDesign.themeNumber("padding.cardHeader.horizontal", default: Spacing.large) }
            public static var itemSpacing: CGFloat { CormacDesign.themeNumber("padding.cardHeader.itemSpacing", default: Spacing.small) }
            public static var compactItemSpacing: CGFloat { CormacDesign.themeNumber("padding.cardHeader.compactItemSpacing", default: Spacing.xsmall) }
            public static var badgeHorizontal: CGFloat { CormacDesign.themeNumber("padding.cardHeader.badgeHorizontal", default: Spacing.xsmall) }
        }

        public enum Sidebar {
            public static var controlHorizontal: CGFloat { CormacDesign.themeNumber("padding.sidebar.controlHorizontal", default: Spacing.medium) }
            public static var controlTop: CGFloat { CormacDesign.themeNumber("padding.sidebar.controlTop", default: Spacing.medium) }
            public static var controlGap: CGFloat { CormacDesign.themeNumber("padding.sidebar.controlGap", default: Spacing.medium) }
            public static var searchLeading: CGFloat { CormacDesign.themeNumber("padding.sidebar.searchLeading", default: Spacing.large) }
            public static var searchBottom: CGFloat { CormacDesign.themeNumber("padding.sidebar.searchBottom", default: Spacing.large) }
            public static var emptyHorizontal: CGFloat { CormacDesign.themeNumber("padding.sidebar.emptyHorizontal", default: 18) }
            public static var notesPlaceholderHorizontal: CGFloat { CormacDesign.themeNumber("padding.sidebar.notesPlaceholderHorizontal", default: Spacing.settingsInset) }
            public static var fileIconLeading: CGFloat { CormacDesign.themeNumber("padding.sidebar.fileIconLeading", default: 2) }
            public static var fileIconGap: CGFloat { CormacDesign.themeNumber("padding.sidebar.fileIconGap", default: Spacing.xsmall) }
            public static var fileTrailing: CGFloat { CormacDesign.themeNumber("padding.sidebar.fileTrailing", default: Spacing.small) }
            public static var interactionHorizontal: CGFloat { CormacDesign.themeNumber("padding.sidebar.interactionHorizontal", default: Spacing.xlarge) }
            public static var interactionTop: CGFloat { CormacDesign.themeNumber("padding.sidebar.interactionTop", default: 7) }
            public static var interactionSubtitleGap: CGFloat { CormacDesign.themeNumber("padding.sidebar.interactionSubtitleGap", default: 2) }
        }

        public enum StatusBar {
            public static var horizontal: CGFloat { CormacDesign.themeNumber("padding.statusBar.horizontal", default: Spacing.xlarge) }
            public static var pathToGitGap: CGFloat { CormacDesign.themeNumber("padding.statusBar.pathToGitGap", default: Spacing.panelInset) }
            public static var gitItemGap: CGFloat { CormacDesign.themeNumber("padding.statusBar.gitItemGap", default: Spacing.xlarge) }
        }

        public enum StatusPill {
            public static var leading: CGFloat { CormacDesign.themeNumber("padding.statusPill.leading", default: Spacing.medium) }
            public static var itemGap: CGFloat { CormacDesign.themeNumber("padding.statusPill.itemGap", default: Spacing.medium) }
            public static var trailing: CGFloat { CormacDesign.themeNumber("padding.statusPill.trailing", default: Spacing.large) }
        }

        public enum WorkspaceTab {
            public static var content: CormacLayoutInsets {
                CormacLayoutInsets(
                    top: CormacDesign.themeNumber("padding.workspaceTab.contentTop", default: 2),
                    left: CormacDesign.themeNumber("padding.workspaceTab.contentLeft", default: 10),
                    bottom: CormacDesign.themeNumber("padding.workspaceTab.contentBottom", default: 2),
                    right: CormacDesign.themeNumber("padding.workspaceTab.contentRight", default: 6)
                )
            }
            public static var itemSpacing: CGFloat { CormacDesign.themeNumber("padding.workspaceTab.itemSpacing", default: Spacing.small) }
        }

        public enum Overlay {
            public static var helpContent: CGFloat { CormacDesign.themeNumber("padding.overlay.helpContent", default: Spacing.xlarge) }
            public static var keyRecorderHorizontal: CGFloat { CormacDesign.themeNumber("padding.overlay.keyRecorderHorizontal", default: Spacing.small) }
        }

        public enum PreviewCatalog {
            public static var content: CormacLayoutInsets {
                CormacLayoutInsets.all(CormacDesign.themeNumber("padding.previewCatalog.content", default: Spacing.settingsInset))
            }
            public static var rowSample: CormacLayoutInsets {
                CormacLayoutInsets.horizontal(CormacDesign.themeNumber("padding.previewCatalog.rowSampleHorizontal", default: 14), vertical: 0)
            }
        }
    }

    public enum Margin {
        public enum WindowChrome {
            public static var leadingToolbarOffset: CGFloat { CormacDesign.themeNumber("margin.windowChrome.leadingToolbarOffset", default: 72) }
            public static var trailingToolbarButton: CGFloat { CormacDesign.themeNumber("margin.windowChrome.trailingToolbarButton", default: Spacing.xlarge) }
            public static var toolbarButtonTop: CGFloat { CormacDesign.themeNumber("margin.windowChrome.toolbarButtonTop", default: 7) }
            public static var tabBarTop: CGFloat { CormacDesign.themeNumber("margin.windowChrome.tabBarTop", default: Spacing.xsmall) }
            public static var tabBarHeight: CGFloat { CormacDesign.themeNumber("margin.windowChrome.tabBarHeight", default: 34) }
            public static var tabBarHorizontalGap: CGFloat { CormacDesign.themeNumber("margin.windowChrome.tabBarHorizontalGap", default: Spacing.medium) }
            public static var sidebarTop: CGFloat { CormacDesign.themeNumber("margin.windowChrome.sidebarTop", default: Spacing.small) }
            public static var indexingTrailing: CGFloat { CormacDesign.themeNumber("margin.windowChrome.indexingTrailing", default: Spacing.xlarge) }
            public static var indexingBottom: CGFloat { CormacDesign.themeNumber("margin.windowChrome.indexingBottom", default: Spacing.large) }
        }

        public enum Sidebar {
            public static var modeToListGap: CGFloat { CormacDesign.themeNumber("margin.sidebar.modeToListGap", default: Spacing.medium) }
            public static var searchToControlsGap: CGFloat { CormacDesign.themeNumber("margin.sidebar.searchToControlsGap", default: Spacing.medium) }
            public static var interactionBottom: CGFloat { CormacDesign.themeNumber("margin.sidebar.interactionBottom", default: Spacing.medium) }
        }

        public enum EntryCard {
            public static var cardInset: CGFloat { CormacDesign.themeNumber("margin.entryCard.cardInset", default: Spacing.small) }
            public static var helpHorizontal: CGFloat { CormacDesign.themeNumber("margin.entryCard.helpHorizontal", default: Spacing.xlarge) }
            public static var helpBottom: CGFloat { CormacDesign.themeNumber("margin.entryCard.helpBottom", default: Spacing.xlarge) }
        }

        public enum PreviewCatalog {
            public static var sectionGap: CGFloat { CormacDesign.themeNumber("margin.previewCatalog.sectionGap", default: Spacing.settingsInset) }
            public static var rowGap: CGFloat { CormacDesign.themeNumber("margin.previewCatalog.rowGap", default: Spacing.xlarge) }
        }
    }

    public enum Size {
        public static var headerButton: NSSize {
            NSSize(
                width: CormacDesign.themeNumber("size.headerButton.width", default: 18),
                height: CormacDesign.themeNumber("size.headerButton.height", default: 18)
            )
        }
        public static var toolbarButtonWidth: CGFloat { CormacDesign.themeNumber("size.toolbarButtonWidth", default: 24) }
        public static var toolbarHeight: CGFloat { CormacDesign.themeNumber("size.toolbarHeight", default: 30) }
        public static var toolbarIconButton: NSSize {
            NSSize(
                width: CormacDesign.themeNumber("size.toolbarIconButton.width", default: 24),
                height: CormacDesign.themeNumber("size.toolbarIconButton.height", default: 22)
            )
        }
        public static var sidebarControlButton: NSSize {
            NSSize(
                width: CormacDesign.themeNumber("size.sidebarControlButton.width", default: 22),
                height: CormacDesign.themeNumber("size.sidebarControlButton.height", default: 20)
            )
        }
        public static var sidebarModeControlHeight: CGFloat { CormacDesign.themeNumber("size.sidebarModeControlHeight", default: 22) }
        public static var sidebarSearchHeight: CGFloat { CormacDesign.themeNumber("size.sidebarSearchHeight", default: 26) }
        public static var sidebarRowHeight: CGFloat { CormacDesign.themeNumber("size.sidebarRowHeight", default: 22) }
        public static var sidebarInteractionRowHeight: CGFloat { CormacDesign.themeNumber("size.sidebarInteractionRowHeight", default: 50) }
        public static var sidebarIcon: CGFloat { CormacDesign.themeNumber("size.sidebarIcon", default: 16) }
        public static var sidebarTrailingBadgeWidth: CGFloat { CormacDesign.themeNumber("size.sidebarTrailingBadgeWidth", default: 18) }
        public static var sidebarMetaWidth: CGFloat { CormacDesign.themeNumber("size.sidebarMetaWidth", default: 44) }
        public static var sidebarIndentation: CGFloat { CormacDesign.themeNumber("size.sidebarIndentation", default: 14) }
        public static var overlaySearchHeight: CGFloat { CormacDesign.themeNumber("size.overlaySearchHeight", default: 32) }
        public static var statusPillHeight: CGFloat { CormacDesign.themeNumber("size.statusPillHeight", default: 26) }
        public static var statusPillMinWidth: CGFloat { CormacDesign.themeNumber("size.statusPillMinWidth", default: 140) }
        public static var inlineSpinner: CGFloat { CormacDesign.themeNumber("size.inlineSpinner", default: 14) }
        public static var statusDot: CGFloat { CormacDesign.themeNumber("size.statusDot", default: 6) }
        public static var kindDot: CGFloat { CormacDesign.themeNumber("size.kindDot", default: 8) }

        public static var entryHeaderHeight: CGFloat { CormacDesign.themeNumber("size.entryHeaderHeight", default: 28) }
        public static var workspaceTabHeight: CGFloat { CormacDesign.themeNumber("size.workspaceTabHeight", default: 26) }
        public static var diffFileHeaderHeight: CGFloat { CormacDesign.themeNumber("size.diffFileHeaderHeight", default: 34) }
        public static var diffHunkHeaderHeight: CGFloat { CormacDesign.themeNumber("size.diffHunkHeaderHeight", default: 28) }
        public static var diffLineHeight: CGFloat { CormacDesign.themeNumber("size.diffLineHeight", default: 24) }
        public static var splitDividerThickness: CGFloat { CormacDesign.themeNumber("size.splitDividerThickness", default: 4) }
        public static var internalDividerThickness: CGFloat { CormacDesign.themeNumber("size.internalDividerThickness", default: 1) }
        public static var minimapTileWidth: CGFloat { CormacDesign.themeNumber("size.minimapTileWidth", default: 210) }
        public static var minimapKindBarHeight: CGFloat { CormacDesign.themeNumber("size.minimapKindBarHeight", default: 2) }
        public static var letterPillHeight: CGFloat { CormacDesign.themeNumber("size.letterPillHeight", default: 18) }
        public static var letterPillMinWidth: CGFloat { CormacDesign.themeNumber("size.letterPillMinWidth", default: 22) }
    }

    public enum Terminal {
        public static var minimumContrast: CGFloat {
            CormacDesign.themeNumber("terminal.minimumContrast", default: 1)
        }

        public static var backgroundOpacity: CGFloat {
            CormacDesign.themeNumber("terminal.backgroundOpacity", default: 1)
        }

        public static var unfocusedSplitOpacity: CGFloat {
            CormacDesign.themeNumber("terminal.unfocusedSplitOpacity", default: 0.7)
        }
    }

    public enum AgentAttention {
        public static let workspaceTabIconSymbolName = "bell.badge.fill"
        public static var workspaceTabIconSize: NSSize {
            NSSize(
                width: CormacDesign.themeNumber("agentAttention.workspaceTabIcon.width", default: 13),
                height: CormacDesign.themeNumber("agentAttention.workspaceTabIcon.height", default: 13)
            )
        }
        public static var workspaceTabBorderWidth: CGFloat { CormacDesign.themeNumber("agentAttention.workspaceTabBorderWidth", default: 1) }
        public static var cardBorderWidth: CGFloat { CormacDesign.themeNumber("agentAttention.cardBorderWidth", default: 2) }
        public static var paneBorderWidth: CGFloat { CormacDesign.themeNumber("agentAttention.paneBorderWidth", default: 2) }
        public static var minimapWorkspaceBorderWidth: CGFloat { CormacDesign.themeNumber("agentAttention.minimapWorkspaceBorderWidth", default: 2) }
    }
}

public enum CormacLabelStyle {
    case largeTitle
    case title
    case titleSmall
    case body
    case bodyMedium
    case caption
    case captionMedium
    case captionSemibold
    case monospaceCaption
    case monospaceSmall
    case monospaceCaptionMedium
    case monospaceCaptionSemibold
    case monospaceBody
    case monospaceDigitCaption
    case monospaceDigitSmall
    case monospaceSmallBold
    case monospaceBodyBold

    public var font: NSFont {
        switch self {
        case .largeTitle:
            return .systemFont(ofSize: CormacDesign.Typography.largeTitle, weight: .semibold)
        case .title:
            return .systemFont(ofSize: CormacDesign.Typography.title, weight: .semibold)
        case .titleSmall:
            return .systemFont(ofSize: CormacDesign.Typography.titleSmall, weight: .semibold)
        case .body:
            return .systemFont(ofSize: CormacDesign.Typography.body, weight: .regular)
        case .bodyMedium:
            return .systemFont(ofSize: CormacDesign.Typography.body, weight: .medium)
        case .caption:
            return .systemFont(ofSize: CormacDesign.Typography.caption, weight: .regular)
        case .captionMedium:
            return .systemFont(ofSize: CormacDesign.Typography.caption, weight: .medium)
        case .captionSemibold:
            return .systemFont(ofSize: CormacDesign.Typography.captionSmall, weight: .semibold)
        case .monospaceCaption:
            return .monospacedSystemFont(ofSize: CormacDesign.Typography.monospaceCaption, weight: .regular)
        case .monospaceSmall:
            return .monospacedSystemFont(ofSize: CormacDesign.Typography.monospaceSmall, weight: .regular)
        case .monospaceCaptionMedium:
            return .monospacedSystemFont(ofSize: CormacDesign.Typography.monospaceSmall, weight: .medium)
        case .monospaceCaptionSemibold:
            return .monospacedSystemFont(ofSize: CormacDesign.Typography.monospaceCaption, weight: .semibold)
        case .monospaceBody:
            return .monospacedSystemFont(ofSize: CormacDesign.Typography.monospaceBody, weight: .regular)
        case .monospaceDigitCaption:
            return .monospacedDigitSystemFont(ofSize: CormacDesign.Typography.monospaceCaption, weight: .regular)
        case .monospaceDigitSmall:
            return .monospacedDigitSystemFont(ofSize: CormacDesign.Typography.monospaceSmall, weight: .regular)
        case .monospaceSmallBold:
            return .monospacedSystemFont(ofSize: CormacDesign.Typography.monospaceSmall, weight: .bold)
        case .monospaceBodyBold:
            return .monospacedSystemFont(ofSize: CormacDesign.Typography.monospaceBody, weight: .bold)
        }
    }
}

public enum CormacButtonStyle {
    case chrome
    case toolbar
    case toolbarCompact
    case inline
    case largeRounded
}

public extension NSTextField {
    static func cormacLabel(
        _ text: String = "",
        style: CormacLabelStyle = .body,
        color: NSColor? = nil
    ) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.applyCormacLabelStyle(style, color: color)
        return label
    }

    func applyCormacLabelStyle(_ style: CormacLabelStyle, color: NSColor? = nil) {
        font = style.font
        if let color {
            textColor = color
        }
    }
}

public extension NSButton {
    static func cormacButton(
        title: String = "",
        target: AnyObject?,
        action: Selector?,
        style: CormacButtonStyle = .toolbar
    ) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.applyCormacButtonStyle(style)
        return button
    }

    func applyCormacButtonStyle(_ style: CormacButtonStyle) {
        switch style {
        case .chrome:
            setButtonType(.momentaryPushIn)
            bezelStyle = .texturedRounded
            isBordered = false
            focusRingType = .none
            font = .systemFont(ofSize: 11, weight: .medium)
            contentTintColor = .secondaryLabelColor
        case .toolbar:
            bezelStyle = .texturedRounded
            isBordered = false
            focusRingType = .none
            font = .systemFont(ofSize: 12, weight: .medium)
            contentTintColor = .secondaryLabelColor
        case .toolbarCompact:
            bezelStyle = .texturedRounded
            isBordered = false
            focusRingType = .none
            font = .systemFont(ofSize: 11, weight: .medium)
            contentTintColor = .secondaryLabelColor
        case .inline:
            bezelStyle = .inline
            controlSize = .small
        case .largeRounded:
            bezelStyle = .rounded
            controlSize = .large
            font = .systemFont(ofSize: 14, weight: .medium)
        }
    }
}

public extension NSPopUpButton {
    func applyCormacPopupStyle(fontSize: CGFloat = 11, weight: NSFont.Weight = .medium) {
        controlSize = .small
        font = .systemFont(ofSize: fontSize, weight: weight)
        bezelStyle = .texturedRounded
        focusRingType = .none
    }
}

public extension NSSearchField {
    func applyCormacOverlaySearchStyle() {
        font = .systemFont(ofSize: 15)
        isBordered = false
        focusRingType = .none
        drawsBackground = false
    }
}

public extension NSView {
    func applyCormacLayer(
        backgroundColor: NSColor? = nil,
        cornerRadius: CGFloat = 0,
        borderColor: NSColor? = nil,
        borderWidth: CGFloat = 0,
        masksToBounds: Bool = false
    ) {
        wantsLayer = true
        layer?.backgroundColor = backgroundColor?.cgColor
        layer?.cornerRadius = cornerRadius
        layer?.borderColor = borderColor?.cgColor
        layer?.borderWidth = borderWidth
        layer?.masksToBounds = masksToBounds
    }
}

@MainActor
open class CormacOverlayPanelView: NSView {
    public let backgroundView = NSVisualEffectView()

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupPanel()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupPanel()
    }

    private func setupPanel() {
        applyCormacLayer(cornerRadius: CormacDesign.CornerRadius.overlay, masksToBounds: true)

        backgroundView.material = .hudWindow
        backgroundView.state = .active
        backgroundView.blendingMode = .behindWindow
        backgroundView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backgroundView)

        NSLayoutConstraint.activate([
            backgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundView.topAnchor.constraint(equalTo: topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
}

@MainActor
public final class CormacToolbarView: NSView {
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        applyCormacLayer(backgroundColor: CormacDesign.Color.toolbarBackground)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        translatesAutoresizingMaskIntoConstraints = false
        applyCormacLayer(backgroundColor: CormacDesign.Color.toolbarBackground)
    }

    public func applyTheme() {
        applyCormacLayer(backgroundColor: CormacDesign.Color.toolbarBackground)
    }
}

@MainActor
public enum CormacSeparator {
    public static func make(width: CGFloat? = nil) -> NSBox {
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        if let width {
            line.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        return line
    }
}

@MainActor
public enum CormacSettingsControls {
    public static func label(_ text: String, alignment: NSTextAlignment = .left) -> NSTextField {
        let label = NSTextField.cormacLabel(text, style: .body)
        label.alignment = alignment
        return label
    }

    public static func unitLabel(_ text: String) -> NSTextField {
        NSTextField.cormacLabel(text, style: .caption, color: .secondaryLabelColor)
    }

    public static func noteLabel(_ text: String, maxWidth: CGFloat = 480) -> NSTextField {
        let note = NSTextField.cormacLabel(text, style: .caption, color: .secondaryLabelColor)
        note.maximumNumberOfLines = 0
        note.lineBreakMode = .byWordWrapping
        note.preferredMaxLayoutWidth = maxWidth
        return note
    }

    public static func resetButton(title: String = "Reset", target: AnyObject?, action: Selector) -> NSButton {
        NSButton.cormacButton(title: title, target: target, action: action, style: .inline)
    }

    public static func horizontalStack(_ views: [NSView], spacing: CGFloat = CormacDesign.Spacing.small) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = spacing
        stack.alignment = .firstBaseline
        return stack
    }

    public static func configureIntegerField(
        _ field: NSTextField,
        stepper: NSStepper,
        min: Double,
        max: Double,
        increment: Double,
        value: Double,
        target: AnyObject?,
        action: Selector,
        width: CGFloat
    ) {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = min as NSNumber
        formatter.maximum = max as NSNumber
        formatter.allowsFloats = false
        field.formatter = formatter
        field.alignment = .right
        field.doubleValue = value
        field.target = target
        field.action = action
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: width).isActive = true

        stepper.minValue = min
        stepper.maxValue = max
        stepper.increment = increment
        stepper.valueWraps = false
        stepper.doubleValue = value
        stepper.target = target
        stepper.action = action
    }
}
