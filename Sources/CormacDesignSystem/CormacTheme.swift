import AppKit
import Foundation

public enum CormacThemeTokenKind: String, CaseIterable, Codable, Sendable {
    case color
    case number
}

public enum CormacThemeTokenGroup: String, CaseIterable, Codable, Sendable {
    case colors = "Colors"
    case baseRadii = "Base Radii"
    case cornerRadii = "Corner Radii"
    case spacing = "Spacing"
    case typography = "Typography"
    case padding = "Padding"
    case margins = "Margins"
    case sizes = "Sizes"
    case editor = "Editor"
    case terminal = "Terminal"
    case agentAttention = "Agent Attention"
}

public enum CormacThemeComponent: String, CaseIterable, Sendable {
    case foundations = "Foundations"
    case windowChrome = "Window Chrome"
    case entryCards = "Entry Cards"
    case workspaceTabs = "Workspace Tabs"
    case sidebar = "Sidebar"
    case statusBar = "Status Bar"
    case diff = "Diff"
    case fileList = "File List"
    case editor = "Editor"
    case terminal = "Terminal"
    case composer = "Composer"
    case overlays = "Overlays"
    case minimap = "Minimap"
    case agentAttention = "Agent Attention"
    case previewCatalog = "Preview Catalog"

    public var label: String { rawValue }

    public static func component(for tokenID: String, group: CormacThemeTokenGroup) -> CormacThemeComponent {
        let id = tokenID
        let lowercased = id.lowercased()

        if lowercased.contains("difffile")
            || lowercased.contains("diffhunk")
            || lowercased.contains("diffline")
            || lowercased.hasPrefix("color.diff")
            || lowercased == "size.difflineheight" {
            return .diff
        }

        if lowercased.hasPrefix("color.filelist") {
            return .fileList
        }

        if lowercased.hasPrefix("color.editor") {
            return .editor
        }

        if lowercased.contains("sidebar") {
            return .sidebar
        }

        if lowercased.contains("workspacetab") {
            return .workspaceTabs
        }

        if lowercased.contains("statusbar")
            || lowercased.contains("statuspill")
            || lowercased == "size.statusdot"
            || lowercased == "color.runningindicator"
            || lowercased == "color.vimmodeaccent" {
            return .statusBar
        }

        if lowercased.hasPrefix("terminal.") || lowercased.hasPrefix("color.terminal") {
            return .terminal
        }

        if lowercased.contains("composer") {
            return .composer
        }

        if lowercased.hasPrefix("agentattention.")
            || lowercased.hasPrefix("color.agentattention")
            || lowercased == "color.pendingborder" {
            return .agentAttention
        }

        if lowercased.contains("minimap")
            || lowercased.contains("letterpill")
            || lowercased == "size.kinddot" {
            return .minimap
        }

        if lowercased.contains("overlay")
            || lowercased.contains("keyrecorder")
            || lowercased == "color.overlayscrim"
            || lowercased == "color.helpbackground" {
            return .overlays
        }

        if lowercased.contains("cardheader")
            || lowercased.contains("entrycard")
            || lowercased == "color.cardbackground"
            || lowercased == "color.activeborder"
            || lowercased == "color.inactiveborder"
            || lowercased == "color.elevatedborder"
            || lowercased == "cornerradius.card" {
            return .entryCards
        }

        if lowercased.contains("windowchrome")
            || lowercased == "color.stripbackground"
            || lowercased == "color.toolbarbackground"
            || lowercased == "color.floatingchromebackground"
            || lowercased == "color.splitdividerbackground"
            || lowercased == "color.quickterminalborder"
            || lowercased.hasPrefix("size.toolbar")
            || lowercased == "size.headerbutton.width"
            || lowercased == "size.headerbutton.height"
            || lowercased == "size.splitdividerthickness"
            || lowercased == "size.internaldividerthickness" {
            return .windowChrome
        }

        if lowercased.contains("previewcatalog") {
            return .previewCatalog
        }

        switch group {
        case .editor:
            return .editor
        case .terminal:
            return .terminal
        case .agentAttention:
            return .agentAttention
        case .colors,
             .baseRadii,
             .cornerRadii,
             .spacing,
             .typography,
             .padding,
             .margins,
             .sizes:
            return .foundations
        }
    }
}

public struct CormacThemeToken: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let group: CormacThemeTokenGroup
    public let kind: CormacThemeTokenKind
    public let defaultColorHex: String?
    public let defaultNumber: Double?
    public let minValue: Double?
    public let maxValue: Double?
    public let step: Double?
    public let unit: String?

    public init(
        id: String,
        label: String,
        group: CormacThemeTokenGroup,
        defaultColor: NSColor
    ) {
        self.id = id
        self.label = label
        self.group = group
        self.kind = .color
        self.defaultColorHex = defaultColor.cormacHexString
        self.defaultNumber = nil
        self.minValue = nil
        self.maxValue = nil
        self.step = nil
        self.unit = nil
    }

    public init(
        id: String,
        label: String,
        group: CormacThemeTokenGroup,
        defaultNumber: Double,
        minValue: Double = 0,
        maxValue: Double = 240,
        step: Double = 1,
        unit: String = "pt"
    ) {
        self.id = id
        self.label = label
        self.group = group
        self.kind = .number
        self.defaultColorHex = nil
        self.defaultNumber = defaultNumber
        self.minValue = minValue
        self.maxValue = maxValue
        self.step = step
        self.unit = unit
    }
}

public extension CormacThemeToken {
    var component: CormacThemeComponent {
        CormacThemeComponent.component(for: id, group: group)
    }
}

public struct CormacTheme: Codable, Equatable, Sendable {
    public var colors: [String: String]
    public var numbers: [String: Double]

    public init(colors: [String: String] = [:], numbers: [String: Double] = [:]) {
        self.colors = colors
        self.numbers = numbers
    }
}

public struct CormacThemeFile: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var name: String
    public var colors: [String: String]
    public var numbers: [String: Double]

    public init(
        formatVersion: Int = 1,
        name: String,
        colors: [String: String] = [:],
        numbers: [String: Double] = [:]
    ) {
        self.formatVersion = formatVersion
        self.name = name
        self.colors = colors
        self.numbers = numbers
    }

    public init(name: String, theme: CormacTheme) {
        self.init(name: name, colors: theme.colors, numbers: theme.numbers)
    }

    public var theme: CormacTheme {
        CormacTheme(colors: colors, numbers: numbers)
    }

    public static func decode(from data: Data, fallbackName: String = "Imported Theme") throws -> CormacThemeFile {
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(CormacThemeFile.self, from: data)
        } catch {
            let legacyTheme = try decoder.decode(CormacTheme.self, from: data)
            return CormacThemeFile(name: fallbackName, theme: legacyTheme)
        }
    }

    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

public final class CormacThemeManager: @unchecked Sendable {
    public nonisolated static let didChange = Notification.Name("CormacThemeManager.didChange")
    public static let shared = CormacThemeManager()

