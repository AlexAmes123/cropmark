import AppKit
import CoreGraphics
import CropmarkCore
import Foundation
import UniformTypeIdentifiers

public enum CropmarkApplication {
    @MainActor
    public static func run() {
        let args = Array(CommandLine.arguments.dropFirst())
        if let exitCode = handleHeadlessCLI(args: args) {
            exit(exitCode)
        }

        let app = NSApplication.shared
        let launchMode = parseGUILaunchMode(args: args)
        let delegate = CropmarkAppDelegate(launchMode: launchMode)
        app.delegate = delegate
        app.run()
    }

    @MainActor
    private static func handleHeadlessCLI(args: [String]) -> Int32? {
        if let idx = args.firstIndex(of: "--generate-icon") {
            guard idx + 1 < args.count else {
                fputs("Usage: Cropmark --generate-icon <iconset-dir>\n", stderr)
                return 2
            }
            let targetURL = URL(fileURLWithPath: args[idx + 1], isDirectory: true)
            do {
                try AppIconGenerator.writeIconset(to: targetURL)
                print("Generated iconset at \(targetURL.path)")
                return 0
            } catch {
                fputs("Icon generation failed: \(error.localizedDescription)\n", stderr)
                return 1
            }
        }

        if let idx = args.firstIndex(of: "--generate-icns") {
            guard idx + 1 < args.count else {
                fputs("Usage: Cropmark --generate-icns <output.icns>\n", stderr)
                return 2
            }
            let targetURL = URL(fileURLWithPath: args[idx + 1])
            do {
                try AppIconGenerator.writeICNS(to: targetURL)
                print("Generated ICNS at \(targetURL.path)")
                return 0
            } catch {
                fputs("ICNS generation failed: \(error.localizedDescription)\n", stderr)
                return 1
            }
        }

        if let idx = args.firstIndex(of: "--render-showcase") {
            guard idx + 1 < args.count else {
                fputs("Usage: Cropmark --render-showcase <output-dir>\n", stderr)
                return 2
            }
            let outputDir = URL(fileURLWithPath: args[idx + 1], isDirectory: true)
            do {
                let urls = try SampleStudioFactory.renderShowcaseAssets(to: outputDir)
                for url in urls {
                    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                    let bytes = (attrs[.size] as? NSNumber)?.intValue ?? 0
                    print("Rendered \(url.lastPathComponent) (\(bytes) bytes)")
                }
                return 0
            } catch {
                fputs("Showcase rendering failed: \(error.localizedDescription)\n", stderr)
                return 1
            }
        }

        if args.contains("--smoke-test") {
            return runSmokeTest()
        }

        return nil
    }

    @MainActor
    private static func runSmokeTest() -> Int32 {
        let bundle = SampleStudioFactory.makeDemoBundle()
        let store = EditorStore(
            sourceImage: bundle.sourceImage,
            backingScale: bundle.backingScale,
            sourceName: bundle.sourceName,
            initialDocument: bundle.document
        )

        let beforeCount = store.document.annotations.count
        store.send(.selectTool(.arrow))
        store.send(.pointerDown(point: ImagePoint(x: 240, y: 240)))
        store.send(.pointerDragged(point: ImagePoint(x: 520, y: 360)))
        store.send(.pointerUp(point: ImagePoint(x: 520, y: 360)))

        guard store.document.annotations.count == beforeCount + 1, store.canUndo else {
            fputs("Smoke test failed: annotation creation did not update undo stack\n", stderr)
            return 1
        }

        store.send(.undo)
        guard store.document.annotations.count == beforeCount, store.canRedo else {
            fputs("Smoke test failed: undo did not restore state\n", stderr)
            return 1
        }
        store.send(.redo)
        guard store.document.annotations.count == beforeCount + 1 else {
            fputs("Smoke test failed: redo did not reapply annotation\n", stderr)
            return 1
        }

        guard let rendered = store.renderOutputImage(scale: 1.0) else {
            fputs("Smoke test failed: DocumentRenderer returned nil\n", stderr)
            return 1
        }
        guard let pngData = ImageExporter.encode(
            image: rendered,
            format: .png,
            dpi: ImageExporter.dpi(forBackingScale: store.backingScale)
        ), pngData.count > 1024 else {
            fputs("Smoke test failed: PNG encoding failed or produced empty output\n", stderr)
            return 1
        }

        print("Cropmark smoke test OK: rendered \(rendered.width)x\(rendered.height) px, PNG \(pngData.count) bytes")
        return 0
    }

