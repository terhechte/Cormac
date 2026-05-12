import AppKit
import Foundation

public enum CormacThemeImportError: LocalizedError, Equatable, Sendable {
    case unsupportedFormat
    case emptyZedThemeFamily(String)
    case noConvertibleZedColors(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "The selected file is not a Cormac theme or a supported Zed theme family."
        case .emptyZedThemeFamily(let name):
            return "The Zed theme family \"\(name)\" does not contain any themes."
        case .noConvertibleZedColors(let name):
            return "The Zed theme \"\(name)\" does not contain any color values that map to Cormac theme tokens."
        }
    }
}

public enum CormacThemeImporter {
    public static func decodeThemeFiles(from data: Data, fallbackName: String = "Imported Theme") throws -> [CormacThemeFile] {
        if let cormacTheme = try? CormacThemeFile.decode(from: data, fallbackName: fallbackName) {
            return [cormacTheme]
        }

        if let zedThemes = try? ZedThemeImporter.decodeThemeFiles(from: data) {
            return zedThemes
        }

        throw CormacThemeImportError.unsupportedFormat
    }
}

public enum ZedThemeImporter {
    public static func decodeThemeFiles(from data: Data) throws -> [CormacThemeFile] {
        let family = try JSONDecoder().decode(ZedThemeFamily.self, from: data)
        guard !family.themes.isEmpty else {
            throw CormacThemeImportError.emptyZedThemeFamily(family.name)
        }

        return try family.themes.map { theme in
            try convert(theme: theme, familyName: family.name)
        }
    }

    private static func convert(theme zedTheme: ZedThemeDefinition, familyName: String) throws -> CormacThemeFile {
        var colors: [String: String] = [:]
        for mapping in colorMappings {
            if let color = zedTheme.style.color(for: mapping.zedKeys) {
                colors[mapping.cormacTokenID] = color
            }
        }

        guard !colors.isEmpty else {
            throw CormacThemeImportError.noConvertibleZedColors(zedTheme.name)
        }

        return CormacThemeFile(
            name: displayName(for: zedTheme.name, familyName: familyName),
            theme: CormacTheme(colors: colors)
        )
    }

    private static func displayName(for themeName: String, familyName: String) -> String {
        let trimmedThemeName = themeName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedThemeName.isEmpty else { return familyName }
        return trimmedThemeName
    }

