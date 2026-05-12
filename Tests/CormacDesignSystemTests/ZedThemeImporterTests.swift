import AppKit
import CormacDesignSystem
import XCTest

final class ZedThemeImporterTests: XCTestCase {
    func testImportsAllThemesFromZedThemeFamily() throws {
        let json = """
        {
          "name": "Example Family",
          "author": "Example",
          "themes": [
            {
              "name": "Example Light",
              "appearance": "light",
              "style": {
                "accents": ["#39f"],
                "background": "#f0f0f0",
                "title_bar.background": "#eeeeee",
                "tab_bar.background": "#dddddd",
                "tab.inactive_background": "#cccccc",
                "tab.active_background": "#ffffff",
                "toolbar.background": "#fafafa",
                "element.selected": "#cccccc4d",
                "editor.background": "#ffffff",
                "editor.foreground": "#111111",
                "editor.active_line.background": "#22222212",
                "editor.gutter.background": "#f7f7f7",
                "editor.line_number": "#888888",
                "editor.selection_background": "#12345678",
                "editor.cursor": "#fedcba",
                "syntax.keyword": "#aa00ff",
                "syntax.function": "#0066cc",
                "syntax.string": "#008800",
                "syntax.comment": "#999999",
                "syntax.operator": "#ff00aa",
                "syntax.link_uri": "#0055ff",
                "syntax.title": "#cc5500",
                "terminal.background": "#101010",
                "terminal.foreground": "#fefefe",
                "terminal.cursor": "#abcdef",
                "terminal.ansi.red": "#ff5555",
                "terminal.ansi.bright_red": "#ff7777",
                "text": "#222222",
                "text.muted": "#777777",
                "icon.accent": "#339cff",
                "border.variant": "#bbbbbb",
                "border.focused": "#339cff",
                "pane.focused_border": "#339cff",
                "panel.background": "#eeeeee",
                "created.background": "#00ff0033",
                "created": "#00aa44",
                "deleted.background": "#ff000033",
                "deleted": "#cc2233",
                "warning": "#cc8800",
                "success": "#00aa44",
                "vim.normal.background": "#cc8800"
              }
            },
            {
              "name": "Example Dark",
              "appearance": "dark",
              "style": {
                "background": "#111",
                "editor.background": "#000000",
                "text": "#eeeeee"
              }
            }
          ]
        }
        """.data(using: .utf8)!

        let imported = try CormacThemeImporter.decodeThemeFiles(from: json)

        XCTAssertEqual(imported.map(\.name), ["Example Light", "Example Dark"])
        XCTAssertEqual(imported[0].colors["color.appBackground"], "#F0F0F0")
        XCTAssertEqual(imported[0].colors["color.stripBackground"], "#DDDDDD")
        XCTAssertEqual(imported[0].colors["color.cardBackground"], "#FFFFFF")
        XCTAssertEqual(imported[0].colors["color.activeBorder"], "#339CFF")
        XCTAssertEqual(imported[0].colors["color.diffAddedLineBackground"], "#00FF0033")
        XCTAssertEqual(imported[0].colors["color.diffAddedLineForeground"], "#00AA44")
        XCTAssertEqual(imported[0].colors["color.diffRemovedLineBackground"], "#FF000033")
        XCTAssertEqual(imported[0].colors["color.diffRemovedLineForeground"], "#CC2233")
        XCTAssertEqual(imported[0].colors["color.vimModeAccent"], "#CC8800")
        XCTAssertEqual(imported[0].colors["color.fileListBackground"], "#FFFFFF")
        XCTAssertEqual(imported[0].colors["color.fileListAlternateRowBackground"], "#22222212")
        XCTAssertEqual(imported[0].colors["color.fileListSelectedRowBackground"], "#CCCCCC4D")
        XCTAssertEqual(imported[0].colors["color.fileListFolderIcon"], "#339CFF")
        XCTAssertEqual(imported[0].colors["color.editorBackground"], "#FFFFFF")
        XCTAssertEqual(imported[0].colors["color.editorForeground"], "#111111")
        XCTAssertEqual(imported[0].colors["color.editorGutterBackground"], "#F7F7F7")
        XCTAssertEqual(imported[0].colors["color.editorLineNumber"], "#888888")
        XCTAssertEqual(imported[0].colors["color.editorActiveLineBackground"], "#22222212")
        XCTAssertEqual(imported[0].colors["color.editorSelectionBackground"], "#12345678")
        XCTAssertEqual(imported[0].colors["color.editorCursor"], "#FEDCBA")
        XCTAssertEqual(imported[0].colors["color.editorSyntaxKeyword"], "#AA00FF")
        XCTAssertEqual(imported[0].colors["color.editorSyntaxFunction"], "#0066CC")
        XCTAssertEqual(imported[0].colors["color.editorSyntaxString"], "#008800")
        XCTAssertEqual(imported[0].colors["color.editorSyntaxComment"], "#999999")
        XCTAssertEqual(imported[0].colors["color.editorSyntaxOperator"], "#FF00AA")
        XCTAssertEqual(imported[0].colors["color.editorSyntaxLinkUrl"], "#0055FF")
        XCTAssertEqual(imported[0].colors["color.editorSyntaxHeading"], "#CC5500")
        XCTAssertEqual(imported[0].colors["color.terminalBackground"], "#101010")
        XCTAssertEqual(imported[0].colors["color.terminalForeground"], "#FEFEFE")
        XCTAssertEqual(imported[0].colors["color.terminalCursor"], "#ABCDEF")
        XCTAssertEqual(imported[0].colors["color.terminalAnsiRed"], "#FF5555")
        XCTAssertEqual(imported[0].colors["color.terminalAnsiBrightRed"], "#FF7777")
        XCTAssertEqual(imported[1].colors["color.appBackground"], "#111111")
    }

    func testRejectsUnsupportedThemeJSON() {
        let json = #"{"name":"not enough"}"#.data(using: .utf8)!

        XCTAssertThrowsError(try CormacThemeImporter.decodeThemeFiles(from: json)) { error in
            XCTAssertEqual(error as? CormacThemeImportError, .unsupportedFormat)
        }
    }

    func testShortHexColorsAreNormalized() throws {
        let color = try XCTUnwrap(NSColor(cormacHex: "#abc"))
        XCTAssertEqual(color.cormacHexString, "#AABBCC")

        let transparent = try XCTUnwrap(NSColor(cormacHex: "#abcd"))
        XCTAssertEqual(transparent.cormacHexString, "#AABBCCDD")
    }
}
