import AppKit

extension Controller {
    func configureWallpaper() {
        live.onImage = { [weak self] image in
            guard let self,self.presenting else { return }
            self.view.wallpaper.present(image)
        }
        live.onEnd = { [weak self] in self?.view.wallpaper.removeLiveFrame() }
        view.wallpaperCommand = { [weak self] in
            guard let self else { return "实时壁纸" }
            if !self.liveEnabled { return "启用实时壁纸" }
            if !self.canReadLive { return "授权实时壁纸…" }
            if self.live.received { return "关闭实时壁纸" }
            return "当前使用壁纸快照，重试实时同步"
        }
        view.editWallpaper = { [weak self] in self?.changeWallpaperMode() }
        let notifications = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification,NSWorkspace.didWakeNotification,NSWorkspace.screensDidWakeNotification] {
            notifications.addObserver(self,selector:#selector(rebindWallpaper),name:name,object:nil)
        }
    }

    func requestWallpaperAccess() {
        #if !TEST_BUILD
        UserDefaults.standard.removeObject(forKey:"disableLiveWallpaper")
        if CGPreflightScreenCaptureAccess() { show(); return }
        let request = {
            NSApp.activate()
            let granted = CGRequestScreenCaptureAccess()
            print("System request returned",granted)
            fflush(stdout)
            if !granted {
                let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
                NSWorkspace.shared.open(url)
            }
            // A fresh process will see the user's decision at next launch.
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { NSApp.terminate(nil) }
        }
        if presenting { hide(completion:request) } else { DispatchQueue.main.async(execute:request) }
        #endif
    }
    func changeWallpaperMode() {
        if live.received {
            UserDefaults.standard.set(true,forKey:"disableLiveWallpaper")
            live.stop()
            view.wallpaper.removeLiveFrame()
            return
        }
        UserDefaults.standard.removeObject(forKey:"disableLiveWallpaper")
        if CGPreflightScreenCaptureAccess() {
            rebindWallpaper()
        } else { requestWallpaperAccess() }
    }
    @objc func rebindWallpaper() {
        guard presenting, let screen = window.screen else { return }
        stopWallpaper()
        view.wallpaper.removeLiveFrame()
        startWallpaper(screen)
        pollWallpaper()
    }
    func startWallpaper(_ screen:NSScreen) {
        let display = WallpaperScreen(screen)
        wallpaperScreen = display
        #if !TEST_BUILD
        canReadLive = liveEnabled && CGPreflightScreenCaptureAccess()
        if canReadLive { live.start(display) }
        #endif
        wallpaperTimer?.invalidate()
        let timer = Timer(timeInterval:0.85,repeats:true) { [weak self] _ in self?.pollWallpaper() }
        timer.tolerance = 0.07
        RunLoop.main.add(timer,forMode:.common)
        wallpaperTimer = timer
    }
    func stopWallpaper() {
        wallpaperGeneration += 1
        wallpaperTimer?.invalidate()
        wallpaperTimer = nil
        wallpaperBusy = false
        wallpaperScreen = nil
        live.stop()
    }
    func pollWallpaper() {
        guard presenting, !wallpaperBusy, let screen = window.screen else { return }
        let display = WallpaperScreen(screen)
        let before = wallpaperSource
        let generation = wallpaperGeneration
        let rendered = view.wallpaper.image != nil
        wallpaperBusy = true
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let source = WallpaperSource.current(display)
            let changed = source != before || !rendered
            let image = changed ? Desktop.backdrop(source.url) : nil
            DispatchQueue.main.async { [weak self] in
                guard let self, self.presenting, generation == self.wallpaperGeneration else { return }
                self.wallpaperBusy = false
                if changed, let image {
                    self.wallpaperSource = source
                    self.view.wallpaper.image = image
                }
                if self.wallpaperScreen?.id != display.id || self.wallpaperScreen?.url != display.url ||
                    (source.url != before?.url && changed && image != nil) {
                    self.wallpaperScreen = display
                    self.view.wallpaper.removeLiveFrame()
                    if self.liveEnabled && self.canReadLive { self.live.start(display) }
                }
            }
        }
    }
}