    private static let colorMappings: [(cormacTokenID: String, zedKeys: [String])] = [
        ("color.appBackground", ["background", "title_bar.background", "panel.background", "editor.background"]),
        ("color.stripBackground", ["tab_bar.background", "status_bar.background", "title_bar.background", "background"]),
        ("color.cardBackground", ["editor.background", "terminal.background", "surface.background", "background"]),
        ("color.inactiveCardHeaderBackground", ["tab.inactive_background", "title_bar.inactive_background", "surface.background", "background"]),
        ("color.activeCardHeaderBackground", ["tab.active_background", "editor.subheader.background", "toolbar.background", "surface.background"]),
        ("color.inactiveCardHeaderText", ["text.muted", "icon.muted", "text"]),
        ("color.activeCardHeaderText", ["text", "editor.foreground", "terminal.foreground"]),
        ("color.toolbarBackground", ["toolbar.background", "title_bar.background", "surface.background", "background"]),
        ("color.floatingChromeBackground", ["elevated_surface.background", "panel.overlay_background", "panel.background", "surface.background"]),
        ("color.sidebarBorder", ["pane_group.border", "border.variant", "border"]),
        ("color.sidebarIcon", ["icon.muted", "icon", "text.muted"]),
        ("color.sidebarFolderIcon", ["icon.accent", "text.accent", "accent.0", "version_control.modified"]),
        ("color.sidebarSecondaryText", ["text.muted", "text.placeholder", "icon.muted"]),
        ("color.sidebarControlInactive", ["icon.muted", "text.muted", "icon"]),
        ("color.sidebarControlActive", ["icon.accent", "text.accent", "border.selected", "accent.0"]),
        ("color.statusBarBorder", ["border.variant", "pane_group.border", "border"]),
        ("color.statusBarText", ["text.muted", "text", "status_bar.foreground"]),
        ("color.overlayScrim", ["drop_target.background", "editor.document_highlight.read_background", "background"]),
        ("color.activeBorder", ["pane.focused_border", "panel.focused_border", "border.focused", "border.selected"]),
        ("color.inactiveBorder", ["border.transparent", "border.variant", "border"]),
        ("color.elevatedBorder", ["border.variant", "border", "pane_group.border"]),
        ("color.helpBackground", ["panel.overlay_background", "elevated_surface.background", "panel.background"]),
        ("color.diffFileBackground", ["panel.background", "surface.background", "editor.background"]),
        ("color.diffFileHeaderBackground", ["editor.subheader.background", "tab.active_background", "surface.background"]),
        ("color.diffHunkHeaderBackground", ["info.background", "search.match_background", "editor.active_line.background"]),
        ("color.diffContextLineBackground", ["editor.background", "terminal.background", "background"]),
        ("color.diffAddedLineBackground", ["created.background", "success.background", "version_control.conflict_marker.ours"]),
        ("color.diffAddedLineForeground", ["version_control.added", "created", "success", "terminal.ansi.green"]),
        ("color.diffRemovedLineBackground", ["deleted.background", "error.background", "version_control.conflict_marker.theirs"]),
        ("color.diffRemovedLineForeground", ["version_control.deleted", "deleted", "error", "terminal.ansi.red"]),
        ("color.diffLineNumberBackground", ["editor.gutter.background", "editor.background", "surface.background"]),
        ("color.diffCommentIndicator", ["warning", "warning.border", "terminal.ansi.yellow"]),
        ("color.splitDividerBackground", ["pane_group.border", "border.variant", "border"]),
        ("color.quickTerminalBorder", ["border.variant", "terminal.dim_foreground", "border"]),
        ("color.minimapTileBackground", ["minimap.thumb.background", "editor.background", "surface.background"]),
        ("color.minimapTileBorder", ["minimap.thumb.border", "border.variant", "border"]),
        ("color.minimapLetterPillBackground", ["element.selected", "accent.0", "text.accent"]),
        ("color.minimapInternalDivider", ["border.variant", "pane_group.border", "border"]),
        ("color.minimapPaneIdleText", ["text.muted", "editor.line_number", "icon.muted"]),
        ("color.pendingBorder", ["predictive.border", "border.selected", "accent.0"]),
        ("color.agentAttentionBorder", ["info.border", "info", "border.focused", "accent.0"]),
        ("color.agentAttentionIcon", ["info", "icon.accent", "text.accent", "accent.0"]),
        ("color.runningIndicator", ["success", "terminal.ansi.green", "version_control.added"]),
        ("color.vimModeAccent", ["vim.normal.background", "vim.insert.background", "accent.0", "text.accent"]),
        ("color.composerBorder", ["border.variant", "border.focused", "border"]),
        ("color.composerBackground", ["panel.background", "elevated_surface.background", "surface.background"]),
        ("color.composerPromptBackground", ["element.background", "editor.active_line.background", "surface.background"]),
        ("color.composerPromptBorder", ["border.focused", "border.selected", "border"]),
        ("color.composerResponseBackground", ["elevated_surface.background", "panel.overlay_background", "surface.background"]),
        ("color.keyRecorderRecordingBackground", ["element.selected", "accent.0", "text.accent"]),
        ("color.keyRecorderIdleBackground", ["element.background", "ghost_element.hover", "surface.background"]),
        ("color.fileListToolbarBackground", ["editor.subheader.background", "panel.background", "surface.background"]),
        ("color.fileListBackground", ["editor.background", "panel.background", "background"]),
        ("color.fileListHeaderBackground", ["editor.subheader.background", "surface.background", "tab.active_background"]),
        ("color.fileListHeaderText", ["text", "editor.foreground", "terminal.foreground"]),
        ("color.fileListRowBackground", ["editor.background", "surface.background", "background"]),
        ("color.fileListAlternateRowBackground", ["editor.active_line.background", "element.background", "surface.background"]),
        ("color.fileListSelectedRowBackground", ["element.selected", "editor.active_line.background", "accent.0"]),
        ("color.fileListSelectedRowText", ["text", "editor.foreground", "terminal.foreground"]),
        ("color.fileListText", ["text", "editor.foreground", "terminal.foreground"]),
        ("color.fileListSecondaryText", ["text.muted", "editor.line_number", "icon.muted"]),
        ("color.fileListIcon", ["icon.muted", "icon", "text.muted"]),
        ("color.fileListFolderIcon", ["icon.accent", "text.accent", "accent.0"]),
        ("color.fileListGrid", ["border.variant", "pane_group.border", "border"]),
        ("color.editorBackground", ["editor.background", "background"]),
        ("color.editorForeground", ["editor.foreground", "text"]),
        ("color.editorGutterBackground", ["editor.gutter.background", "editor.background", "surface.background"]),
        ("color.editorLineNumber", ["editor.line_number", "editor.invisible", "text.muted", "icon.muted"]),
        ("color.editorActiveLineBackground", ["editor.active_line.background", "element.hover", "surface.background"]),
        ("color.editorSelectionBackground", ["editor.selection_background", "element.selected", "accent.0"]),
        ("color.editorCursor", ["editor.cursor", "editor.foreground", "text.accent", "accent.0"]),
        ("color.editorToolbarText", ["text.muted", "editor.line_number", "icon.muted"]),
        ("color.editorModeBackground", ["vim.normal.background", "element.selected", "accent.0"]),
        ("color.editorModeText", ["vim.normal.foreground", "text", "editor.foreground"]),
        ("color.editorCommandLineBackground", ["editor.active_line.background", "element.background", "surface.background"]),
        ("color.editorErrorBackground", ["error.background", "deleted.background", "version_control.conflict_marker.theirs"]),
        ("color.editorErrorForeground", ["error", "version_control.deleted", "terminal.ansi.red"]),
        ("color.editorSyntaxText", ["syntax.text", "editor.foreground", "text"]),
        ("color.editorSyntaxKeyword", ["syntax.keyword", "syntax.keyword.control", "syntax.keyword.operator"]),
        ("color.editorSyntaxTypeName", ["syntax.type", "syntax.type.builtin", "syntax.interface", "syntax.namespace"]),
        ("color.editorSyntaxTag", ["syntax.tag", "syntax.tag.delimiter"]),
        ("color.editorSyntaxAttribute", ["syntax.attribute", "syntax.property"]),
        ("color.editorSyntaxConstructor", ["syntax.constructor", "syntax.type", "syntax.function"]),
        ("color.editorSyntaxFunction", ["syntax.function", "syntax.function.call"]),
        ("color.editorSyntaxMethod", ["syntax.method", "syntax.function.method", "syntax.function"]),
        ("color.editorSyntaxMacro", ["syntax.macro", "syntax.function.macro", "syntax.function.special"]),
        ("color.editorSyntaxString", ["syntax.string", "syntax.string.special"]),
        ("color.editorSyntaxEscape", ["syntax.escape", "syntax.string.escape"]),
        ("color.editorSyntaxCharacter", ["syntax.character", "syntax.string"]),
        ("color.editorSyntaxNumber", ["syntax.number", "syntax.constant.numeric"]),
        ("color.editorSyntaxBoolean", ["syntax.boolean", "syntax.constant.builtin", "syntax.constant"]),
        ("color.editorSyntaxConstant", ["syntax.constant", "syntax.constant.builtin"]),
        ("color.editorSyntaxComment", ["syntax.comment", "text.muted", "editor.line_number"]),
        ("color.editorSyntaxVariable", ["syntax.variable", "editor.foreground", "text"]),
        ("color.editorSyntaxParameter", ["syntax.parameter", "syntax.variable.parameter"]),
        ("color.editorSyntaxProperty", ["syntax.property", "syntax.field", "syntax.variable.member"]),
        ("color.editorSyntaxModule", ["syntax.module", "syntax.namespace", "syntax.type"]),
        ("color.editorSyntaxLabel", ["syntax.label", "syntax.keyword"]),
        ("color.editorSyntaxPunctuation", ["syntax.punctuation", "editor.foreground", "text"]),
        ("color.editorSyntaxOperator", ["syntax.operator", "syntax.keyword.operator"]),
        ("color.editorSyntaxHeading", ["syntax.title", "syntax.heading", "syntax.markup.heading"]),
        ("color.editorSyntaxRawText", ["syntax.embedded", "syntax.raw", "syntax.text", "editor.foreground"]),
        ("color.editorSyntaxLink", ["syntax.link_text", "syntax.link", "text.accent", "accent.0"]),
        ("color.editorSyntaxLinkUrl", ["syntax.link_uri", "syntax.link.url", "text.accent", "accent.0"]),
        ("color.editorSyntaxEmphasis", ["syntax.emphasis", "syntax.markup.italic"]),
        ("color.editorSyntaxStrong", ["syntax.strong", "syntax.markup.bold"]),
        ("color.editorSyntaxUnknown", ["editor.foreground", "text"]),
        ("color.terminalBackground", ["terminal.background", "editor.background", "background"]),
        ("color.terminalForeground", ["terminal.foreground", "editor.foreground", "text"]),
        ("color.terminalCursor", ["terminal.cursor", "terminal.cursor.background", "editor.foreground", "text"]),
        ("color.terminalCursorText", ["terminal.cursor_text", "terminal.cursor.foreground", "terminal.background", "background"]),
        ("color.terminalSelectionBackground", ["terminal.selection_background", "element.selected", "editor.active_line.background", "accent.0"]),
        ("color.terminalSelectionForeground", ["terminal.selection_foreground", "terminal.foreground", "editor.foreground", "text"]),
        ("color.terminalSearchBackground", ["terminal.search.match_background", "search.match_background", "warning.background", "terminal.ansi.yellow"]),
        ("color.terminalSearchForeground", ["terminal.search.match_foreground", "search.match_foreground", "terminal.background", "background"]),
        ("color.terminalSearchSelectedBackground", ["terminal.search.selected_background", "search.selected_match_background", "warning", "terminal.ansi.yellow"]),
        ("color.terminalSearchSelectedForeground", ["terminal.search.selected_foreground", "search.selected_match_foreground", "terminal.background", "background"]),
        ("color.terminalSplitDivider", ["pane_group.border", "border.variant", "border"]),
        ("color.terminalUnfocusedSplitFill", ["terminal.background", "editor.background", "background"]),
        ("color.terminalAnsiBlack", ["terminal.ansi.black"]),
        ("color.terminalAnsiRed", ["terminal.ansi.red", "error", "version_control.deleted"]),
        ("color.terminalAnsiGreen", ["terminal.ansi.green", "success", "version_control.added"]),
        ("color.terminalAnsiYellow", ["terminal.ansi.yellow", "warning"]),
        ("color.terminalAnsiBlue", ["terminal.ansi.blue", "info", "accent.0"]),
        ("color.terminalAnsiMagenta", ["terminal.ansi.magenta", "terminal.ansi.purple"]),
        ("color.terminalAnsiCyan", ["terminal.ansi.cyan", "terminal.ansi.teal"]),
        ("color.terminalAnsiWhite", ["terminal.ansi.white", "text"]),
        ("color.terminalAnsiBrightBlack", ["terminal.ansi.bright_black", "terminal.ansi.brightBlack", "text.muted"]),
        ("color.terminalAnsiBrightRed", ["terminal.ansi.bright_red", "terminal.ansi.brightRed", "error"]),
        ("color.terminalAnsiBrightGreen", ["terminal.ansi.bright_green", "terminal.ansi.brightGreen", "success"]),
        ("color.terminalAnsiBrightYellow", ["terminal.ansi.bright_yellow", "terminal.ansi.brightYellow", "warning"]),
        ("color.terminalAnsiBrightBlue", ["terminal.ansi.bright_blue", "terminal.ansi.brightBlue", "info", "accent.0"]),
        ("color.terminalAnsiBrightMagenta", ["terminal.ansi.bright_magenta", "terminal.ansi.brightMagenta"]),
        ("color.terminalAnsiBrightCyan", ["terminal.ansi.bright_cyan", "terminal.ansi.brightCyan"]),
        ("color.terminalAnsiBrightWhite", ["terminal.ansi.bright_white", "terminal.ansi.brightWhite", "text"]),
    ]
}

