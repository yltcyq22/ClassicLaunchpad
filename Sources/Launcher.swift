import AppKit

final class LaunchView: Flipped, NSTextFieldDelegate {
    let library: Library
    let icons = Icons()
    let wallpaper = Backdrop()
    let search = SearchBox()
    let dots = Dots()
    let viewport = Passthrough()
    let strip = Passthrough()
    let defocus = HomeDefocus()
    let glass = FolderGlass()
    let heading = plainField(29,weight:.medium)
    let message = NSTextField(labelWithString:"")
    var dismiss: (() -> Void)?
    var wallpaperCommand: (() -> String)?
    var editWallpaper: (() -> Void)?
    var launch: ((String,Bool) -> Void)?
    var safe = NSRect.zero
    var grid = Geometry(box:.zero,cols:7,rows:5)
    var items = [Tile]()
    var cells = [Int:Cell]()
    private var reusable = [String:Cell]()
    var selection: Int?
    var page = 0
    var homePage = 0
    var folder: String?
    var query: String { search.input.stringValue.trimmingCharacters(in:.whitespacesAndNewlines) }
    var isSearching: Bool { !query.isEmpty }
    var pages: Int { max(1,(items.count+grid.count-1)/grid.count) }
    var first: Int { page*grid.count }
    var down: NSPoint = .zero
    var held: Int?
    enum Gesture { case idle, pending, paging, arranging }
    var gesture = Gesture.idle
    let holdDuration: TimeInterval = 0.43
    var holdTimer: Timer?
    var previewTimer: Timer?
    var pendingSlot: Int?
    var downTime: TimeInterval = 0
    var swipeMotion = PageGesture()
    var wasEditing = false
    var didMoveIcon = false
    var grabOffset: NSPoint = .zero
    var previewIndex: Int?
    var lastPoint: NSPoint = .zero
    var moving: Tile?
    var ghost: Cell?
    var flights: Passthrough?
    var finishFlights: (() -> Void)?
    var sourceFolder: String?
    var mergeIndex: Int?
    var edgeTimer: Timer?
    var edge = 0
    var lastWheel: TimeInterval = 0
    var track = false
    var releaseTimer: Timer?
    var transition = 0
    var inMenu = false
    var ready = false
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init(library: Library) {
        self.library = library
        super.init(frame:.zero)
        appearance = NSAppearance(named:.darkAqua)
        wantsLayer = true
        layer?.masksToBounds = true
        for v in [wallpaper,defocus,glass,viewport,search,heading,message,dots] {
            v.wantsLayer = true
            addSubview(v)
        }
        viewport.layer?.masksToBounds = true
        strip.wantsLayer = true
        strip.layerContentsRedrawPolicy = .onSetNeedsDisplay
        viewport.addSubview(strip)
        heading.alignment = .left
        heading.setAccessibilityLabel("文件夹名称")
        heading.delegate = self
        search.input.delegate = self
        search.clear.target = self
        search.clear.action = #selector(clearSearch)
        message.alignment = .center
        message.font = .systemFont(ofSize:24,weight:.medium)
        message.textColor = white.withAlphaComponent(0.8)
        dots.choose = { [weak self] p in self?.navigate(p) }
        setAccessibilityLabel("启动台")
    }
    required init?(coder:NSCoder) { fatalError() }

