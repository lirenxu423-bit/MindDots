import AppKit
import WebKit
import UniformTypeIdentifiers

// Serve the selected document without granting WebKit access to file://.
// Keep relative assets inside the document folder, even through symlinks.
struct PreviewDocument: Sendable {
    let file: URL
    static let entry = URL(string: "minddots-preview://local/index.html")!
    static let policy = "default-src 'none'; script-src 'unsafe-inline' minddots-preview:; style-src 'unsafe-inline' minddots-preview:; img-src data: blob: minddots-preview:; font-src data: minddots-preview:; media-src data: blob: minddots-preview:; connect-src 'none'; base-uri 'none'; form-action 'none'; frame-src 'none'; object-src 'none'; worker-src 'none'"
    static func isPage(_ url: URL) -> Bool {
        url.scheme == entry.scheme && url.host == entry.host && url.path == entry.path
    }
    func resource(_ url: URL) -> URL? {
        guard url.scheme == Self.entry.scheme, url.host == Self.entry.host else { return nil }
        if Self.isPage(url) { return file }
        let path = url.path(percentEncoded: false)
        let parts = path.split(separator: "/")
        guard !parts.isEmpty, parts.allSatisfy({ !$0.hasPrefix(".") }),
              !path.contains("\0"),
              ["css","js","mjs","png","jpeg","jpg","gif","webp","avif","svg","woff","woff2","ttf","otf","ico"].contains(url.pathExtension.lowercased()) else { return nil }
        let folder = file.deletingLastPathComponent().resolvingSymlinksInPath()
        let candidate = folder.appendingPathComponent(parts.joined(separator: "/"))
        guard candidate.resolvingSymlinksInPath().path == candidate.path else { return nil }
        return candidate
    }
    func read(_ url: URL) throws -> (Data, String) {
        guard let item = resource(url),
              try item.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile == true,
              try item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw URLError(.noPermissionsToReadFile)
        }
        let type: String
        switch item.pathExtension.lowercased() {
        case "html","htm": type = "text/html"
        case "css": type = "text/css"
        case "js","mjs": type = "text/javascript"
        default: type = UTType(filenameExtension: item.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
        return (try Data(contentsOf: item, options: .mappedIfSafe), type)
    }
}

@MainActor private final class PreviewScheme: NSObject, WKURLSchemeHandler {
    let document: PreviewDocument
    private var pending: [ObjectIdentifier: Task<Void, Never>] = [:]
    init(_ file: URL) { document = PreviewDocument(file: file) }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { task.didFailWithError(URLError(.badURL)); return }
        let id = ObjectIdentifier(task)
        pending[id] = Task { [weak self, document] in
            defer { self?.pending[id] = nil }
            do {
                let (data, type) = try await Task.detached(priority: .userInitiated) { try document.read(url) }.value
                try Task.checkCancellation()
                guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                    headerFields: ["Content-Type": type, "Content-Security-Policy": PreviewDocument.policy,
                                   "Cache-Control": "no-store", "Referrer-Policy": "no-referrer"]) else { throw URLError(.badServerResponse) }
                task.didReceive(response)
                // Yield between chunks so closing a large HTML file remains responsive.
                let chunk = 512 * 1024
                for offset in stride(from: 0, to: data.count, by: chunk) {
                    try Task.checkCancellation()
                    task.didReceive(data.subdata(in: offset..<min(offset + chunk, data.count)))
                    await Task.yield()
                }
                if !Task.isCancelled { task.didFinish() }
            } catch {
                if !Task.isCancelled { task.didFailWithError(error) }
            }
        }
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        pending.removeValue(forKey: ObjectIdentifier(task))?.cancel()
    }
}

@MainActor final class HTMLPreview: NSView, WKNavigationDelegate {
    let web: WKWebView
    private let openOriginal: () -> Void
    private let status = NSTextField(labelWithString: "正在载入…")
    private let percent = NSTextField(labelWithString: "100%")
    private var autoFit = true
    private var fitWork: DispatchWorkItem?
    private var revision = 0
    private var ready = false
    private var zoomObservation: NSKeyValueObservation?
    private var lastSize = CGSize.zero

