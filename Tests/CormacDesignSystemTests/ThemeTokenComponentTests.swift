import CormacDesignSystem
import XCTest

final class ThemeTokenComponentTests: XCTestCase {
    func testComponentGroupingCollectsMixedAtomTypes() {
        let tokens = Dictionary(uniqueKeysWithValues: CormacThemeManager.tokens.map { ($0.id, $0) })

        XCTAssertEqual(tokens["color.sidebarIcon"]?.component, .sidebar)
        XCTAssertEqual(tokens["padding.sidebar.controlGap"]?.component, .sidebar)
        XCTAssertEqual(tokens["size.sidebarRowHeight"]?.component, .sidebar)

        XCTAssertEqual(tokens["color.diffAddedLineBackground"]?.component, .diff)
        XCTAssertEqual(tokens["size.diffLineHeight"]?.component, .diff)

        XCTAssertEqual(tokens["color.editorBackground"]?.component, .editor)
        XCTAssertEqual(tokens["color.terminalBackground"]?.component, .terminal)
    }

    func testUnscopedDesignAtomsRemainFoundations() {
        let tokens = Dictionary(uniqueKeysWithValues: CormacThemeManager.tokens.map { ($0.id, $0) })

        XCTAssertEqual(tokens["color.appBackground"]?.component, .foundations)
        XCTAssertEqual(tokens["spacing.medium"]?.component, .foundations)
        XCTAssertEqual(tokens["typography.body"]?.component, .foundations)
    }
}