    private let defaults: UserDefaults
    private let defaultsKey = "Cormac.design.theme"
    private let lock = NSRecursiveLock()
    private var storedTheme: CormacTheme
    private var defaultTheme = CormacTheme()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(CormacTheme.self, from: data) {
            storedTheme = decoded
        } else {
            storedTheme = CormacTheme()
        }
    }

    public var theme: CormacTheme {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedTheme
        }
        set {
            save(newValue)
        }
    }

    public var hasOverrides: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !storedTheme.colors.isEmpty || !storedTheme.numbers.isEmpty
    }

    public func color(id: String, default defaultColor: NSColor) -> NSColor {
        lock.lock()
        let override = storedTheme.colors[id]
        let fallback = defaultTheme.colors[id]
        lock.unlock()

        guard let override, let color = NSColor(cormacHex: override) else {
            guard let fallback, let color = NSColor(cormacHex: fallback) else {
                return defaultColor
            }
            return color
        }
        return color
    }

    public func colorHex(id: String, default defaultColor: NSColor) -> String {
        lock.lock()
        let override = storedTheme.colors[id]
        let fallback = defaultTheme.colors[id]
        lock.unlock()
        return override ?? fallback ?? defaultColor.cormacHexString
    }

    public func number(id: String, default defaultNumber: CGFloat) -> CGFloat {
        lock.lock()
        let override = storedTheme.numbers[id]
        let fallback = defaultTheme.numbers[id]
        lock.unlock()
        if let override {
            return CGFloat(override)
        }
        if let fallback {
            return CGFloat(fallback)
        }
        return defaultNumber
    }

    public func numberValue(id: String, default defaultNumber: Double) -> Double {
        lock.lock()
        let override = storedTheme.numbers[id]
        let fallback = defaultTheme.numbers[id]
        lock.unlock()
        return override ?? fallback ?? defaultNumber
    }

    public func setColor(id: String, hex: String) {
        let normalized = NSColor(cormacHex: hex)?.cormacHexString ?? hex
        lock.lock()
        var next = storedTheme
        next.colors[id] = normalized
        lock.unlock()
        save(next)
    }

    public func setNumber(id: String, value: Double) {
        lock.lock()
        var next = storedTheme
        next.numbers[id] = value
        lock.unlock()
        save(next)
    }

    public func applyTheme(_ theme: CormacTheme) {
        save(sanitized(theme))
    }

    public func setDefaultTheme(_ theme: CormacTheme) {
        let next = sanitized(theme)
        lock.lock()
        guard defaultTheme != next else {
            lock.unlock()
            return
        }
        defaultTheme = next
        lock.unlock()
        postChangeNotification()
    }

    public func resolvedTheme(tokens: [CormacThemeToken] = CormacThemeManager.tokens) -> CormacTheme {
        var colors: [String: String] = [:]
        var numbers: [String: Double] = [:]

        for token in tokens {
            switch token.kind {
            case .color:
                guard let hex = token.defaultColorHex,
                      let defaultColor = NSColor(cormacHex: hex) else {
                    continue
                }
                colors[token.id] = colorHex(id: token.id, default: defaultColor)
            case .number:
                guard let defaultNumber = token.defaultNumber else { continue }
                numbers[token.id] = numberValue(id: token.id, default: defaultNumber)
            }
        }

        return CormacTheme(colors: colors, numbers: numbers)
    }

    public func resolvedThemeFile(name: String, tokens: [CormacThemeToken] = CormacThemeManager.tokens) -> CormacThemeFile {
        CormacThemeFile(name: name, theme: resolvedTheme(tokens: tokens))
    }

    public func resetToken(id: String) {
        lock.lock()
        var next = storedTheme
        next.colors.removeValue(forKey: id)
        next.numbers.removeValue(forKey: id)
        lock.unlock()
        save(next)
    }

    public func resetAll() {
        save(CormacTheme())
    }

    private func sanitized(_ theme: CormacTheme) -> CormacTheme {
        var colorIDs: [String: CormacThemeToken] = [:]
        var numberIDs: [String: CormacThemeToken] = [:]

        for token in Self.tokens {
            switch token.kind {
            case .color:
                colorIDs[token.id] = token
            case .number:
                numberIDs[token.id] = token
            }
        }

        let colors = theme.colors.reduce(into: [String: String]()) { result, item in
            guard colorIDs[item.key] != nil,
                  let color = NSColor(cormacHex: item.value) else { return }
            result[item.key] = color.cormacHexString
        }

        let numbers = theme.numbers.reduce(into: [String: Double]()) { result, item in
            guard let token = numberIDs[item.key] else { return }
            let minValue = token.minValue ?? -Double.greatestFiniteMagnitude
            let maxValue = token.maxValue ?? .greatestFiniteMagnitude
            result[item.key] = min(max(item.value, minValue), maxValue)
        }

        return CormacTheme(colors: colors, numbers: numbers)
    }

    private func save(_ next: CormacTheme) {
        lock.lock()
        storedTheme = next
        let data = try? JSONEncoder().encode(next)
        if let data {
            defaults.set(data, forKey: defaultsKey)
        } else {
            defaults.removeObject(forKey: defaultsKey)
        }
        lock.unlock()
        postChangeNotification()
    }

    private func postChangeNotification() {
        let post = {
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
        if Thread.isMainThread {
            post()
        } else {
            DispatchQueue.main.async {
                post()
            }
        }
    }
}

