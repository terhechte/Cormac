import AppKit
import Foundation

struct WorkspaceAccentColor: Codable, Sendable, Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    var nsColor: NSColor {
        NSColor(
            calibratedRed: red,
            green: green,
            blue: blue,
            alpha: alpha
        )
    }

    static func preset(_ index: Int) -> WorkspaceAccentColor {
        palette[index % palette.count]
    }

    private static let palette: [WorkspaceAccentColor] = [
        WorkspaceAccentColor(red: 0.16, green: 0.70, blue: 0.52),
        WorkspaceAccentColor(red: 0.18, green: 0.54, blue: 0.94),
        WorkspaceAccentColor(red: 0.94, green: 0.52, blue: 0.18),
        WorkspaceAccentColor(red: 0.78, green: 0.30, blue: 0.60),
        WorkspaceAccentColor(red: 0.00, green: 0.67, blue: 0.78),
        WorkspaceAccentColor(red: 0.92, green: 0.73, blue: 0.09),
    ]
}
