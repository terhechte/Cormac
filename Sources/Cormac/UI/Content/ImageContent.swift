import AppKit
import PDFKit

@MainActor
final class ImageContent: NSObject, WorkspaceEntryContent {
    let url: URL
    private let containerView = NSView()
    private let toolbar = NSView()
    private let filenameLabel = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let imageView = NSImageView()
    private let pdfView = PDFView()
    private let isPDF: Bool

    private(set) var title: String

    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?

    init(url: URL) {
        self.url = url
        self.title = url.lastPathComponent
        self.isPDF = url.pathExtension.lowercased() == "pdf"
        super.init()
        setupViews()
    }

    private func setupViews() {
        containerView.wantsLayer = true
        containerView.autoresizingMask = [.width, .height]

        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.6).cgColor

        filenameLabel.font = .systemFont(ofSize: 12, weight: .medium)
        filenameLabel.textColor = .secondaryLabelColor
        filenameLabel.lineBreakMode = .byTruncatingMiddle
        filenameLabel.stringValue = url.lastPathComponent

        let zoomOut = toolbarButton(title: "−", action: #selector(zoomOut))
        let zoomReset = toolbarButton(title: "1:1", action: #selector(zoomReset))
        let zoomIn = toolbarButton(title: "+", action: #selector(zoomIn))

        let toolStack = NSStackView(views: [filenameLabel, NSView(), zoomOut, zoomReset, zoomIn])
        toolStack.orientation = .horizontal
        toolStack.spacing = 8
        toolStack.alignment = .centerY
        toolStack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolStack)

        containerView.addSubview(toolbar)

        if isPDF {
            pdfView.document = PDFDocument(url: url)
            pdfView.autoScales = true
            pdfView.translatesAutoresizingMaskIntoConstraints = false
            containerView.addSubview(pdfView)

            NSLayoutConstraint.activate([
                pdfView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                pdfView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                pdfView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
                pdfView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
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
            containerView.addSubview(scrollView)

            NSLayoutConstraint.activate([
                scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                scrollView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
                scrollView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            ])
        }

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: containerView.topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 30),

            toolStack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 10),
            toolStack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            toolStack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
        ])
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

    // MARK: - WorkspaceEntryContent

    var view: NSView { containerView }

    var isProcessAlive: Bool { false }

    func makeFirstResponder() {
        let target: NSView = isPDF ? pdfView : scrollView
        target.window?.makeFirstResponder(target)
    }

    func willClose() {}
}
