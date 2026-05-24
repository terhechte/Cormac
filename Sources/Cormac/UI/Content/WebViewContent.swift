import AppKit
import CormacDesignSystem
import CormacVimBindings
import WebKit

@MainActor
final class WebViewContent: NSObject, WorkspaceEntryContent, WKNavigationDelegate {
    private let containerView = NSView()
    private let webView: WKWebView
    private let toolbar = CormacToolbarView()
    private let urlField = NSTextField()
    private let backButton = NSButton(title: "◀", target: nil, action: nil)
    private let forwardButton = NSButton(title: "▶", target: nil, action: nil)
    private let reloadButton = NSButton(title: "⟳", target: nil, action: nil)

    private(set) var title: String
    private var currentURL: URL?

    var onTitleChange: ((String) -> Void)?
    var onURLChange: ((URL) -> Void)?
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

        for button in [backButton, forwardButton, reloadButton] {
            button.applyCormacButtonStyle(.toolbar)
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
    var canGoBack: Bool { webView.canGoBack }
    var canGoForward: Bool { webView.canGoForward }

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

    func browserState(maxElements: Int = 120, maxTextLength: Int = 8_000) async -> CormacBrowserToolResult {
        let text = await readVisibleText().map { Self.truncated($0, to: maxTextLength) }
        return CormacBrowserToolResult(
            message: "Browser state",
            url: currentURL?.absoluteString,
            title: title,
            text: text,
            elements: await interactiveElements(maxElements: maxElements)
        )
    }

    func browserNavigate(to url: URL) async -> CormacBrowserToolResult {
        load(url)
        return CormacBrowserToolResult(
            message: "Navigating to \(url.absoluteString)",
            url: url.absoluteString,
            title: title
        )
    }

    func browserSearch(query: String, engine: String?) async -> CormacBrowserToolResult {
        let normalizedEngine = (engine ?? "duckduckgo").lowercased()
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let urlString: String
        switch normalizedEngine {
        case "google":
            urlString = "https://www.google.com/search?q=\(encoded)"
        case "bing":
            urlString = "https://www.bing.com/search?q=\(encoded)"
        default:
            urlString = "https://duckduckgo.com/?q=\(encoded)"
        }
        guard let url = URL(string: urlString) else {
            return CormacBrowserToolResult(message: "Could not build search URL.")
        }
        load(url)
        return CormacBrowserToolResult(
            message: "Searching for \(query)",
            url: url.absoluteString,
            title: title
        )
    }

    func browserGoBack() async -> CormacBrowserToolResult {
        goBack()
        return CormacBrowserToolResult(message: "Went back", url: currentURL?.absoluteString, title: title)
    }

    func browserWait(seconds: Double) async -> CormacBrowserToolResult {
        let clamped = min(max(seconds, 0), 30)
        if clamped > 0 {
            try? await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
        }
        return await browserState(maxElements: 120, maxTextLength: 8_000)
    }

    func browserClick(index: Int) async throws -> CormacBrowserToolResult {
        let value = try await evaluateBrowserJavaScript(Self.clickJavaScript(index: index))
        try Self.throwIfBrowserScriptError(value)
        return CormacBrowserToolResult(
            message: "Clicked element \(index)",
            url: currentURL?.absoluteString,
            title: title,
            value: Self.stringValue(from: value),
            elements: await interactiveElements(maxElements: 120)
        )
    }

    func browserInput(index: Int, text: String) async throws -> CormacBrowserToolResult {
        let value = try await evaluateBrowserJavaScript(Self.inputJavaScript(index: index, text: text))
        try Self.throwIfBrowserScriptError(value)
        return CormacBrowserToolResult(
            message: "Input text into element \(index)",
            url: currentURL?.absoluteString,
            title: title,
            value: Self.stringValue(from: value)
        )
    }

    func browserScroll(direction: String, amount: Int?) async -> CormacBrowserToolResult {
        let rawAmount = amount ?? Int(webView.bounds.height * 0.85)
        let signedAmount: Int
        switch direction.lowercased() {
        case "up", "backward", "previous":
            signedAmount = -abs(rawAmount)
        case "left":
            scrollBy(x: CGFloat(-abs(rawAmount)), y: 0)
            return CormacBrowserToolResult(message: "Scrolled left", url: currentURL?.absoluteString, title: title)
        case "right":
            scrollBy(x: CGFloat(abs(rawAmount)), y: 0)
            return CormacBrowserToolResult(message: "Scrolled right", url: currentURL?.absoluteString, title: title)
        default:
            signedAmount = abs(rawAmount)
        }
        scrollBy(x: 0, y: CGFloat(signedAmount))
        return CormacBrowserToolResult(message: "Scrolled \(direction)", url: currentURL?.absoluteString, title: title)
    }

    func browserFindText(_ text: String) async -> CormacBrowserToolResult {
        scrollToMatch(text)
        return CormacBrowserToolResult(message: "Searched in page for \(text)", url: currentURL?.absoluteString, title: title)
    }

    func browserSendKeys(_ keys: String) async throws -> CormacBrowserToolResult {
        let value = try await evaluateBrowserJavaScript(Self.sendKeysJavaScript(keys: keys))
        try Self.throwIfBrowserScriptError(value)
        return CormacBrowserToolResult(
            message: "Sent keys: \(keys)",
            url: currentURL?.absoluteString,
            title: title,
            value: Self.stringValue(from: value)
        )
    }

    func browserEvaluate(_ script: String) async throws -> CormacBrowserToolResult {
        let value = try await evaluateBrowserJavaScript(script)
        return CormacBrowserToolResult(
            message: "Evaluated JavaScript",
            url: currentURL?.absoluteString,
            title: title,
            value: Self.stringValue(from: value)
        )
    }

    func browserExtract(selector: String?, includeHTML: Bool, maxTextLength: Int) async -> CormacBrowserToolResult {
        let selectorLiteral = selector.map(Self.javaScriptStringLiteral) ?? "null"
        let js = """
        (() => {
          const selector = \(selectorLiteral);
          const root = selector ? document.querySelector(selector) : document.body;
          if (!root) return { error: "No element matched selector." };
          return {
            text: (root.innerText || root.textContent || "").trim(),
            html: \(includeHTML ? "root.outerHTML || ''" : "''")
          };
        })()
        """
        do {
            let value = try await evaluateBrowserJavaScript(js)
            if let dict = value as? [String: Any], let error = dict["error"] as? String {
                return CormacBrowserToolResult(message: error, url: currentURL?.absoluteString, title: title)
            }
            let dict = value as? [String: Any]
            let text = (dict?["text"] as? String).map { Self.truncated($0, to: maxTextLength) }
            let html = includeHTML ? (dict?["html"] as? String).map { Self.truncated($0, to: maxTextLength) } : nil
            return CormacBrowserToolResult(
                message: "Extracted page content",
                url: currentURL?.absoluteString,
                title: title,
                text: text,
                html: html
            )
        } catch {
            return CormacBrowserToolResult(message: error.localizedDescription, url: currentURL?.absoluteString, title: title)
        }
    }

    func browserDropdownOptions(index: Int) async throws -> CormacBrowserToolResult {
        let value = try await evaluateBrowserJavaScript(Self.dropdownOptionsJavaScript(index: index))
        try Self.throwIfBrowserScriptError(value)
        let options = (value as? [[String: Any]] ?? []).compactMap(Self.dropdownOption(from:))
        return CormacBrowserToolResult(
            message: "Dropdown options for element \(index)",
            url: currentURL?.absoluteString,
            title: title,
            options: options
        )
    }

    func browserSelectDropdown(index: Int, value: String) async throws -> CormacBrowserToolResult {
        let result = try await evaluateBrowserJavaScript(Self.selectDropdownJavaScript(index: index, value: value))
        try Self.throwIfBrowserScriptError(result)
        return CormacBrowserToolResult(
            message: "Selected dropdown option for element \(index)",
            url: currentURL?.absoluteString,
            title: title,
            value: Self.stringValue(from: result)
        )
    }

    func browserScreenshot(to path: String) async throws -> CormacBrowserToolResult {
        let image: NSImage = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<NSImage, Error>) in
            webView.takeSnapshot(with: nil) { image, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let image else {
                    continuation.resume(throwing: CocoaError(.fileNoSuchFile))
                    return
                }
                continuation.resume(returning: image)
            }
        }
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: url, options: Data.WritingOptions.atomic)
        return CormacBrowserToolResult(
            message: "Saved screenshot",
            url: currentURL?.absoluteString,
            title: title,
            screenshotPath: url.path
        )
    }

    func browserUploadFile(index: Int, path: String) async -> CormacBrowserToolResult {
        CormacBrowserToolResult(
            message: "upload_file is not available for Cormac WebView cards because WebKit does not allow programmatic file input selection. Use the page's file picker manually.",
            url: currentURL?.absoluteString,
            title: title,
            value: "\(index):\(path)"
        )
    }

    // MARK: - Navigation

    @objc func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    @objc func goForward() {
        if webView.canGoForward { webView.goForward() }
    }

    @objc func reload() {
        webView.reload()
    }

    @objc private func commitURL() {
        let text = urlField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard let url = Self.resolveURL(from: text) else { return }
        load(url)
    }

    private func load(_ url: URL) {
        updateCurrentURL(url)
        urlField.stringValue = url.absoluteString
        webView.load(URLRequest(url: url))
    }

    private func updateCurrentURL(_ url: URL) {
        let previousURL = currentURL
        currentURL = url
        if previousURL != url {
            onURLChange?(url)
        }
    }

    static func resolveURL(from text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if let url = URL(string: text), let scheme = url.scheme {
            let lowercasedScheme = scheme.lowercased()
            if lowercasedScheme != "localhost" || text.contains("://") {
                return url
            }
        }
        if text.hasPrefix("/") || text.hasPrefix("~") {
            let expanded = (text as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded)
        }
        if Self.looksLikeLocalHost(text) {
            return URL(string: "http://\(text)")
        }
        if Self.looksLikeHost(text) {
            return URL(string: "https://\(text)")
        }
        return Self.searchURL(for: text)
    }

    private static func looksLikeHost(_ text: String) -> Bool {
        guard !text.contains(where: { $0.isWhitespace }) else { return false }
        if looksLikeLocalHost(text) { return true }
        return text.contains(".")
    }

    private static func looksLikeLocalHost(_ text: String) -> Bool {
        guard !text.contains(where: { $0.isWhitespace }) else { return false }
        let lowercased = text.lowercased()
        if lowercased == "localhost"
            || lowercased.hasPrefix("localhost:")
            || lowercased.hasPrefix("localhost/") {
            return true
        }
        if lowercased.range(
            of: #"^\d{1,3}(\.\d{1,3}){3}(:\d+)?(/.*)?$"#,
            options: .regularExpression
        ) != nil {
            return true
        }
        return false
    }

    private static func searchURL(for query: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "duckduckgo.com"
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        return components.url
    }

    // MARK: - Title observation

    private func handlePageTitle(_ newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != title else { return }
        title = trimmed
        onTitleChange?(trimmed)
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.targetFrame?.isMainFrame != false,
           let url = navigationAction.request.url {
            updateCurrentURL(url)
            urlField.stringValue = url.absoluteString
        }
        decisionHandler(.allow)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            if let url = webView.url {
                self.updateCurrentURL(url)
                self.urlField.stringValue = url.absoluteString
            }
        }
    }
}