    func prepare(_ screen:NSScreen) {
        ready = false
        frame = NSRect(origin:.zero,size:screen.frame.size)
        wallpaper.frame = bounds
        let inset = screen.safeAreaInsets
        safe = NSRect(x:inset.left,y:inset.top,width:bounds.width-inset.left-inset.right,height:bounds.height-inset.top-inset.bottom)
        window?.makeFirstResponder(self)
        search.input.stringValue = ""
        homePage = 0
        folder = nil
        page = 0
        releaseDrag()
        ready = true
        reload()
    }
    func suspend() {
        ready = false
        endFlights()
        defocus.clear()
        window?.makeFirstResponder(self)
        releaseDrag()
        releaseTimer?.invalidate()
        track = false
        lastWheel = 0
        strip.layer?.removeAllAnimations()
    }
    func geometry() {
        let h = safe.height, w = safe.width
        search.isHidden = folder != nil
        glass.isHidden = folder == nil
        heading.isHidden = folder == nil
        if folder == nil { defocus.clear() }
        if let folder {
            let gw = min(w*0.84,h*1.47)
            let gh = min(h*0.743,gw*0.62)
            let b = NSRect(x:safe.midX-gw/2,y:safe.midY-gh/2+h*0.023,width:gw,height:gh).integral
            glass.frame = b
            let fontSize = min(46,max(26,round(gh*0.048)))
            heading.font = .systemFont(ofSize:fontSize,weight:.semibold)
            heading.frame = NSRect(x:b.minX+gw*0.068,y:b.minY-fontSize*1.93,width:gw*0.864,height:fontSize*1.42).integral
            if heading.currentEditor() == nil {
                heading.stringValue = library.roots.first { $0.id == folder }?.name ?? ""
            }
            grid = Geometry(box:NSRect(x:b.minX+gw*0.038,y:b.minY+gh*0.026,width:gw*0.924,height:gh*0.905),cols:7,rows:4)
        } else {
            grid = Geometry.home(in:safe)
            let sw = min(408,max(w*0.17,270)), sh: CGFloat = h >= 1080 ? 46 : 36
            search.frame = NSRect(x:safe.midX-sw/2,y:safe.minY+max(sh/2+6,h*0.051)-sh/2,width:sw,height:sh).integral
            search.sync()
        }
        for v in [glass, viewport, heading, dots] { v.layer?.removeAllAnimations() }
        // Use screen coordinates inside the viewport too. When a folder
        // is open, its glass edge clips both pages during a swipe.
        let aperture = folder == nil ? bounds : glass.frame
        viewport.frame = aperture
        viewport.bounds = aperture
        viewport.layer?.cornerRadius = folder == nil ? 0 : glass.radius
        viewport.layer?.cornerCurve = .continuous
        dots.partial = 0
        dots.count = pages
        dots.current = page
        dots.spacing = min(h > 1000 ? 21 : 18, (safe.width-24)/CGFloat(pages))
        let y = folder == nil ? safe.minY+h*0.933 : glass.frame.maxY - glass.frame.height*0.041
        let dw = CGFloat(pages)*dots.spacing
        dots.frame = NSRect(x:safe.midX-dw/2,y:y-15,width:dw,height:30).integral
        message.frame = NSRect(x:safe.minX,y:safe.midY-24,width:safe.width,height:48)
        message.isHidden = !items.isEmpty
        message.stringValue = isSearching ? "没有找到应用" : "正在载入应用…"
    }
    func reload() {
        endFlights()
        guard ready else { return }
        transition += 1
        releaseTimer?.invalidate()
        track = false
        strip.layer?.removeAllAnimations()
        if let id = folder, library.children(id).isEmpty { folder = nil; page = homePage }
        items = folder.map(library.children) ?? library.search(query)
        if let sel = selection { cells[sel]?.chosen = false }
        selection = isSearching && !items.isEmpty ? 0 : nil
        grid.cols = 7
        grid.rows = folder == nil ? 5 : 4
        page = min(pages-1,max(0,page))
        if selection != nil { selection = first }
        geometry()
        // Reuse the original surfaces on a reorder instead of destroying and
        // rebuilding the entire NSView tree when the pointer is released.
        for cell in cells.values { reusable[cell.tile.id] = cell }
        cells.removeAll(keepingCapacity:true)
        strip.frame = NSRect(x:-CGFloat(page)*pageSpan,y:0,width:pageSpan*CGFloat(pages-1)+bounds.width,height:bounds.height)
        populate(page)
        warmNeighbors()
        for c in reusable.values { c.removeFromSuperview() }
        reusable.removeAll(keepingCapacity:true)
    }

    func warmNeighbors() {
        if pages <= 3 {
            for number in 0..<pages { populate(number) }
        } else {
            if page+1<pages { populate(page+1) }
            if page>0 { populate(page-1) }
        }
        for (i,c) in cells {
            c.setAccessibilityElement(i/grid.count == page)
        }
    }

