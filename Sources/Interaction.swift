import AppKit

extension LaunchView {
    override func hitTest(_ point:NSPoint) -> NSView? {
        let p = convert(point,from:superview)
        guard bounds.contains(p) else { return nil }
        if !search.isHidden, let hit = search.hitTest(p) { return hit }
        if !dots.isHidden && dots.frame.contains(p) { return dots }
        if !heading.isHidden, let hit = heading.hitTest(p) { return hit }
        return self
    }
    func index(at p:NSPoint) -> Int? {
        let i = grid.index(p) + first
        guard items.indices.contains(i) else { return nil }
        let c = grid.center(i)
        let r = grid.iconSize * 0.47
        let textWidth = min(grid.width*0.47,CGFloat(library.title(items[i]).count)*grid.fontSize*0.5+12)
        if (abs(p.x-c.x)<r && abs(p.y-c.y)<r) ||
            (abs(p.x-c.x)<textWidth && p.y>=c.y+r && p.y<c.y+r+grid.fontSize+10) { return i }
        return nil
    }

    func undoEdit() {
        if moving != nil { return }
        library.undo()
        reload()
    }

    override func rightMouseDown(with event:NSEvent) {
        guard gesture == .idle else { return }
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow,from:nil)
        let menu = NSMenu()
        func add(_ title:String, _ name:String, _ item:Tile? = nil, _ symbol:String = "") {
            let command = NSMenuItem(title:title,action:#selector(performAction(_:)),keyEquivalent:"")
            command.target = self
            command.identifier = NSUserInterfaceItemIdentifier(name)
            command.representedObject = item?.id
            if !symbol.isEmpty { command.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil) }
            menu.addItem(command)
        }
        if let i = index(at:p) {
            let tile = items[i]
            add("打开","open",tile,tile.isFolder ? "folder" : "arrow.up.forward.app")
            if tile.isFolder {
                add("重新命名","rename",tile,"pencil")
                add("解散文件夹","unpack",tile,"square.grid.3x3")
            } else {
                add("在访达中显示","reveal",tile,"magnifyingglass")
            }
            if !isSearching {
                if folder != nil { add("移出文件夹","out",tile,"arrow.up.right") }
                if pages>1 { menu.addItem(.separator()) }
                if page>0 { add("移到上一页","previous",tile,"chevron.left") }
                if page+1<pages { add("移到下一页","next",tile,"chevron.right") }
            }
        }
        if library.canUndo || menu.items.isEmpty {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            if library.canUndo { add("撤销上次整理","undo",nil,"arrow.uturn.backward") }
            if let title = wallpaperCommand?() {
                add(title,"wallpaper",nil,"photo")
            }
            add("收起启动台","close",nil,"xmark")
            add("退出启动台","quit",nil,"power")
        }
        inMenu = true
        NSMenu.popUpContextMenu(menu,with:event,for:self)
        inMenu = false
    }
    @objc func performAction(_ sender:NSMenuItem) {
        let op = sender.identifier?.rawValue
        if op == "wallpaper" { DispatchQueue.main.async { [weak self] in self?.editWallpaper?() }; return }
        if op == "undo" { undoEdit(); return }
        if op == "close" { dismiss?(); return }
        if op == "quit" { NSApp.terminate(nil); return }
        guard let id = sender.representedObject as? String, let tile = items.first(where: { $0.id == id }) else { return }
        switch op {
        case "open","reveal": activate(tile,reveal:op == "reveal")
        case "rename": activate(tile); heading.selectText(nil)
        case "unpack": library.unpack(id); reload()
        case "out":
            guard let folder, let i = library.roots.firstIndex(where: { $0.id == folder }) else { return }
            library.move(tile,to:i+1)
            leaveFolder()
            navigate((i+1)/pageSize)
        case "previous","next":
            let dest = page + (op == "next" ? 1 : -1)
            let position = dest*grid.count + (dest<page ? grid.count-1 : 0)
            if let folder { library.sortInside(folder,id:id,at:position) }
            else { library.move(tile,to:position) }
            page = dest
            reload()
        default: break
        }
    }
}
