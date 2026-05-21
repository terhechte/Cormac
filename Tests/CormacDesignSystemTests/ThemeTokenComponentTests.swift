import AppKit
import CormacDesignSystem
import XCTest

final class ThemeTokenComponentTests: XCTestCase {
    func testDefaultThemeIsFallbackUnderUserOverrides() {
        let suiteName = "CormacThemeManagerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let manager = CormacThemeManager(defaults: defaults)
        manager.setDefaultTheme(
            CormacTheme(
                colors: ["color.appBackground": "#112233"],
                numbers: ["spacing.medium": 11]
            )
        )

        XCTAssertFalse(manager.hasOverrides)
        XCTAssertEqual(manager.colorHex(id: "color.appBackground", default: .white), "#112233")
        XCTAssertEqual(manager.numberValue(id: "spacing.medium", default: 8), 11)

        manager.setColor(id: "color.appBackground", hex: "#445566")
        manager.setNumber(id: "spacing.medium", value: 13)
        XCTAssertTrue(manager.hasOverrides)
        XCTAssertEqual(manager.colorHex(id: "color.appBackground", default: .white), "#445566")
        XCTAssertEqual(manager.numberValue(id: "spacing.medium", default: 8), 13)

        manager.resetAll()
        XCTAssertFalse(manager.hasOverrides)
        XCTAssertEqual(manager.colorHex(id: "color.appBackground", default: .white), "#112233")
        XCTAssertEqual(manager.numberValue(id: "spacing.medium", default: 8), 11)
    }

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
