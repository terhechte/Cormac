import AppKit
import CormacDesignSystem

/// Text-field-shaped control that captures a single keyboard chord.
///
/// Click to enter recording mode (the field highlights). The next
/// key-down event commits the chord and fires the target/action. Esc
/// cancels without committing. Pure modifier keys alone are ignored —
/// every commit needs a non-modifier key.
///
/// The embedding view is responsible for conflict detection; this
/// control just reports "user pressed X" via `didRecord`.
@MainActor
final class KeyRecorderView: NSView {
    var didRecord: ((ShortcutBinding) -> Void)?
    var didCancel: (() -> Void)?

    private let label = NSTextField(labelWithString: "")
    private(set) var binding: ShortcutBinding?
    private(set) var isRecording = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = CormacDesign.Radius.control
        layer?.borderWidth = 1
        updateAppearance()

        label.translatesAutoresizingMaskIntoConstraints = false
        label.alignment = .center
        label.font = .systemFont(ofSize: 12)
        label.textColor = .labelColor
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 140, height: 22)
    }

    override var acceptsFirstResponder: Bool {
        isRecording
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    func setBinding(_ binding: ShortcutBinding) {
        self.binding = binding
        refreshLabel()
    }

    func beginRecording() {
        guard !isRecording else { return }
        isRecording = true
        label.stringValue = "Press a key…"
        label.textColor = .secondaryLabelColor
        updateAppearance()
        window?.makeFirstResponder(self)
    }

    func endRecording() {
        isRecording = false
        refreshLabel()
        updateAppearance()
        if window?.firstResponder === self {
            window?.makeFirstResponder(nil)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if !isRecording {
            beginRecording()
        }
    }

    override func resignFirstResponder() -> Bool {
        if isRecording {
            isRecording = false
            refreshLabel()
            updateAppearance()
            didCancel?()
        }
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }

        if event.keyCode == 53 { // Esc
            endRecording()
            didCancel?()
            return
        }

        guard let keyEquivalent = event.charactersIgnoringModifiers, !keyEquivalent.isEmpty else {
            return
        }

        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let recorded = ShortcutBinding(keyEquivalent: keyEquivalent.lowercased(), modifiers: modifiers)
        binding = recorded
        isRecording = false
        refreshLabel()
        updateAppearance()
        if window?.firstResponder === self {
            window?.makeFirstResponder(nil)
        }
        didRecord?(recorded)
    }

    override func flagsChanged(with event: NSEvent) {
        // Swallow stray modifier-only events while recording so they
        // don't beep or propagate.
        if isRecording { return }
        super.flagsChanged(with: event)
    }

    override func drawFocusRingMask() {
        NSBezierPath(
            roundedRect: bounds,
            xRadius: CormacDesign.Radius.control,
            yRadius: CormacDesign.Radius.control
        ).fill()
    }

    override var focusRingMaskBounds: NSRect { bounds }

    private func refreshLabel() {
        if let binding, !binding.keyEquivalent.isEmpty {
            label.stringValue = CommandRouter.formatKeybind(binding)
            label.textColor = .labelColor
        } else {
            label.stringValue = "—"
            label.textColor = .tertiaryLabelColor
        }
    }

    private func updateAppearance() {
        if isRecording {
            layer?.backgroundColor = CormacDesign.Color.keyRecorderRecordingBackground.cgColor
            layer?.borderColor = NSColor.controlAccentColor.cgColor
        } else {
            layer?.backgroundColor = CormacDesign.Color.keyRecorderIdleBackground.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
}
