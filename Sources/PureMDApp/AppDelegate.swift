import AppKit
import UniformTypeIdentifiers
import PureMDCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowControllers: [ReaderWindowController] = []
    private var didReceiveOpenFileDuringLaunch = false
    private var nextCascadePoint: NSPoint = .zero

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMinimalMenu()

        let cliURLs = parseCommandLineFileURLs()
        if !cliURLs.isEmpty {
            didReceiveOpenFileDuringLaunch = true
            openFiles(cliURLs)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            if !self.didReceiveOpenFileDuringLaunch && self.windowControllers.isEmpty {
                self.showEmptyWindow()
            }
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        didReceiveOpenFileDuringLaunch = true
        openFiles(urls)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showEmptyWindow()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Opening Files

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.message = "Choose a Markdown file to read"

        var allowedTypes: [UTType] = []
        for ext in DocumentLoader.supportedExtensions {
            if let type = UTType(filenameExtension: ext), !allowedTypes.contains(type) {
                allowedTypes.append(type)
            }
        }
        if !allowedTypes.isEmpty {
            panel.allowedContentTypes = allowedTypes
        }

        if panel.runModal() == .OK {
            openFiles(panel.urls)
        }
    }

    func openFiles(_ urls: [URL]) {
        for url in urls {
            openSingleFile(url, fragment: nil)
        }
    }

    private func openSingleFile(_ url: URL, fragment: String?) {
        let standardized = url.standardizedFileURL

        Task {
            do {
                let rendered = try await Task.detached(priority: .userInitiated) { () -> (url: URL, title: String, html: String) in
                    let doc = try DocumentLoader.load(from: standardized)
                    let html = MarkdownRenderer.renderDocument(markdown: doc.markdown, title: doc.title)
                    return (doc.url, doc.title, html)
                }.value

                self.presentRenderedDocument(
                    url: rendered.url,
                    title: rendered.title,
                    html: rendered.html,
                    fragment: fragment
                )
            } catch {
                self.presentLoadError(error)
            }
        }
    }

    private func presentRenderedDocument(url: URL, title: String, html: String, fragment: String?) {
        if let existing = windowControllers.first(where: { $0.documentURL == url }) {
            existing.displayRenderedDocument(url: url, title: title, html: html, fragment: fragment)
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }

        if let emptyController = windowControllers.first(where: { $0.isEmptyState }) {
            emptyController.displayRenderedDocument(url: url, title: title, html: html, fragment: fragment)
            if let window = emptyController.window, windowControllers.count == 1 {
                nextCascadePoint = NSPoint(x: window.frame.minX + 24, y: window.frame.maxY - 24)
            }
            emptyController.showWindow(nil)
            emptyController.window?.makeKeyAndOrderFront(nil)
            return
        }

        let controller = createWindowController()
        controller.displayRenderedDocument(url: url, title: title, html: html, fragment: fragment)
        positionWindow(controller.window)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private func showEmptyWindow() {
        if let existingEmpty = windowControllers.first(where: { $0.isEmptyState }) {
            existingEmpty.showWindow(nil)
            existingEmpty.window?.makeKeyAndOrderFront(nil)
            return
        }

        let controller = createWindowController()
        controller.showEmptyState()
        controller.window?.center()
        if let window = controller.window {
            nextCascadePoint = NSPoint(x: window.frame.minX + 24, y: window.frame.maxY - 24)
        }
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private func createWindowController() -> ReaderWindowController {
        let controller = ReaderWindowController()
        controller.onRequestOpenFile = { [weak self] in
            self?.openDocument(nil)
        }
        controller.onDropFiles = { [weak self] urls in
            self?.openFiles(urls)
        }
        controller.onOpenLinkedMarkdown = { [weak self] url, fragment in
            self?.openSingleFile(url, fragment: fragment)
        }
        controller.onWindowClosed = { [weak self] closed in
            self?.windowControllers.removeAll { $0 === closed }
        }
        windowControllers.append(controller)
        return controller
    }

    private func positionWindow(_ window: NSWindow?) {
        guard let window else { return }
        if windowControllers.count <= 1 || nextCascadePoint == .zero {
            window.center()
            nextCascadePoint = NSPoint(x: window.frame.minX + 24, y: window.frame.maxY - 24)
        } else {
            nextCascadePoint = window.cascadeTopLeft(from: nextCascadePoint)
        }
    }

    private func presentLoadError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Unable to Open File"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func parseCommandLineFileURLs() -> [URL] {
        let args = Array(CommandLine.arguments.dropFirst())
        var urls: [URL] = []
        var skipNext = false

        for arg in args {
            if skipNext {
                skipNext = false
                continue
            }
            if arg.hasPrefix("-psn_") {
                continue
            }
            if arg == "-NSDocumentRevisionsDebugMode" || arg == "-AppleLanguages" {
                skipNext = true
                continue
            }
            if arg.hasPrefix("-") {
                continue
            }
            let url = URL(fileURLWithPath: arg).standardizedFileURL
            if FileManager.default.fileExists(atPath: url.path) {
                urls.append(url)
            }
        }
        return urls
    }

    // MARK: - Minimal Menu Bar (Open, Close, Copy, Select All, Window, Quit)

    private func buildMinimalMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About PureMD", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide PureMD", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit PureMD", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // File menu
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Open…", action: #selector(openDocument(_:)), keyEquivalent: "o")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu

        // Edit menu
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        // Window menu
        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }
}
