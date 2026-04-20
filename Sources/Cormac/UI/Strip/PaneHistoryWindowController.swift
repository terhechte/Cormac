import AppKit

/// Floating panel that shows the captured scrollback text from the
/// previous session for one pane. Read-only; standard ⌘C/⌘A work.
/// When a plausible last-run command is detected in the captured
/// text, a "Copy last command" button at the bottom puts it on the
/// pasteboard so the user can paste-and-rerun in a fresh shell.
@MainActor
final class PaneHistoryWindowController: NSWindowController, NSWindowDelegate {
    private let textView: NSTextView
    private let lastCommand: String?
    private let copyButton = NSButton(title: "", target: nil, action: nil)
    private var copyResetWorkItem: DispatchWorkItem?

    init(title: String, text: String) {
        let contentRect = NSRect(x: 0, y: 0, width: 720, height: 480)
        let panel = NSPanel(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .hudWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Last Session — \(title)"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        let container = NSView(frame: contentRect)
        container.autoresizingMask = [.width, .height]

        let footerHeight: CGFloat = 36
        let scroll = NSScrollView(frame: NSRect(
            x: 0,
            y: footerHeight,
            width: contentRect.width,
            height: contentRect.height - footerHeight
        ))
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = false
        scroll.borderType = .noBorder
        scroll.autoresizingMask = [.width, .height]
        scroll.drawsBackground = false

        let tv = NSTextView(frame: scroll.bounds)
        tv.autoresizingMask = [.width]
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: scroll.bounds.width, height: CGFloat.greatestFiniteMagnitude)
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = false
        tv.drawsBackground = false
        tv.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.textColor = .labelColor
        tv.string = text

        scroll.documentView = tv
        container.addSubview(scroll)

        let lastCommand = Self.extractLastCommand(from: text)
        self.textView = tv
        self.lastCommand = lastCommand

        let footer = NSView(frame: NSRect(x: 0, y: 0, width: contentRect.width, height: footerHeight))
        footer.autoresizingMask = [.width, .maxYMargin]
        container.addSubview(footer)

        panel.contentView = container

        super.init(window: panel)
        panel.delegate = self

        configureCopyButton(in: footer)

        DispatchQueue.main.async { [weak tv] in
            guard let tv else { return }
            tv.scrollToEndOfDocument(nil)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present(near referenceWindow: NSWindow?) {
        if let referenceWindow, let window {
            var frame = window.frame
            let refFrame = referenceWindow.frame
            frame.origin.x = refFrame.midX - frame.width / 2
            frame.origin.y = refFrame.midY - frame.height / 2
            window.setFrame(frame, display: false)
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Footer

    private func configureCopyButton(in footer: NSView) {
        copyButton.target = self
        copyButton.action = #selector(copyLastCommand(_:))
        copyButton.bezelStyle = .rounded
        copyButton.controlSize = .regular
        copyButton.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        copyButton.lineBreakMode = .byTruncatingTail
        copyButton.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(copyButton)

        NSLayoutConstraint.activate([
            copyButton.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 12),
            copyButton.trailingAnchor.constraint(lessThanOrEqualTo: footer.trailingAnchor, constant: -12),
            copyButton.centerYAnchor.constraint(equalTo: footer.centerYAnchor)
        ])

        if let lastCommand {
            copyButton.title = "Copy last command: \(Self.truncated(lastCommand, to: 80))"
            copyButton.toolTip = lastCommand
            copyButton.isEnabled = true
        } else {
            copyButton.title = "No last command detected"
            copyButton.isEnabled = false
        }
    }

    @objc private func copyLastCommand(_ sender: Any?) {
        guard let lastCommand else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(lastCommand, forType: .string)

        let previousTitle = "Copy last command: \(Self.truncated(lastCommand, to: 80))"
        copyButton.title = "Copied"
        copyResetWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.copyButton.title = previousTitle
        }
        copyResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    // MARK: - Last command extraction

    /// Walk the captured text backwards looking for a line that ends with
    /// a shell-prompt marker (`$`, `%`, `>`, `#`) followed by non-empty
    /// text. That text is treated as the last command the user typed.
    /// If the tail is just a bare prompt (shell returned to idle), keep
    /// walking back until we find one. Returns nil on no plausible match.
    static func extractLastCommand(from text: String) -> String? {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline })
        // Trim trailing blank lines.
        var idx = lines.count - 1
        while idx >= 0, lines[idx].trimmingCharacters(in: .whitespaces).isEmpty {
            idx -= 1
        }
        while idx >= 0 {
            let raw = String(lines[idx])
            if let command = commandFromPromptLine(raw), !command.isEmpty {
                return command
            }
            idx -= 1
            // Only look a short distance — last few lines, not full history.
            if idx < lines.count - 40 { break }
        }
        return nil
    }

    /// If `line` matches `<prompt><marker> <command>`, return the command.
    /// Markers recognised: `$`, `%`, `>`, `#`, optionally followed by a
    /// space. Must have non-empty text after the marker.
    private static func commandFromPromptLine(_ line: String) -> String? {
        let markers: [Character] = ["$", "%", ">", "#"]
        // Scan from the right to find the last prompt marker followed by
        // a space and then non-whitespace text. This avoids matching `$`
        // that appears inside command output.
        let chars = Array(line)
        var i = chars.count - 2
        while i > 0 {
            let c = chars[i]
            if markers.contains(c), chars[i + 1] == " " {
                let tail = String(chars[(i + 2)...]).trimmingCharacters(in: .whitespaces)
                if !tail.isEmpty { return tail }
            }
            i -= 1
        }
        return nil
    }

    private static func truncated(_ s: String, to max: Int) -> String {
        guard s.count > max else { return s }
        let end = s.index(s.startIndex, offsetBy: max)
        return String(s[..<end]) + "…"
    }
}
