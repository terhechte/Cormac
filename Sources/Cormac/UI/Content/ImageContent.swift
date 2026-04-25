import AppKit
import CormacVimBindings
import PDFKit
import UniformTypeIdentifiers

@MainActor
final class ImageContent: NSObject, WorkspaceEntryContent {
    private let containerView = DocumentDropView()
    private let toolbar = NSView()
    private let filenameLabel = NSTextField(labelWithString: "")
    private let contentHost = NSView()
    private let emptyStateView = NSView()
    private let openButton = NSButton(title: "Open Image / PDF", target: nil, action: nil)
    private let recentsTitleLabel = NSTextField(labelWithString: "Recents")
    private let recentsStack = NSStackView()
    private let scrollView = NSScrollView()
    private let imageView = NSImageView()
    private let pdfView = PDFView()
    private var toolbarHeightConstraint: NSLayoutConstraint?
    private var recentURLs: [URL]
    private var currentURL: URL?

    private(set) var title: String

    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?
    var onChooseDocument: (() -> Void)?
    var onDocumentSelected: ((URL) -> Void)?

    init(url: URL?, recentURLs: [URL] = []) {
        self.currentURL = url
        self.recentURLs = Array(recentURLs.prefix(10))
        self.title = url?.lastPathComponent ?? "Image / PDF"
        super.init()
        setupViews()
        if let url {
            loadDocument(url)
        } else {
            showEmptyState()
        }
    }

    func updateRecents(_ urls: [URL]) {
        recentURLs = Array(urls.prefix(10))
        if currentURL == nil {
            rebuildRecents()
        }
    }

    func displayDocument(_ url: URL, recentURLs: [URL]) {
        self.recentURLs = Array(recentURLs.prefix(10))
        loadDocument(url)
    }

    private var isPDF: Bool {
        currentURL?.pathExtension.lowercased() == "pdf"
    }

    private func setupViews() {
        containerView.wantsLayer = true
        containerView.autoresizingMask = [.width, .height]
        containerView.onDocumentDropped = { [weak self] url in
            self?.onDocumentSelected?(url)
        }

        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.6).cgColor

        filenameLabel.font = .systemFont(ofSize: 12, weight: .medium)
        filenameLabel.textColor = .secondaryLabelColor
        filenameLabel.lineBreakMode = .byTruncatingMiddle

