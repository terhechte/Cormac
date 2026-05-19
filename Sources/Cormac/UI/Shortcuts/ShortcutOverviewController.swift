import AppKit
import CormacDesignSystem
import SwiftUI

struct ShortcutOverviewRow: Equatable {
    var key: String
    var action: String
}

struct ShortcutOverviewSection: Equatable {
    var title: String
    var rows: [ShortcutOverviewRow]
}

struct ShortcutOverviewSnapshot: Equatable {
    var title: String
    var activeCardTitle: String
    var activeCardSubtitle: String?
    var globalSections: [ShortcutOverviewSection]
    var activeCardSections: [ShortcutOverviewSection]
}

enum ShortcutOverviewPresentation {
    case pinned
    case held
}

@MainActor
final class ShortcutOverviewController: NSObject {
    private let overlayContentView = ShortcutOverviewContentView(
        frame: NSRect(x: 0, y: 0, width: 900, height: 600)
    )
    private weak var activeHost: WorkspaceOverlayHost?
    private var detachedWindowController: ShortcutOverviewWindowController?
    private var presentation: ShortcutOverviewPresentation?
    var onDismiss: (@MainActor () -> Void)?

    var isPresenting: Bool {
        isPresentingOverlay || isPresentingDetached
    }

    var isPresentingHeld: Bool {
        presentation == .held && isPresentingOverlay
    }

    func show(
        snapshot: ShortcutOverviewSnapshot,
        in host: WorkspaceOverlayHost?,
        presentation: ShortcutOverviewPresentation
    ) {
        guard let host else { return }
        dismissDetachedWindow()
        overlayContentView.update(snapshot: snapshot)
        overlayContentView.onDismiss = { [weak self] in self?.dismiss() }

        activeHost = host
        self.presentation = presentation
        host.onDismiss = { [weak self] in self?.handleHostDismiss() }
        host.presentWindowFilling(overlayContentView, inset: 22)
        host.window?.makeFirstResponder(overlayContentView)
    }

    func showDetached(snapshot: ShortcutOverviewSnapshot, near referenceWindow: NSWindow?) {
        activeHost?.dismiss()
        let controller = detachedWindowController ?? ShortcutOverviewWindowController()
        detachedWindowController = controller
        controller.onClose = { [weak self, weak controller] in
            guard let self, self.detachedWindowController === controller else { return }
            self.detachedWindowController = nil
            self.onDismiss?()
        }
        controller.show(snapshot: snapshot, near: referenceWindow)
    }

    func dismiss() {
        activeHost?.dismiss()
        dismissDetachedWindow()
    }

    func dismissIfHeld() {
        guard presentation == .held else { return }
        dismiss()
    }

    private var isPresentingOverlay: Bool {
        activeHost?.isPresenting(overlayContentView) == true
    }

    private var isPresentingDetached: Bool {
        detachedWindowController?.isPresenting == true
    }

    private func dismissDetachedWindow() {
        detachedWindowController?.close()
    }

    private func handleHostDismiss() {
        activeHost = nil
        presentation = nil
        onDismiss?()
    }
}

@MainActor
private final class ShortcutOverviewWindowController: NSWindowController, NSWindowDelegate {
    private let contentView = ShortcutOverviewContentView(
        frame: NSRect(x: 0, y: 0, width: 900, height: 600)
    )

    var onClose: (@MainActor () -> Void)?

    var isPresenting: Bool {
        window?.isVisible == true
    }