    init(file: URL, frame: NSRect, open: @escaping () -> Void) {
        openOriginal = open
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.setURLSchemeHandler(PreviewScheme(file), forURLScheme: PreviewDocument.entry.scheme!)
        web = WKWebView(frame: .zero, configuration: config)
        super.init(frame: frame)
        web.navigationDelegate = self
        web.allowsMagnification = true
        web.allowsLinkPreview = false
        let bar = NSStackView()
        bar.spacing = 7
        bar.orientation = .horizontal
        bar.alignment = .centerY
        status.lineBreakMode = .byTruncatingTail
        status.textColor = .secondaryLabelColor
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bar.addArrangedSubview(status)
        func button(_ name: String, _ help: String, _ action: Selector) {
            let b = NSButton(title: name, target: self, action: action)
            b.bezelStyle = .rounded
            b.toolTip = help
            b.setAccessibilityLabel(help)
            bar.addArrangedSubview(b)
        }
        button("−", "缩小 ⌘−", #selector(smaller))
        percent.alignment = .center
        percent.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        percent.widthAnchor.constraint(equalToConstant: 43).isActive = true
        bar.addArrangedSubview(percent)
        button("＋", "放大 ⌘＋", #selector(larger))
        button("适应窗口", "适应窗口 ⌘0", #selector(fit))
        button("打开原件", "用默认应用打开原件", #selector(openFile))
        for view in [bar as NSView, web] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            bar.topAnchor.constraint(equalTo: topAnchor), bar.heightAnchor.constraint(equalToConstant: 40),
            web.topAnchor.constraint(equalTo: bar.bottomAnchor), web.bottomAnchor.constraint(equalTo: bottomAnchor),
            web.leadingAnchor.constraint(equalTo: leadingAnchor), web.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        zoomObservation = web.observe(\.magnification, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updatePercent() }
        }
        web.load(URLRequest(url: PreviewDocument.entry))
    }
    required init?(coder: NSCoder) { nil }
    override func layout() {
        super.layout()
        guard lastSize != web.bounds.size else { return }
        lastSize = web.bounds.size
        if ready && autoFit { scheduleFit() }
    }
    private func scheduleFit() {
        fitWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.fit() }
        fitWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }
    @objc func fit() {
        fitWork?.cancel()
        revision += 1
        let token = revision
        autoFit = true
        web.magnification = 1
        web.pageZoom = 1
        updatePercent()
        guard ready else { return }
        // Fit fixed slide canvases on both axes when scrolling is disabled.
        // A long article should still be readable at the full window width.
        let measurement = """
        (() => {
            const root = document.documentElement, body = document.body;
            const clipped = [root,body].some(e => e && ['hidden','clip'].includes(getComputedStyle(e).overflowY));
            const x = root.clientWidth / Math.max(1, root.scrollWidth, body?.scrollWidth || 0);
            const y = root.clientHeight / Math.max(1, root.scrollHeight, body?.scrollHeight || 0);
            return clipped ? Math.min(x,y) : x;
        })()
        """
        web.evaluateJavaScript(measurement, in: nil, in: .defaultClient) { [weak self] result in
            guard let self, self.revision == token, self.autoFit,
                  case .success(let number as NSNumber) = result, number.doubleValue > 0 else { return }
            self.web.pageZoom = max(0.1, min(1, CGFloat(number.doubleValue)))
            self.updatePercent()
        }
    }
    private func updatePercent() {
        percent.stringValue = "\(Int((web.magnification * web.pageZoom * 100).rounded()))%"
    }
    @objc func smaller() { zoom(1/1.25) }
    @objc func larger() { zoom(1.25) }
    // Magnify the rendered viewport. Changing pageZoom alone causes responsive
    // decks to recompute their own scale and undo the user's zoom.
    private func zoom(_ factor: CGFloat) {
        fitWork?.cancel()
        revision += 1
        autoFit = false
        let scale = min(5, max(0.1, web.magnification * web.pageZoom * factor))
        web.setMagnification(scale / web.pageZoom, centeredAt: NSPoint(x: web.bounds.midX, y: web.bounds.midY))
        updatePercent()
    }
    @objc private func openFile() { openOriginal() }
    func shortcut(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command,.control,.option,.shift])
        guard mods == .command || mods == [.command,.shift] else { return false }
        switch event.charactersIgnoringModifiers {
        case "+","=": larger()
        case "-","_": smaller()
        case "0": fit()
        default: return false
        }
        return true
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard action.targetFrame?.isMainFrame == true, let url = action.request.url,
              PreviewDocument.isPage(url), !action.shouldPerformDownload else { decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        status.stringValue = "HTML · 离线预览"
        status.toolTip = "仅加载本地内容。需要联网的页面可点「打开原件」。"
        if autoFit { fit() }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { failed() }
    private func failed() { status.stringValue = "预览失败，请打开原件" }
    func stop() {
        revision += 1
        fitWork?.cancel()
        zoomObservation = nil
        web.navigationDelegate = nil
        web.stopLoading()
    }
}
