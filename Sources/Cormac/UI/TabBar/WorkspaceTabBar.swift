import AppKit

struct WorkspaceTabItem {
    let id: Workspace.ID
    let title: String
    let entryCount: Int
    let accentColor: NSColor
    let hasRunningProcess: Bool
    let isActive: Bool
}

@MainActor
final class WorkspaceTabBarView: NSView {
    var onSelectWorkspace: ((Workspace.ID) -> Void)?
    var onCloseWorkspace: ((Workspace.ID) -> Void)?
    var onCreateWorkspace: (() -> Void)?

    private let stackView = NSStackView()
    private let addButton = NSButton(title: "+", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.72).cgColor
        layer?.cornerRadius = 10
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 8
        stackView.translatesAutoresizingMaskIntoConstraints = false

        addButton.bezelStyle = .texturedRounded
        addButton.font = .systemFont(ofSize: 16, weight: .semibold)
        addButton.target = self
        addButton.action = #selector(handleCreateWorkspace)
        addButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(stackView)
        addSubview(addButton)

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            addButton.leadingAnchor.constraint(equalTo: stackView.trailingAnchor, constant: 8),
            addButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            addButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    func updateTabs(_ items: [WorkspaceTabItem]) {
        for arrangedSubview in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(arrangedSubview)
            arrangedSubview.removeFromSuperview()
        }

        for item in items {
            let tabView = WorkspaceTabButton(item: item)
            tabView.onSelect = { [weak self] in
                self?.onSelectWorkspace?(item.id)
            }
            tabView.onClose = { [weak self] in
                self?.onCloseWorkspace?(item.id)
            }
            stackView.addArrangedSubview(tabView)
        }
    }

    @objc private func handleCreateWorkspace() {
        onCreateWorkspace?()
    }
}

@MainActor
private final class WorkspaceTabButton: NSView {
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?

    private let selectButton = NSButton(title: "", target: nil, action: nil)
    private let closeButton = NSButton(title: "×", target: nil, action: nil)
    private let item: WorkspaceTabItem

    init(item: WorkspaceTabItem) {
        self.item = item
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setupViews()
        configure()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        let stackView = NSStackView()
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 4
        stackView.translatesAutoresizingMaskIntoConstraints = false

        selectButton.bezelStyle = item.isActive ? .rounded : .texturedRounded
        selectButton.font = .systemFont(ofSize: 12, weight: .medium)
        selectButton.target = self
        selectButton.action = #selector(handleSelect)

        closeButton.bezelStyle = .texturedRounded
        closeButton.font = .systemFont(ofSize: 11, weight: .semibold)
        closeButton.target = self
        closeButton.action = #selector(handleClose)

        stackView.addArrangedSubview(selectButton)
        stackView.addArrangedSubview(closeButton)

        addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private func configure() {
        let title = decoratedTitle()
        selectButton.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .foregroundColor: item.isActive ? NSColor.labelColor : NSColor.secondaryLabelColor,
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            ]
        )
        closeButton.contentTintColor = item.isActive ? item.accentColor : .secondaryLabelColor
    }

    override var intrinsicContentSize: NSSize {
        let width = selectButton.fittingSize.width + closeButton.fittingSize.width + 4
        let height = max(selectButton.fittingSize.height, closeButton.fittingSize.height)
        return NSSize(width: width, height: height)
    }

    private func decoratedTitle() -> String {
        let accent = "●"
        let running = item.hasRunningProcess ? " •" : ""
        return "\(accent) \(item.title) \(item.entryCount)\(running)"
    }

    @objc private func handleSelect() {
        onSelect?()
    }

    @objc private func handleClose() {
        onClose?()
    }
}