public extension NSColor {
    convenience init?(cormacHex: String) {
        let trimmed = cormacHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let compact = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        let raw: String
        switch compact.count {
        case 3, 4:
            raw = compact.map { "\($0)\($0)" }.joined()
        default:
            raw = compact
        }
        guard raw.count == 6 || raw.count == 8,
              let value = UInt64(raw, radix: 16) else {
            return nil
        }

        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let alpha: CGFloat
        if raw.count == 8 {
            red = CGFloat((value & 0xFF00_0000) >> 24) / 255
            green = CGFloat((value & 0x00FF_0000) >> 16) / 255
            blue = CGFloat((value & 0x0000_FF00) >> 8) / 255
            alpha = CGFloat(value & 0x0000_00FF) / 255
        } else {
            red = CGFloat((value & 0xFF0000) >> 16) / 255
            green = CGFloat((value & 0x00FF00) >> 8) / 255
            blue = CGFloat(value & 0x0000FF) / 255
            alpha = 1
        }

        self.init(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    var cormacHexString: String {
        let color = usingColorSpace(.sRGB) ?? usingColorSpace(.deviceRGB) ?? self
        let red = Int((color.redComponent * 255).rounded())
        let green = Int((color.greenComponent * 255).rounded())
        let blue = Int((color.blueComponent * 255).rounded())
        let alpha = Int((color.alphaComponent * 255).rounded())
        if alpha < 255 {
            return String(format: "#%02X%02X%02X%02X", red, green, blue, alpha)
        }
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

public enum CormacThemeDefaults {
    public enum Color {
        private static func hex(_ value: String) -> NSColor {
            NSColor(cormacHex: value) ?? .labelColor
        }

        public static let appBackground = NSColor(calibratedWhite: 0.07, alpha: 1.0)
        public static let stripBackground = NSColor(calibratedWhite: 0.08, alpha: 1.0)
        public static let cardBackground = hex("#171A1D")
        public static let inactiveCardHeaderBackground = NSColor(calibratedRed: 0x15 / 255, green: 0x15 / 255, blue: 0x15 / 255, alpha: 1.0)
        public static let activeCardHeaderBackground = NSColor(calibratedRed: 0x20 / 255, green: 0x20 / 255, blue: 0x20 / 255, alpha: 1.0)
        public static let inactiveCardHeaderText = NSColor(calibratedRed: 0xAB / 255, green: 0xAB / 255, blue: 0xAB / 255, alpha: 1.0)
        public static let activeCardHeaderText = NSColor.white
        public static let toolbarBackground = NSColor.windowBackgroundColor.withAlphaComponent(0.6)
        public static let floatingChromeBackground = NSColor.windowBackgroundColor.withAlphaComponent(0.72)
        public static let sidebarBorder = NSColor.separatorColor.withAlphaComponent(0.28)
        public static let sidebarIcon = NSColor.secondaryLabelColor
        public static let sidebarFolderIcon = NSColor.systemBlue
        public static let sidebarSecondaryText = NSColor.secondaryLabelColor
        public static let sidebarControlInactive = NSColor(calibratedWhite: 0.72, alpha: 1.0)
        public static let sidebarControlActive = NSColor.controlAccentColor
        public static let statusBarBorder = NSColor.separatorColor.withAlphaComponent(0.28)
        public static let statusBarText = NSColor.secondaryLabelColor
        public static let overlayScrim = NSColor.black.withAlphaComponent(0.35)
        public static let activeBorder = NSColor(calibratedRed: 0x97 / 255, green: 0x97 / 255, blue: 0x97 / 255, alpha: 1.0)
        public static let inactiveBorder = NSColor.clear
        public static let elevatedBorder = NSColor.separatorColor.withAlphaComponent(0.65)
        public static let helpBackground = NSColor(calibratedWhite: 0.04, alpha: 0.92)
        public static let diffFileBackground = NSColor(calibratedWhite: 0.12, alpha: 1)
        public static let diffFileHeaderBackground = NSColor(calibratedWhite: 0.16, alpha: 1)
        public static let diffHunkHeaderBackground = NSColor.systemBlue.withAlphaComponent(0.16)
        public static let diffContextLineBackground = NSColor(calibratedWhite: 0.10, alpha: 1)
        public static let diffAddedLineBackground = NSColor(calibratedRed: 0.04, green: 0.18, blue: 0.10, alpha: 1)
        public static let diffAddedLineForeground = NSColor(calibratedRed: 0.70, green: 0.95, blue: 0.76, alpha: 1)
        public static let diffRemovedLineBackground = NSColor.systemRed.withAlphaComponent(0.17)
        public static let diffRemovedLineForeground = NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.70, alpha: 1)
        public static let diffLineNumberBackground = NSColor.black.withAlphaComponent(0.18)
        public static let diffCommentIndicator = NSColor.systemYellow.withAlphaComponent(0.8)
        public static let splitDividerBackground = NSColor(calibratedWhite: 0.42, alpha: 0.9)
        public static let quickTerminalBorder = NSColor.separatorColor.withAlphaComponent(0.35)
        public static let minimapTileBackground = NSColor(calibratedWhite: 0.18, alpha: 0.94)
        public static let minimapTileBorder = NSColor.white.withAlphaComponent(0.18)
        public static let minimapLetterPillBackground = NSColor.black.withAlphaComponent(0.86)
        public static let minimapInternalDivider = NSColor.white.withAlphaComponent(0.18)
        public static let minimapPaneIdleText = NSColor.white.withAlphaComponent(0.62)
        public static let pendingBorder = NSColor.systemCyan
        public static let agentAttentionBorder = NSColor(calibratedRed: 0.28, green: 0.64, blue: 1.0, alpha: 1.0)
        public static let agentAttentionIcon = NSColor(calibratedRed: 0.62, green: 0.84, blue: 1.0, alpha: 1.0)
        public static let agentAttentionWindowBackground = hex("#1A1A26")
        public static let agentAttentionPanelBackground = hex("#0D0D0D")
        public static let agentAttentionPanelBorder = NSColor.separatorColor
        public static let agentAttentionTitleText = NSColor.labelColor
        public static let agentAttentionSecondaryText = NSColor.secondaryLabelColor
        public static let agentAttentionPrimaryActionBackground = agentAttentionIcon
        public static let agentAttentionPrimaryActionForeground = hex("#101018")
        public static let agentAttentionDestructiveActionBackground = NSColor.systemRed
        public static let agentAttentionDestructiveActionForeground = NSColor.white
        public static let runningIndicator = NSColor.systemGreen
        public static let vimModeAccent = NSColor.systemYellow
        public static let composerBorder = NSColor(calibratedRed: 0.24, green: 0.28, blue: 0.36, alpha: 0.95)
        public static let composerBackground = NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.19, alpha: 0.98)
        public static let composerPromptBackground = NSColor.clear
        public static let composerPromptBorder = NSColor.clear
        public static let composerResponseBackground = NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.14, alpha: 0.96)
        public static let composerPrimaryText = NSColor.labelColor
        public static let composerSecondaryText = NSColor.secondaryLabelColor
        public static let composerCursor = NSColor.controlAccentColor
        public static let composerShadow = NSColor.black.withAlphaComponent(0.28)
        public static let composerButtonBackground = composerBorder.withAlphaComponent(0.6)
        public static let composerButtonForeground = NSColor.labelColor.withAlphaComponent(0.85)
        public static let composerButtonBorder = NSColor.white.withAlphaComponent(0.10)
        public static let composerPrimaryButtonBackground = NSColor.controlAccentColor
        public static let composerPrimaryButtonForeground = NSColor.white
        public static let composerPrimaryButtonBorder = NSColor.white.withAlphaComponent(0.18)
        public static let keyRecorderRecordingBackground = NSColor.selectedControlColor.withAlphaComponent(0.3)
        public static let keyRecorderIdleBackground = NSColor.textBackgroundColor.withAlphaComponent(0.5)
        public static let fileListToolbarBackground = NSColor(calibratedWhite: 0.16, alpha: 1)
        public static let fileListBackground = NSColor(calibratedWhite: 0.10, alpha: 1)
        public static let fileListHeaderBackground = NSColor(calibratedWhite: 0.12, alpha: 1)
        public static let fileListHeaderText = NSColor.labelColor
        public static let fileListRowBackground = NSColor(calibratedWhite: 0.10, alpha: 1)
        public static let fileListAlternateRowBackground = NSColor(calibratedWhite: 0.13, alpha: 1)
        public static let fileListSelectedRowBackground = NSColor.selectedContentBackgroundColor
        public static let fileListSelectedRowText = NSColor.selectedTextColor
        public static let fileListText = NSColor.labelColor
        public static let fileListSecondaryText = NSColor.secondaryLabelColor
        public static let fileListIcon = NSColor.secondaryLabelColor
        public static let fileListFolderIcon = NSColor.systemBlue
        public static let fileListGrid = NSColor.separatorColor.withAlphaComponent(0.35)
        public static let editorBackground = NSColor(calibratedWhite: 0.10, alpha: 1)
        public static let editorForeground = NSColor.labelColor
        public static let editorGutterBackground = NSColor.controlBackgroundColor.withAlphaComponent(0.32)
        public static let editorLineNumber = NSColor.tertiaryLabelColor
        public static let editorActiveLineBackground = NSColor.selectedTextBackgroundColor.withAlphaComponent(0.10)
        public static let editorSelectionBackground = NSColor.selectedTextBackgroundColor.withAlphaComponent(0.42)
        public static let editorCursor = NSColor.controlAccentColor
        public static let editorToolbarText = NSColor.secondaryLabelColor
        public static let editorModeBackground = NSColor.controlAccentColor.withAlphaComponent(0.16)
        public static let editorModeText = NSColor.labelColor
        public static let editorCommandLineBackground = NSColor.controlBackgroundColor.withAlphaComponent(0.42)
        public static let editorErrorBackground = NSColor.systemRed.withAlphaComponent(0.12)
        public static let editorErrorForeground = NSColor.systemRed
        public static let editorSyntaxText = editorForeground
        public static let editorSyntaxKeyword = hex("#FF7AB2")
        public static let editorSyntaxTypeName = hex("#DABAFF")
        public static let editorSyntaxTag = hex("#7DD3FC")
        public static let editorSyntaxAttribute = hex("#F6C177")
        public static let editorSyntaxConstructor = hex("#DABAFF")
        public static let editorSyntaxFunction = hex("#82AAFF")
        public static let editorSyntaxMethod = hex("#82AAFF")
        public static let editorSyntaxMacro = hex("#C792EA")
        public static let editorSyntaxString = hex("#C3E88D")
        public static let editorSyntaxEscape = hex("#F78C6C")
        public static let editorSyntaxCharacter = hex("#C3E88D")
        public static let editorSyntaxNumber = hex("#F78C6C")
        public static let editorSyntaxBoolean = hex("#FFCB6B")
        public static let editorSyntaxConstant = hex("#FFCB6B")
        public static let editorSyntaxComment = hex("#6B7280")
        public static let editorSyntaxVariable = editorForeground
        public static let editorSyntaxParameter = hex("#F6C177")
        public static let editorSyntaxProperty = hex("#B4C7FF")
        public static let editorSyntaxModule = hex("#DABAFF")
        public static let editorSyntaxLabel = hex("#F6C177")
        public static let editorSyntaxPunctuation = hex("#C7CBD8")
        public static let editorSyntaxOperator = hex("#89DDFF")
        public static let editorSyntaxHeading = hex("#82AAFF")
        public static let editorSyntaxRawText = editorForeground
        public static let editorSyntaxLink = hex("#82AAFF")
        public static let editorSyntaxLinkUrl = hex("#89DDFF")
        public static let editorSyntaxEmphasis = hex("#F6C177")
        public static let editorSyntaxStrong = hex("#FFCB6B")
        public static let editorSyntaxUnknown = editorForeground
        public static let terminalBackground = NSColor.black
        public static let terminalForeground = NSColor.white
        public static let terminalCursor = NSColor.white
        public static let terminalCursorText = NSColor.black
        public static let terminalSelectionBackground = NSColor.selectedContentBackgroundColor
        public static let terminalSelectionForeground = NSColor.selectedTextColor
        public static let terminalSearchBackground = NSColor(calibratedRed: 0xFF / 255, green: 0xE0 / 255, blue: 0x82 / 255, alpha: 1)
        public static let terminalSearchForeground = NSColor.black
        public static let terminalSearchSelectedBackground = NSColor(calibratedRed: 0xF2 / 255, green: 0xA5 / 255, blue: 0x7E / 255, alpha: 1)
        public static let terminalSearchSelectedForeground = NSColor.black
        public static let terminalSplitDivider = NSColor.separatorColor.withAlphaComponent(0.35)
        public static let terminalUnfocusedSplitFill = NSColor.black
        public static let terminalAnsiBlack = NSColor(calibratedRed: 0x00 / 255, green: 0x00 / 255, blue: 0x00 / 255, alpha: 1)
        public static let terminalAnsiRed = NSColor(calibratedRed: 0xCC / 255, green: 0x00 / 255, blue: 0x00 / 255, alpha: 1)
        public static let terminalAnsiGreen = NSColor(calibratedRed: 0x4E / 255, green: 0x9A / 255, blue: 0x06 / 255, alpha: 1)
        public static let terminalAnsiYellow = NSColor(calibratedRed: 0xC4 / 255, green: 0xA0 / 255, blue: 0x00 / 255, alpha: 1)
        public static let terminalAnsiBlue = NSColor(calibratedRed: 0x34 / 255, green: 0x65 / 255, blue: 0xA4 / 255, alpha: 1)
        public static let terminalAnsiMagenta = NSColor(calibratedRed: 0x75 / 255, green: 0x50 / 255, blue: 0x7B / 255, alpha: 1)
        public static let terminalAnsiCyan = NSColor(calibratedRed: 0x06 / 255, green: 0x98 / 255, blue: 0x9A / 255, alpha: 1)
        public static let terminalAnsiWhite = NSColor(calibratedRed: 0xD3 / 255, green: 0xD7 / 255, blue: 0xCF / 255, alpha: 1)
        public static let terminalAnsiBrightBlack = NSColor(calibratedRed: 0x55 / 255, green: 0x57 / 255, blue: 0x53 / 255, alpha: 1)
        public static let terminalAnsiBrightRed = NSColor(calibratedRed: 0xEF / 255, green: 0x29 / 255, blue: 0x29 / 255, alpha: 1)
        public static let terminalAnsiBrightGreen = NSColor(calibratedRed: 0x8A / 255, green: 0xE2 / 255, blue: 0x34 / 255, alpha: 1)
        public static let terminalAnsiBrightYellow = NSColor(calibratedRed: 0xFC / 255, green: 0xE9 / 255, blue: 0x4F / 255, alpha: 1)
        public static let terminalAnsiBrightBlue = NSColor(calibratedRed: 0x72 / 255, green: 0x9F / 255, blue: 0xCF / 255, alpha: 1)
        public static let terminalAnsiBrightMagenta = NSColor(calibratedRed: 0xAD / 255, green: 0x7F / 255, blue: 0xA8 / 255, alpha: 1)
        public static let terminalAnsiBrightCyan = NSColor(calibratedRed: 0x34 / 255, green: 0xE2 / 255, blue: 0xE2 / 255, alpha: 1)
        public static let terminalAnsiBrightWhite = NSColor(calibratedRed: 0xEE / 255, green: 0xEE / 255, blue: 0xEC / 255, alpha: 1)
    }
}

public extension CormacThemeManager {
    static var tokens: [CormacThemeToken] {
        colorTokens + numberTokens
    }

