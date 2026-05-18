/// Capability flags describe what a card can do with vim-style commands.
/// The engine checks these before dispatching, so unsupported commands are
/// deterministic no-ops instead of leaking card-specific conditionals into
/// the parser.
public struct VimCapabilities: OptionSet, Sendable, Equatable {
    public let rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let verticalNavigation = VimCapabilities(rawValue: 1 << 0)
    public static let horizontalNavigation = VimCapabilities(rawValue: 1 << 1)
    public static let boundaryNavigation = VimCapabilities(rawValue: 1 << 2)
    public static let pageNavigation = VimCapabilities(rawValue: 1 << 3)
    public static let activation = VimCapabilities(rawValue: 1 << 4)
    public static let visualSelection = VimCapabilities(rawValue: 1 << 5)
    public static let clipboard = VimCapabilities(rawValue: 1 << 6)
    public static let deletion = VimCapabilities(rawValue: 1 << 7)
    public static let paste = VimCapabilities(rawValue: 1 << 8)
    public static let historyNavigation = VimCapabilities(rawValue: 1 << 9)
    public static let reload = VimCapabilities(rawValue: 1 << 10)
    public static let primaryInput = VimCapabilities(rawValue: 1 << 11)
    public static let staging = VimCapabilities(rawValue: 1 << 12)
    public static let stash = VimCapabilities(rawValue: 1 << 13)
    public static let commenting = VimCapabilities(rawValue: 1 << 14)
    public static let search = VimCapabilities(rawValue: 1 << 15)
    public static let cancellation = VimCapabilities(rawValue: 1 << 16)

    public static let navigation: VimCapabilities = [
        .verticalNavigation,
        .horizontalNavigation,
        .boundaryNavigation,
        .pageNavigation,
    ]

    public static let fileOperations: VimCapabilities = [
        .visualSelection,
        .clipboard,
        .deletion,
        .paste,
    ]

    public static let browserActions: VimCapabilities = [
        .historyNavigation,
        .reload,
        .primaryInput,
    ]

    public static let diffActions: VimCapabilities = [
        .staging,
        .stash,
        .deletion,
        .commenting,
        .clipboard,
        .reload,
        .search,
        .cancellation,
    ]
}
