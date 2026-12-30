import AppKit

enum Checks {
    static func run() {
        do { try systemIcon() } catch { print("FAILED icon test",error); exit(1) }
        let fm = FileManager.default
        let folder = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("snapshots")
        try! fm.createDirectory(at:folder,withIntermediateDirectories:true)
        let file = folder.appendingPathComponent(UUID().uuidString+".json")
        var stamp = Date()
        func elapsed(_ what:String) {
            print(what,Int(1000*Date().timeIntervalSince(stamp)),"ms")
            stamp = Date()
        }
        let lib = Library(file:file)
        var data = Catalog()
        elapsed("scan")
        lib.refresh(data)
        let view = LaunchView(library:lib)
        let screen = NSScreen.main!
        let win = createWindow(view,screen)
        let display = WallpaperScreen(screen)
        let source = WallpaperSource.current(display)
        print("wallpaper",source.kind,source.url?.lastPathComponent ?? "-")
        view.wallpaper.image = Desktop.backdrop(source.url)
        elapsed("wallpaper")
        view.prepare(screen)
        win.makeFirstResponder(view)
        elapsed("prepare")
        print(data.apps.count,"apps",lib.roots.count,"root tiles",view.pages,"pages")
        print("safe",view.safe,"size",view.grid.iconSize,"frame",view.frame)

        func check(_ pass:Bool, _ text:String) {
            if !pass { print("FAILED:",text); exit(1) }
            print("OK",text)
        }
        func snap(_ name:String) {
            view.layoutSubtreeIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:rep)
            try! rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
        }
        check(view.wallpaper.image != nil,"system wallpaper first frame")
        let level = Int(CGWindowLevelForKey(.desktopWindow))
        let rect = CGRect(origin:.zero,size:display.size)
        check(WallpaperWindow.matches(owner:"com.apple.WindowManager",level:level-1,frame:rect,display:rect),"allow wallpaper host only at the desktop plane")
        check(!WallpaperWindow.matches(owner:"com.apple.finder",level:level,frame:rect,display:rect) &&
              !WallpaperWindow.matches(owner:"com.apple.WindowManager",level:0,frame:rect,display:rect) &&
              !WallpaperWindow.matches(owner:"com.apple.WindowManager",level:level-1,frame:rect.offsetBy(dx:rect.width,dy:0),display:rect) &&
              !WallpaperWindow.matches(owner:launcherID,level:level,frame:rect,display:rect),"reject other windows or displays")
        let test = CIImage(color:.init(red:0.2,green:0.6,blue:0.7)).cropped(to:CGRect(x:0,y:0,width:800,height:450))
        let frame = Desktop.blur(test)!
        check(LiveWallpaper.visible(frame) && !LiveWallpaper.visible(Desktop.blur(CIImage(color:.clear).cropped(to:test.extent))!),"accept color, reject empty capture")
        view.wallpaper.present(frame)
        check(view.wallpaper.layer?.sublayers?.contains { $0.contents != nil } == true,"live layer attached")
        view.wallpaper.removeLiveFrame()
        check(view.wallpaper.layer?.sublayers?.isEmpty ?? true,"stop clears live surface")
        let fixture = folder.appendingPathComponent("wallpaper-test-" + UUID().uuidString)
        try! fm.createDirectory(at:fixture,withIntermediateDirectories:true)
        let date = Date()
        let key = String(date.timeIntervalSinceReferenceDate.bitPattern,radix:16)
        for spec in ["a-1920-1080-0-\(key)","b-\(Int(rect.width))-\(Int(rect.height))-0-\(key)","c-\(Int(rect.width))-\(Int(rect.height))-0-1111111111111111"] {
            try! Data().write(to:fixture.appendingPathComponent(spec+".bmp"))
        }
        let match = WallpaperSource.matchingFrame(in:fixture,screen:display,stamp:date)
        check(match != nil && match?.lastPathComponent.first != "c","ignore wrong aerial ID")
        check(WallpaperSource.matchingFrame(in:fixture,screen:display,stamp:date.addingTimeInterval(-1)) == nil,"no unrelated wallpaper fallback")
        // Golden sizes and centers from 2.3. A change in page motion
        // should not affect the position or scale of any resting icon.
        func checkHome(_ area:NSRect,_ side:CGFloat,_ cols:[CGFloat],_ rows:[CGFloat]) {
            let grid = Geometry.home(in:area)
            let matches = (0..<(grid.count*2)).allSatisfy { i in
                let point = grid.center(i)
                return point.x == cols[i%7] && point.y == rows[(i/7)%5] &&
                       grid.index(point) == i%grid.count
            }
            check(grid.count == 35 && grid.iconSize == side && matches,"2.3 home grid at "+NSStringFromRect(area))
        }
        checkHome(NSRect(x:0,y:0,width:2560,height:1440),154,[457,731,1006,1280,1554,1829,2103],[220,459,699,938,1177])
        checkHome(NSRect(x:0,y:0,width:1440,height:900),102,[257,411,566,720,874,1029,1183],[136,285,435,585,734])
        checkHome(NSRect(x:0,y:32,width:1512,height:950),108,[270,432,594,756,918,1080,1242],[175,333,491,649,807])
        let reference = FolderGrid(box:CGRect(x:0,y:0,width:224,height:224))
        check(reference.slot(0) == CGRect(x:32,y:32,width:46,height:46) &&
              reference.slot(4) == CGRect(x:89,y:89,width:46,height:46) &&
              reference.slot(7) == CGRect(x:89,y:146,width:46,height:46) &&
              reference.slot(8) == CGRect(x:146,y:146,width:46,height:46),
              "phone folder reference has equal insets and 11-unit gaps")
        for side:CGFloat in [62.5,95,124.74,178] {
            let grid = FolderGrid(box:CGRect(x:13,y:19,width:side,height:side))
            let slots = (0..<9).map(grid.slot)
            let layoutOK = slots.enumerated().allSatisfy { i,slot in
                grid.box.contains(slot) && (i%3 == 0 || slot.minX > slots[i-1].maxX) &&
                (i<3 || slot.minY > slots[i-3].maxY)
            }
            check(layoutOK && abs(slots[0].minX-grid.box.minX-(grid.box.maxY-slots[8].maxY))<0.001,
                  "symmetric 3 by 3 preview at width "+String(Double(side)))
        }
        check(view.cells.values.contains { $0.tile.children.count > 9 && $0.miniatures?.icons.count == 9 },
              "large folder preview caps at nine without removing apps")
        checkPinned(win,view,check)
        pagePhysics(view,check)
        snap("Home")
        elapsed("bitmap")
        check(view.pages > 1 && view.cells.keys.filter { $0<35 }.count == 35,"home")
        check(!lib.apps.keys.contains("/System/Applications/Apps.app"),"no recursion")
        func mouse(_ point:NSPoint, _ type:NSEvent.EventType) {
            let e = NSEvent.mouseEvent(with:type,location:view.convert(point,to:nil),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            switch type {
            case .leftMouseDown: view.mouseDown(with:e)
            case .leftMouseDragged: view.mouseDragged(with:e)
            case .leftMouseUp: view.mouseUp(with:e)
            default: break
            }
        }
        func click(_ pos:Int) {
            let p = view.grid.center(pos)
            mouse(p,.leftMouseDown)
            mouse(p,.leftMouseUp)
        }
        func wait(_ seconds:Double) { RunLoop.current.run(until:Date(timeIntervalSinceNow:seconds)) }
        func hold(_ pos:NSPoint) {
            mouse(pos,.leftMouseDown)
            wait(view.holdDuration+0.055)
            check(view.gesture == .arranging && view.ghost != nil,"long press lifts the icon")
        }
        func drag(_ from:Int,_ to:Int,_ offset:CGFloat = 0) {
            let p = view.grid.center(from)
            var q = view.grid.center(to)
            q.x += offset
            hold(p)
            mouse(q,.leftMouseDragged)
            mouse(q,.leftMouseUp)
        }
        var activation: String?
        view.launch = { path,_ in activation = path }
        click(0)
        check(activation==view.items[0].id,"click target")
        activation = nil
        var exits = 0
        view.dismiss = { exits += 1 }
        let original = lib.roots
        let center = view.grid.center(17)
        let clear = NSPoint(x:view.bounds.width*0.09,y:view.bounds.midY)
        check(view.safe.width == screen.frame.width-screen.safeAreaInsets.left-screen.safeAreaInsets.right && view.safe.minY == screen.safeAreaInsets.top && view.safe.maxY == screen.frame.height-screen.safeAreaInsets.bottom && win.level.rawValue > NSWindow.Level.statusBar.rawValue,"full display bounds above menu and Dock")
        mouse(center,.leftMouseDown)
        wait(0.045)
        let left = NSPoint(x:center.x-view.bounds.width*0.395,y:center.y)
        mouse(left,.leftMouseDragged)
        check(view.gesture == .paging && view.moving==nil && abs(view.strip.frame.origin.x-(left.x-center.x))<1,"drag from icon follows pointer")
        snap("Drag")
        wait(view.holdDuration)
        check(view.gesture == .paging && view.ghost == nil,"a slow continuing swipe never picks up icon")
        mouse(left,.leftMouseUp)
        check(view.page == 1 && activation == nil && lib.roots == original && exits==0,"icon swipe flips, no launch or reorder")
        wait(0.54)
        mouse(clear,.leftMouseDown)
        check(exits==0 && view.gesture == .pending,"blank press does not dismiss")
        let right = NSPoint(x:clear.x+355,y:clear.y)
        mouse(right,.leftMouseDragged)
        mouse(right,.leftMouseUp)
        check(view.page == 0 && exits==0 && lib.roots == original,"blank swipe returns to page one")
        wait(0.54)
        mouse(center,.leftMouseDown)
        mouse(NSPoint(x:center.x+410,y:center.y),.leftMouseDragged)
        check(view.strip.frame.minX>0 && view.strip.frame.minX<410,"edge drag has resistance")
        mouse(NSPoint(x:center.x+410,y:center.y),.leftMouseUp)
        check(view.page==0 && activation == nil,"no wrap past first page")
        wait(0.54)
        mouse(center,.leftMouseDown)
        mouse(NSPoint(x:center.x-15,y:center.y+2),.leftMouseDragged)
        mouse(NSPoint(x:center.x-15,y:center.y+2),.leftMouseUp)
        check(view.page == 0 && activation == nil && lib.roots == original,"short drag cancels click")
        mouse(clear,.leftMouseDown)
        mouse(clear,.leftMouseUp)
        check(exits==1,"blank click dismisses once on release")
        hold(center)
        mouse(center,.leftMouseUp)
        check(activation == nil && lib.roots == original,"stationary hold neither opens nor edits")
        hold(view.grid.center(0))
        mouse(view.grid.center(3),.leftMouseDragged)
        view.escape()
        mouse(view.grid.center(3),.leftMouseUp)
        check(lib.roots==original && view.ghost == nil,"Escape cancels arrange")
        hold(view.grid.center(0))
        let border = NSPoint(x:view.bounds.maxX-6,y:view.grid.center(3).y)
        mouse(border,.leftMouseDragged)
        wait(0.59)
        check(view.page==1 && view.gesture == .arranging,"edge hold changes page while carrying")
        var gap = view.grid.center(0)
        gap.x += view.grid.iconSize*0.45
        mouse(gap,.leftMouseDragged)
        mouse(gap,.leftMouseUp)
        check(lib.roots[35]==original[0],"drop across pages")
        view.undoEdit()
        view.navigate(0,animate:false)
        check(lib.roots==original,"cross-page undo")
        hold(view.grid.center(0))
        mouse(border,.leftMouseDragged)
        wait(0.59)
        mouse(view.grid.center(0),.leftMouseDragged)
        mouse(view.grid.center(0),.leftMouseUp)
        check(view.folder == nil && lib.roots[34].children == [original[35].id, original[0].id],"group on next page and keep closed")
        check(view.page == 0 && lib.roots[34].children.contains(original[0].id),"return to resulting folder after page shift")
        view.undoEdit()
        drag(0,3)
        check(view.folder == nil && lib.roots[2].children == [original[3].id,original[0].id],"center drop creates a closed folder without a second hold")
        view.undoEdit()
        check(view.folder == nil && lib.roots == original && !lib.canUndo,"undo creation in one action")
        let inset = view.grid.iconSize*0.41
        var grab = view.grid.center(0)
        grab.x -= inset
        hold(grab)
        var overlap = view.grid.center(2)
        overlap.x -= inset
        var approach = overlap
        approach.x -= view.grid.iconSize*0.47
        mouse(approach,.leftMouseDragged)
        wait(0.155)
        check(view.previewIndex == 1 && view.cells[2]?.frame.origin == view.grid.frame(2).origin,"gap leaves the next target in place")
        mouse(overlap,.leftMouseDragged)
        wait(0.15)
        check(view.mergeIndex == 2 && view.cells[2]?.receiving == true && view.ghost?.alphaValue == 1 && view.cells[2]?.miniatures == nil && lib.roots == original,"overlap uses the lifted icon even with off-center grab")
        mouse(approach,.leftMouseDragged)
        check(view.mergeIndex == nil && view.cells[2]?.receiving == false && view.ghost?.alphaValue == 1,"moving out restores the lifted app")
        mouse(overlap,.leftMouseDragged)
        wait(0.13)
        view.escape()
        mouse(overlap,.leftMouseUp)
        wait(0.13)
        check(view.ghost == nil && view.cells.values.allSatisfy { !$0.receiving && $0.alphaValue == 1 } && lib.roots == original,"cancel restores the entire grid")
        hold(view.grid.center(0))
        var side = view.grid.center(2)
        side.x += inset
        mouse(side,.leftMouseDragged)
        wait(0.16)
        mouse(view.grid.center(1),.leftMouseDragged)
        mouse(view.grid.center(1),.leftMouseUp)
        check(lib.roots[1].children == [original[2].id,original[0].id],"drop uses the visible neighbor after a reorder preview")
        view.undoEdit()
        let other = view.items.firstIndex(where: { $0.name == "其他" })!
        click(other)
        check(view.folder != nil && view.pages > 1,"open utility folder")
        snap("Folder")
        view.navigate(1,animate:false)
        check(view.page == 1,"folder page")
        view.escape()
        let initial = lib.roots
        check(view.folder == nil && view.page == 0,"exit folder")
        hold(view.grid.center(0))
        mouse(view.grid.center(1),.leftMouseDragged)
        wait(0.31)
        check(view.cells[1]?.receiving == true && lib.roots == initial,"preview only, no save until mouse up")
        snap("PairPreview")
        mouse(view.grid.center(1),.leftMouseUp)
        check(lib.roots[0].children == [initial[1].id,initial[0].id],"create folder")
        let folderID = lib.roots[0].id
        check(view.folder == nil && view.cells[0]?.miniatures?.icons.count == 2,"created pair stays on the home grid")
        click(0)
        check(view.folder == folderID && view.heading.stringValue == Tile.newFolderName,"click to expand the pair and rename")
        snap("Created")
        view.heading.stringValue = "常用"
        view.controlTextDidEndEditing(Notification(name:NSControl.textDidEndEditingNotification,object:view.heading))
        check(lib.roots[0].name == "常用","rename via folder title")
        view.escape()
        drag(1,0)
        check(lib.roots[0].children.count==3 && view.folder == nil,"add to folder with no second hold")
        let restored = Library(file:file)
        restored.refresh(data)
        check(restored.roots == lib.roots,"folder membership and title persist after reopening")
        drag(0,1)
        check(lib.roots[1].id == folderID && lib.roots[1].children.count == 3,"dragging a folder reorders without nesting")
        view.undoEdit()
        click(0)
        drag(2,0)
        check(lib.roots[0].children[0]==initial[2].id,"reorder in folder")
        let outside = NSPoint(x:view.safe.width*0.1,y:view.safe.minY+60)
        hold(view.grid.center(0))
        mouse(outside,.leftMouseDragged)
        check(view.folder == nil && view.gesture == .arranging && view.ghost?.alphaValue == 1 && view.cells[0]?.miniatures?.icons.count == 2, "carry out without duplicating the lifted thumbnail")
        let returnPoint = view.grid.center(0)
        let prior = lib.roots
        mouse(returnPoint,.leftMouseDragged)
        mouse(returnPoint,.leftMouseUp)
        check(view.folder == nil && lib.roots == prior,"returning to the source folder cancels removal")
        click(0)
        hold(view.grid.center(0))
        mouse(outside,.leftMouseDragged)
        mouse(outside,.leftMouseUp)
        check(view.folder==nil && lib.roots.first?.id == initial[2].id,"drag out of folder")
        click(1)
        let lastPair = lib.roots[1].children
        hold(view.grid.center(0))
        mouse(outside,.leftMouseDragged)
        mouse(outside,.leftMouseUp)
        check(lib.roots[0].id == lastPair[0] && lib.roots[2].id == lastPair[1] && !lib.roots.contains { $0.id == folderID },"two-app folder dissolves when one app is removed")
        view.undoEdit()
        lib.unpack(folderID)
        check(lib.roots.count == initial.count,"unpack")
        while lib.canUndo { lib.undo() }
        view.reload()
        check(lib.roots == initial,"undo all")
        drag(0,2,view.grid.iconSize*0.4)
        check(lib.roots[2] == initial[0],"reorder")
        let saved = Library(file:file)
        saved.refresh(data)
        check(saved.roots==lib.roots, "persistent layout")
        view.undoEdit()
        for (query,expected) in [("微信","WeChat"),("weixin","WeChat"),("wx","WeChat"),("terminal","Terminal"),("zd","Terminal"),("xtsz","System Settings"),("fcp","Final Cut Pro Creator Studio"),("jianying","VideoFusion-macOS")] {
            let hits = lib.search(query).compactMap { lib.apps[$0.id]?.filename }
            if lib.apps.values.contains(where: { $0.filename==expected }) { check(hits.contains(expected),"search "+query+" -> "+hits.prefix(5).joined(separator:", ")) }
        }
        view.navigate(1,animate:false)
        check(view.page == 1,"next page")
        snap("Page2")
        if view.pages>2 { view.navigate(2,animate:false); snap("Page3") }
        view.startTyping()
        view.search.input.stringValue = "微信"
        view.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification,object:view.search.input))
        snap("Search")
        view.accept()
        if lib.apps["/Applications/WeChat.app"] != nil { check(activation == "/Applications/WeChat.app","search enter") }
        view.escape()
        check(!view.isSearching,"clear")
        let item = initial[0]
        data.apps.removeValue(forKey:item.id)
        saved.refresh(data)
        check(!saved.roots.contains(item),"remove missing app")
        let normal = Catalog()
        saved.refresh(normal)
        check(saved.roots.last == item, "append new app")
        let all = saved.roots.flatMap { $0.isFolder ? $0.children : [$0.id] }
        check(Set(all).count == normal.apps.count && all.count==normal.apps.count,"unique apps")
        print("ALL CHECKS PASSED")
        exit(0)
    }
}