    func makeCell(_ tile: Tile, frame: NSRect, floating: Bool = false) -> Cell {
        let pixelScale = window?.backingScaleFactor ?? 1
        if !floating, let cell = reusable[tile.id], cell.tile == tile, cell.frame.size == frame.size,
           cell.iconSize == grid.iconSize,cell.labelSize == grid.fontSize,
           cell.backingScale == pixelScale,cell.revision == icons.revision {
            reusable[tile.id] = nil
            cell.pressed = false
            cell.receiving = false
            cell.layer?.removeAllAnimations()
            if cell.frame.origin != frame.origin { cell.setFrameOrigin(frame.origin) }
            return cell
        }
        let c = Cell(frame:frame)
        c.tile = tile
        c.iconSize = grid.iconSize
        c.labelSize = grid.fontSize
        c.label = library.title(tile)
        c.images = (tile.isFolder ? Array(tile.children.prefix(9)) : [tile.id]).map(icons.image)
        c.wantsLayer = true
        c.floating = floating
        c.revision = icons.revision
        c.setAccessibilityRole(.button)
        c.prepareTexture(in:icons,scale:pixelScale)
        c.setAccessibilityLabel(c.label + (tile.isFolder ? "，文件夹" : ""))
        c.setAccessibilityElement(!floating)
        if (c.label as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:c.labelSize)]).width > frame.width-2 { c.toolTip = c.label }
        c.onPress = { [weak self] in self?.activate(tile) }
        return c
    }
    func populate(_ number:Int) {
        guard (0..<pages).contains(number) else { return }
        guard cells[number*grid.count] == nil else { return }
        let range = number*grid.count..<min((number+1)*grid.count, items.count)
        for i in range where cells[i] == nil {
            let f = grid.frame(i).offsetBy(dx:CGFloat(number)*pageSpan,dy:0)
            var displayed = items[i]
            // Preview extraction without writing to disk. The hit target stays
            // the original folder, so dropping back on it cancels the edit.
            if folder == nil, displayed.id == sourceFolder, let moving {
                displayed.children.removeAll { $0 == moving.id }
                if displayed.children.count == 1 { displayed = Tile(displayed.children[0]) }
            }
            let c = makeCell(displayed,frame:f)
            c.chosen = selection == i
            c.alphaValue = moving?.id == items[i].id ? 0 : 1
            c.setAccessibilityElement(number == page)
            if moving != nil && number == page { c.wiggle(i) }
            cells[i] = c
            if c.superview !== strip { strip.addSubview(c) }
        }
    }
    func select(_ index:Int?) {
        if let sel = selection { cells[sel]?.chosen = false }
        selection = index
        if let index { cells[index]?.chosen = true }
    }
    func activate(_ tile: Tile, reveal: Bool = false) {
        if tile.isFolder {
            window?.makeFirstResponder(self)
            endFlights()
            let index = items.firstIndex(where:{ $0.id == tile.id }) ?? first
            let source = cells[index]?.thumbnailRects(in:self) ?? []
            let box = grid.folderBox(index)
            defocus.capture(self)
            retireGrid(toward:box,closing:false,excluding:index)
            homePage = page
            folder = tile.id
            page = 0
            reload()
            unfold(from:box,thumbnails:source)
        } else { launch?(tile.id,reveal) }
    }
    func leaveFolder(animated: Bool = true) {
        window?.makeFirstResponder(self)
        endFlights()
        var returning = [String:CGRect]()
        var target: Int?
        if animated, let id = folder, let position = library.roots.firstIndex(where:{ $0.id==id }) {
            target = position
            let home = Geometry.home(in:safe)
            let visible = visibleIconRects()
            // Only the remaining first nine fly to new thumbnail slots.
            // The lifted app stays above the panel under the pointer.
            for child in items.lazy.filter({ $0.id != self.moving?.id }).prefix(9) {
                returning[child.id] = visible[child.id]
            }
            retireGrid(toward:home.folderBox(position),closing:true,returning:Set(returning.keys))
        }
        folder = nil
        page = homePage
        reload()
        if animated {
            zoom(0.955)
            fadeIn([strip,search,dots],duration:0.20)
            if let target, let cell = cells[target] { retract(returning,into:cell) }
        }
    }
    @objc func clearSearch() {
        window?.makeFirstResponder(self)
        search.input.stringValue = ""
        page = homePage
        reload()
    }
    func escape() {
        if gesture != .idle { releaseDrag(); reload() }
        else if isSearching || !search.input.stringValue.isEmpty { clearSearch() }
        else if search.expanded && folder == nil { window?.makeFirstResponder(self); search.sync() }
        else if folder != nil { leaveFolder() }
        else { dismiss?() }
    }
    func controlTextDidBeginEditing(_ obj:Notification) { search.sync() }
    func controlTextDidEndEditing(_ obj:Notification) {
        if let field = obj.object as? NSTextField, field === heading, let folder {
            library.rename(folder,heading.stringValue)
            heading.stringValue = library.roots.first { $0.id == folder }?.name ?? ""
        }
        search.sync()
    }
    func controlTextDidChange(_ obj:Notification) {
        guard obj.object as? NSTextField === search.input else { return }
        if !search.isHidden && !query.isEmpty && items == library.roots { homePage = page }
        page = isSearching ? 0 : homePage
        reload()
    }
    func control(_ control:NSControl, textView:NSTextView, doCommandBy commandSelector:Selector) -> Bool {
        if textView.hasMarkedText() { return false }
        let name = NSStringFromSelector(commandSelector)
        if control === heading {
            if name == "cancelOperation:" || name.hasPrefix("insertNewline") {
                if name == "cancelOperation:", let folder {
                    heading.stringValue = library.roots.first { $0.id == folder }?.name ?? ""
                }
                window?.makeFirstResponder(self)
                return true
            }
            return false
        }
        switch name {
        case "cancelOperation:": escape()
        case "insertNewline:", "insertLineBreak:": accept()
        case "moveUp:": step(-grid.cols)
        case "moveDown:": step(grid.cols)
        case "moveLeft:" where isSearching && textView.selectedRange().location == 0: step(-1)
        case "moveRight:" where isSearching && NSMaxRange(textView.selectedRange()) == (textView.string as NSString).length: step(1)
        case "insertTab:": step(1)
        case "insertBacktab:": step(-1)
        default: return false
        }
        return true
    }
    func accept(_ reveal: Bool = false) {
        guard let i = selection ?? (isSearching ? first : nil), items.indices.contains(i) else { return }
        activate(items[i],reveal:reveal)
    }
    func step(_ delta:Int) {
        guard !items.isEmpty else { return }
        let i = min(items.count-1,max(0,selection.map { $0+delta } ?? first))
        if i/grid.count != page { navigate(i/grid.count,select:i) } else { select(i) }
    }
    func startTyping() {
        if folder != nil { leaveFolder(animated:false) }
        if !isSearching { homePage = page }
        window?.makeFirstResponder(search.input)
        search.sync()
    }
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            let key = event.charactersIgnoringModifiers?.lowercased()
            if event.keyCode == 123 || event.keyCode == 124 {
                if gesture == .idle { navigate(page + (event.keyCode == 123 ? -1 : 1)) }
                return true
            }
            if key == "q" { NSApp.terminate(nil); return true }
            if key == "w" { dismiss?(); return true }
            if key == "f" { startTyping(); search.input.selectText(nil); return true }
            if event.keyCode == 36 { accept(true); return true }
            if let tv = window?.firstResponder as? NSTextView {
                switch key {
                case "a": tv.selectAll(nil)
                case "v": tv.pasteAsPlainText(nil)
                case "c": tv.copy(nil)
                case "x": tv.cut(nil)
                case "z": tv.undoManager?.undo()
                default: return false
                }
                return true
            }
            if key == "v" { startTyping(); (search.input.currentEditor() as? NSTextView)?.pasteAsPlainText(nil); return true }
            if key == "z" { undoEdit(); return true }
        }
        return super.performKeyEquivalent(with:event)
    }
    override func keyDown(with event:NSEvent) {
        if gesture != .idle && event.keyCode != 53 { return }
        switch event.keyCode {
        case 53: escape()
        case 36,76: accept(event.modifierFlags.contains(.command))
        case 123,124:
            let dir = event.keyCode == 123 ? -1 : 1
            if selection == nil && pages>1 { navigate(page+dir) } else { step(dir) }
        case 125: step(grid.cols)
        case 126: step(-grid.cols)
        case 48: step(event.modifierFlags.contains(.shift) ? -1 : 1)
        case 116: navigate(page-1)
        case 121: navigate(page+1)
        case 115: navigate(0)
        case 119: navigate(pages-1)
        case 51: if isSearching { clearSearch() }
        default:
            guard !event.modifierFlags.contains(.command), !event.modifierFlags.contains(.control),
                  let chars = event.characters, !chars.isEmpty, chars.unicodeScalars.allSatisfy({ $0.value < 0xf700 && $0.value >= 0x20 }) else { return }
            startTyping()
            (search.input.currentEditor() as? NSTextView)?.keyDown(with:event)
        }
    }
    override func swipe(with event:NSEvent) {
        if gesture == .idle && event.deltaX != 0 { navigate(page + (event.deltaX < 0 ? 1 : -1)) }
    }
    override func magnify(with event:NSEvent) {
        if gesture == .idle && event.magnification > 0.07 { dismiss?() }
    }
}