private extension WebViewContent {
    static let interactableSelector = """
    a[href], button, input:not([type="hidden"]), textarea, select, summary, [role="button"], [role="link"], [tabindex]:not([tabindex="-1"]), [contenteditable="true"]
    """

    func interactiveElements(maxElements: Int) async -> [CormacBrowserElement] {
        do {
            let value = try await evaluateBrowserJavaScript(Self.elementsJavaScript(maxElements: maxElements))
            return (value as? [[String: Any]] ?? []).compactMap(Self.element(from:))
        } catch {
            return []
        }
    }

    func evaluateBrowserJavaScript(_ script: String) async throws -> Any? {
        try await webView.evaluateJavaScript(script)
    }

    static func elementsJavaScript(maxElements: Int) -> String {
        """
        (() => {
          \(browserScriptPrelude)
          return candidates().slice(0, \(max(1, maxElements))).map((el, index) => describe(el, index));
        })()
        """
    }

    static func clickJavaScript(index: Int) -> String {
        """
        (() => {
          \(browserScriptPrelude)
          const el = candidates()[\(index)];
          if (!el) return { error: "No interactable element at index \(index)." };
          el.scrollIntoView({ block: "center", inline: "center" });
          try { el.focus({ preventScroll: true }); } catch (_) { try { el.focus(); } catch (_) {} }
          el.click();
          return describe(el, \(index));
        })()
        """
    }

