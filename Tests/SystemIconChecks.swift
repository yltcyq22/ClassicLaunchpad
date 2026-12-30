import AppKit

extension Checks {
    /// Work on a disposable copy only. Never set an icon on a release build,
    /// on the test runner or on the user's existing launcher.
    static func systemIcon() throws {
        let fm = FileManager.default
        let suite = "local.cyq.LaunchpadTests.icons." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        let root = fm.temporaryDirectory.appendingPathComponent(suite)
        let target = root.appendingPathComponent("Applications/Launcher.app")
        try fm.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
        defer {
            defaults.removePersistentDomain(forName:suite)
            try? fm.removeItem(at:root)
        }
        try fm.copyItem(at:Bundle.main.bundleURL,to:target)
        let original = target.appendingPathComponent("Contents/Resources/AppIcon.icns")
        let originalBytes = try Data(contentsOf:original)
        let marker = target.appendingPathComponent("Icon\r")
        let source = SystemAppIcon.source
        let key = SystemAppIcon.installedKey
        func read(_ url:URL,_ installed:Bool) -> NSImage? {
            SystemAppIcon.resolve(target:target,system:url,
                roots:installed ? [target.deletingLastPathComponent()] : [],defaults:defaults)
        }
        func verify(_ ok:Bool,_ text:String) {
            guard ok else { print("FAILED",text); exit(1) }
            print("OK",text)
        }
        verify(read(root,true) == nil && !fm.fileExists(atPath:marker.path), "missing system app keeps fallback")
        guard Bundle(url:source)?.bundleIdentifier == "com.apple.apps.launcher" else { return }
        verify(read(source,false) != nil && !fm.fileExists(atPath:marker.path) && defaults.data(forKey:key)==nil,
               "uninstalled copy uses memory only")
        let first = read(source,true)
        verify(first != nil && fm.fileExists(atPath:marker.path) && defaults.data(forKey:key) != nil,
               "first writable installation gets Finder icon")
        let firstDate = try fm.attributesOfItem(atPath:marker.path)[.modificationDate] as? Date
        _ = read(source,true)
        let nextDate = try fm.attributesOfItem(atPath:marker.path)[.modificationDate] as? Date
        verify(firstDate != nil && firstDate == nextDate, "second launch does not rewrite icon")
        defaults.removeObject(forKey:key)
        _ = read(source,true)
        verify(defaults.data(forKey:key) == nil, "preserve pre-existing custom icon")
        defaults.set(try target.appendingPathComponent("Contents/MacOS/ClassicLaunchpad")
            .resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier as? Data,forKey:key)
        verify(NSWorkspace.shared.setIcon(nil,forFile:target.path,options:[]), "can clear the custom icon in Finder")
        _ = read(source,true)
        verify(!fm.fileExists(atPath:marker.path), "honor manual icon removal")
        verify(try Data(contentsOf:original) == originalBytes, "bundled fallback unchanged")
    }
}
