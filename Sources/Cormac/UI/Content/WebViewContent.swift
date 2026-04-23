import AppKit
import WebKit

@MainActor
final class WebViewContent: NSObject, WorkspaceEntryContent, WKNavigationDelegate {
    private let containerView = NSView()
    private let webView: WKWebView
    private let toolbar = NSView()
    private let urlBar = NSView()
    private let urlField = NSTextField()
    private let secureIcon = NSImageView()
    private let bookmarkButton = IconButton(iconName: "star", size: 26)
    private let backButton = IconButton(iconName: "chevron.left", size: 26)
    private let forwardButton = IconButton(iconName: "chevron.right", size: 26)
    private let reloadButton = IconButton(iconName: "arrow.clockwise", size: 26)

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
        containerView.layer?.backgroundColor = Theme.canvas.cgColor

        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = Theme.tint(.web, alpha: 0.12).cgColor

        let toolbarDivider = HairlineDivider(color: Theme.borderQuiet)
        toolbarDivider.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(toolbarDivider)

        backButton.tooltip = "Back"
        backButton.action = { [weak self] in self?.goBack() }
        forwardButton.tooltip = "Forward"
        forwardButton.action = { [weak self] in self?.goForward() }
        reloadButton.tooltip = "Reload"
        reloadButton.action = { [weak self] in self?.reload() }
        bookmarkButton.tooltip = "Bookmark"

        // URL bar styled as a rounded bordered well housing a secure icon +
        // editable field.
        urlBar.wantsLayer = true
        urlBar.layer?.cornerRadius = Theme.Radius.tile
        urlBar.layer?.cornerCurve = .continuous
        urlBar.layer?.borderWidth = 1
        urlBar.layer?.borderColor = Theme.borderQuiet.cgColor
        urlBar.layer?.backgroundColor = Theme.surfaceInset.cgColor
        urlBar.translatesAutoresizingMaskIntoConstraints = false

        let lockConfig = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        secureIcon.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?
            .withSymbolConfiguration(lockConfig)
        secureIcon.contentTintColor = Theme.accent(.web)
        secureIcon.translatesAutoresizingMaskIntoConstraints = false

        urlField.font = Typography.mono(Typography.monoSize, weight: .regular)
        urlField.textColor = Theme.textPrimary
        urlField.isBordered = false
        urlField.drawsBackground = false
        urlField.focusRingType = .none
        urlField.target = self
        urlField.action = #selector(commitURL)
        urlField.translatesAutoresizingMaskIntoConstraints = false
        urlField.placeholderString = "Enter a URL"
        urlField.stringValue = currentURL?.absoluteString ?? ""

        urlBar.addSubview(secureIcon)
        urlBar.addSubview(urlField)

        toolbar.addSubview(backButton)
        toolbar.addSubview(forwardButton)
        toolbar.addSubview(reloadButton)
        toolbar.addSubview(urlBar)
        toolbar.addSubview(bookmarkButton)
        containerView.addSubview(toolbar)

        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.setValue(Theme.canvas, forKey: "backgroundColor")
        containerView.addSubview(webView)

        backButton.translatesAutoresizingMaskIntoConstraints = false
        forwardButton.translatesAutoresizingMaskIntoConstraints = false
        reloadButton.translatesAutoresizingMaskIntoConstraints = false
        bookmarkButton.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: containerView.topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 40),

            backButton.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 8),
            backButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            forwardButton.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 2),
            forwardButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            reloadButton.leadingAnchor.constraint(equalTo: forwardButton.trailingAnchor, constant: 2),
            reloadButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            urlBar.leadingAnchor.constraint(equalTo: reloadButton.trailingAnchor, constant: 8),
            urlBar.trailingAnchor.constraint(equalTo: bookmarkButton.leadingAnchor, constant: -6),
            urlBar.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            urlBar.heightAnchor.constraint(equalToConstant: 26),

            secureIcon.leadingAnchor.constraint(equalTo: urlBar.leadingAnchor, constant: 10),
            secureIcon.centerYAnchor.constraint(equalTo: urlBar.centerYAnchor),
            secureIcon.widthAnchor.constraint(equalToConstant: 13),
            secureIcon.heightAnchor.constraint(equalToConstant: 13),

            urlField.leadingAnchor.constraint(equalTo: secureIcon.trailingAnchor, constant: 8),
            urlField.trailingAnchor.constraint(equalTo: urlBar.trailingAnchor, constant: -10),
            urlField.centerYAnchor.constraint(equalTo: urlBar.centerYAnchor),

            bookmarkButton.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            bookmarkButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),

            toolbarDivider.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor),
            toolbarDivider.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor),
            toolbarDivider.bottomAnchor.constraint(equalTo: toolbar.bottomAnchor),

            webView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            webView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            webView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
        ])

        refreshSecureIcon(for: currentURL)
    }

    private func refreshSecureIcon(for url: URL?) {
        let symbol = (url?.scheme == "https") ? "lock.fill" : "globe"
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        secureIcon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        secureIcon.contentTintColor = (url?.scheme == "https")
            ? Theme.accent(.terminal)
            : Theme.accent(.web)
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
        refreshSecureIcon(for: url)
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
                self.refreshSecureIcon(for: url)
            }
        }
    }
}
