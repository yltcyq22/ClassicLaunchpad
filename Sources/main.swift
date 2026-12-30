import AppKit

final class LaunchWindow: NSWindow, NSWindowDelegate {
    private var displayFrame: NSRect?
    private var routingEdge = false

    // The only place that can change our frame is display selection.
    // A borderless style by itself does not prevent external frame requests.
    func pin(to display:NSScreen) {
        let rect = display.frame
        displayFrame = rect
        routingEdge = false
        if minSize != rect.size || maxSize != rect.size {
            minSize = .zero
            maxSize = rect.size
            minSize = rect.size
        }
        if frame != rect { super.setFrame(rect,display:false) }
    }
    override func setFrame(_ rect:NSRect, display flag:Bool) {
        super.setFrame(displayFrame ?? rect,display:flag)
    }
    override func setFrame(_ rect:NSRect, display flag:Bool, animate:Bool) {
        super.setFrame(displayFrame ?? rect,display:flag,animate:displayFrame == nil && animate)
    }
    override func setFrameOrigin(_ point:NSPoint) {
        super.setFrameOrigin(displayFrame?.origin ?? point)
    }
    override func setContentSize(_ size:NSSize) {
        super.setContentSize(displayFrame?.size ?? size)
    }
    func windowWillResize(_ sender:NSWindow, to size:NSSize) -> NSSize {
        displayFrame?.size ?? size
    }
    func windowShouldZoom(_ window:NSWindow, toFrame newFrame:NSRect) -> Bool { false }
    func windowDidMove(_ n:Notification) { repairFrame() }
    func windowDidResize(_ n:Notification) { repairFrame() }
    private func repairFrame() {
        guard let displayFrame, frame != displayFrame else { return }
        super.setFrame(displayFrame,display:true)
    }

    // Forward the entire sequence, even after the cursor leaves the inset.
    // Controls elsewhere keep their usual AppKit field editing and hit testing.
    override func sendEvent(_ event:NSEvent) {
        if let grid = contentView as? LaunchView, grid.ready {
            if event.type == .leftMouseDown {
                let p = grid.convert(event.locationInWindow,from:nil)
                routingEdge = !event.modifierFlags.contains(.control) && !grid.bounds.insetBy(dx:14,dy:14).contains(p)
            }
            if routingEdge {
                switch event.type {
                case .leftMouseDown: grid.mouseDown(with:event); return
                case .leftMouseDragged: grid.mouseDragged(with:event); return
                case .leftMouseUp: routingEdge = false; grid.mouseUp(with:event); return
                default: break
                }
            }
        }
        super.sendEvent(event)
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    // Handle shortcuts while the field editor is first responder as well.
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        if contentView?.performKeyEquivalent(with:event) == true { return true }
        return super.performKeyEquivalent(with:event)
    }
}

func createWindow(_ view: LaunchView, _ screen:NSScreen) -> LaunchWindow {
    let w = LaunchWindow(contentRect:screen.frame,styleMask:[.borderless],backing:.buffered,defer:false)
    w.title = "启动台"
    w.isReleasedWhenClosed = false
    w.isOpaque = true
    w.backgroundColor = .black
    w.hasShadow = false
    w.isMovableByWindowBackground = false
    w.isMovable = false
    w.isRestorable = false
    w.tabbingMode = .disallowed
    w.delegate = w
    w.acceptsMouseMovedEvents = true
    w.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.fullScreenDisallowsTiling,.stationary,.ignoresCycle]
    w.level = NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+1)
    w.animationBehavior = .none
    w.contentView = view
    w.pin(to:screen)
    return w
}