    init() {
        let contentRect = NSRect(x: 0, y: 0, width: 900, height: 600)
        let panel = ShortcutOverviewPanel(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Shortcuts"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 640, height: 440)
        panel.collectionBehavior = [.fullScreenAuxiliary]

        super.init(window: panel)
        panel.delegate = self
        panel.contentView = contentView
        contentView.onDismiss = { [weak self] in self?.close() }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(snapshot: ShortcutOverviewSnapshot, near referenceWindow: NSWindow?) {
        contentView.update(snapshot: snapshot)
        positionIfNeeded(near: referenceWindow)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(contentView)
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }

    private func positionIfNeeded(near referenceWindow: NSWindow?) {
        guard !isPresenting,
              let referenceWindow,
              let window else {
            return
        }
        var frame = window.frame
        let referenceFrame = referenceWindow.frame
        frame.origin.x = referenceFrame.midX - frame.width / 2
        frame.origin.y = referenceFrame.midY - frame.height / 2
        window.setFrame(frame, display: false)
    }
}

private final class ShortcutOverviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

@MainActor
private final class ShortcutOverviewContentView: CormacOverlayPanelView {
    private var hostingController: NSHostingController<ShortcutOverviewRootView>
    var onDismiss: (() -> Void)?

    override init(frame frameRect: NSRect) {
        hostingController = NSHostingController(
            rootView: ShortcutOverviewRootView(snapshot: .empty)
        )
        super.init(frame: frameRect)

        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    func update(snapshot: ShortcutOverviewSnapshot) {
        hostingController.rootView = ShortcutOverviewRootView(snapshot: snapshot)
    }

    override func cancelOperation(_ sender: Any?) {
        onDismiss?()
    }
}

private struct ShortcutOverviewRootView: View {
    let snapshot: ShortcutOverviewSnapshot

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                header
                Divider()
                ScrollView(.vertical, showsIndicators: true) {
                    overviewContent(width: proxy.size.width)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 22)
                }
            }
            .background(Color.clear)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(snapshot.title)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .labelColor))
                HStack(spacing: 8) {
                    Text(snapshot.activeCardTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(nsColor: .labelColor))
                    if let subtitle = snapshot.activeCardSubtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    }
                }
            }
            Spacer(minLength: 12)
            Text("Esc")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(nsColor: .labelColor).opacity(0.08))
                )
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 20)
    }

    @ViewBuilder
    private func overviewContent(width: CGFloat) -> some View {
        if width >= 880 {
            HStack(alignment: .top, spacing: 26) {
                globalColumn
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                activeCardColumn
                    .frame(width: min(430, max(330, width * 0.38)), alignment: .topLeading)
            }
        } else {
            VStack(alignment: .leading, spacing: 26) {
                activeCardColumn
                globalColumn
            }
        }
    }

    private var globalColumn: some View {
        VStack(alignment: .leading, spacing: 18) {
            columnHeader("App")
            LazyVGrid(
                columns: [
                    GridItem(.adaptive(minimum: 280, maximum: 360), spacing: 18, alignment: .top)
                ],
                alignment: .leading,
                spacing: 18
            ) {
                ForEach(Array(snapshot.globalSections.enumerated()), id: \.offset) { _, section in
                    ShortcutOverviewSectionView(section: section)
                }
            }
        }
    }

    private var activeCardColumn: some View {
        VStack(alignment: .leading, spacing: 18) {
            columnHeader("Active Card")
            ForEach(Array(snapshot.activeCardSections.enumerated()), id: \.offset) { _, section in
                ShortcutOverviewSectionView(section: section)
            }
        }
    }

    private func columnHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            .textCase(.uppercase)
    }
}

private struct ShortcutOverviewSectionView: View {
    let section: ShortcutOverviewSection

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(section.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(nsColor: .labelColor))

            if section.rows.isEmpty {
                Text("No card-specific shortcuts")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(section.rows.enumerated()), id: \.offset) { index, row in
                        ShortcutOverviewRowView(row: row)
                        if index < section.rows.count - 1 {
                            Divider()
                                .opacity(0.5)
                        }
                    }
                }
            }
        }
    }
}

private struct ShortcutOverviewRowView: View {
    let row: ShortcutOverviewRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(row.key)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color(nsColor: .labelColor))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(minWidth: 62, alignment: .trailing)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(nsColor: .labelColor).opacity(0.08))
                )

            Text(row.action)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .labelColor))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
    }
}

private extension ShortcutOverviewSnapshot {
    static let empty = ShortcutOverviewSnapshot(
        title: "Shortcuts",
        activeCardTitle: "No Active Card",
        activeCardSubtitle: nil,
        globalSections: [],
        activeCardSections: [
            ShortcutOverviewSection(title: "Active Card", rows: [])
        ]
    )
}
