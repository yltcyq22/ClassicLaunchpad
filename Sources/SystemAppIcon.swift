import AppKit

/// Only the user's Mac supplies the system artwork. No icon data is downloaded
/// or copied into Contents/Resources, and the application never re-signs itself.
enum SystemAppIcon {
    static let source = URL(fileURLWithPath:"/System/Applications/Apps.app",isDirectory:true)
    static let installedKey = "systemIconInstalledForExecutable"

    static func configure() {
        let target = Bundle.main.bundleURL
        let roots = FileManager.default.urls(for:.applicationDirectory,in:[.localDomainMask,.userDomainMask])
        let image = resolve(target:target, system:source, roots:roots, defaults:.standard)
        if let image { NSApp.applicationIconImage = image }
    }

    static func resolve(target:URL,system:URL,roots:[URL],defaults:UserDefaults) -> NSImage? {
        let fm = FileManager.default
        let ws = NSWorkspace.shared
        let url = target.resolvingSymlinksInPath()
        guard url.pathExtension == "app", let executable = Bundle(url:url)?.executableURL else { return nil }

        // Finder stores a directory icon in a hidden file ending with CR.
        // customIconKey alone can return nil even for an existing custom icon.
        let file = url.appendingPathComponent("Icon\r")
        let identity = (try? executable.resourceValues(forKeys:[.fileResourceIdentifierKey]))?.fileResourceIdentifier as? Data
        if fm.fileExists(atPath:file.path) || (try? fm.destinationOfSymbolicLink(atPath:file.path)) != nil ||
            (try? url.resourceValues(forKeys:[.customIconKey]))?.customIcon != nil ||
            (identity != nil && defaults.data(forKey:installedKey) == identity) {
            return ws.icon(forFile:url.path)
        }

        guard system.standardizedFileURL == source,
              Bundle(url:system)?.bundleIdentifier == "com.apple.apps.launcher" else { return nil }
        let image = ws.icon(forFile:system.path)
        guard image.isValid else { return nil }
        image.size = NSSize(width:512,height:512)
        // A DMG, translocated launch or development build can use an in-memory
        // icon. Only a writable installation gets Finder's persistent icon.
        guard roots.contains(where:{ url.path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }),
              !url.pathComponents.contains("AppTranslocation"),
              let info = try? url.resourceValues(forKeys:[.volumeIsReadOnlyKey,.isWritableKey]),
              info.volumeIsReadOnly == false, info.isWritable == true else { return image }
        if ws.setIcon(image,forFile:url.path,options:[]), let identity {
            defaults.set(identity,forKey:installedKey)
        }
        return image
    }
}
