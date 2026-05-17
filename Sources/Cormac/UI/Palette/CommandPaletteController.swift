import AppKit
import CormacDesignSystem
import SwiftUI

@MainActor
final class CommandPaletteController: NSObject {
    static let contentWidth: CGFloat = 600
    static let contentHeight: CGFloat = 420

    private let viewModel = CommandPaletteViewModel()
    private let contentView: CommandPaletteContentView
    private weak var activeHost: WorkspaceOverlayHost?

    override init() {
        contentView = CommandPaletteContentView(
            frame: NSRect(x: 0, y: 0, width: Self.contentWidth, height: Self.contentHeight),
            viewModel: viewModel
        )
        super.init()
        viewModel.onDismiss = { [weak self] in self?.dismiss() }
        viewModel.onRunCommand = { command in
            // Dispatch to the next runloop turn so the overlay fully
            // tears down before the action fires (some actions open
            // their own sheets/panels).
            DispatchQueue.main.async {
                command.handler()
            }
        }
    }

    func show(
        router: CommandRouter,
        in host: WorkspaceOverlayHost?,
        restrictTo section: Command.Section? = nil,
        placeholder: String = "Type a command…"
    ) {
        guard let host else { return }
        viewModel.bind(router: router, section: section, placeholder: placeholder)
        viewModel.refresh()

        activeHost = host
        host.onDismiss = { [weak self] in self?.handleHostDismiss() }
        host.present(contentView, width: Self.contentWidth, height: Self.contentHeight)
        host.window?.makeFirstResponder(contentView)
    }

    func dismiss() {
        activeHost?.dismiss()
    }

    private func handleHostDismiss() {
        viewModel.unbind()
        activeHost = nil
    }
}

@Observable
@MainActor
final class CommandPaletteViewModel {
    var query: String = ""
    var placeholder: String = "Type a command…"
    var results: [Command] = []
    var selection: Int = 0
    /// Bumped whenever the palette is re-shown so the SwiftUI tree can
    /// re-focus the search field via `.task(id:)`.
    var sessionToken: Int = 0

    @ObservationIgnored var router: CommandRouter?
    @ObservationIgnored var restrictedSection: Command.Section?
    @ObservationIgnored var onDismiss: (() -> Void)?
    @ObservationIgnored var onRunCommand: ((Command) -> Void)?

    func bind(router: CommandRouter, section: Command.Section?, placeholder: String) {
        self.router = router
        restrictedSection = section
        self.placeholder = placeholder
        query = ""
        selection = 0
        sessionToken &+= 1
    }

    func unbind() {
        router = nil
        restrictedSection = nil
        results = []
    }

    func refresh() {
        guard let router else {
            results = []
            return
        }
        results = router.search(query, restrictTo: restrictedSection)
        if selection >= results.count {
            selection = max(0, results.count - 1)
        }
    }

    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        selection = max(0, min(results.count - 1, selection + delta))
    }

    func runSelected() {
        guard results.indices.contains(selection) else { return }
        let command = results[selection]
        let dismiss = onDismiss
        let run = onRunCommand
        dismiss?()
        run?(command)
    }
}

private struct CommandPaletteRootView: View {
    @Bindable var viewModel: CommandPaletteViewModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchRow
            Divider()
            resultsList
        }
        .background(Color.clear)
        .task(id: viewModel.sessionToken) {
            searchFocused = true
        }
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.secondary)

            TextField(viewModel.placeholder, text: $viewModel.query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searchFocused)
                .onSubmit { viewModel.runSelected() }
                .onChange(of: viewModel.query) { _, _ in viewModel.refresh() }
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

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 2) {
                    ForEach(Array(viewModel.results.enumerated()), id: \.element.id) { index, command in
                        CommandResultRow(command: command, isSelected: index == viewModel.selection)
                            .id(index)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) {
                                viewModel.selection = index
                                viewModel.runSelected()
                            }
                            .onTapGesture {
                                viewModel.selection = index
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

private struct CommandResultRow: View {
    let command: Command
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(command.title)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? Color.white : Color(nsColor: .labelColor))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subtitleText)
                    .font(.system(size: 12))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color(nsColor: .secondaryLabelColor))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            if let hint = command.keybindHint, !hint.isEmpty {
                Text(hint)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color(nsColor: .secondaryLabelColor))
                    .frame(minWidth: 40, alignment: .trailing)
            }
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

    private var subtitleText: String {
        var parts: [String] = [command.section.title]
        if let subtitle = command.subtitle, !subtitle.isEmpty {
            parts.append(subtitle)
        }
        return parts.joined(separator: " · ")
    }
}

/// Root content view for the Command Palette. Hosts a SwiftUI palette on
/// top of a translucent panel surface. Owns a single cancel hook so the
/// overlay host's `cancelOperation` can reach the controller.
@MainActor
private final class CommandPaletteContentView: CormacOverlayPanelView {
    private let hostingController: NSHostingController<CommandPaletteRootView>
    private let viewModel: CommandPaletteViewModel

    init(frame frameRect: NSRect, viewModel: CommandPaletteViewModel) {
        self.viewModel = viewModel
        hostingController = NSHostingController(
            rootView: CommandPaletteRootView(viewModel: viewModel)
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
        // Forward focus into the SwiftUI hierarchy so the @FocusState
        // search field actually starts receiving keystrokes.
        if let window {
            return window.makeFirstResponder(hostingController.view)
        }
        return super.becomeFirstResponder()
    }

    override func cancelOperation(_ sender: Any?) {
        viewModel.onDismiss?()
    }
}
