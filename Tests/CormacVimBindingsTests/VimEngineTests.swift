import CormacVimBindings
import XCTest

@MainActor
final class VimEngineTests: XCTestCase {
    func testInsertModePassesKeysThroughAndDoesNotMutateCardState() {
        assertScenario(
            before: CardState(cursor: 2, rowCount: 10),
            keys: "5j",
            capabilities: [.verticalNavigation],
            expected: CardState(cursor: 2, rowCount: 10),
            expectedMode: .insert,
            expectedDispositions: [.passedThrough, .passedThrough]
        )
    }

    func testModeToggleEntersNormalModeAndCountedMotionMovesDeterministically() {
        assertScenario(
            before: CardState(cursor: 0, rowCount: 10),
            keys: "<toggle>5j",
            capabilities: [.verticalNavigation],
            expected: CardState(cursor: 5, rowCount: 10),
            expectedMode: .normal,
            expectedDispositions: [.handled, .pending, .handled]
        )
    }

    func testCountsResetAfterEachHandledMotion() {
        assertScenario(
            before: CardState(cursor: 0, rowCount: 10),
            keys: "<toggle>5j2k",
            capabilities: [.verticalNavigation],
            expected: CardState(cursor: 3, rowCount: 10),
            expectedMode: .normal,
            expectedDispositions: [.handled, .pending, .handled, .pending, .handled]
        )
    }

    func testBoundaryCommandsUsePendingPrefixes() {
        assertScenario(
            before: CardState(cursor: 4, rowCount: 10),
            keys: "<toggle>Ggg",
            capabilities: [.boundaryNavigation],
            expected: CardState(cursor: 0, rowCount: 10),
            expectedMode: .normal,
            expectedDispositions: [.handled, .handled, .pending, .handled]
        )
    }

    func testVisualSelectionExtendsFromAnchorWithCountedMotion() {
        var expected = CardState(cursor: 4, rowCount: 10)
        expected.visualAnchor = 1
        expected.selection = [1, 2, 3, 4]

        assertScenario(
            before: CardState(cursor: 1, rowCount: 10, selection: [1]),
            keys: "<toggle>v3j",
            capabilities: [.verticalNavigation, .visualSelection],
            expected: expected,
            expectedMode: .visual,
            expectedDispositions: [.handled, .handled, .pending, .handled]
        )
    }

    func testCopySelectionLeavesVisualModeAndCopiesSelectedRows() {
        var expected = CardState(cursor: 3, rowCount: 10)
        expected.selection = [1, 2, 3]
        expected.clipboard = [1, 2, 3]

        assertScenario(
            before: CardState(cursor: 1, rowCount: 10, selection: [1]),
            keys: "<toggle>v2jy",
            capabilities: [.verticalNavigation, .visualSelection, .clipboard],
            expected: expected,
            expectedMode: .normal,
            expectedDispositions: [.handled, .handled, .pending, .handled, .handled]
        )
    }

    func testDeleteSelectionLeavesVisualModeAndRecordsDeletedRows() {
        var expected = CardState(cursor: 2, rowCount: 8)
        expected.selection = [0, 1, 2]
        expected.deleted = [0, 1, 2]

        assertScenario(
            before: CardState(cursor: 0, rowCount: 8, selection: [0]),
            keys: "<toggle>v2jd",
            capabilities: [.verticalNavigation, .visualSelection, .deletion],
            expected: expected,
            expectedMode: .normal,
            expectedDispositions: [.handled, .handled, .pending, .handled, .handled]
        )
    }

    func testUnsupportedVisualSelectionIsANoopButLaterNavigationStillWorks() {
        assertScenario(
            before: CardState(cursor: 0, rowCount: 10),
            keys: "<toggle>v3j",
            capabilities: [.verticalNavigation],
            expected: CardState(cursor: 3, rowCount: 10),
            expectedMode: .normal,
            expectedDispositions: [.handled, .unsupported, .pending, .handled]
        )
    }

    func testUnsupportedClipboardCommandClearsCountAndDoesNotMutateState() {
        assertScenario(
            before: CardState(cursor: 0, rowCount: 10, selection: [0]),
            keys: "<toggle>3y",
            capabilities: [.verticalNavigation],
            expected: CardState(cursor: 0, rowCount: 10, selection: [0]),
            expectedMode: .normal,
            expectedDispositions: [.handled, .pending, .unsupported]
        )
    }

    func testPasteDispatchesOnlyWhenCapabilityExists() {
        var expected = CardState(cursor: 0, rowCount: 10)
        expected.pasteCount = 1

        assertScenario(
            before: CardState(cursor: 0, rowCount: 10),
            keys: "<toggle>p",
            capabilities: [.paste],
            expected: expected,
            expectedMode: .normal,
            expectedDispositions: [.handled, .handled]
        )
    }

    func testSearchAndCancelDispatchWhenCapabilitiesExist() {
        var expected = CardState(cursor: 0, rowCount: 10)
        expected.searchCount = 1
        expected.cancelCount = 1

        assertScenario(
            before: CardState(cursor: 0, rowCount: 10),
            keys: "<toggle>/<escape>",
            capabilities: [.search, .cancellation],
            expected: expected,
            expectedMode: .normal,
            expectedDispositions: [.handled, .handled, .handled]
        )
    }

    func testEscapeExitsVisualModeBeforeDispatchingCancel() {
        var expected = CardState(cursor: 0, rowCount: 10, selection: [0])
        expected.cancelCount = 1

        assertScenario(
            before: CardState(cursor: 0, rowCount: 10),
            keys: "<toggle>v<escape><escape>",
            capabilities: [.visualSelection, .cancellation],
            expected: expected,
            expectedMode: .normal,
            expectedDispositions: [.handled, .handled, .handled, .handled]
        )
    }