    static func inputJavaScript(index: Int, text: String) -> String {
        let literal = javaScriptStringLiteral(text)
        return """
        (() => {
          \(browserScriptPrelude)
          const el = candidates()[\(index)];
          const text = \(literal);
          if (!el) return { error: "No interactable element at index \(index)." };
          el.scrollIntoView({ block: "center", inline: "center" });
          try { el.focus({ preventScroll: true }); } catch (_) { try { el.focus(); } catch (_) {} }
          if (el.isContentEditable) {
            el.textContent = text;
          } else if ("value" in el) {
            el.value = text;
          } else {
            return { error: "Element at index \(index) cannot receive text input." };
          }
          el.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText", data: text }));
          el.dispatchEvent(new Event("change", { bubbles: true }));
          return describe(el, \(index));
        })()
        """
    }

    static func sendKeysJavaScript(keys: String) -> String {
        let literal = javaScriptStringLiteral(keys)
        return """
        (() => {
          const raw = \(literal);
          const el = document.activeElement || document.body;
          if (!el) return { error: "No active element." };
          const keys = raw.split(/[,+]/).map((part) => part.trim()).filter(Boolean);
          const dispatched = [];
          for (const key of (keys.length ? keys : [raw])) {
            el.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }));
            if (key === "Enter" && el.form) {
              if (el.form.requestSubmit) el.form.requestSubmit();
              else el.form.submit();
            } else if (key === "Escape") {
              if (el.blur) el.blur();
            } else if (key.length === 1 && "value" in el) {
              el.value = (el.value || "") + key;
              el.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText", data: key }));
            }
            el.dispatchEvent(new KeyboardEvent("keyup", { key, bubbles: true, cancelable: true }));
            dispatched.push(key);
          }
          return { keys: dispatched.join(", ") };
        })()
        """
    }

