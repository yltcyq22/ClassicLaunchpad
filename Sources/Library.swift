import AppKit

let launcherID = "local.cyq.ClassicLaunchpad"
let pageSize = 35

func compact(_ s: String) -> String {
    String(s.folding(options: [.diacriticInsensitive, .widthInsensitive, .caseInsensitive], locale: Locale(identifier:"zh_CN")).lowercased().filter { $0.isLetter || $0.isNumber })
}

struct Application: Equatable {
    let path: String
    let title: String
    let filename: String
    let keys: [String]
    let updated: Date?
    var url: URL { URL(fileURLWithPath: path) }

    init(_ url: URL) {
        path = url.path
        filename = url.deletingPathExtension().lastPathComponent
        title = FileManager.default.displayName(atPath: path).replacingOccurrences(of: #"\.app$"#, with: "", options: .regularExpression)
        updated = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        var names = [title, filename]
        if title.unicodeScalars.contains(where: { $0.value >= 0x3400 }),
           let latin = title.applyingTransform(.toLatin, reverse: false) {
            names += [latin, String(latin.split(separator: " ").compactMap(\.first))]
        }
        names.append(String(filename.split(separator: " ").compactMap(\.first)))
        switch filename {
        case "Google Chrome": names += ["谷歌浏览器","谷歌","浏览器","guge"]
        case "Safari": names += ["浏览器","liulanqi"]
        case "System Settings": names += ["系统偏好设置","settings","xtsz"]
        case "Final Cut Pro Creator Studio": names += ["fcp","fcpx"]
        case "App Store": names += ["应用商店","商店"]
        case "VideoFusion-macOS": names += ["jianying","jy"]
        case "Activity Monitor": names += ["任务管理器"]
        default: break
        }
        keys = names.map(compact).filter { !$0.isEmpty }
    }

    func rank(_ query: String) -> Int? {
        if keys.contains(query) { return 0 }
        if keys.contains(where: { $0.hasPrefix(query) }) { return 1 }
        if keys.contains(where: { $0.contains(query) }) { return 2 }
        return nil
    }
}

struct Catalog {
    var apps = [String: Application]()
    var pinned = [String]()
    init() {
        let fm = FileManager.default
        func add(_ url: URL) {
            guard url.pathExtension.lowercased() == "app",
                  !["Apps.app","Siri AI.app"].contains(url.lastPathComponent) || !url.path.hasPrefix("/System/Applications/"),
                  !fm.fileExists(atPath: url.appendingPathComponent("Contents/MacOS/ClassicLaunchpad").path),
                  fm.fileExists(atPath: url.appendingPathComponent("Contents/Info.plist").path) ||
                  fm.fileExists(atPath: url.appendingPathComponent("Info.plist").path) else { return }
            apps[url.path] = Application(url)
        }
        let roots = ["/System/Applications", "/Applications", fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        for path in roots {
            guard let iter = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.isDirectoryKey,.isPackageKey], options: [.skipsHiddenFiles,.skipsPackageDescendants]) else { continue }
            for case let u as URL in iter {
                if u.pathExtension.lowercased() == "app" {
                    iter.skipDescendants()
                    add(u)
                } else if iter.level >= 5 { iter.skipDescendants() }
            }
        }
        // The Safari link in /Applications is marked hidden on some systems.
        add(URL(fileURLWithPath:"/Applications/Safari.app"))
        let dock = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [[String:Any]] ?? []
        for tile in dock {
            guard let data = tile["tile-data"] as? [String:Any], let file = data["file-data"] as? [String:Any],
                  let raw = file["_CFURLString"] as? String, let url = URL(string: raw), url.isFileURL,
                  url.pathExtension == "app", !url.path.hasPrefix("/Volumes/") else { continue }
            if apps[url.path] == nil { add(url) }
            if apps[url.path] != nil { pinned.append(url.path) }
        }
    }

    func initialOrder() -> [Tile] {
        var rest = apps.values.sorted {
            let cmp = $0.title.localizedStandardCompare($1.title)
            return cmp == .orderedSame ? $0.path < $1.path : cmp == .orderedAscending
        }
        var roots = [Tile]()
        func collect(_ label: String, _ test: (Application) -> Bool) {
            let children = rest.filter(test).map(\.path)
            rest.removeAll(where: test)
            if children.count > 1 { roots.append(Tile(folder: label, children: children)) }
            else if let single = children.first { roots.append(Tile(single)) }
        }
        let names = [
            "Safari","Mail","Contacts","Calendar","Reminders","Notes","Maps",
            "Messages","FaceTime","Photos","Photo Booth","Clock","Weather","FindMy",
            "Music","Podcasts","TV","Books","App Store","System Settings","@utilities",
            "Shortcuts","Home","VoiceMemos","Freeform","Passwords","iPhone Mirroring","Preview"
        ]
        for name in names {
            if name == "@utilities" {
                let extras = ["Time Machine","Automator","Image Capture","Font Book","Mission Control","Dictionary","Stickies","TextEdit","QuickTime Player","Calculator","Chess"]
                collect("其他") { $0.path.contains("/Utilities/") || extras.contains($0.filename) }
            } else if let i = rest.firstIndex(where: { $0.filename == name }) {
                roots.append(Tile(rest.remove(at:i).path))
            }
        }
        for path in pinned {
            if let i = rest.firstIndex(where: { $0.path == path }) { roots.append(Tile(rest.remove(at:i).path)) }
        }
        collect("Windows 应用") { $0.path.contains("/Applications/CrossOver/") }
        roots.append(contentsOf: rest.map { Tile($0.path) })
        return roots
    }
}