    private static func parseGUILaunchMode(args: [String]) -> GUILaunchMode {
        if let idx = args.firstIndex(of: "--open"), idx + 1 < args.count {
            return .openFile(URL(fileURLWithPath: args[idx + 1]))
        }
        if args.contains("--demo") {
            return .demo
        }
        return .menuBarOnly
    }
}

fileprivate enum GUILaunchMode {
    case menuBarOnly
    case demo
    case openFile(URL)
}

private struct RecentCaptureEntry {
    let id: UUID
    let image: CGImage
    let backingScale: CGFloat
    let sourceName: String
    let timestamp: Date
}

@MainActor
public final class CropmarkAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let openEditorImmediatelyKey = "cropmark.openEditorImmediately"
    private static let maxRecentCaptures = 8

    private let launchMode: GUILaunchMode
    private let hotKeyManager = HotKeyManager()
    private let captureOverlay = CaptureOverlayController()
    private let quickPreviewHUD = QuickPreviewHUDController()

    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private var editorControllers: [EditorWindowController] = []
    private var pinnedControllers: [UUID: PinnedImageWindowController] = [:]
    private var recentCaptures: [RecentCaptureEntry] = []
    private var countdownTask: Task<Void, Never>?
    private var pendingOpenURLs: [URL] = []
    private var didFinishLaunching = false

    private var openEditorImmediately: Bool {
        get { UserDefaults.standard.bool(forKey: Self.openEditorImmediatelyKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.openEditorImmediatelyKey) }
    }

    fileprivate init(launchMode: GUILaunchMode) {
        self.launchMode = launchMode
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        didFinishLaunching = true
        NSApp.setActivationPolicy(.accessory)
        installFallbackAppIconIfNeeded()
        setupMainMenu()
        setupStatusItem()

        hotKeyManager.registerAll { [weak self] action in
            self?.handleHotKey(action)
        }

        switch launchMode {
        case .demo:
            openSampleCanvas()
        case let .openFile(url):
            openImageFile(at: url)
        case .menuBarOnly:
            break
        }

        if !pendingOpenURLs.isEmpty {
            let urls = pendingOpenURLs
            pendingOpenURLs.removeAll()
            for url in urls {
                openImageFile(at: url)
            }
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        countdownTask?.cancel()
        hotKeyManager.unregisterAll()
        captureOverlay.dismiss()
        quickPreviewHUD.dismiss(animated: false)
    }

    public func application(_ application: NSApplication, open urls: [URL]) {
        guard didFinishLaunching else {
            pendingOpenURLs.append(contentsOf: urls)
            return
        }
        for url in urls {
            openImageFile(at: url)
        }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusButtonDefaultIcon(on: item)

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        self.statusItem = item
        self.statusMenu = menu
        rebuildStatusMenu(menu)
    }

    private func updateStatusButtonDefaultIcon(on item: NSStatusItem? = nil) {
        guard let button = (item ?? statusItem)?.button else { return }
        button.title = ""
        if let symbol = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Cropmark") {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            let configured = symbol.withSymbolConfiguration(config)
            configured?.isTemplate = true
            button.image = configured
        } else {
            button.title = "Cropmark"
        }
        button.toolTip = "Cropmark — Screenshot & Annotation Studio"
    }

    private func setStatusCountdownBadge(_ secondsRemaining: Int?) {
        guard let button = statusItem?.button else { return }
        if let secondsRemaining {
            button.image = nil
            button.title = " \(secondsRemaining) "
            button.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        } else {
            updateStatusButtonDefaultIcon()
        }
    }

    public func menuWillOpen(_ menu: NSMenu) {
        if menu === statusMenu {
            rebuildStatusMenu(menu)
        }
    }

    private func rebuildStatusMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        menu.addItem(makeMenuItem(
            title: "Capture Area",
            symbol: "rectangle.dashed",
            shortcutHint: "⌘⇧6",
            action: #selector(menuCaptureArea)
        ))
        menu.addItem(makeMenuItem(
            title: "Capture Window",
            symbol: "macwindow",
            shortcutHint: "⌘⇧7",
            action: #selector(menuCaptureWindow)
        ))
        menu.addItem(makeMenuItem(
            title: "Capture Full Display",
            symbol: "display",
            action: #selector(menuCaptureFullDisplay)
        ))
        menu.addItem(makeMenuItem(
            title: "Capture Area in 3 Seconds",
            symbol: "timer",
            action: #selector(menuCaptureDelayedArea)
        ))

        menu.addItem(.separator())

        menu.addItem(makeMenuItem(
            title: "Open Clipboard Image",
            symbol: "doc.on.clipboard",
            shortcutHint: "⌘⇧8",
            action: #selector(menuOpenClipboard)
        ))
        menu.addItem(makeMenuItem(
            title: "Open Image File…",
            symbol: "folder",
            keyEquivalent: "o",
            action: #selector(menuOpenFile)
        ))
        menu.addItem(makeMenuItem(
            title: "Open Sample Canvas",
            symbol: "sparkles",
            action: #selector(menuOpenSampleCanvas)
        ))

        let recentsItem = NSMenuItem(title: "Recent Captures", action: nil, keyEquivalent: "")
        recentsItem.image = menuSymbol("clock.arrow.circlepath")
        let recentsMenu = NSMenu()
        if recentCaptures.isEmpty {
            let emptyItem = NSMenuItem(title: "No Recent Captures", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            recentsMenu.addItem(emptyItem)
        } else {
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            formatter.dateStyle = .none
            for entry in recentCaptures {
                let timeStr = formatter.string(from: entry.timestamp)
                let dims = "\(entry.image.width)×\(entry.image.height)"
                let item = NSMenuItem(
                    title: "\(entry.sourceName) (\(dims) · \(timeStr))",
                    action: #selector(menuOpenRecent(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = entry.id
                recentsMenu.addItem(item)
            }
            recentsMenu.addItem(.separator())
            let clearItem = NSMenuItem(title: "Clear Recents", action: #selector(menuClearRecents), keyEquivalent: "")
            clearItem.target = self
            recentsMenu.addItem(clearItem)
        }
        recentsItem.submenu = recentsMenu
        menu.addItem(recentsItem)

        menu.addItem(.separator())

        let immediateItem = NSMenuItem(
            title: "Open Editor Immediately",
            action: #selector(menuToggleOpenImmediately),
            keyEquivalent: ""
        )
        immediateItem.target = self
        immediateItem.state = openEditorImmediately ? .on : .off
        menu.addItem(immediateItem)

        let hasPermission = ScreenCaptureService.hasScreenRecordingPermission()
        if hasPermission {
            let permItem = NSMenuItem(title: "Screen Recording: Enabled", action: nil, keyEquivalent: "")
            permItem.image = menuSymbol("checkmark.shield.fill", tint: .systemGreen)
            permItem.isEnabled = false
            menu.addItem(permItem)
        } else {
            let permItem = NSMenuItem(
                title: "Enable Screen Recording Permission…",
                action: #selector(menuOpenScreenRecordingSettings),
                keyEquivalent: ""
            )
            permItem.target = self
            permItem.image = menuSymbol("exclamationmark.shield.fill", tint: .systemOrange)
            menu.addItem(permItem)

            let relaunchItem = NSMenuItem(
                title: "Relaunch Cropmark",
                action: #selector(menuRelaunchApp),
                keyEquivalent: ""
            )
            relaunchItem.target = self
            relaunchItem.image = menuSymbol("arrow.clockwise")
            menu.addItem(relaunchItem)
        }

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Cropmark", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func makeMenuItem(
        title: String,
        symbol: String,
        shortcutHint: String? = nil,
        keyEquivalent: String = "",
        action: Selector
    ) -> NSMenuItem {
        let displayTitle = shortcutHint.map { "\(title)\t\($0)" } ?? title
        let item = NSMenuItem(title: displayTitle, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        item.image = menuSymbol(symbol)
        return item
    }

    private func menuSymbol(_ name: String, tint: NSColor? = nil) -> NSImage? {
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
            return nil
        }
        var config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        if let tint {
            config = config.applying(.init(hierarchicalColor: tint))
        }
        return image.withSymbolConfiguration(config)
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Cropmark", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Cropmark", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Cropmark", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let captureItem = fileMenu.addItem(withTitle: "Capture Area", action: #selector(menuCaptureArea), keyEquivalent: "")
        captureItem.target = self
        let openItem = fileMenu.addItem(withTitle: "Open Image File…", action: #selector(menuOpenFile), keyEquivalent: "o")
        openItem.target = self
        let sampleItem = fileMenu.addItem(withTitle: "Open Sample Canvas", action: #selector(menuOpenSampleCanvas), keyEquivalent: "")
        sampleItem.target = self
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Save", action: #selector(EditorWindowController.saveDocument(_:)), keyEquivalent: "s")
        let exportItem = fileMenu.addItem(withTitle: "Export…", action: #selector(EditorWindowController.saveDocumentAs(_:)), keyEquivalent: "S")
        exportItem.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: #selector(EditorWindowController.undo(_:)), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "Redo", action: #selector(EditorWindowController.redo(_:)), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(EditorWindowController.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Duplicate", action: #selector(EditorWindowController.duplicate(_:)), keyEquivalent: "d")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(EditorWindowController.zoomIn(_:)), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(EditorWindowController.zoomOut(_:)), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Zoom to Fit", action: #selector(EditorWindowController.zoomToFit(_:)), keyEquivalent: "0")
        viewMenu.addItem(withTitle: "Actual Size", action: #selector(EditorWindowController.zoomToActualSize(_:)), keyEquivalent: "1")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Toggle Inspector", action: #selector(EditorWindowController.toggleInspector(_:)), keyEquivalent: "\\")
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    private func handleHotKey(_ action: HotKeyAction) {
        switch action {
        case .captureArea:
            beginInteractiveCapture(windowMode: false)
        case .captureWindow:
            beginInteractiveCapture(windowMode: true)
        case .openClipboard:
            openClipboardImage()
        }
    }

    @objc private func menuCaptureArea() {
        beginInteractiveCapture(windowMode: false)
    }

    @objc private func menuCaptureWindow() {
        beginInteractiveCapture(windowMode: true)
    }

    @objc private func menuCaptureFullDisplay() {
        Task { @MainActor [weak self] in
            await self?.captureFullDisplay()
        }
    }

    @objc private func menuCaptureDelayedArea() {
        countdownTask?.cancel()
        countdownTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.setStatusCountdownBadge(nil) }
            for remaining in stride(from: 3, through: 1, by: -1) {
                self.setStatusCountdownBadge(remaining)
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            self.setStatusCountdownBadge(nil)
            self.beginInteractiveCapture(windowMode: false)
        }
    }

    @objc private func menuOpenClipboard() {
        openClipboardImage()
    }

    @objc private func menuOpenFile() {
        let panel = NSOpenPanel()
        panel.title = "Open Image in Cropmark"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .image]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            openImageFile(at: url)
        }
    }

    @objc private func menuOpenSampleCanvas() {
        openSampleCanvas()
    }

    @objc private func menuOpenRecent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let entry = recentCaptures.first(where: { $0.id == id }) else {
            return
        }
        openEditor(image: entry.image, backingScale: entry.backingScale, sourceName: entry.sourceName)
    }

    @objc private func menuClearRecents() {
        recentCaptures.removeAll()
    }

    @objc private func menuToggleOpenImmediately() {
        openEditorImmediately.toggle()
    }

    @objc private func menuOpenScreenRecordingSettings() {
        ScreenCaptureService.openSystemSettingsPrivacyPane()
    }

    @objc private func menuRelaunchApp() {
        relaunchApp()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    private func beginInteractiveCapture(windowMode: Bool) {
        guard let screen = activeCaptureScreen() else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            // Give menu bar dropdown a moment to dismiss cleanly before capturing.
            try? await Task.sleep(for: .milliseconds(120))
            do {
                let snapshot = try await ScreenCaptureService.captureDisplaySnapshot(for: screen)
                self.captureOverlay.present(snapshot: snapshot, initialWindowMode: windowMode) { [weak self] outcome in
                    self?.handleOverlayOutcome(outcome, snapshot: snapshot)
                }
            } catch ScreenCaptureError.permissionDenied {
                self.presentPermissionAlert()
            } catch {
                self.presentErrorAlert(title: "Capture Failed", message: error.localizedDescription)
            }
        }
    }

    private func captureFullDisplay() async {
        guard let screen = activeCaptureScreen() else { return }

        try? await Task.sleep(for: .milliseconds(120))
        do {
            let result = try await ScreenCaptureService.captureFullDisplay(for: screen)
            handleNewCapture(result)
        } catch ScreenCaptureError.permissionDenied {
            presentPermissionAlert()
        } catch {
            presentErrorAlert(title: "Capture Failed", message: error.localizedDescription)
        }
    }

    private func handleOverlayOutcome(_ outcome: CaptureOverlayOutcome, snapshot: CapturedDisplaySnapshot) {
        switch outcome {
        case .cancelled:
            break
        case let .region(image, scale):
            let result = CapturedResult(image: image, backingScale: scale, sourceName: "Area Capture")
            handleNewCapture(result)
        case let .window(candidate):
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let result = try await ScreenCaptureService.captureWindow(
                        windowID: candidate.id,
                        backingScale: snapshot.backingScale,
                        fallbackSnapshot: snapshot
                    )
                    self.handleNewCapture(result)
                } catch {
                    self.presentErrorAlert(title: "Window Capture Failed", message: error.localizedDescription)
                }
            }
        }
    }

    private func handleNewCapture(_ result: CapturedResult) {
        recordRecentCapture(image: result.image, backingScale: result.backingScale, sourceName: result.sourceName)
        ClipboardService.copyImage(result.image, backingScale: result.backingScale)

        if openEditorImmediately {
            openEditor(image: result.image, backingScale: result.backingScale, sourceName: result.sourceName)
            return
        }

        quickPreviewHUD.show(image: result.image, backingScale: result.backingScale) { [weak self] action in
            guard let self else { return }
            switch action {
            case .edit:
                self.openEditor(image: result.image, backingScale: result.backingScale, sourceName: result.sourceName)
            case .copy:
                ClipboardService.copyImage(result.image, backingScale: result.backingScale)
            case .save:
                _ = try? FileExportService.quickSave(result.image, backingScale: result.backingScale)
            case .pin:
                self.pinImage(result.image, backingScale: result.backingScale, sourceName: result.sourceName)
            case .dismiss:
                break
            }
        }
    }

    private func openClipboardImage() {
        guard let loaded = ClipboardService.readImage() else {
            presentErrorAlert(
                title: "Clipboard Has No Image",
                message: "Copy an image or screenshot first, then choose Open Clipboard Image (⌘⇧8)."
            )
            return
        }
        recordRecentCapture(image: loaded.image, backingScale: loaded.backingScale, sourceName: "Clipboard")
        openEditor(image: loaded.image, backingScale: loaded.backingScale, sourceName: "Clipboard")
    }

    private func openImageFile(at url: URL) {
        guard let loaded = FileExportService.loadImage(from: url) else {
            presentErrorAlert(
                title: "Could Not Open Image",
                message: "Unsupported or unreadable image file: \(url.lastPathComponent)"
            )
            return
        }
        let name = url.deletingPathExtension().lastPathComponent
        recordRecentCapture(image: loaded.image, backingScale: loaded.backingScale, sourceName: name)
        openEditor(image: loaded.image, backingScale: loaded.backingScale, sourceName: name)
    }

    private func openSampleCanvas() {
        let bundle = SampleStudioFactory.makeDemoBundle()
        openEditor(
            image: bundle.sourceImage,
            backingScale: bundle.backingScale,
            sourceName: bundle.sourceName,
            initialDocument: bundle.document
        )
    }

    private func openEditor(
        image: CGImage,
        backingScale: CGFloat,
        sourceName: String,
        initialDocument: CanvasDocument? = nil
    ) {
        let controller = EditorWindowController(
            sourceImage: image,
            backingScale: backingScale,
            sourceName: sourceName,
            initialDocument: initialDocument,
            onPinImage: { [weak self] pinnedImage, pinnedScale, pinnedName in
                self?.pinImage(pinnedImage, backingScale: pinnedScale, sourceName: pinnedName)
            },
            onClose: { [weak self] closedController in
                self?.handleEditorClosed(closedController)
            }
        )
        editorControllers.append(controller)
        syncActivationPolicy()
        controller.present()
    }

    private func handleEditorClosed(_ controller: EditorWindowController) {
        editorControllers.removeAll { $0 === controller }
        syncActivationPolicy()
    }

    private func pinImage(_ image: CGImage, backingScale: CGFloat, sourceName: String) {
        let pinID = UUID()
        let controller = PinnedImageWindowController(
            image: image,
            backingScale: backingScale,
            onEdit: { [weak self] in
                self?.openEditor(image: image, backingScale: backingScale, sourceName: sourceName)
            },
            onCopy: {
                ClipboardService.copyImage(image, backingScale: backingScale)
            },
            onClose: { [weak self] in
                self?.pinnedControllers.removeValue(forKey: pinID)
            }
        )
        pinnedControllers[pinID] = controller
        controller.show()
    }

    private func syncActivationPolicy() {
        let desiredPolicy: NSApplication.ActivationPolicy = editorControllers.isEmpty ? .accessory : .regular
        if NSApp.activationPolicy() != desiredPolicy {
            NSApp.setActivationPolicy(desiredPolicy)
        }
    }

    private func recordRecentCapture(image: CGImage, backingScale: CGFloat, sourceName: String) {
        let entry = RecentCaptureEntry(
            id: UUID(),
            image: image,
            backingScale: backingScale,
            sourceName: sourceName,
            timestamp: Date()
        )
        recentCaptures.insert(entry, at: 0)
        if recentCaptures.count > Self.maxRecentCaptures {
            recentCaptures.removeLast(recentCaptures.count - Self.maxRecentCaptures)
        }
    }

    private func relaunchApp() {
        let bundlePath = Bundle.main.bundlePath
        if bundlePath.hasSuffix(".app") {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-n", bundlePath]
            try? process.run()
            NSApp.terminate(nil)
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            Task { @MainActor in
                NSApp.terminate(nil)
            }
        }
    }

    private func presentPermissionAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Screen Recording Permission Required"
        alert.informativeText = "Cropmark captures your screen locally using macOS ScreenCaptureKit. Enable Cropmark in System Settings > Privacy & Security > Screen Recording, then click Relaunch Cropmark so macOS applies the permission. If Cropmark was already enabled before a rebuild, remove it with (-) and re-add it."
        alert.addButton(withTitle: "Relaunch Cropmark")
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Open Sample Canvas")
        alert.addButton(withTitle: "Cancel")

        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            relaunchApp()
        case .alertSecondButtonReturn:
            ScreenCaptureService.openSystemSettingsPrivacyPane()
        case .alertThirdButtonReturn:
            openSampleCanvas()
        default:
            break
        }
    }

    private func presentErrorAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func activeCaptureScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        if let containing = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) {
            return containing
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func installFallbackAppIconIfNeeded() {
        guard Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") == nil,
              let cgIcon = AppIconGenerator.renderIcon(size: 512) else {
            return
        }
        NSApp.applicationIconImage = NSImage(cgImage: cgIcon, size: NSSize(width: 256, height: 256))
    }
}