        let zoomOut = toolbarButton(title: "-", action: #selector(zoomOut))
        let zoomReset = toolbarButton(title: "1:1", action: #selector(zoomReset))
        let zoomIn = toolbarButton(title: "+", action: #selector(zoomIn))

        let toolStack = NSStackView(views: [filenameLabel, NSView(), zoomOut, zoomReset, zoomIn])
        toolStack.orientation = .horizontal
        toolStack.spacing = 8
        toolStack.alignment = .centerY
        toolStack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolStack)

        contentHost.translatesAutoresizingMaskIntoConstraints = false
        contentHost.wantsLayer = true

        containerView.addSubview(toolbar)
        containerView.addSubview(contentHost)

        let toolbarHeight = toolbar.heightAnchor.constraint(equalToConstant: 30)
        toolbarHeightConstraint = toolbarHeight

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: containerView.topAnchor),
            toolbarHeight,

            toolStack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 10),
            toolStack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            toolStack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            contentHost.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            contentHost.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            contentHost.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            contentHost.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
        ])

        setupEmptyState()
    }

    private func setupEmptyState() {
        emptyStateView.translatesAutoresizingMaskIntoConstraints = false

        openButton.bezelStyle = .rounded
        openButton.controlSize = .large
        openButton.font = .systemFont(ofSize: 14, weight: .medium)
        openButton.target = self
        openButton.action = #selector(chooseDocument)

        recentsTitleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        recentsTitleLabel.textColor = .secondaryLabelColor
        recentsTitleLabel.alignment = .center

        recentsStack.orientation = .vertical
        recentsStack.spacing = 4
        recentsStack.alignment = .centerX
        recentsStack.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [openButton, recentsTitleLabel, recentsStack])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.alignment = .centerX
        stack.translatesAutoresizingMaskIntoConstraints = false
        emptyStateView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: emptyStateView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: emptyStateView.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: emptyStateView.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: emptyStateView.trailingAnchor, constant: -24),
            recentsStack.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
        ])
    }

    private func showEmptyState() {
        currentURL = nil
        title = "Image / PDF"
        toolbar.isHidden = true
        toolbarHeightConstraint?.constant = 0
        contentHost.subviews.forEach { $0.removeFromSuperview() }
        pdfView.document = nil
        imageView.image = nil
        scrollView.documentView = nil

        contentHost.addSubview(emptyStateView)
        NSLayoutConstraint.activate([
            emptyStateView.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            emptyStateView.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            emptyStateView.topAnchor.constraint(equalTo: contentHost.topAnchor),
            emptyStateView.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),
        ])
        rebuildRecents()
    }

    private func rebuildRecents() {
        recentsStack.arrangedSubviews.forEach { view in
            recentsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        recentsTitleLabel.isHidden = recentURLs.isEmpty
        recentsStack.isHidden = recentURLs.isEmpty

        for url in recentURLs.prefix(10) {
            let button = RecentDocumentButton(url: url, target: self, action: #selector(openRecent(_:)))
            button.bezelStyle = .inline
            button.isBordered = false
            button.font = .systemFont(ofSize: 12)
            button.contentTintColor = .secondaryLabelColor
            button.lineBreakMode = .byTruncatingMiddle
            button.toolTip = url.path
            recentsStack.addArrangedSubview(button)
        }
    }

    private func loadDocument(_ url: URL) {
        currentURL = url
        title = url.lastPathComponent
        filenameLabel.stringValue = url.lastPathComponent
        toolbar.isHidden = false
        toolbarHeightConstraint?.constant = 30
        contentHost.subviews.forEach { $0.removeFromSuperview() }
        pdfView.document = nil
        imageView.image = nil
        scrollView.documentView = nil

        if isPDF {
            pdfView.document = PDFDocument(url: url)
            pdfView.autoScales = true
            pdfView.translatesAutoresizingMaskIntoConstraints = false
            contentHost.addSubview(pdfView)

            NSLayoutConstraint.activate([
                pdfView.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
                pdfView.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
                pdfView.topAnchor.constraint(equalTo: contentHost.topAnchor),
                pdfView.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),
            ])
        } else {
            let image = NSImage(contentsOf: url)
            imageView.image = image
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.imageAlignment = .alignCenter
            if let image {
                imageView.frame = NSRect(origin: .zero, size: image.size)
            }

            scrollView.documentView = imageView
            scrollView.hasVerticalScroller = true
            scrollView.hasHorizontalScroller = true
            scrollView.allowsMagnification = true
            scrollView.minMagnification = 0.05
            scrollView.maxMagnification = 20
            scrollView.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 1.0)
            scrollView.drawsBackground = true
            scrollView.translatesAutoresizingMaskIntoConstraints = false
            contentHost.addSubview(scrollView)

            NSLayoutConstraint.activate([
                scrollView.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
                scrollView.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
                scrollView.topAnchor.constraint(equalTo: contentHost.topAnchor),
                scrollView.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),
            ])
        }
    }

    private func toolbarButton(title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .texturedRounded
        button.isBordered = false
        button.font = .systemFont(ofSize: 13, weight: .medium)
        button.contentTintColor = .secondaryLabelColor
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    @objc private func chooseDocument() {
        onChooseDocument?()
    }

    @objc private func openRecent(_ sender: NSButton) {
        guard let button = sender as? RecentDocumentButton else { return }
        onDocumentSelected?(button.url)
    }

    @objc func zoomIn() {
        if isPDF {
            pdfView.scaleFactor = min(pdfView.scaleFactor * 1.25, 20)
        } else {
            scrollView.magnification = min(scrollView.magnification * 1.25, 20)
        }
    }

    @objc func zoomOut() {
        if isPDF {
            pdfView.scaleFactor = max(pdfView.scaleFactor / 1.25, 0.05)
        } else {
            scrollView.magnification = max(scrollView.magnification / 1.25, 0.05)
        }
    }

    @objc func zoomReset() {
        if isPDF {
            pdfView.scaleFactor = 1.0
        } else {
            scrollView.magnification = 1.0
        }
    }

    private func scrollImageBy(x: CGFloat, y: CGFloat) {
        guard !isPDF, let documentView = scrollView.documentView else { return }
        let visible = scrollView.contentView.bounds
        let maxX = max(0, documentView.bounds.width - visible.width)
        let maxY = max(0, documentView.bounds.height - visible.height)
        let point = NSPoint(
            x: min(max(visible.origin.x + x, 0), maxX),
            y: min(max(visible.origin.y + y, 0), maxY)
        )
        scrollView.contentView.scroll(to: point)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func jumpImage(x: CGFloat? = nil, y: CGFloat? = nil) {
        guard !isPDF, let documentView = scrollView.documentView else { return }
        let visible = scrollView.contentView.bounds
        let maxX = max(0, documentView.bounds.width - visible.width)
        let maxY = max(0, documentView.bounds.height - visible.height)
        let point = NSPoint(
            x: min(max(x ?? visible.origin.x, 0), maxX),
            y: min(max(y ?? visible.origin.y, 0), maxY)
        )
        scrollView.contentView.scroll(to: point)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    // MARK: - WorkspaceEntryContent

    var view: NSView { containerView }

    var isProcessAlive: Bool { false }

    func makeFirstResponder() {
        guard currentURL != nil else {
            openButton.window?.makeFirstResponder(openButton)
            return
        }
        let target: NSView = isPDF ? pdfView : scrollView
        target.window?.makeFirstResponder(target)
    }

    func willClose() {}
}

extension ImageContent: VimCommandHandling {
    var vimCapabilities: VimCapabilities {
        [
            .verticalNavigation,
            .horizontalNavigation,
            .boundaryNavigation,
            .pageNavigation,
            .activation,
        ]
    }

    func handleVimCommand(_ command: VimCommand, context: VimCommandContext) -> VimCommandHandlingResult {
        switch command {
        case .move(.down, let count):
            if isPDF {
                for _ in 0..<count { pdfView.scrollLineDown(nil) }
            } else {
                scrollImageBy(x: 0, y: CGFloat(72 * count))
            }
            return .handled
        case .move(.up, let count):
            if isPDF {
                for _ in 0..<count { pdfView.scrollLineUp(nil) }
            } else {
                scrollImageBy(x: 0, y: CGFloat(-72 * count))
            }
            return .handled
        case .move(.right, let count):
            scrollImageBy(x: CGFloat(96 * count), y: 0)
            return .handled
        case .move(.left, let count):
            scrollImageBy(x: CGFloat(-96 * count), y: 0)
            return .handled
        case .page(.down, let count):
            if isPDF {
                for _ in 0..<count { pdfView.goToNextPage(nil) }
            } else {
                scrollImageBy(x: 0, y: scrollView.contentView.bounds.height * 0.85 * CGFloat(count))
            }
            return .handled
        case .page(.up, let count):
            if isPDF {
                for _ in 0..<count { pdfView.goToPreviousPage(nil) }
            } else {
                scrollImageBy(x: 0, y: -scrollView.contentView.bounds.height * 0.85 * CGFloat(count))
            }
            return .handled
        case .jump(.first, _):
            if isPDF {
                pdfView.goToFirstPage(nil)
            } else {
                jumpImage(y: 0)
            }
            return .handled
        case .jump(.last, _):
            if isPDF {
                pdfView.goToLastPage(nil)
            } else if let documentView = scrollView.documentView {
                jumpImage(y: max(0, documentView.bounds.height - scrollView.contentView.bounds.height))
            }
            return .handled
        case .jump(.lineStart, _):
            jumpImage(x: 0)
            return .handled
        case .jump(.lineEnd, _):
            if let documentView = scrollView.documentView {
                jumpImage(x: max(0, documentView.bounds.width - scrollView.contentView.bounds.width))
            }
            return .handled
        case .activate:
            if currentURL == nil {
                onChooseDocument?()
            } else {
                zoomReset()
            }
            return .handled
        default:
            return .ignored
        }
    }
}

private final class RecentDocumentButton: NSButton {
    let url: URL

    init(url: URL, target: AnyObject?, action: Selector) {
        self.url = url
        super.init(frame: .zero)
        title = url.lastPathComponent
        self.target = target
        self.action = action
    }

    required init?(coder: NSCoder) {
        nil
    }
}

@MainActor
private final class DocumentDropView: NSView {
    var onDocumentDropped: ((URL) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        documentURL(from: sender) == nil ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = documentURL(from: sender) else { return false }
        onDocumentDropped?(url)
        return true
    }

    private func documentURL(from draggingInfo: NSDraggingInfo) -> URL? {
        guard let urlString = draggingInfo.draggingPasteboard.string(forType: .fileURL),
              let url = URL(string: urlString),
              Self.isSupportedDocument(url) else {
            return nil
        }
        return url
    }

    private static func isSupportedDocument(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .pdf)
    }
}
