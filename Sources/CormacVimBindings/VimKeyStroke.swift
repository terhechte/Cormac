public enum VimSpecialKey: String, Sendable, Equatable {
    case enter
    case escape
    case backspace
    case delete
    case tab
    case upArrow
    case downArrow
    case leftArrow
    case rightArrow
    case pageUp
    case pageDown
    case home
    case end
    case modeToggle
}

public enum VimKeyStroke: Sendable, Equatable {
    case character(Character)
    case special(VimSpecialKey)

    public static let enter = VimKeyStroke.special(.enter)
    public static let escape = VimKeyStroke.special(.escape)
    public static let backspace = VimKeyStroke.special(.backspace)
    public static let delete = VimKeyStroke.special(.delete)
    public static let tab = VimKeyStroke.special(.tab)
    public static let upArrow = VimKeyStroke.special(.upArrow)
    public static let downArrow = VimKeyStroke.special(.downArrow)
    public static let leftArrow = VimKeyStroke.special(.leftArrow)
    public static let rightArrow = VimKeyStroke.special(.rightArrow)
    public static let pageUp = VimKeyStroke.special(.pageUp)
    public static let pageDown = VimKeyStroke.special(.pageDown)
    public static let home = VimKeyStroke.special(.home)
    public static let end = VimKeyStroke.special(.end)
    public static let modeToggle = VimKeyStroke.special(.modeToggle)

    public static func characters(_ string: String) -> [VimKeyStroke] {
        string.map { .character($0) }
    }
}
