import AppKit
import CormacDesignSystem
import SwiftUI

/// Modal overlay (presented through `WorkspaceOverlayHost`, like the
/// Command Palette) that lists every agent attention event currently
/// awaiting user input. Each row exposes the event's actions inline so the
/// user can approve/deny without dismissing first, and pressing Return
/// jumps to the originating pane.
@MainActor
final class AgentControlCenterController: NSObject {
    static let contentWidth: CGFloat = 640
    static let contentHeight: CGFloat = 480

    private let viewModel = AgentControlCenterViewModel()
    private let contentView: AgentControlCenterContentView
    private weak var activeHost: WorkspaceOverlayHost?
    private var attentionObserver: NSObjectProtocol?

    override init() {
        contentView = AgentControlCenterContentView(
            frame: NSRect(x: 0, y: 0, width: Self.contentWidth, height: Self.contentHeight),
            viewModel: viewModel
        )
        super.init()
        viewModel.onDismiss = { [weak self] in self?.dismiss() }
    }

    func show(
        in host: WorkspaceOverlayHost?,
        onActivate: @escaping (AgentAttentionEvent) -> Void
    ) {
        guard let host else { return }
        viewModel.bind(onActivate: onActivate)
        viewModel.refresh()

        attentionObserver = NotificationCenter.default.addObserver(
            forName: AgentAttentionCenter.didChange,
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
        if let token = attentionObserver {
            NotificationCenter.default.removeObserver(token)
            attentionObserver = nil
        }
        viewModel.unbind()
        activeHost = nil
    }
}

@Observable
@MainActor
final class AgentControlCenterViewModel {
    var events: [AgentAttentionEvent] = []
    var selection: Int = 0
    /// Bumped on each `show()` so SwiftUI re-focuses the panel.
    var sessionToken: Int = 0

    @ObservationIgnored var onDismiss: (() -> Void)?
    @ObservationIgnored var onActivate: ((AgentAttentionEvent) -> Void)?

    func bind(onActivate: @escaping (AgentAttentionEvent) -> Void) {
        self.onActivate = onActivate
        sessionToken &+= 1
    }

    func unbind() {
        onActivate = nil
        events = []
    }

    func refresh() {
        events = AgentAttentionCenter.shared.pendingEvents()
        if events.isEmpty {
            selection = 0
        } else if selection >= events.count {
            selection = events.count - 1
        }
    }

    func moveSelection(by delta: Int) {
        guard !events.isEmpty else { return }
        selection = max(0, min(events.count - 1, selection + delta))
    }

    func runSelected() {
        guard events.indices.contains(selection) else { return }
        let event = events[selection]
        let activate = onActivate
        let dismiss = onDismiss
        dismiss?()
        activate?(event)
    }

    func performAction(eventID: String, actionID: String) {
        AgentAttentionCenter.shared.resolve(eventID: eventID, actionID: actionID, text: nil)
        refresh()
    }

    func dismissEvent(eventID: String) {
        AgentAttentionCenter.shared.dismissFloatingWindow(eventID: eventID)
        refresh()
    }
}

private struct AgentControlCenterRootView: View {
    @Bindable var viewModel: AgentControlCenterViewModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            list
            Divider()
            footer
        }
        .background(Color.clear)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Color(nsColor: CormacDesign.Color.agentAttentionIcon))
            Text("Agents needing attention")
                .font(.system(size: 13, weight: .medium))
            Spacer()
            Text("\(viewModel.events.count) pending")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var list: some View {
        if viewModel.events.isEmpty {
            VStack(spacing: 6) {
                Spacer()
                Image(systemName: "checkmark.seal")
                    .font(.system(size: 28))
                    .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                Text("No agents need your attention")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(viewModel.events.enumerated()), id: \.element.id) { index, event in
                            AgentControlCenterRow(
                                event: event,
                                isSelected: index == viewModel.selection,
                                onApprove: { actionID in
                                    viewModel.performAction(eventID: event.id, actionID: actionID)
                                },
                                onDismiss: {
                                    viewModel.dismissEvent(eventID: event.id)
                                },
                                onJump: {
                                    viewModel.selection = index
                                    viewModel.runSelected()
                                }
                            )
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
            Text("↵ jump to pane  ·  ⎋ close")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

private struct AgentControlCenterRow: View {
    let event: AgentAttentionEvent
    let isSelected: Bool
    let onApprove: (String) -> Void
    let onDismiss: () -> Void
    let onJump: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(badgeText)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(badgeForeground)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(badgeBackground)
                    )
                Text(event.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Text(relativeTime)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            }
            Text(event.message)
                .font(.system(size: 12))
                .foregroundStyle(messageColor)
                .lineLimit(2)
                .truncationMode(.tail)
            if let detail = event.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            HStack(spacing: 6) {
                ForEach(event.actions ?? [], id: \.id) { action in
                    Button(action.label) {
                        onApprove(action.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(action.style == .destructive ? .red : (action.style == .primary ? .accentColor : Color(nsColor: .secondaryLabelColor)))
                }
                Spacer(minLength: 4)
                Button("Jump", action: onJump)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("Dismiss", action: onDismiss)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected
                      ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.55)
                      : Color(nsColor: .controlBackgroundColor).opacity(0.45))
                .padding(.horizontal, 8)
        )
    }

    private var badgeText: String {
        switch event.kind {
        case .permission: return "PERM"
        case .question: return "ASK"
        case .idle: return "IDLE"
        case .denied: return "DENY"
        case .stopped: return "STOP"
        case .unknown: return "AGENT"
        }
    }

    private var badgeBackground: Color {
        switch event.kind {
        case .permission: return Color.orange.opacity(0.25)
        case .question: return Color.blue.opacity(0.25)
        case .idle: return Color(nsColor: .secondaryLabelColor).opacity(0.18)
        case .denied, .stopped: return Color.red.opacity(0.22)
        case .unknown: return Color(nsColor: .secondaryLabelColor).opacity(0.18)
        }
    }

    private var badgeForeground: Color {
        Color(nsColor: .labelColor)
    }

    private var titleColor: Color {
        Color(nsColor: .labelColor)
    }

    private var messageColor: Color {
        Color(nsColor: .secondaryLabelColor)
    }

    private var relativeTime: String {
        Self.formatter.localizedString(for: event.createdAt, relativeTo: Date())
    }

    private static let formatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()
}

@MainActor
private final class AgentControlCenterContentView: CormacOverlayPanelView {
    private let hostingController: NSHostingController<AgentControlCenterRootView>
    private let viewModel: AgentControlCenterViewModel

    init(frame frameRect: NSRect, viewModel: AgentControlCenterViewModel) {
        self.viewModel = viewModel
        hostingController = NSHostingController(
            rootView: AgentControlCenterRootView(viewModel: viewModel)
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

    override func keyDown(with event: NSEvent) {
        if let delta = event.cormacEmacsSelectionDelta {
            viewModel.moveSelection(by: delta)
            return
        }

        let key = event.charactersIgnoringModifiers ?? ""
        switch key {
        case String(NSEvent.SpecialKey.upArrow.unicodeScalar):
            viewModel.moveSelection(by: -1)
        case String(NSEvent.SpecialKey.downArrow.unicodeScalar):
            viewModel.moveSelection(by: 1)
        case "\r", "\n":
            viewModel.runSelected()
        default:
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        viewModel.onDismiss?()
    }
}