    func testExplicitInsertCommandRestoresPassThroughBehavior() {
        assertScenario(
            before: CardState(cursor: 0, rowCount: 10),
            keys: "<toggle>i5j",
            capabilities: [.verticalNavigation],
            expected: CardState(cursor: 0, rowCount: 10),
            expectedMode: .insert,
            expectedDispositions: [.handled, .handled, .passedThrough, .passedThrough]
        )
    }

    private func assertScenario(
        before: CardState,
        keys: String,
        capabilities: VimCapabilities,
        expected: CardState,
        expectedMode: VimMode,
        expectedDispositions: [VimKeyHandlingDisposition],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let engine = VimEngine()
        let card = RecordingCard(state: before, capabilities: capabilities)
        let results = engine.handle(parseKeys(keys), target: card)

        XCTAssertEqual(card.state, expected, file: file, line: line)
        XCTAssertEqual(engine.mode, expectedMode, file: file, line: line)
        XCTAssertEqual(results.map(\.disposition), expectedDispositions, file: file, line: line)
        XCTAssertNil(engine.pendingCount, file: file, line: line)
    }

    private func parseKeys(_ input: String) -> [VimKeyStroke] {
        var keys: [VimKeyStroke] = []
        var remaining = input[...]
        while !remaining.isEmpty {
            if remaining.hasPrefix("<toggle>") {
                keys.append(.modeToggle)
                remaining.removeFirst("<toggle>".count)
                continue
            }
            if remaining.hasPrefix("<enter>") {
                keys.append(.enter)
                remaining.removeFirst("<enter>".count)
                continue
            }
            if remaining.hasPrefix("<escape>") {
                keys.append(.escape)
                remaining.removeFirst("<escape>".count)
                continue
            }
            keys.append(.character(remaining.removeFirst()))
        }
        return keys
    }
}

private struct CardState: Equatable {
    var cursor: Int
    var rowCount: Int
    var selection: Set<Int> = []
    var visualAnchor: Int?
    var clipboard: [Int] = []
    var deleted: [Int] = []
    var pasteCount = 0
    var searchCount = 0
    var cancelCount = 0

    init(
        cursor: Int,
        rowCount: Int,
        selection: Set<Int> = [],
        visualAnchor: Int? = nil,
        clipboard: [Int] = [],
        deleted: [Int] = [],
        pasteCount: Int = 0,
        searchCount: Int = 0,
        cancelCount: Int = 0
    ) {
        self.cursor = cursor
        self.rowCount = rowCount
        self.selection = selection
        self.visualAnchor = visualAnchor
        self.clipboard = clipboard
        self.deleted = deleted
        self.pasteCount = pasteCount
        self.searchCount = searchCount
        self.cancelCount = cancelCount
    }
}

@MainActor
private final class RecordingCard: VimCommandHandling {
    private(set) var state: CardState
    let vimCapabilities: VimCapabilities

    init(state: CardState, capabilities: VimCapabilities) {
        self.state = state
        self.vimCapabilities = capabilities
    }

    func handleVimCommand(_ command: VimCommand, context: VimCommandContext) -> VimCommandHandlingResult {
        switch command {
        case .move(let direction, let count):
            move(direction, count: count, mode: context.mode)
            return .handled
        case .jump(.first, let count):
            state.cursor = clamp((count ?? 1) - 1)
            refreshVisualSelectionIfNeeded(mode: context.mode)
            return .handled
        case .jump(.last, let count):
            if let count {
                state.cursor = clamp(count - 1)
            } else {
                state.cursor = clamp(state.rowCount - 1)
            }
            refreshVisualSelectionIfNeeded(mode: context.mode)
            return .handled
        case .jump(.lineStart, _):
            state.cursor = 0
            refreshVisualSelectionIfNeeded(mode: context.mode)
            return .handled
        case .jump(.lineEnd, _):
            state.cursor = clamp(state.rowCount - 1)
            refreshVisualSelectionIfNeeded(mode: context.mode)
            return .handled
        case .enterVisualMode:
            state.visualAnchor = state.cursor
            state.selection = [state.cursor]
            return .handled
        case .exitVisualMode:
            state.visualAnchor = nil
            return .handled
        case .copySelection:
            state.clipboard = state.selection.sorted()
            state.visualAnchor = nil
            return .handled
        case .deleteSelection:
            state.deleted = state.selection.sorted()
            state.visualAnchor = nil
            return .handled
        case .paste:
            state.pasteCount += 1
            return .handled
        case .search:
            state.searchCount += 1
            return .handled
        case .cancel:
            state.cancelCount += 1
            return .handled
        case .activate:
            return .handled
        case .page,
             .history,
             .reload,
             .focusPrimaryInput,
             .stageSelection,
             .stashSelection,
             .commentSelection,
             .enterInsertMode,
             .enterNormalMode:
            return .ignored
        }
    }

    private func move(_ direction: VimDirection, count: Int, mode: VimMode) {
        switch direction {
        case .up:
            state.cursor = clamp(state.cursor - count)
        case .down:
            state.cursor = clamp(state.cursor + count)
        case .left, .right:
            break
        }
        refreshVisualSelectionIfNeeded(mode: mode)
    }

    private func refreshVisualSelectionIfNeeded(mode: VimMode) {
        guard mode == .visual, let anchor = state.visualAnchor else { return }
        let lower = min(anchor, state.cursor)
        let upper = max(anchor, state.cursor)
        state.selection = Set(lower...upper)
    }

    private func clamp(_ value: Int) -> Int {
        min(max(0, value), max(0, state.rowCount - 1))
    }
}
