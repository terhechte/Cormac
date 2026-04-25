import AppKit
import CormacVimBindings
import WebKit

@MainActor
final class WebViewContent: NSObject, WorkspaceEntryContent, WKNavigationDelegate {
    private let containerView = NSView()
    private let webView: WKWebView
    private let toolbar = NSView()
    private let urlField = NSTextField()
    private let backButton = NSButton(title: "◀", target: nil, action: nil)
    private let forwardButton = NSButton(title: "▶", target: nil, action: nil)
    private let reloadButton = NSButton(title: "⟳", target: nil, action: nil)

    private(set) var title: String
    private var currentURL: URL?

    var onTitleChange: ((String) -> Void)?
    var onBecomeActive: (() -> Void)?

    private var titleObservation: NSKeyValueObservation?

    init(initialURL: URL?, title: String = "Web") {
        let configuration = WKWebViewConfiguration()
        self.webView = WKWebView(frame: .zero, configuration: configuration)
        self.title = title.isEmpty ? (initialURL?.host ?? "Web") : title
        self.currentURL = initialURL
        super.init()

        setupViews()
        webView.navigationDelegate = self
        titleObservation = webView.observe(\.title, options: [.new]) { [weak self] _, change in
            guard let self else { return }
            let newTitle = change.newValue?.flatMap { $0 } ?? ""
            MainActor.assumeIsolated {
                self.handlePageTitle(newTitle)
            }
        }

        if let initialURL {
            load(initialURL)
        }
    }

    deinit {
        titleObservation?.invalidate()
    }

    private func setupViews() {
        containerView.autoresizingMask = [.width, .height]
        containerView.wantsLayer = true

        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.6).cgColor

        for button in [backButton, forwardButton, reloadButton] {
            button.bezelStyle = .texturedRounded
            button.isBordered = false
            button.font = .systemFont(ofSize: 12, weight: .medium)
            button.contentTintColor = .secondaryLabelColor
            button.translatesAutoresizingMaskIntoConstraints = false
        }
        backButton.target = self
        backButton.action = #selector(goBack)
        forwardButton.target = self
        forwardButton.action = #selector(goForward)
        reloadButton.target = self
        reloadButton.action = #selector(reload)

        urlField.font = .systemFont(ofSize: 12)
        urlField.bezelStyle = .roundedBezel
        urlField.focusRingType = .none
        urlField.target = self
        urlField.action = #selector(commitURL)
        urlField.translatesAutoresizingMaskIntoConstraints = false
        urlField.placeholderString = "Enter a URL"
        urlField.stringValue = currentURL?.absoluteString ?? ""

        let navStack = NSStackView(views: [backButton, forwardButton, reloadButton, urlField])
        navStack.orientation = .horizontal
        navStack.spacing = 6
        navStack.alignment = .centerY
        navStack.translatesAutoresizingMaskIntoConstraints = false

        toolbar.addSubview(navStack)
        containerView.addSubview(toolbar)