    private static var colorTokens: [CormacThemeToken] {
        [
            .init(id: "color.appBackground", label: "App Background", group: .colors, defaultColor: CormacThemeDefaults.Color.appBackground),
            .init(id: "color.stripBackground", label: "Strip Background", group: .colors, defaultColor: CormacThemeDefaults.Color.stripBackground),
            .init(id: "color.cardBackground", label: "Card Background", group: .colors, defaultColor: CormacThemeDefaults.Color.cardBackground),
            .init(id: "color.inactiveCardHeaderBackground", label: "Inactive Card Header Background", group: .colors, defaultColor: CormacThemeDefaults.Color.inactiveCardHeaderBackground),
            .init(id: "color.activeCardHeaderBackground", label: "Active Card Header Background", group: .colors, defaultColor: CormacThemeDefaults.Color.activeCardHeaderBackground),
            .init(id: "color.inactiveCardHeaderText", label: "Inactive Card Header Text", group: .colors, defaultColor: CormacThemeDefaults.Color.inactiveCardHeaderText),
            .init(id: "color.activeCardHeaderText", label: "Active Card Header Text", group: .colors, defaultColor: CormacThemeDefaults.Color.activeCardHeaderText),
            .init(id: "color.toolbarBackground", label: "Toolbar Background", group: .colors, defaultColor: CormacThemeDefaults.Color.toolbarBackground),
            .init(id: "color.floatingChromeBackground", label: "Floating Chrome Background", group: .colors, defaultColor: CormacThemeDefaults.Color.floatingChromeBackground),
            .init(id: "color.sidebarBorder", label: "Sidebar Border", group: .colors, defaultColor: CormacThemeDefaults.Color.sidebarBorder),
            .init(id: "color.sidebarIcon", label: "Sidebar Icon", group: .colors, defaultColor: CormacThemeDefaults.Color.sidebarIcon),
            .init(id: "color.sidebarFolderIcon", label: "Sidebar Folder Icon", group: .colors, defaultColor: CormacThemeDefaults.Color.sidebarFolderIcon),
            .init(id: "color.sidebarSecondaryText", label: "Sidebar Secondary Text", group: .colors, defaultColor: CormacThemeDefaults.Color.sidebarSecondaryText),
            .init(id: "color.sidebarControlInactive", label: "Sidebar Control Inactive", group: .colors, defaultColor: CormacThemeDefaults.Color.sidebarControlInactive),
            .init(id: "color.sidebarControlActive", label: "Sidebar Control Active", group: .colors, defaultColor: CormacThemeDefaults.Color.sidebarControlActive),
            .init(id: "color.statusBarBorder", label: "Status Bar Border", group: .colors, defaultColor: CormacThemeDefaults.Color.statusBarBorder),
            .init(id: "color.statusBarText", label: "Status Bar Text", group: .colors, defaultColor: CormacThemeDefaults.Color.statusBarText),
            .init(id: "color.overlayScrim", label: "Overlay Scrim", group: .colors, defaultColor: CormacThemeDefaults.Color.overlayScrim),
            .init(id: "color.activeBorder", label: "Active Border", group: .colors, defaultColor: CormacThemeDefaults.Color.activeBorder),
            .init(id: "color.inactiveBorder", label: "Inactive Border", group: .colors, defaultColor: CormacThemeDefaults.Color.inactiveBorder),
            .init(id: "color.elevatedBorder", label: "Elevated Border", group: .colors, defaultColor: CormacThemeDefaults.Color.elevatedBorder),
            .init(id: "color.helpBackground", label: "Help Background", group: .colors, defaultColor: CormacThemeDefaults.Color.helpBackground),
            .init(id: "color.diffFileBackground", label: "Diff File Background", group: .colors, defaultColor: CormacThemeDefaults.Color.diffFileBackground),
            .init(id: "color.diffFileHeaderBackground", label: "Diff File Header Background", group: .colors, defaultColor: CormacThemeDefaults.Color.diffFileHeaderBackground),
            .init(id: "color.diffHunkHeaderBackground", label: "Diff Hunk Header Background", group: .colors, defaultColor: CormacThemeDefaults.Color.diffHunkHeaderBackground),
            .init(id: "color.diffContextLineBackground", label: "Diff Context Line Background", group: .colors, defaultColor: CormacThemeDefaults.Color.diffContextLineBackground),
            .init(id: "color.diffAddedLineBackground", label: "Diff Added Line Background", group: .colors, defaultColor: CormacThemeDefaults.Color.diffAddedLineBackground),
            .init(id: "color.diffAddedLineForeground", label: "Diff Added Line Foreground", group: .colors, defaultColor: CormacThemeDefaults.Color.diffAddedLineForeground),
            .init(id: "color.diffRemovedLineBackground", label: "Diff Removed Line Background", group: .colors, defaultColor: CormacThemeDefaults.Color.diffRemovedLineBackground),
            .init(id: "color.diffRemovedLineForeground", label: "Diff Removed Line Foreground", group: .colors, defaultColor: CormacThemeDefaults.Color.diffRemovedLineForeground),
            .init(id: "color.diffLineNumberBackground", label: "Diff Line Number Background", group: .colors, defaultColor: CormacThemeDefaults.Color.diffLineNumberBackground),
            .init(id: "color.diffCommentIndicator", label: "Diff Comment Indicator", group: .colors, defaultColor: CormacThemeDefaults.Color.diffCommentIndicator),
            .init(id: "color.splitDividerBackground", label: "Split Divider Background", group: .colors, defaultColor: CormacThemeDefaults.Color.splitDividerBackground),
            .init(id: "color.quickTerminalBorder", label: "Quick Terminal Border", group: .colors, defaultColor: CormacThemeDefaults.Color.quickTerminalBorder),
            .init(id: "color.minimapTileBackground", label: "Minimap Tile Background", group: .colors, defaultColor: CormacThemeDefaults.Color.minimapTileBackground),
            .init(id: "color.minimapTileBorder", label: "Minimap Tile Border", group: .colors, defaultColor: CormacThemeDefaults.Color.minimapTileBorder),
            .init(id: "color.minimapLetterPillBackground", label: "Minimap Letter Pill Background", group: .colors, defaultColor: CormacThemeDefaults.Color.minimapLetterPillBackground),
            .init(id: "color.minimapInternalDivider", label: "Minimap Internal Divider", group: .colors, defaultColor: CormacThemeDefaults.Color.minimapInternalDivider),
            .init(id: "color.minimapPaneIdleText", label: "Minimap Pane Idle Text", group: .colors, defaultColor: CormacThemeDefaults.Color.minimapPaneIdleText),
            .init(id: "color.pendingBorder", label: "Pending Border", group: .colors, defaultColor: CormacThemeDefaults.Color.pendingBorder),
            .init(id: "color.agentAttentionBorder", label: "Agent Attention Border", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionBorder),
            .init(id: "color.agentAttentionIcon", label: "Agent Attention Icon", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionIcon),
            .init(id: "color.agentAttentionWindowBackground", label: "Agent Attention Window Background", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionWindowBackground),
            .init(id: "color.agentAttentionPanelBackground", label: "Agent Attention Panel Background", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionPanelBackground),
            .init(id: "color.agentAttentionPanelBorder", label: "Agent Attention Panel Border", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionPanelBorder),
            .init(id: "color.agentAttentionTitleText", label: "Agent Attention Title Text", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionTitleText),
            .init(id: "color.agentAttentionSecondaryText", label: "Agent Attention Secondary Text", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionSecondaryText),
            .init(id: "color.agentAttentionPrimaryActionBackground", label: "Agent Attention Primary Action Background", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionPrimaryActionBackground),
            .init(id: "color.agentAttentionPrimaryActionForeground", label: "Agent Attention Primary Action Foreground", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionPrimaryActionForeground),
            .init(id: "color.agentAttentionDestructiveActionBackground", label: "Agent Attention Destructive Action Background", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionDestructiveActionBackground),
            .init(id: "color.agentAttentionDestructiveActionForeground", label: "Agent Attention Destructive Action Foreground", group: .colors, defaultColor: CormacThemeDefaults.Color.agentAttentionDestructiveActionForeground),
            .init(id: "color.runningIndicator", label: "Running Indicator", group: .colors, defaultColor: CormacThemeDefaults.Color.runningIndicator),
            .init(id: "color.vimModeAccent", label: "Vim Mode Accent", group: .colors, defaultColor: CormacThemeDefaults.Color.vimModeAccent),
            .init(id: "color.composerBorder", label: "Composer Border", group: .colors, defaultColor: CormacThemeDefaults.Color.composerBorder),
            .init(id: "color.composerBackground", label: "Composer Background", group: .colors, defaultColor: CormacThemeDefaults.Color.composerBackground),
            .init(id: "color.composerPromptBackground", label: "Composer Prompt Background", group: .colors, defaultColor: CormacThemeDefaults.Color.composerPromptBackground),
            .init(id: "color.composerPromptBorder", label: "Composer Prompt Border", group: .colors, defaultColor: CormacThemeDefaults.Color.composerPromptBorder),
            .init(id: "color.composerResponseBackground", label: "Composer Response Background", group: .colors, defaultColor: CormacThemeDefaults.Color.composerResponseBackground),
            .init(id: "color.composerPrimaryText", label: "Composer Primary Text", group: .colors, defaultColor: CormacThemeDefaults.Color.composerPrimaryText),
            .init(id: "color.composerSecondaryText", label: "Composer Secondary Text", group: .colors, defaultColor: CormacThemeDefaults.Color.composerSecondaryText),
            .init(id: "color.composerCursor", label: "Composer Cursor", group: .colors, defaultColor: CormacThemeDefaults.Color.composerCursor),
            .init(id: "color.composerShadow", label: "Composer Shadow", group: .colors, defaultColor: CormacThemeDefaults.Color.composerShadow),
            .init(id: "color.composerButtonBackground", label: "Composer Button Background", group: .colors, defaultColor: CormacThemeDefaults.Color.composerButtonBackground),
            .init(id: "color.composerButtonForeground", label: "Composer Button Foreground", group: .colors, defaultColor: CormacThemeDefaults.Color.composerButtonForeground),
            .init(id: "color.composerButtonBorder", label: "Composer Button Border", group: .colors, defaultColor: CormacThemeDefaults.Color.composerButtonBorder),
            .init(id: "color.composerPrimaryButtonBackground", label: "Composer Primary Button Background", group: .colors, defaultColor: CormacThemeDefaults.Color.composerPrimaryButtonBackground),
            .init(id: "color.composerPrimaryButtonForeground", label: "Composer Primary Button Foreground", group: .colors, defaultColor: CormacThemeDefaults.Color.composerPrimaryButtonForeground),
            .init(id: "color.composerPrimaryButtonBorder", label: "Composer Primary Button Border", group: .colors, defaultColor: CormacThemeDefaults.Color.composerPrimaryButtonBorder),
            .init(id: "color.keyRecorderRecordingBackground", label: "Key Recorder Recording Background", group: .colors, defaultColor: CormacThemeDefaults.Color.keyRecorderRecordingBackground),
            .init(id: "color.keyRecorderIdleBackground", label: "Key Recorder Idle Background", group: .colors, defaultColor: CormacThemeDefaults.Color.keyRecorderIdleBackground),
            .init(id: "color.fileListToolbarBackground", label: "File List Toolbar Background", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListToolbarBackground),
            .init(id: "color.fileListBackground", label: "File List Background", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListBackground),
            .init(id: "color.fileListHeaderBackground", label: "File List Header Background", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListHeaderBackground),
            .init(id: "color.fileListHeaderText", label: "File List Header Text", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListHeaderText),
            .init(id: "color.fileListRowBackground", label: "File List Row Background", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListRowBackground),
            .init(id: "color.fileListAlternateRowBackground", label: "File List Alternate Row Background", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListAlternateRowBackground),
            .init(id: "color.fileListSelectedRowBackground", label: "File List Selected Row Background", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListSelectedRowBackground),
            .init(id: "color.fileListSelectedRowText", label: "File List Selected Row Text", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListSelectedRowText),
            .init(id: "color.fileListText", label: "File List Text", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListText),
            .init(id: "color.fileListSecondaryText", label: "File List Secondary Text", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListSecondaryText),
            .init(id: "color.fileListIcon", label: "File List Icon", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListIcon),
            .init(id: "color.fileListFolderIcon", label: "File List Folder Icon", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListFolderIcon),
            .init(id: "color.fileListGrid", label: "File List Grid", group: .colors, defaultColor: CormacThemeDefaults.Color.fileListGrid),
            .init(id: "color.editorBackground", label: "Background", group: .editor, defaultColor: CormacThemeDefaults.Color.editorBackground),
            .init(id: "color.editorForeground", label: "Foreground", group: .editor, defaultColor: CormacThemeDefaults.Color.editorForeground),
            .init(id: "color.editorGutterBackground", label: "Gutter Background", group: .editor, defaultColor: CormacThemeDefaults.Color.editorGutterBackground),
            .init(id: "color.editorLineNumber", label: "Line Number", group: .editor, defaultColor: CormacThemeDefaults.Color.editorLineNumber),
            .init(id: "color.editorActiveLineBackground", label: "Active Line Background", group: .editor, defaultColor: CormacThemeDefaults.Color.editorActiveLineBackground),
            .init(id: "color.editorSelectionBackground", label: "Selection Background", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSelectionBackground),
            .init(id: "color.editorCursor", label: "Cursor", group: .editor, defaultColor: CormacThemeDefaults.Color.editorCursor),
            .init(id: "color.editorToolbarText", label: "Toolbar Text", group: .editor, defaultColor: CormacThemeDefaults.Color.editorToolbarText),
            .init(id: "color.editorModeBackground", label: "Mode Background", group: .editor, defaultColor: CormacThemeDefaults.Color.editorModeBackground),
            .init(id: "color.editorModeText", label: "Mode Text", group: .editor, defaultColor: CormacThemeDefaults.Color.editorModeText),
            .init(id: "color.editorCommandLineBackground", label: "Command Line Background", group: .editor, defaultColor: CormacThemeDefaults.Color.editorCommandLineBackground),
            .init(id: "color.editorErrorBackground", label: "Error Background", group: .editor, defaultColor: CormacThemeDefaults.Color.editorErrorBackground),
            .init(id: "color.editorErrorForeground", label: "Error Foreground", group: .editor, defaultColor: CormacThemeDefaults.Color.editorErrorForeground),
            .init(id: "color.editorSyntaxText", label: "Syntax Text", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxText),
            .init(id: "color.editorSyntaxKeyword", label: "Syntax Keyword", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxKeyword),
            .init(id: "color.editorSyntaxTypeName", label: "Syntax Type Name", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxTypeName),
            .init(id: "color.editorSyntaxTag", label: "Syntax Tag", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxTag),
            .init(id: "color.editorSyntaxAttribute", label: "Syntax Attribute", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxAttribute),
            .init(id: "color.editorSyntaxConstructor", label: "Syntax Constructor", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxConstructor),
            .init(id: "color.editorSyntaxFunction", label: "Syntax Function", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxFunction),
            .init(id: "color.editorSyntaxMethod", label: "Syntax Method", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxMethod),
            .init(id: "color.editorSyntaxMacro", label: "Syntax Macro", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxMacro),
            .init(id: "color.editorSyntaxString", label: "Syntax String", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxString),
            .init(id: "color.editorSyntaxEscape", label: "Syntax Escape", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxEscape),
            .init(id: "color.editorSyntaxCharacter", label: "Syntax Character", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxCharacter),
            .init(id: "color.editorSyntaxNumber", label: "Syntax Number", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxNumber),
            .init(id: "color.editorSyntaxBoolean", label: "Syntax Boolean", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxBoolean),
            .init(id: "color.editorSyntaxConstant", label: "Syntax Constant", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxConstant),
            .init(id: "color.editorSyntaxComment", label: "Syntax Comment", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxComment),
            .init(id: "color.editorSyntaxVariable", label: "Syntax Variable", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxVariable),
            .init(id: "color.editorSyntaxParameter", label: "Syntax Parameter", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxParameter),
            .init(id: "color.editorSyntaxProperty", label: "Syntax Property", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxProperty),
            .init(id: "color.editorSyntaxModule", label: "Syntax Module", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxModule),
            .init(id: "color.editorSyntaxLabel", label: "Syntax Label", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxLabel),
            .init(id: "color.editorSyntaxPunctuation", label: "Syntax Punctuation", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxPunctuation),
            .init(id: "color.editorSyntaxOperator", label: "Syntax Operator", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxOperator),
            .init(id: "color.editorSyntaxHeading", label: "Syntax Heading", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxHeading),
            .init(id: "color.editorSyntaxRawText", label: "Syntax Raw Text", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxRawText),
            .init(id: "color.editorSyntaxLink", label: "Syntax Link", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxLink),
            .init(id: "color.editorSyntaxLinkUrl", label: "Syntax Link URL", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxLinkUrl),
            .init(id: "color.editorSyntaxEmphasis", label: "Syntax Emphasis", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxEmphasis),
            .init(id: "color.editorSyntaxStrong", label: "Syntax Strong", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxStrong),
            .init(id: "color.editorSyntaxUnknown", label: "Syntax Unknown", group: .editor, defaultColor: CormacThemeDefaults.Color.editorSyntaxUnknown),
            .init(id: "color.terminalBackground", label: "Background", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalBackground),
            .init(id: "color.terminalForeground", label: "Foreground", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalForeground),
            .init(id: "color.terminalCursor", label: "Cursor", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalCursor),
            .init(id: "color.terminalCursorText", label: "Cursor Text", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalCursorText),
            .init(id: "color.terminalSelectionBackground", label: "Selection Background", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalSelectionBackground),
            .init(id: "color.terminalSelectionForeground", label: "Selection Foreground", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalSelectionForeground),
            .init(id: "color.terminalSearchBackground", label: "Search Background", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalSearchBackground),
            .init(id: "color.terminalSearchForeground", label: "Search Foreground", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalSearchForeground),
            .init(id: "color.terminalSearchSelectedBackground", label: "Selected Search Background", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalSearchSelectedBackground),
            .init(id: "color.terminalSearchSelectedForeground", label: "Selected Search Foreground", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalSearchSelectedForeground),
            .init(id: "color.terminalSplitDivider", label: "Split Divider", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalSplitDivider),
            .init(id: "color.terminalUnfocusedSplitFill", label: "Unfocused Split Fill", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalUnfocusedSplitFill),
            .init(id: "color.terminalAnsiBlack", label: "ANSI Black", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiBlack),
            .init(id: "color.terminalAnsiRed", label: "ANSI Red", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiRed),
            .init(id: "color.terminalAnsiGreen", label: "ANSI Green", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiGreen),
            .init(id: "color.terminalAnsiYellow", label: "ANSI Yellow", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiYellow),
            .init(id: "color.terminalAnsiBlue", label: "ANSI Blue", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiBlue),
            .init(id: "color.terminalAnsiMagenta", label: "ANSI Magenta", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiMagenta),
            .init(id: "color.terminalAnsiCyan", label: "ANSI Cyan", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiCyan),
            .init(id: "color.terminalAnsiWhite", label: "ANSI White", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiWhite),
            .init(id: "color.terminalAnsiBrightBlack", label: "ANSI Bright Black", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiBrightBlack),
            .init(id: "color.terminalAnsiBrightRed", label: "ANSI Bright Red", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiBrightRed),
            .init(id: "color.terminalAnsiBrightGreen", label: "ANSI Bright Green", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiBrightGreen),
            .init(id: "color.terminalAnsiBrightYellow", label: "ANSI Bright Yellow", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiBrightYellow),
            .init(id: "color.terminalAnsiBrightBlue", label: "ANSI Bright Blue", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiBrightBlue),
            .init(id: "color.terminalAnsiBrightMagenta", label: "ANSI Bright Magenta", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiBrightMagenta),
            .init(id: "color.terminalAnsiBrightCyan", label: "ANSI Bright Cyan", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiBrightCyan),
            .init(id: "color.terminalAnsiBrightWhite", label: "ANSI Bright White", group: .terminal, defaultColor: CormacThemeDefaults.Color.terminalAnsiBrightWhite),
        ]
    }

