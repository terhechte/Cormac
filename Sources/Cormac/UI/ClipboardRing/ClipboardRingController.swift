import AppKit
import CormacDesignSystem
import SwiftUI

/// Modal palette listing the most recent Cormac-side clipboard entries.
/// Picks (Enter) replace the system pasteboard with the chosen entry and
/// paste it into whichever pane held focus before the modal opened.
@MainActor
final class ClipboardRingController: NSObject {
    static let contentWidth: CGFloat = 600
    static let contentHeight: CGFloat = 420

    private let viewModel = ClipboardRingViewModel()
    private let contentView: ClipboardRingContentView
    private weak var activeHost: WorkspaceOverlayHost?
    private var changeObserver: NSObjectProtocol?

    override init() {
        contentView = ClipboardRingContentView(
            frame: NSRect(x: 0, y: 0, width: Self.contentWidth, height: Self.contentHeight),
            viewModel: viewModel
        )
        super.init()
        viewModel.onDismiss = { [weak self] in self?.dismiss() }
    }

    func show(
        in host: WorkspaceOverlayHost?,
        onPick: @escaping (ClipboardRingEntry) -> Void
    ) {
        guard let host else { return }
        viewModel.bind(onPick: onPick)
        viewModel.refresh()

        changeObserver = NotificationCenter.default.addObserver(
            forName: ClipboardRing.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.viewModel.refresh()
            }
        }

        activeHost = host
        host.onDismiss = { [weak self] in self?.handleHostDismiss() }
        host.present(contentView, width: Self.contentWidth, height: Self.contentHeight)
        host.window?.makeFirstResponder(contentView)
    }

    func dismiss() {
        activeHost?.dismiss()
    }

    private func handleHostDismiss() {
        if let token = changeObserver {
            NotificationCenter.default.removeObserver(token)
            changeObserver = nil
        }
        viewModel.unbind()
        activeHost = nil
    }
}

@Observable
@MainActor
final class ClipboardRingViewModel {
    var query: String = ""
    var entries: [ClipboardRingEntry] = []
    var selection: Int = 0
    var sessionToken: Int = 0

    @ObservationIgnored var onDismiss: (() -> Void)?
    @ObservationIgnored var onPick: ((ClipboardRingEntry) -> Void)?

    func bind(onPick: @escaping (ClipboardRingEntry) -> Void) {
        self.onPick = onPick
        query = ""
        sessionToken &+= 1
    }

    func unbind() {
        onPick = nil
        entries = []
    }

    func refresh() {
        let snapshot = ClipboardRing.shared.snapshot()
        // Show newest first — that's what the user just copied.
        let reversed = Array(snapshot.reversed())
        let trimmed = query.trimmingCharacters(in: .whitespaces).lowercased()
        if trimmed.isEmpty {
            entries = reversed
        } else {
            entries = reversed.filter { $0.text.lowercased().contains(trimmed) }
        }
        if entries.indices.contains(selection) == false {
            // The previously selected entry was filtered out; restart at the top.
            selection = 0
        }
    }

    func moveSelection(by delta: Int) {
        guard !entries.isEmpty else { return }
        selection = max(0, min(entries.count - 1, selection + delta))
    }

    func runSelected() {
        guard entries.indices.contains(selection) else { return }
        let entry = entries[selection]
        let pick = onPick
        let dismiss = onDismiss
        dismiss?()
        pick?(entry)
    }
}

private struct ClipboardRingRootView: View {
    @Bindable var viewModel: ClipboardRingViewModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchRow
            Divider()
            list
            Divider()
            footer
        }
        .background(Color.clear)
        .task(id: viewModel.sessionToken) {
            searchFocused = true
        }
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            TextField("Filter clipboard history…", text: $viewModel.query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searchFocused)
                .onChange(of: viewModel.query) { _, _ in viewModel.refresh() }
                .onSubmit { viewModel.runSelected() }
                .onKeyPress(.upArrow) {
                    viewModel.moveSelection(by: -1)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    viewModel.moveSelection(by: 1)
                    return .handled
                }
                .onKeyPress { press in
                    guard let delta = press.cormacEmacsSelectionDelta else { return .ignored }
                    viewModel.moveSelection(by: delta)
                    return .handled
                }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var list: some View {
        if viewModel.entries.isEmpty {
            VStack(spacing: 6) {
                Spacer()
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 24))
                    .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                Text(viewModel.query.isEmpty ? "Clipboard history is empty" : "No clipboard entries match")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(viewModel.entries.enumerated()), id: \.element.id) { index, entry in
                            ClipboardRingRow(entry: entry, isSelected: index == viewModel.selection)
                                .id(index)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    viewModel.selection = index
                                }
                                .onTapGesture(count: 2) {
                                    viewModel.selection = index
                                    viewModel.runSelected()
                                }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: viewModel.selection) { _, new in
                    withAnimation(.linear(duration: 0.05)) {
                        proxy.scrollTo(new, anchor: .center)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("↵ paste into active pane  ·  ⎋ close")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            Spacer()
            Text("\(viewModel.entries.count) item\(viewModel.entries.count == 1 ? "" : "s")")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

private struct ClipboardRingRow: View {
    let entry: ClipboardRingEntry
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.previewLine)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(isSelected ? Color.white : Color(nsColor: .labelColor))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(secondaryText)
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color(nsColor: .secondaryLabelColor))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            Text(relativeTime)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(isSelected ? Color.white.opacity(0.75) : Color(nsColor: .tertiaryLabelColor))
                .frame(minWidth: 50, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .selectedContentBackgroundColor).opacity(isSelected ? 0.85 : 0))
                .padding(.horizontal, 8)
        )
    }

    private var secondaryText: String {
        let total = entry.text.count
        let lineCount = entry.text.split(whereSeparator: \.isNewline).count
        if lineCount > 1 {
            return "\(lineCount) lines · \(total) chars"
        }
        return "\(total) char\(total == 1 ? "" : "s")"
    }

    private var relativeTime: String {
        Self.formatter.localizedString(for: entry.capturedAt, relativeTo: Date())
    }

    private static let formatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()
}

@MainActor
private final class ClipboardRingContentView: CormacOverlayPanelView {
    private let hostingController: NSHostingController<ClipboardRingRootView>
    private let viewModel: ClipboardRingViewModel

    init(frame frameRect: NSRect, viewModel: ClipboardRingViewModel) {
        self.viewModel = viewModel
        hostingController = NSHostingController(
            rootView: ClipboardRingRootView(viewModel: viewModel)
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

    override func becomeFirstResponder() -> Bool {
        if let window {
            return window.makeFirstResponder(hostingController.view)
        }
        return super.becomeFirstResponder()
    }

    override func cancelOperation(_ sender: Any?) {
        viewModel.onDismiss?()
    }
}