    static func dropdownOptionsJavaScript(index: Int) -> String {
        """
        (() => {
          \(browserScriptPrelude)
          const el = candidates()[\(index)];
          if (!el) return { error: "No interactable element at index \(index)." };
          if (el.tagName.toLowerCase() !== "select") return { error: "Element at index \(index) is not a select dropdown." };
          return Array.from(el.options).map((option, index) => ({
            index,
            value: option.value,
            label: (option.label || option.textContent || "").trim(),
            isSelected: option.selected
          }));
        })()
        """
    }

    static func selectDropdownJavaScript(index: Int, value: String) -> String {
        let literal = javaScriptStringLiteral(value)
        return """
        (() => {
          \(browserScriptPrelude)
          const el = candidates()[\(index)];
          const wanted = \(literal);
          if (!el) return { error: "No interactable element at index \(index)." };
          if (el.tagName.toLowerCase() !== "select") return { error: "Element at index \(index) is not a select dropdown." };
          const options = Array.from(el.options);
          let option = options.find((candidate) => candidate.value === wanted)
            || options.find((candidate) => (candidate.label || candidate.textContent || "").trim() === wanted);
          if (!option && /^\\d+$/.test(wanted)) option = options[Number(wanted)];
          if (!option) return { error: "No dropdown option matched " + wanted + "." };
          el.value = option.value;
          option.selected = true;
          el.dispatchEvent(new Event("input", { bubbles: true }));
          el.dispatchEvent(new Event("change", { bubbles: true }));
          return { value: option.value, label: (option.label || option.textContent || "").trim() };
        })()
        """
    }