public struct ZedThemeFamily: Decodable, Equatable, Sendable {
    public var name: String
    public var author: String
    public var themes: [ZedThemeDefinition]
}

public struct ZedThemeDefinition: Decodable, Equatable, Sendable {
    public var name: String
    public var appearance: String
    public var style: ZedThemeStyle
}

public struct ZedThemeStyle: Decodable, Equatable, Sendable {
    private var colorsByKey: [String: String]
    private var accents: [String]

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: ThemeStyleKey.self)
        var colorsByKey: [String: String] = [:]
        var accents: [String] = []

        for key in container.allKeys {
            if key.stringValue == "accents" {
                let values = (try? container.decode([String?].self, forKey: key)) ?? []
                accents = values.compactMap { value in
                    value.flatMap(Self.normalizedColor)
                }
                continue
            }

            guard let value = try? container.decodeIfPresent(String.self, forKey: key),
                  let normalized = Self.normalizedColor(value) else {
                continue
            }
            colorsByKey[key.stringValue] = normalized
        }

        self.colorsByKey = colorsByKey
        self.accents = accents
    }

    public init(colorsByKey: [String: String], accents: [String] = []) {
        self.colorsByKey = colorsByKey.reduce(into: [String: String]()) { result, item in
            guard let normalized = Self.normalizedColor(item.value) else { return }
            result[item.key] = normalized
        }
        self.accents = accents.compactMap(Self.normalizedColor)
    }

    public func color(for candidates: [String]) -> String? {
        for candidate in candidates {
            if let accentIndex = Self.accentIndex(from: candidate),
               accents.indices.contains(accentIndex) {
                return accents[accentIndex]
            }
            if let color = colorsByKey[candidate] {
                return color
            }
        }
        return nil
    }

    private static func accentIndex(from key: String) -> Int? {
        guard key.hasPrefix("accent.") else { return nil }
        return Int(key.dropFirst("accent.".count))
    }

    private static func normalizedColor(_ value: String) -> String? {
        NSColor(cormacHex: value)?.cormacHexString
    }
}

private struct ThemeStyleKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = "\(intValue)"
        self.intValue = intValue
    }
}