        webView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(webView)

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: containerView.topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 32),

            navStack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 8),
            navStack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            navStack.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            backButton.widthAnchor.constraint(equalToConstant: 24),
            forwardButton.widthAnchor.constraint(equalToConstant: 24),
            reloadButton.widthAnchor.constraint(equalToConstant: 24),

            webView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            webView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            webView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
        ])
    }

    // MARK: - WorkspaceEntryContent

    var view: NSView { containerView }

    var isProcessAlive: Bool { false }

    func makeFirstResponder() {
        webView.window?.makeFirstResponder(webView)
    }

    func focusAddressBar() {
        guard let window = urlField.window ?? view.window else { return }
        window.makeFirstResponder(urlField)
        urlField.currentEditor()?.selectAll(nil)
    }

    func willClose() {
        webView.stopLoading()
    }

    var currentPageURL: URL? { currentURL }

    /// Scroll the first occurrence of `query` into view using WebKit's
    /// built-in find. Best-effort: if the query isn't on the page (or the
    /// page hasn't loaded), the call is a no-op. `window.find` highlights
    /// only transiently — good enough for "take me there," not for a
    /// persistent in-page highlight bar (would require CSS Highlight API
    /// which is still patchy on WKWebView).
    func scrollToMatch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let escaped = trimmed
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        let js = "window.find(\"\(escaped)\", false, false, true, false, false, false);"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private func scrollBy(x: CGFloat, y: CGFloat) {
        let js = "window.scrollBy({ left: \(Int(x)), top: \(Int(y)), behavior: 'auto' });"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private func scrollTo(x: String? = nil, y: String? = nil) {
        let xValue = x ?? "window.scrollX"
        let yValue = y ?? "window.scrollY"
        let js = "window.scrollTo({ left: \(xValue), top: \(yValue), behavior: 'auto' });"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Extract visible text content from the loaded document. Returns nil
    /// if nothing has loaded yet, or if the page doesn't expose a body
    /// (e.g. blank tab, error page). Runs asynchronously against WebKit
    /// — expect a few-millisecond roundtrip per call.
    func readVisibleText() async -> String? {
        let js = "document.body ? document.body.innerText : ''"
        do {
            let result = try await webView.evaluateJavaScript(js)
            let text = result as? String ?? ""
            return text.isEmpty ? nil : text
        } catch {
            return nil
        }
    }

    // MARK: - Navigation

    @objc private func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    @objc private func goForward() {
        if webView.canGoForward { webView.goForward() }
    }

    @objc private func reload() {
        webView.reload()
    }

    @objc private func commitURL() {
        let text = urlField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard let url = Self.resolveURL(from: text) else { return }
        load(url)
    }

    private func load(_ url: URL) {
        currentURL = url
        urlField.stringValue = url.absoluteString
        webView.load(URLRequest(url: url))
    }

    static func resolveURL(from text: String) -> URL? {
        if let url = URL(string: text), url.scheme != nil {
            return url
        }
        if text.hasPrefix("/") || text.hasPrefix("~") {
            let expanded = (text as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded)
        }
        if text.contains(".") && !text.contains(" ") {
            return URL(string: "https://\(text)")
        }
        return nil
    }

    // MARK: - Title observation

    private func handlePageTitle(_ newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != title else { return }
        title = trimmed
        onTitleChange?(trimmed)
    }

    // MARK: - WKNavigationDelegate

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            if let url = webView.url {
                self.currentURL = url
                self.urlField.stringValue = url.absoluteString
            }
        }
    }
}

extension WebViewContent: VimCommandHandling {
    var vimCapabilities: VimCapabilities {
        [
            .verticalNavigation,
            .horizontalNavigation,
            .boundaryNavigation,
            .pageNavigation,
            .activation,
            .historyNavigation,
            .reload,
            .primaryInput,
        ]
    }

    func handleVimCommand(_ command: VimCommand, context: VimCommandContext) -> VimCommandHandlingResult {
        switch command {
        case .move(.down, let count):
            scrollBy(x: 0, y: CGFloat(72 * count))
            return .handled
        case .move(.up, let count):
            scrollBy(x: 0, y: CGFloat(-72 * count))
            return .handled
        case .move(.right, let count):
            scrollBy(x: CGFloat(96 * count), y: 0)
            return .handled
        case .move(.left, let count):
            scrollBy(x: CGFloat(-96 * count), y: 0)
            return .handled
        case .page(.down, let count):
            scrollBy(x: 0, y: webView.bounds.height * 0.85 * CGFloat(count))
            return .handled
        case .page(.up, let count):
            scrollBy(x: 0, y: -webView.bounds.height * 0.85 * CGFloat(count))
            return .handled
        case .jump(.first, _):
            scrollTo(y: "0")
            return .handled
        case .jump(.last, _):
            scrollTo(y: "document.scrollingElement ? document.scrollingElement.scrollHeight : document.body.scrollHeight")
            return .handled
        case .jump(.lineStart, _):
            scrollTo(x: "0")
            return .handled
        case .jump(.lineEnd, _):
            scrollTo(x: "document.scrollingElement ? document.scrollingElement.scrollWidth : document.body.scrollWidth")
            return .handled
        case .history(.back):
            goBack()
            return .handled
        case .history(.forward):
            goForward()
            return .handled
        case .reload:
            reload()
            return .handled
        case .focusPrimaryInput:
            focusAddressBar()
            return .handled
        case .activate:
            focusAddressBar()
            return .handled
        default:
            return .ignored
        }
    }
}