struct Tile: Codable, Equatable {
    static let newFolderName = "文件夹"
    let id: String
    var name: String
    var children: [String]
    var isFolder: Bool { !children.isEmpty }
    init(_ path: String) { id = path; name = ""; children = [] }
    init(folder: String, children: [String]) { id = UUID().uuidString; name = folder; self.children = children }
}

final class Library {
    private(set) var roots = [Tile]()
    private(set) var apps = [String:Application]()
    private var history = [[Tile]]()
    private let file: URL
    private(set) var lastError: String?
    var canUndo: Bool { !history.isEmpty }
    init(file: URL? = nil) {
        self.file = file ?? FileManager.default.urls(for:.applicationSupportDirectory, in:.userDomainMask)[0]
            .appendingPathComponent(launcherID).appendingPathComponent("layout.json")
        if let data = try? Data(contentsOf:self.file) {
            roots = (try? JSONDecoder().decode([Tile].self, from:data)) ?? []
        }
    }
    func title(_ tile: Tile) -> String { tile.isFolder ? tile.name : apps[tile.id]?.title ?? "" }
    func children(_ folder: String) -> [Tile] { (roots.first { $0.id == folder }?.children ?? []).map(Tile.init) }
    func search(_ text: String) -> [Tile] {
        let key = compact(text)
        if key.isEmpty { return text.isEmpty ? roots : [] }
        let paths = roots.flatMap { $0.isFolder ? $0.children : [$0.id] }
        return paths.compactMap { path -> (Tile,Int)? in
            guard let rank = apps[path]?.rank(key) else { return nil }
            return (Tile(path),rank)
        }.sorted { $0.1 < $1.1 }.map { $0.0 }
    }
    @discardableResult func refresh(_ catalog: Catalog) -> Bool {
        if apps == catalog.apps { return false }
        apps = catalog.apps
        guard !apps.isEmpty else { return false }
        history.removeAll()
        let prev = roots
        if roots.isEmpty {
            roots = catalog.initialOrder()
        } else {
            var unseen = Set(apps.keys)
            roots = roots.compactMap { entry in
                var item = entry
                if !entry.isFolder { return unseen.remove(entry.id) == nil ? nil : entry }
                item.children = item.children.filter { unseen.remove($0) != nil }
                if item.children.count == 1 { return Tile(item.children[0]) }
                return item.children.isEmpty ? nil : item
            }
            let newApps = unseen.sorted { apps[$0]!.title.localizedStandardCompare(apps[$1]!.title) == .orderedAscending }
            roots += newApps.map(Tile.init)
        }
        if roots != prev { save() }
        return true
    }
    private func save() {
        do {
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(), withIntermediateDirectories:true)
            try JSONEncoder().encode(roots).write(to:file,options:.atomic)
            lastError = nil
        } catch { lastError = "无法保存布局，请检查磁盘空间和文件夹权限。" }
    }
    func undo() {
        guard let prior = history.popLast() else { return }
        roots = prior
        save()
    }
    private func edit(_ block: () -> Void) {
        let prev = roots
        block()
        guard roots != prev else { return }
        let ids = roots.flatMap { $0.isFolder ? $0.children : [$0.id] }
        guard ids.count == apps.count, Set(ids) == Set(apps.keys) else { roots = prev; return }
        if history.count >= 30 { history.removeFirst() }
        history.append(prev)
        save()
    }
    func rename(_ folder: String, _ text: String) {
        let name = text.trimmingCharacters(in:.whitespacesAndNewlines)
        if !name.isEmpty, let i = roots.firstIndex(where: { $0.id == folder && $0.isFolder }) {
            edit { roots[i].name = String(name.prefix(50)) }
        }
    }
    func unpack(_ folder: String) {
        guard let i = roots.firstIndex(where: { $0.id == folder && $0.isFolder }) else { return }
        edit { roots.replaceSubrange(i...i,with:roots[i].children.map(Tile.init)) }
    }
    func sortInside(_ folder: String, id: String, at index: Int) {
        guard let i = roots.firstIndex(where: { $0.id == folder }),
              let old = roots[i].children.firstIndex(of:id) else { return }
        edit {
            roots[i].children.remove(at:old)
            let dest = min(max(0,index),roots[i].children.count)
            roots[i].children.insert(id,at:dest)
        }
    }
    // Resolve the target by identity after removing the source. A two-item folder
    // collapses to its remaining app, so its old index stays valid.
    func move(_ item: Tile, to index: Int, into target: String? = nil) {
        if item.id == target || (item.isFolder && target != nil) { return }
        edit {
            if let i = roots.firstIndex(where: { $0.id == item.id }) {
                roots.remove(at:i)
            } else if let i = roots.firstIndex(where: { $0.children.contains(item.id) }) {
                if roots[i].id == target { return }
                roots[i].children.removeAll { $0 == item.id }
                if roots[i].children.count == 1 { roots[i] = Tile(roots[i].children[0]) }
            } else { return }
            if let target, let i = roots.firstIndex(where: { $0.id == target }) {
                if roots[i].isFolder { roots[i].children.append(item.id) }
                else { roots[i] = Tile(folder:Tile.newFolderName,children:[target,item.id]) }
            } else {
                roots.insert(item,at:min(max(index,0),roots.count))
            }
        }
    }
}