    private static var numberTokens: [CormacThemeToken] {
        [
            .init(id: "radius.control", label: "Control", group: .baseRadii, defaultNumber: 5, maxValue: 48),
            .init(id: "radius.small", label: "Small", group: .baseRadii, defaultNumber: 6, maxValue: 48),
            .init(id: "radius.medium", label: "Medium", group: .baseRadii, defaultNumber: 10, maxValue: 64),
            .init(id: "radius.overlay", label: "Overlay", group: .baseRadii, defaultNumber: 12, maxValue: 80),
            .init(id: "radius.composer", label: "Composer", group: .baseRadii, defaultNumber: 30, maxValue: 96),
            .init(id: "radius.pill", label: "Pill", group: .baseRadii, defaultNumber: 9, maxValue: 80),
            .init(id: "radius.tile", label: "Tile", group: .baseRadii, defaultNumber: 7, maxValue: 48),
            .init(id: "radius.bubble", label: "Bubble", group: .baseRadii, defaultNumber: 14, maxValue: 96),
            .init(id: "radius.largeBubble", label: "Large Bubble", group: .baseRadii, defaultNumber: 22, maxValue: 120),

            .init(id: "cornerRadius.control", label: "Control", group: .cornerRadii, defaultNumber: 5, maxValue: 48),
            .init(id: "cornerRadius.card", label: "Card", group: .cornerRadii, defaultNumber: 6, maxValue: 48),
            .init(id: "cornerRadius.cardHeader", label: "Card Header", group: .cornerRadii, defaultNumber: 6, maxValue: 48),
            .init(id: "cornerRadius.workspaceTab", label: "Workspace Tab", group: .cornerRadii, defaultNumber: 6, maxValue: 48),
            .init(id: "cornerRadius.sidebarRow", label: "Sidebar Row", group: .cornerRadii, defaultNumber: 6, maxValue: 48),
            .init(id: "cornerRadius.statusPill", label: "Status Pill", group: .cornerRadii, defaultNumber: 10, maxValue: 64),
            .init(id: "cornerRadius.overlay", label: "Overlay", group: .cornerRadii, defaultNumber: 12, maxValue: 80),
            .init(id: "cornerRadius.composer", label: "Composer", group: .cornerRadii, defaultNumber: 30, maxValue: 96),
            .init(id: "cornerRadius.pill", label: "Pill", group: .cornerRadii, defaultNumber: 9, maxValue: 80),
            .init(id: "cornerRadius.tile", label: "Tile", group: .cornerRadii, defaultNumber: 7, maxValue: 48),
            .init(id: "cornerRadius.bubble", label: "Bubble", group: .cornerRadii, defaultNumber: 14, maxValue: 96),
            .init(id: "cornerRadius.largeBubble", label: "Large Bubble", group: .cornerRadii, defaultNumber: 22, maxValue: 120),

            .init(id: "spacing.xsmall", label: "Extra Small", group: .spacing, defaultNumber: 4, maxValue: 64),
            .init(id: "spacing.small", label: "Small", group: .spacing, defaultNumber: 6, maxValue: 64),
            .init(id: "spacing.medium", label: "Medium", group: .spacing, defaultNumber: 8, maxValue: 80),
            .init(id: "spacing.large", label: "Large", group: .spacing, defaultNumber: 10, maxValue: 96),
            .init(id: "spacing.xlarge", label: "Extra Large", group: .spacing, defaultNumber: 12, maxValue: 120),
            .init(id: "spacing.panelInset", label: "Panel Inset", group: .spacing, defaultNumber: 16, maxValue: 160),
            .init(id: "spacing.settingsInset", label: "Settings Inset", group: .spacing, defaultNumber: 24, maxValue: 200),

            .init(id: "typography.largeTitle", label: "Large Title", group: .typography, defaultNumber: 24, minValue: 8, maxValue: 48, step: 0.5),
            .init(id: "typography.title", label: "Title", group: .typography, defaultNumber: 15, minValue: 8, maxValue: 36, step: 0.5),
            .init(id: "typography.titleSmall", label: "Small Title", group: .typography, defaultNumber: 14, minValue: 8, maxValue: 32, step: 0.5),
            .init(id: "typography.body", label: "Body", group: .typography, defaultNumber: 13, minValue: 8, maxValue: 28, step: 0.5),
            .init(id: "typography.caption", label: "Caption", group: .typography, defaultNumber: 12, minValue: 8, maxValue: 24, step: 0.5),
            .init(id: "typography.captionSmall", label: "Small Caption", group: .typography, defaultNumber: 11, minValue: 8, maxValue: 22, step: 0.5),
            .init(id: "typography.monospaceCaption", label: "Monospace Caption", group: .typography, defaultNumber: 10, minValue: 8, maxValue: 24, step: 0.5),
            .init(id: "typography.monospaceSmall", label: "Monospace Small", group: .typography, defaultNumber: 11, minValue: 8, maxValue: 24, step: 0.5),
            .init(id: "typography.monospaceBody", label: "Monospace Body", group: .typography, defaultNumber: 12, minValue: 8, maxValue: 28, step: 0.5),
            .init(id: "terminal.minimumContrast", label: "Minimum Contrast", group: .terminal, defaultNumber: 1, minValue: 1, maxValue: 21, step: 0.1, unit: "ratio"),
            .init(id: "terminal.backgroundOpacity", label: "Background Opacity", group: .terminal, defaultNumber: 1, minValue: 0.15, maxValue: 1, step: 0.01, unit: ""),
            .init(id: "terminal.unfocusedSplitOpacity", label: "Unfocused Split Opacity", group: .terminal, defaultNumber: 0.7, minValue: 0.15, maxValue: 1, step: 0.01, unit: ""),

            .init(id: "padding.cardHeader.horizontal", label: "Card Header Horizontal", group: .padding, defaultNumber: 10, maxValue: 120),
            .init(id: "padding.cardHeader.itemSpacing", label: "Card Header Item Spacing", group: .padding, defaultNumber: 6, maxValue: 80),
            .init(id: "padding.cardHeader.compactItemSpacing", label: "Card Header Compact Item Spacing", group: .padding, defaultNumber: 4, maxValue: 80),
            .init(id: "padding.cardHeader.badgeHorizontal", label: "Card Header Badge Horizontal", group: .padding, defaultNumber: 4, maxValue: 80),
            .init(id: "padding.sidebar.controlHorizontal", label: "Sidebar Control Horizontal", group: .padding, defaultNumber: 8, maxValue: 120),
            .init(id: "padding.sidebar.controlTop", label: "Sidebar Control Top", group: .padding, defaultNumber: 8, maxValue: 120),
            .init(id: "padding.sidebar.controlGap", label: "Sidebar Control Gap", group: .padding, defaultNumber: 8, maxValue: 120),
            .init(id: "padding.sidebar.searchLeading", label: "Sidebar Search Leading", group: .padding, defaultNumber: 10, maxValue: 160),
            .init(id: "padding.sidebar.searchBottom", label: "Sidebar Search Bottom", group: .padding, defaultNumber: 10, maxValue: 160),
            .init(id: "padding.sidebar.emptyHorizontal", label: "Sidebar Empty Horizontal", group: .padding, defaultNumber: 18, maxValue: 180),
            .init(id: "padding.sidebar.notesPlaceholderHorizontal", label: "Sidebar Notes Placeholder Horizontal", group: .padding, defaultNumber: 24, maxValue: 200),
            .init(id: "padding.sidebar.fileIconLeading", label: "Sidebar File Icon Leading", group: .padding, defaultNumber: 2, maxValue: 80),
            .init(id: "padding.sidebar.fileIconGap", label: "Sidebar File Icon Gap", group: .padding, defaultNumber: 4, maxValue: 80),
            .init(id: "padding.sidebar.fileTrailing", label: "Sidebar File Trailing", group: .padding, defaultNumber: 6, maxValue: 100),
            .init(id: "padding.sidebar.interactionHorizontal", label: "Sidebar Interaction Horizontal", group: .padding, defaultNumber: 12, maxValue: 160),
            .init(id: "padding.sidebar.interactionTop", label: "Sidebar Interaction Top", group: .padding, defaultNumber: 7, maxValue: 80),
            .init(id: "padding.sidebar.interactionSubtitleGap", label: "Sidebar Interaction Subtitle Gap", group: .padding, defaultNumber: 2, maxValue: 64),
            .init(id: "padding.statusBar.horizontal", label: "Status Bar Horizontal", group: .padding, defaultNumber: 12, maxValue: 160),
            .init(id: "padding.statusBar.pathToGitGap", label: "Status Bar Path To Git Gap", group: .padding, defaultNumber: 16, maxValue: 180),
            .init(id: "padding.statusBar.gitItemGap", label: "Status Bar Git Item Gap", group: .padding, defaultNumber: 12, maxValue: 160),
            .init(id: "padding.statusPill.leading", label: "Status Pill Leading", group: .padding, defaultNumber: 8, maxValue: 120),
            .init(id: "padding.statusPill.itemGap", label: "Status Pill Item Gap", group: .padding, defaultNumber: 8, maxValue: 120),
            .init(id: "padding.statusPill.trailing", label: "Status Pill Trailing", group: .padding, defaultNumber: 10, maxValue: 120),
            .init(id: "padding.workspaceTab.contentTop", label: "Workspace Tab Content Top", group: .padding, defaultNumber: 2, maxValue: 80),
            .init(id: "padding.workspaceTab.contentLeft", label: "Workspace Tab Content Left", group: .padding, defaultNumber: 10, maxValue: 120),
            .init(id: "padding.workspaceTab.contentBottom", label: "Workspace Tab Content Bottom", group: .padding, defaultNumber: 2, maxValue: 80),
            .init(id: "padding.workspaceTab.contentRight", label: "Workspace Tab Content Right", group: .padding, defaultNumber: 6, maxValue: 120),
            .init(id: "padding.workspaceTab.itemSpacing", label: "Workspace Tab Item Spacing", group: .padding, defaultNumber: 6, maxValue: 80),
            .init(id: "padding.overlay.helpContent", label: "Overlay Help Content", group: .padding, defaultNumber: 12, maxValue: 160),
            .init(id: "padding.overlay.keyRecorderHorizontal", label: "Overlay Key Recorder Horizontal", group: .padding, defaultNumber: 6, maxValue: 120),
            .init(id: "padding.previewCatalog.content", label: "Preview Catalog Content", group: .padding, defaultNumber: 24, maxValue: 200),
            .init(id: "padding.previewCatalog.rowSampleHorizontal", label: "Preview Catalog Row Sample Horizontal", group: .padding, defaultNumber: 14, maxValue: 160),

            .init(id: "margin.windowChrome.leadingToolbarOffset", label: "Window Leading Toolbar Offset", group: .margins, defaultNumber: 72, maxValue: 260),
            .init(id: "margin.windowChrome.trailingToolbarButton", label: "Window Trailing Toolbar Button", group: .margins, defaultNumber: 12, maxValue: 160),
            .init(id: "margin.windowChrome.toolbarButtonTop", label: "Window Toolbar Button Top", group: .margins, defaultNumber: 7, maxValue: 100),
            .init(id: "margin.windowChrome.tabBarTop", label: "Window Tab Bar Top", group: .margins, defaultNumber: 4, maxValue: 100),
            .init(id: "margin.windowChrome.tabBarHeight", label: "Window Tab Bar Height", group: .margins, defaultNumber: 34, maxValue: 120),
            .init(id: "margin.windowChrome.tabBarHorizontalGap", label: "Window Tab Bar Horizontal Gap", group: .margins, defaultNumber: 8, maxValue: 120),
            .init(id: "margin.windowChrome.sidebarTop", label: "Window Sidebar Top", group: .margins, defaultNumber: 6, maxValue: 120),
            .init(id: "margin.windowChrome.indexingTrailing", label: "Window Indexing Trailing", group: .margins, defaultNumber: 12, maxValue: 200),
            .init(id: "margin.windowChrome.indexingBottom", label: "Window Indexing Bottom", group: .margins, defaultNumber: 10, maxValue: 200),
            .init(id: "margin.sidebar.modeToListGap", label: "Sidebar Mode To List Gap", group: .margins, defaultNumber: 8, maxValue: 120),
            .init(id: "margin.sidebar.searchToControlsGap", label: "Sidebar Search To Controls Gap", group: .margins, defaultNumber: 8, maxValue: 120),
            .init(id: "margin.sidebar.interactionBottom", label: "Sidebar Interaction Bottom", group: .margins, defaultNumber: 8, maxValue: 120),
            .init(id: "margin.entryCard.cardInset", label: "Entry Card Inset", group: .margins, defaultNumber: 6, maxValue: 120),
            .init(id: "margin.entryCard.helpHorizontal", label: "Entry Card Help Horizontal", group: .margins, defaultNumber: 12, maxValue: 160),
            .init(id: "margin.entryCard.helpBottom", label: "Entry Card Help Bottom", group: .margins, defaultNumber: 12, maxValue: 160),
            .init(id: "margin.previewCatalog.sectionGap", label: "Preview Catalog Section Gap", group: .margins, defaultNumber: 24, maxValue: 200),
            .init(id: "margin.previewCatalog.rowGap", label: "Preview Catalog Row Gap", group: .margins, defaultNumber: 12, maxValue: 160),

            .init(id: "size.headerButton.width", label: "Header Button Width", group: .sizes, defaultNumber: 18, maxValue: 100),
            .init(id: "size.headerButton.height", label: "Header Button Height", group: .sizes, defaultNumber: 18, maxValue: 100),
            .init(id: "size.toolbarButtonWidth", label: "Toolbar Button Width", group: .sizes, defaultNumber: 24, maxValue: 120),
            .init(id: "size.toolbarHeight", label: "Toolbar Height", group: .sizes, defaultNumber: 30, maxValue: 120),
            .init(id: "size.toolbarIconButton.width", label: "Toolbar Icon Button Width", group: .sizes, defaultNumber: 24, maxValue: 120),
            .init(id: "size.toolbarIconButton.height", label: "Toolbar Icon Button Height", group: .sizes, defaultNumber: 22, maxValue: 120),
            .init(id: "size.sidebarControlButton.width", label: "Sidebar Control Button Width", group: .sizes, defaultNumber: 22, maxValue: 120),
            .init(id: "size.sidebarControlButton.height", label: "Sidebar Control Button Height", group: .sizes, defaultNumber: 20, maxValue: 120),
            .init(id: "size.sidebarModeControlHeight", label: "Sidebar Mode Control Height", group: .sizes, defaultNumber: 22, maxValue: 100),
            .init(id: "size.sidebarSearchHeight", label: "Sidebar Search Height", group: .sizes, defaultNumber: 26, maxValue: 120),
            .init(id: "size.sidebarRowHeight", label: "Sidebar Row Height", group: .sizes, defaultNumber: 22, maxValue: 120),
            .init(id: "size.sidebarInteractionRowHeight", label: "Sidebar Interaction Row Height", group: .sizes, defaultNumber: 50, maxValue: 180),
            .init(id: "size.sidebarIcon", label: "Sidebar Icon", group: .sizes, defaultNumber: 16, maxValue: 80),
            .init(id: "size.sidebarTrailingBadgeWidth", label: "Sidebar Trailing Badge Width", group: .sizes, defaultNumber: 18, maxValue: 120),
            .init(id: "size.sidebarMetaWidth", label: "Sidebar Meta Width", group: .sizes, defaultNumber: 44, maxValue: 200),
            .init(id: "size.sidebarIndentation", label: "Sidebar Indentation", group: .sizes, defaultNumber: 14, maxValue: 120),
            .init(id: "size.overlaySearchHeight", label: "Overlay Search Height", group: .sizes, defaultNumber: 32, maxValue: 120),
            .init(id: "size.statusPillHeight", label: "Status Pill Height", group: .sizes, defaultNumber: 26, maxValue: 120),
            .init(id: "size.statusPillMinWidth", label: "Status Pill Minimum Width", group: .sizes, defaultNumber: 140, maxValue: 360),
            .init(id: "size.inlineSpinner", label: "Inline Spinner", group: .sizes, defaultNumber: 14, maxValue: 80),
            .init(id: "size.statusDot", label: "Status Dot", group: .sizes, defaultNumber: 6, maxValue: 48),
            .init(id: "size.kindDot", label: "Kind Dot", group: .sizes, defaultNumber: 8, maxValue: 48),
            .init(id: "size.entryHeaderHeight", label: "Entry Header Height", group: .sizes, defaultNumber: 28, maxValue: 120),
            .init(id: "size.workspaceTabHeight", label: "Workspace Tab Height", group: .sizes, defaultNumber: 26, maxValue: 120),
            .init(id: "size.diffFileHeaderHeight", label: "Diff File Header Height", group: .sizes, defaultNumber: 34, maxValue: 140),
            .init(id: "size.diffHunkHeaderHeight", label: "Diff Hunk Header Height", group: .sizes, defaultNumber: 28, maxValue: 140),
            .init(id: "size.diffLineHeight", label: "Diff Line Height", group: .sizes, defaultNumber: 24, maxValue: 120),
            .init(id: "size.splitDividerThickness", label: "Split Divider Thickness", group: .sizes, defaultNumber: 4, maxValue: 48),
            .init(id: "size.internalDividerThickness", label: "Internal Divider Thickness", group: .sizes, defaultNumber: 1, maxValue: 16, step: 0.5),
            .init(id: "size.minimapTileWidth", label: "Minimap Tile Width", group: .sizes, defaultNumber: 210, maxValue: 520),
            .init(id: "size.minimapKindBarHeight", label: "Minimap Kind Bar Height", group: .sizes, defaultNumber: 2, maxValue: 32),
            .init(id: "size.letterPillHeight", label: "Letter Pill Height", group: .sizes, defaultNumber: 18, maxValue: 100),
            .init(id: "size.letterPillMinWidth", label: "Letter Pill Minimum Width", group: .sizes, defaultNumber: 22, maxValue: 120),

            .init(id: "agentAttention.workspaceTabIcon.width", label: "Workspace Tab Icon Width", group: .agentAttention, defaultNumber: 13, maxValue: 80),
            .init(id: "agentAttention.workspaceTabIcon.height", label: "Workspace Tab Icon Height", group: .agentAttention, defaultNumber: 13, maxValue: 80),
            .init(id: "agentAttention.workspaceTabBorderWidth", label: "Workspace Tab Border Width", group: .agentAttention, defaultNumber: 1, maxValue: 16, step: 0.5),
            .init(id: "agentAttention.cardBorderWidth", label: "Card Border Width", group: .agentAttention, defaultNumber: 2, maxValue: 24, step: 0.5),
            .init(id: "agentAttention.paneBorderWidth", label: "Pane Border Width", group: .agentAttention, defaultNumber: 2, maxValue: 24, step: 0.5),
            .init(id: "agentAttention.minimapWorkspaceBorderWidth", label: "Minimap Workspace Border Width", group: .agentAttention, defaultNumber: 2, maxValue: 24, step: 0.5),
        ]
    }
}