    static var browserScriptPrelude: String {
        """
        const selector = \(javaScriptStringLiteral(interactableSelector));
        const isVisible = (el) => {
          const style = window.getComputedStyle(el);
          const rect = el.getBoundingClientRect();
          return style.visibility !== "hidden"
            && style.display !== "none"
            && Number(style.opacity || "1") > 0
            && rect.width > 0
            && rect.height > 0;
        };
        const labelFor = (el) => {
          const text = [
            el.innerText,
            el.value,
            el.getAttribute("aria-label"),
            el.getAttribute("placeholder"),
            el.getAttribute("title"),
            el.getAttribute("alt"),
            el.href
          ].find((candidate) => candidate && String(candidate).trim().length > 0) || "";
          return String(text).replace(/\\s+/g, " ").trim().slice(0, 240);
        };
        const describe = (el, index) => ({
          index,
          tag: el.tagName.toLowerCase(),
          type: el.getAttribute("type") || "",
          role: el.getAttribute("role") || "",
          text: labelFor(el),
          placeholder: el.getAttribute("placeholder") || "",
          value: "value" in el ? String(el.value || "").slice(0, 240) : "",
          href: el.href || "",
          isEnabled: !el.disabled
        });
        const candidates = () => Array.from(document.querySelectorAll(selector)).filter(isVisible);
        """
    }

    static func element(from dict: [String: Any]) -> CormacBrowserElement? {
        guard let index = dict["index"] as? Int,
              let tag = dict["tag"] as? String else { return nil }
        return CormacBrowserElement(
            index: index,
            tag: tag,
            type: (dict["type"] as? String)?.nilIfEmpty,
            role: (dict["role"] as? String)?.nilIfEmpty,
            text: dict["text"] as? String ?? "",
            placeholder: (dict["placeholder"] as? String)?.nilIfEmpty,
            value: (dict["value"] as? String)?.nilIfEmpty,
            href: (dict["href"] as? String)?.nilIfEmpty,
            isEnabled: dict["isEnabled"] as? Bool ?? true
        )
    }

    static func dropdownOption(from dict: [String: Any]) -> CormacBrowserDropdownOption? {
        guard let index = dict["index"] as? Int else { return nil }
        return CormacBrowserDropdownOption(
            index: index,
            value: dict["value"] as? String ?? "",
            label: dict["label"] as? String ?? "",
            isSelected: dict["isSelected"] as? Bool ?? false
        )
    }

    static func throwIfBrowserScriptError(_ value: Any?) throws {
        if let dict = value as? [String: Any],
           let error = dict["error"] as? String {
            throw NSError(domain: "CormacBrowserTool", code: 1, userInfo: [NSLocalizedDescriptionKey: error])
        }
    }

    static func stringValue(from value: Any?) -> String? {
        guard let value else { return nil }
        if let string = value as? String { return string }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
           let string = String(data: data, encoding: .utf8) {
            return string
        }
        return String(describing: value)
    }

    static func javaScriptStringLiteral(_ string: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: string, options: []),
              let encoded = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return encoded
    }

    static func truncated(_ string: String, to limit: Int) -> String {
        guard limit > 0, string.count > limit else { return string }
        return String(string.prefix(limit))
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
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