final class Controller: NSObject, NSApplicationDelegate {
    #if TEST_BUILD
    let library = Library(file:FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".json"))
    #else
    let library = Library()
    #endif
    lazy var view = LaunchView(library:library)
    var window: LaunchWindow!
    var idle: Timer?
    var presenting = false
    private var previousPresentation: NSApplication.PresentationOptions?
    func coverDesktop() {
        #if TEST_BUILD
        if CommandLine.arguments.contains("--frame-checks") { return }
        #endif
        guard presenting, NSApp.isActive, previousPresentation == nil else { return }
        previousPresentation = NSApp.presentationOptions
        NSApp.presentationOptions = [.hideDock,.hideMenuBar]
    }
    func uncoverDesktop() {
        guard let previous = previousPresentation else { return }
        previousPresentation = nil
        NSApp.presentationOptions = previous
    }
    func applicationDidBecomeActive(_ notification:Notification) { coverDesktop() }
    func applicationWillTerminate(_ note:Notification) { stopWallpaper(); uncoverDesktop() }
    var generation = 0
    let live = LiveWallpaper()
    var wallpaperSource: WallpaperSource?
    var wallpaperTimer: Timer?
    var wallpaperBusy = false
    var wallpaperGeneration = 0
    var wallpaperScreen: WallpaperScreen?
    var liveEnabled: Bool { !UserDefaults.standard.bool(forKey:"disableLiveWallpaper") }
    var canReadLive = false
    var lastShown = Date.distantPast
    var currentDesktop: NSScreen {
        NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation,$0.frame,false) }) ?? NSScreen.main ?? NSScreen.screens[0]
    }

    func applicationDidFinishLaunching(_ note:Notification) {
        #if !TEST_BUILD
        SystemAppIcon.configure()
        #else
        if CommandLine.arguments.contains("--checks") {
            Checks.run()
            return
        }
        #endif
        window = createWindow(view,currentDesktop)
        configureWallpaper()
        #if !TEST_BUILD
        if CommandLine.arguments.contains("--enable-live-wallpaper") && !CGPreflightScreenCaptureAccess() {
            requestWallpaperAccess()
            return
        }
        #endif
        view.dismiss = { [weak self] in self?.hide() }
        view.launch = { [weak self] path,reveal in self?.open(path,reveal:reveal) }
        #if TEST_BUILD
        if CommandLine.arguments.contains("--frame-checks") {
            library.refresh(Catalog())
            prepareScene(currentDesktop)
            window.ignoresMouseEvents = true
            window.alphaValue = 0.006
            window.orderFrontRegardless()
            presenting = true
            FrameProbe(self).start()
            return
        }
        #endif
        show()
        if CommandLine.arguments.contains("--verify-wallpaper") {
            DispatchQueue.main.asyncAfter(deadline:.now()+2.55) { [weak self] in
                guard let self else { return }
                #if TEST_BUILD
                print("Edge probe",self.window.frame,"page",self.view.page,"gesture",self.view.gesture,"viewport",self.view.viewport.frame)
                #endif
                print("Source",self.wallpaperSource?.kind ?? "none","authorized",self.canReadLive,"stream",self.live.reason,"received",self.live.received,"active",self.presenting)
                fflush(stdout)
                self.hide(instant:true)
                NSApp.terminate(nil)
            }
        }
        #if TEST_BUILD
        if CommandLine.arguments.contains("--motion-checks") {
            Timer.scheduledTimer(withTimeInterval:0.55,repeats:false) { _ in Checks.motion(self) }
        }
        if CommandLine.arguments.contains("--glass-checks") {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.55) { Checks.glass(self) }
        }
        if CommandLine.arguments.contains("--window-checks") {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.52) { Checks.live(self) }
        }
        #endif
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        guard window != nil else { return true }
        if presenting {
            if Date().timeIntervalSince(lastShown)>0.32 { hide() }
        } else { show() }
        return false
    }
    func applicationDidResignActive(_ notification:Notification) {
        #if TEST_BUILD
        if CommandLine.arguments.contains("--frame-checks") { return }
        #endif
        if presenting && !view.inMenu { hide(instant:true) }
    }
    func applicationDidChangeScreenParameters(_ note:Notification) {
        if presenting && !NSScreen.screens.isEmpty {
            let screen = currentDesktop
            if screen.frame != window.frame {
                window.pin(to:screen)
                stopWallpaper()
                prepareScene(screen)
                startWallpaper(screen)
            }
        }
    }
    func prepareScene(_ screen:NSScreen) {
        let display = WallpaperScreen(screen)
        let before = wallpaperSource
        let rendered = view.wallpaper.image != nil
        final class ResultBox: @unchecked Sendable { var image:NSImage?; var source:WallpaperSource? }
        let result = ResultBox()
        let work = DispatchWorkItem {
            let source = WallpaperSource.current(display)
            result.source = source
            if before != source || !rendered { result.image = Desktop.backdrop(source.url) }
        }
        DispatchQueue.global(qos:.userInitiated).async(execute:work)
        view.prepare(screen)
        work.wait()
        view.wallpaper.removeLiveFrame()
        if let image = result.image { view.wallpaper.image = image }
        else if result.source != before { view.wallpaper.image = nil }
        wallpaperSource = result.source
    }
    func show() {
        if presenting { return }
        idle?.invalidate()
        generation += 1
        let serial = generation
        let screen = currentDesktop
        window.pin(to:screen)
        if library.apps.isEmpty {
            library.refresh(Catalog())
        } else {
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                let catalog = Catalog()
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == serial, self.presenting, self.view.gesture == .idle, !self.view.track, !self.view.inMenu else { return }
                    if self.library.refresh(catalog) { self.view.icons.flush(); self.view.reload() }
                }
            }
        }
        prepareScene(screen)
        window.alphaValue = reduceMotion ? 1 : 0
        presenting = true
        lastShown = Date()
        if NSApp.isHidden { NSApp.unhide(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        window.makeFirstResponder(view)
        // An accessory app may finish launching before LaunchServices has
        // transferred activation. Request focus once more on the next run loop.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.presenting, self.generation == serial else { return }
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps:true) }
            if !self.window.isKeyWindow { self.window.makeKeyAndOrderFront(nil) }
        }
        coverDesktop()
        startWallpaper(screen)
        view.zoom(1.125)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reduceMotion ? 0 : 0.15
            ctx.timingFunction = CAMediaTimingFunction(name:.easeOut)
            window.animator().alphaValue = 1
        }
        if let error = library.lastError { showError(error) }
    }

    func hide(instant: Bool = false, completion: (() -> Void)? = nil) {
        guard presenting else { return }
        presenting = false
        stopWallpaper()
        generation += 1
        let serial = generation
        view.suspend()
        if !instant { view.expandOut() }
        let finish = { [weak self] in
            guard let self, self.generation == serial else { return }
            self.window.orderOut(nil)
            self.view.wallpaper.removeLiveFrame()
            self.uncoverDesktop()
            if NSApp.isActive { NSApp.hide(nil) }
            completion?()
            // Free the cache and exit after a period of inactivity.
            self.idle = Timer.scheduledTimer(withTimeInterval:180,repeats:false) { [weak self] _ in
                if self?.presenting == false { NSApp.terminate(nil) }
            }
        }
        if instant || reduceMotion { finish(); return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.17
            ctx.timingFunction = CAMediaTimingFunction(name:.easeOut)
            window.animator().alphaValue = 0
        } completionHandler: { finish() }
    }
    func open(_ path:String,reveal:Bool) {
        let url = URL(fileURLWithPath:path)
        hide { [weak self] in
            if reveal {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } else {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at:url,configuration:config) { _,error in
                    if let error {
                        DispatchQueue.main.async {
                            self?.show()
                            self?.showError("未能打开“\(url.deletingPathExtension().lastPathComponent)”。\n\(error.localizedDescription)")
                        }
                    }
                }
            }
        }
    }
    func showError(_ message:String) {
        let alert = NSAlert()
        alert.messageText = "启动台"
        alert.informativeText = message
        alert.addButton(withTitle:"好")
        alert.beginSheetModal(for:window)
    }
}

let app = NSApplication.shared
let controller = Controller()
app.delegate = controller
app.run()