extension Checks {
    // Only target this test build's own window. No system event injection.
    static func live(_ owner: Controller) {
        let win = owner.window!
        let view = owner.view
        let saved = view.library.roots
        var launches = 0
        view.launch = { _,_ in launches += 1 }
        var failures = 0
        func require(_ valid:Bool,_ name:String) {
            if !valid { failures += 1 }
            print(valid ? "PASS" : "FAIL",name)
        }
        func run(_ s:Double) { RunLoop.current.run(until: Date(timeIntervalSinceNow:s)) }
        func send(_ type:NSEvent.EventType, _ point:CGPoint) {
            let event = NSEvent.mouseEvent(with:type,location:view.convert(point,to:nil),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            win.sendEvent(event)
        }
        print("window",win.frame,win.level.rawValue,"active",NSApp.isActive,"key",win.isKeyWindow,"options",NSApp.currentSystemPresentationOptions.rawValue)
        require(NSApp.isActive && win.isKeyWindow && win.frame == owner.currentDesktop.frame,"key and full-screen")
        require(NSApp.presentationOptions.contains([.hideDock,.hideMenuBar]),"menu and Dock temporarily hidden")
        checkPinned(win,view,require)
        run(0.09)
        let down = view.grid.center(16)
        let drag = NSPoint(x:down.x-410,y:down.y)
        send(.leftMouseDown,down)
        run(0.06)
        send(.leftMouseDragged,drag)
        run(0.075)
        require(view.gesture == .paging && abs(view.strip.frame.minX + 410) < 1,"real window drag on icon follows cursor")
        send(.leftMouseUp,drag)
        run(0.09)
        let sliding = view.strip.layer?.presentation()?.transform.m41 ?? 0
        print("remaining travel",sliding)
        require(reduceMotion || (sliding>0 && sliding<win.frame.width-410),"spring visibly in motion")
        run(0.48)
        require(view.page == 1 && launches == 0 && view.library.roots == saved,"swipe did not click or edit")
        let blank = CGPoint(x:win.frame.width*0.06,y:win.frame.midY)
        let dest = CGPoint(x:blank.x+360,y:blank.y)
        send(.leftMouseDown,blank)
        run(0.045)
        send(.leftMouseDragged,dest)
        run(0.06)
        send(.leftMouseUp,dest)
        run(0.55)
        require(view.page == 0 && owner.presenting,"background swipe")
        // Reverse a page in flight. It should stick at the displayed
        // position instead of jumping to either endpoint on mouse-down.
        if !reduceMotion {
            view.navigate(1)
            run(0.082)
            let visible = view.presentedX
            send(.leftMouseDown,down)
            let caught = view.strip.frame.minX
            let shifted = CGPoint(x:down.x+96,y:down.y)
            send(.leftMouseDragged,shifted)
            require(view.gesture == .paging && abs(visible-caught) < 4 && abs(view.strip.frame.minX-caught-96)<2,"interrupt spring without a jump")
            send(.leftMouseUp,shifted)
            view.navigate(0,animate:false)
            run(0.08)
        }
        let a = view.grid.center(1)
        var b = view.grid.center(2)
        b.x += view.grid.iconSize*0.39
        send(.leftMouseDown,a)
        run(0.55)
        require(view.gesture == .arranging && view.ghost != nil && (reduceMotion || view.cells[5]?.layer?.animation(forKey:"wiggle") != nil),"lift and jiggle")
        send(.leftMouseDragged,b)
        run(0.16)
        require(view.previewIndex == 2 && view.library.roots == saved,"reordering preview without committing")
        send(.leftMouseUp,b)
        run(0.36)
        require(view.library.roots[2] == saved[1] && launches == 0,"single edit after holding")
        view.undoEdit()
        send(.leftMouseDown,a)
        run(0.06)
        send(.leftMouseUp,a)
        require(view.library.roots == saved && launches == 1,"short click opens the correct action once")
        let target = view.grid.center(2)
        send(.leftMouseDown,a)
        run(0.50)
        send(.leftMouseDragged,target)
        run(0.27)
        require(view.cells[2]?.receiving == true && view.library.roots == saved && view.ghost?.alphaValue == 1,"hover preserves full moving app")
        send(.leftMouseUp,target)
        require(reduceMotion || (view.flights?.layer?.sublayers?.count == 2 && view.cells[1]?.miniatures?.concealed == [0,1]),"two full images shrink into distinct thumbnail slots")
        run(0.38)
        require(view.folder == nil && view.flights == nil && view.cells[1]?.miniatures?.concealed.isEmpty == true,"settle into closed folder")
        let result = view.grid.center(1)
        send(.leftMouseDown,result)
        send(.leftMouseUp,result)
        require(reduceMotion || (view.flights != nil && view.glass.layer?.animation(forKey:"unfold") != nil),"unfold from thumbnail positions")
        run(0.41)
        require(view.folder != nil && view.items == [saved[2],saved[1]] && !view.heading.isHidden && launches == 1,"click opens the pair in place")
        send(.leftMouseDown,CGPoint(x:view.heading.frame.midX,y:view.heading.frame.midY))
        send(.leftMouseUp,CGPoint(x:view.heading.frame.midX,y:view.heading.frame.midY))
        run(0.06)
        require(view.heading.currentEditor() != nil,"click title to rename")
        win.makeFirstResponder(view)
        view.undoEdit()
        run(0.22)
        require(view.folder == nil && view.library.roots == saved,"undo returns to the grid")
        if let i = view.items.firstIndex(where:{$0.isFolder}),i<35 {
            let icon = view.grid.center(i)
            send(.leftMouseDown,icon)
            send(.leftMouseUp,icon)
            run(0.38)
            let first = view.grid.center(0)
            let observed = view.cells[0].map { $0.convert(NSPoint(x:$0.bounds.midX,y:view.grid.iconSize/2),to:view) } ?? .zero
            require(view.folder != nil && view.viewport.frame == view.glass.frame && hypot(first.x-observed.x,first.y-observed.y) < 2,"folder zoom and aligned viewport")
            send(.leftMouseDown,blank)
            send(.leftMouseUp,blank)
            run(0.30)
            require(view.folder == nil && view.viewport.frame == view.bounds,"return from folder")
        }
        send(.leftMouseDown,blank)
        send(.leftMouseUp,blank)
        // Let the main queue process AppKit's fade completion before checking.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45) {
            print("dismiss snapshot",owner.presenting,win.isVisible,NSApp.isActive,NSApp.presentationOptions.rawValue,NSApp.currentSystemPresentationOptions.rawValue)
            require(!owner.presenting && !win.isVisible && !NSApp.presentationOptions.contains(.hideDock) && !NSApp.presentationOptions.contains(.hideMenuBar),"dismiss restores desktop")
            print("integration failures",failures)
            exit(failures==0 ? 0 : 1)
        }
    }
}
