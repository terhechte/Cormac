import AppKit

/// Reusable diff styling primitives. Backs `Sources/CormacGitDiff/GitDiffView`
/// — exposed so any future diff-shaped surface (PR review, AI-generated
/// diffs, etc.) reuses the same colors, line heights, and chrome.
@MainActor
public enum CormacDiffStyling {
    public enum LineKind: Sendable {
        case added
        case removed
        case context
    }

    public static func applyFileContainerStyle(_ view: NSView) {
        view.applyCormacLayer(
            backgroundColor: CormacDesign.Color.diffFileBackground,
            cornerRadius: CormacDesign.CornerRadius.card,
            borderColor: CormacDesign.Color.elevatedBorder,
            borderWidth: 1
        )
    }

    public static func applyFileHeaderStyle(_ view: NSView) {
        view.applyCormacLayer(backgroundColor: CormacDesign.Color.diffFileHeaderBackground)
    }

    public static func applyHunkHeaderStyle(_ view: NSView) {
        view.applyCormacLayer(backgroundColor: CormacDesign.Color.diffHunkHeaderBackground)
    }

    public static func backgroundColor(for kind: LineKind) -> NSColor {
        switch kind {
        case .added:
            return readableAddedLineBackground()
        case .removed:
            return CormacDesign.Color.diffRemovedLineBackground
        case .context:
            return CormacDesign.Color.diffContextLineBackground
        }
    }

    public static func textColor(for kind: LineKind) -> NSColor {
        switch kind {
        case .added:
            return CormacDesign.Color.diffAddedLineForeground
        case .removed:
            return CormacDesign.Color.diffRemovedLineForeground
        case .context:
            return .labelColor
        }
    }

    public static func lineNumberLabel(_ value: Int?) -> NSTextField {
        let label = NSTextField(labelWithString: value.map(String.init) ?? "")
        label.applyCormacLabelStyle(.monospaceDigitSmall, color: .tertiaryLabelColor)
        label.alignment = .right
        label.applyCormacLayer(backgroundColor: CormacDesign.Color.diffLineNumberBackground)
        return label
    }

    public static func applyCommentIndicator(_ view: NSView) {
        view.layer?.borderColor = CormacDesign.Color.diffCommentIndicator.cgColor
        view.layer?.borderWidth = 1
    }

    public static func clearCommentIndicator(_ view: NSView) {
        view.layer?.borderWidth = 0
    }

    private static func readableAddedLineBackground() -> NSColor {
        let target = NSColor(calibratedRed: 0.04, green: 0.18, blue: 0.10, alpha: 1)
        return CormacDesign.Color.diffAddedLineBackground.blended(withFraction: 0.65, of: target) ?? target
    }
}
