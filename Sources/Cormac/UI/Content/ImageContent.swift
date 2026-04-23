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
    private let metadataStrip = NSView()
    private let metadataLabel = NSTextField(labelWithString: "")
    private let checkerboard = CheckerboardView()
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
        containerView.layer?.backgroundColor = Theme.canvas.cgColor

        // --- Toolbar
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = Theme.tint(.image, alpha: 0.12).cgColor
        let toolbarDivider = HairlineDivider(color: Theme.borderQuiet)
        toolbarDivider.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolbarDivider)

        filenameLabel.font = Typography.body(Typography.bodySize, weight: .medium)
        filenameLabel.textColor = Theme.textPrimary
        filenameLabel.lineBreakMode = .byTruncatingMiddle
        filenameLabel.stringValue = url.lastPathComponent
        filenameLabel.translatesAutoresizingMaskIntoConstraints = false

        let zoomOut = IconButton(iconName: "minus.magnifyingglass", size: 26)
        zoomOut.tooltip = "Zoom out"
        zoomOut.action = { [weak self] in self?.zoomOut() }
        let zoomReset = IconButton(iconName: "1.magnifyingglass", size: 26)
        zoomReset.tooltip = "Reset zoom"
        zoomReset.action = { [weak self] in self?.zoomReset() }
        let zoomIn = IconButton(iconName: "plus.magnifyingglass", size: 26)
        zoomIn.tooltip = "Zoom in"
        zoomIn.action = { [weak self] in self?.zoomIn() }
        zoomOut.translatesAutoresizingMaskIntoConstraints = false
        zoomReset.translatesAutoresizingMaskIntoConstraints = false
        zoomIn.translatesAutoresizingMaskIntoConstraints = false

        toolbar.addSubview(filenameLabel)
        toolbar.addSubview(zoomOut)
        toolbar.addSubview(zoomReset)
        toolbar.addSubview(zoomIn)
        containerView.addSubview(toolbar)

        // --- Content
        if isPDF {
            pdfView.document = PDFDocument(url: url)
            pdfView.autoScales = true
            pdfView.translatesAutoresizingMaskIntoConstraints = false
            pdfView.backgroundColor = Theme.canvas
            containerView.addSubview(pdfView)

            NSLayoutConstraint.activate([
                pdfView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                pdfView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                pdfView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
                pdfView.bottomAnchor.constraint(equalTo: metadataStrip.topAnchor),
            ])
        } else {
            checkerboard.translatesAutoresizingMaskIntoConstraints = false
            containerView.addSubview(checkerboard)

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
            scrollView.drawsBackground = false
            scrollView.translatesAutoresizingMaskIntoConstraints = false
            containerView.addSubview(scrollView)

            NSLayoutConstraint.activate([
                checkerboard.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                checkerboard.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                checkerboard.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
                checkerboard.bottomAnchor.constraint(equalTo: metadataStrip.topAnchor),

                scrollView.leadingAnchor.constraint(equalTo: checkerboard.leadingAnchor),
                scrollView.trailingAnchor.constraint(equalTo: checkerboard.trailingAnchor),
                scrollView.topAnchor.constraint(equalTo: checkerboard.topAnchor),
                scrollView.bottomAnchor.constraint(equalTo: checkerboard.bottomAnchor),
            ])
        }

        // --- Metadata strip
        metadataStrip.translatesAutoresizingMaskIntoConstraints = false
        metadataStrip.wantsLayer = true
        metadataStrip.layer?.backgroundColor = Theme.surface.cgColor
        let metadataDivider = HairlineDivider(color: Theme.borderQuiet)
        metadataDivider.translatesAutoresizingMaskIntoConstraints = false
        metadataStrip.addSubview(metadataDivider)

        metadataLabel.font = Typography.mono(Typography.technicalSize, weight: .regular)
        metadataLabel.textColor = Theme.textTertiary
        metadataLabel.lineBreakMode = .byTruncatingTail
        metadataLabel.translatesAutoresizingMaskIntoConstraints = false
        metadataLabel.stringValue = describeMetadata()
        metadataStrip.addSubview(metadataLabel)
        containerView.addSubview(metadataStrip)

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: containerView.topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 40),

            filenameLabel.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 16),
            filenameLabel.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            zoomIn.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            zoomIn.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            zoomReset.trailingAnchor.constraint(equalTo: zoomIn.leadingAnchor, constant: -2),
            zoomReset.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            zoomOut.trailingAnchor.constraint(equalTo: zoomReset.leadingAnchor, constant: -2),
            zoomOut.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            toolbarDivider.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor),
            toolbarDivider.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor),
            toolbarDivider.bottomAnchor.constraint(equalTo: toolbar.bottomAnchor),

            metadataStrip.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            metadataStrip.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            metadataStrip.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            metadataStrip.heightAnchor.constraint(equalToConstant: 24),

            metadataDivider.leadingAnchor.constraint(equalTo: metadataStrip.leadingAnchor),
            metadataDivider.trailingAnchor.constraint(equalTo: metadataStrip.trailingAnchor),
            metadataDivider.topAnchor.constraint(equalTo: metadataStrip.topAnchor),

            metadataLabel.leadingAnchor.constraint(equalTo: metadataStrip.leadingAnchor, constant: 16),
            metadataLabel.trailingAnchor.constraint(equalTo: metadataStrip.trailingAnchor, constant: -16),
            metadataLabel.centerYAnchor.constraint(equalTo: metadataStrip.centerYAnchor),
        ])
    }

    /// Compose filename · dimensions · size, middle-dot separated per design.
    private func describeMetadata() -> String {
        var parts: [String] = [url.lastPathComponent]
        if !isPDF, let image = NSImage(contentsOf: url) {
            let w = Int(image.size.width)
            let h = Int(image.size.height)
            if w > 0, h > 0 {
                parts.append("\(w) × \(h)")
            }
        }
        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let bytes = values.fileSize {
            parts.append(Self.byteFormatter.string(fromByteCount: Int64(bytes)))
        }
        return parts.joined(separator: " · ")
    }

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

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

// MARK: - CheckerboardView

/// Simple two-tone checkerboard used as a backdrop for transparent images.
@MainActor
private final class CheckerboardView: NSView {
    private let tile: CGFloat = 14

    override var isFlipped: Bool { true }
    override var wantsDefaultClipping: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let darker = Theme.surfaceInset.cgColor
        let lighter = Theme.surface.cgColor
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(darker)
        ctx.fill(dirtyRect)
        ctx.setFillColor(lighter)
        var y: CGFloat = 0
        while y < bounds.height {
            var x: CGFloat = 0
            var row = 0
            while x < bounds.width {
                if (Int(y / tile) + row) % 2 == 0 {
                    ctx.fill(CGRect(x: x, y: y, width: tile, height: tile))
                }
                x += tile
                row += 1
            }
            y += tile
        }
    }
}
