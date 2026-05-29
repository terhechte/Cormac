import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// CLI flags parsed from `CommandLine.arguments`.
///
/// - `statePath`: alternate `state.json` to seed the initial `WorkspaceStore`.
///   When set, the usual `~/Library/Application Support/Cormac/state.json`
///   is bypassed and no persistence writes are attached, so the supplied
///   fixture stays byte-identical on disk.
/// - `outputPath`: once the window has had a beat to render, the main
///   window is captured to a PNG at this path and the app terminates.
///
/// Intended combined use: spin up the app against a known state, snap the
/// rendered UI to a file, exit — a screenshot harness for UI review.
struct CormacLaunchOptions {
    /// Which (if any) overlay to present before the screenshot harness
    /// snaps the window. Used to verify the SwiftUI overlay rewrites
    /// against fixture state without manual key chord choreography.
    enum ScreenshotOverlay: String {
        case palette
        case search
        case composer
        case gitReview = "git-review"
        case minimap
        case workspaceMinimap = "workspace-minimap"
    }

    var statePath: URL?
    var outputPath: URL?
    var screenshotOverlay: ScreenshotOverlay?

    static func parse(_ arguments: [String]) -> CormacLaunchOptions {
        var options = CormacLaunchOptions()
        var iterator = arguments.dropFirst().makeIterator()
        while let arg = iterator.next() {
            switch arg {
            case "--state":
                if let value = iterator.next() {
                    options.statePath = URL(fileURLWithPath: value)
                }
            case "--output":
                if let value = iterator.next() {
                    options.outputPath = URL(fileURLWithPath: value)
                }
            case "--screenshot-overlay":
                if let value = iterator.next() {
                    options.screenshotOverlay = ScreenshotOverlay(rawValue: value)
                }
            default:
                break
            }
        }
        return options
    }
}

enum WindowScreenshot {
    enum CaptureError: Error, CustomStringConvertible {
        case noWindowNumber
        case captureFailed
        case destinationFailed(URL)
        case finalizeFailed(URL)

        var description: String {
            switch self {
            case .noWindowNumber:
                return "window has no window number yet"
            case .captureFailed:
                return "CGWindowListCreateImage returned nil"
            case .destinationFailed(let url):
                return "could not create PNG destination at \(url.path)"
            case .finalizeFailed(let url):
                return "could not finalize PNG at \(url.path)"
            }
        }
    }

    @MainActor
    static func capture(_ window: NSWindow, to url: URL) throws {
        let windowID = CGWindowID(window.windowNumber)
        guard windowID != 0 else { throw CaptureError.noWindowNumber }
        guard let image = CGWindowListCreateImage(
            .null,
            .optionIncludingWindow,
            windowID,
            [.boundsIgnoreFraming, .bestResolution]
        ) else {
            throw CaptureError.captureFailed
        }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw CaptureError.destinationFailed(url)
        }
        CGImageDestinationAddImage(dest, image, nil)
        if !CGImageDestinationFinalize(dest) {
            throw CaptureError.finalizeFailed(url)
        }
    }
}
