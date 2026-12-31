import AppKit
import WebKit
import PureMDCore

@MainActor
final class LocalAssetSchemeHandler: NSObject, WKURLSchemeHandler {
    private var activeTasks: Set<ObjectIdentifier> = []
    var currentDocumentURL: URL?

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let taskID = ObjectIdentifier(urlSchemeTask)
        activeTasks.insert(taskID)

        guard let requestURL = urlSchemeTask.request.url,
              let fileURL = AssetURLMapper.fileURL(fromAssetURL: requestURL),
              let docURL = currentDocumentURL,
              AssetURLMapper.isAllowedLocalImage(fileURL, relativeToDocument: docURL) else {
            finishWithError(urlSchemeTask, taskID: taskID, code: NSURLErrorNoPermissionsToReadFile)
            return
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDir),
              !isDir.boolValue else {
            finishWithError(urlSchemeTask, taskID: taskID, code: NSURLErrorFileDoesNotExist)
            return
        }

        do {
            let data = try Data(contentsOf: fileURL)
            guard activeTasks.contains(taskID) else { return }

            let mime = AssetURLMapper.mimeType(forFileURL: fileURL)
            let response = URLResponse(
                url: requestURL,
                mimeType: mime,
                expectedContentLength: data.count,
                textEncodingName: nil
            )
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
            activeTasks.remove(taskID)
        } catch {
            finishWithError(urlSchemeTask, taskID: taskID, code: NSURLErrorNoPermissionsToReadFile)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        activeTasks.remove(ObjectIdentifier(urlSchemeTask))
    }

    private func finishWithError(_ task: any WKURLSchemeTask, taskID: ObjectIdentifier, code: Int) {
        guard activeTasks.contains(taskID) else { return }
        activeTasks.remove(taskID)
        task.didFailWithError(NSError(domain: NSURLErrorDomain, code: code))
    }
}

final class MinimalReaderWebView: WKWebView {
    var onDropFiles: (([URL]) -> Void)?

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Opt out of macOS Services menu injection so right-click stays strictly read-only.
    override func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?,
        returnType: NSPasteboard.PasteboardType?
    ) -> Any? {
        nil
    }

    /// Keep context menu strictly read-only: retain only Copy when available.
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        menu.allowsContextMenuPlugIns = false
        super.willOpenMenu(menu, with: event)
        let allowedIdentifiers: Set<String> = [
            "WKMenuItemIdentifierCopy"
        ]
        for item in menu.items {
            let id = item.identifier?.rawValue ?? ""
            if !allowedIdentifiers.contains(id) {
                menu.removeItem(item)
            }
        }
    }

    private func extractMarkdownURLs(from sender: NSDraggingInfo) -> [URL] {
        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL] else {
            return []
        }
        return urls.filter { url in
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                  !isDir.boolValue else {
                return false
            }
            return DocumentLoader.isMarkdownFile(url)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        extractMarkdownURLs(from: sender).isEmpty ? [] : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        extractMarkdownURLs(from: sender).isEmpty ? [] : .copy
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !extractMarkdownURLs(from: sender).isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = extractMarkdownURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onDropFiles?(urls)
        return true
    }
}

@MainActor
final class ReaderWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate {
    private let webView: MinimalReaderWebView
    private let schemeHandler = LocalAssetSchemeHandler()

    private(set) var documentURL: URL?
    private var currentAssetBaseURL: URL?
    private var pendingFragment: String?

    var onRequestOpenFile: (() -> Void)?
    var onDropFiles: (([URL]) -> Void)?
    var onOpenLinkedMarkdown: ((URL, String?) -> Void)?
    var onWindowClosed: ((ReaderWindowController) -> Void)?

    var isEmptyState: Bool {
        documentURL == nil
    }

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.setURLSchemeHandler(schemeHandler, forURLScheme: AssetURLMapper.scheme)

        let webView = MinimalReaderWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsMagnification = true
        self.webView = webView

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 420, height: 320)
        window.title = "PureMD"
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(srgbRed: 0.086, green: 0.086, blue: 0.094, alpha: 1.0)
                : NSColor.white
        }
        window.contentView = webView

        super.init(window: window)

        window.delegate = self
        webView.navigationDelegate = self
        webView.onDropFiles = { [weak self] urls in
            self?.onDropFiles?(urls)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showEmptyState() {
        documentURL = nil
        currentAssetBaseURL = nil
        pendingFragment = nil
        schemeHandler.currentDocumentURL = nil
        window?.title = "PureMD"
        window?.representedURL = nil
        let html = MarkdownRenderer.renderEmptyState()
        webView.loadHTMLString(html, baseURL: nil)
    }

    func displayRenderedDocument(url: URL, title: String, html: String, fragment: String? = nil) {
        documentURL = url
        currentAssetBaseURL = AssetURLMapper.baseURL(forDocumentFile: url)
        pendingFragment = fragment
        schemeHandler.currentDocumentURL = url
        window?.title = title
        window?.representedURL = url

        webView.loadHTMLString(html, baseURL: currentAssetBaseURL)
    }

    func scrollToFragment(_ fragment: String) {
        let decoded = fragment.removingPercentEncoding ?? fragment
        guard !decoded.isEmpty else { return }
        guard let jsonData = try? JSONSerialization.data(withJSONObject: [decoded]),
              let jsonArray = String(data: jsonData, encoding: .utf8) else {
            return
        }
        let script = """
        (function() {
            var id = \(jsonArray)[0];
            var el = document.getElementById(id);
            if (el) { el.scrollIntoView({ behavior: 'smooth', block: 'start' }); }
        })();
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        onWindowClosed?(self)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let fragment = pendingFragment {
            pendingFragment = nil
            scrollToFragment(fragment)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        // Empty-state click-to-open action
        if url.scheme?.lowercased() == "puremd-action" {
            if url.host?.lowercased() == "open" {
                onRequestOpenFile?()
            }
            decisionHandler(.cancel)
            return
        }

        // Allow initial loadHTMLString navigation
        if navigationAction.navigationType == .other {
            if url.absoluteString == "about:blank" || url == currentAssetBaseURL {
                decisionHandler(.allow)
                return
            }
            if let base = currentAssetBaseURL,
               url.scheme == base.scheme,
               url.host == base.host,
               url.path == base.path,
               url.fragment != nil {
                decisionHandler(.allow)
                return
            }
        }

        // Handle user link clicks
        if navigationAction.navigationType == .linkActivated {
            // Same-document anchor (#heading)
            if let base = currentAssetBaseURL,
               url.scheme == base.scheme,
               url.host == base.host,
               url.path == base.path,
               url.fragment != nil {
                decisionHandler(.allow)
                return
            }

            // Local relative Markdown link (strictly Markdown files only)
            if url.scheme?.lowercased() == AssetURLMapper.scheme,
               let localURL = AssetURLMapper.fileURL(fromAssetURL: url) {
                if FileManager.default.fileExists(atPath: localURL.path),
                   DocumentLoader.isMarkdownFile(localURL) {
                    onOpenLinkedMarkdown?(localURL, url.fragment)
                }
                decisionHandler(.cancel)
                return
            }

            // External links (http, https, mailto) -> open in default browser/app
            if let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" || scheme == "mailto" {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.cancel)
            return
        }

        decisionHandler(.cancel)
    }
}
