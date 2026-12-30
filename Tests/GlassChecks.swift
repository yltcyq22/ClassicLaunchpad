import AppKit

extension Checks {
    static func glass(_ app:Controller) {
        let view = app.view
        let window = app.window!
        app.view.launch = { _,_ in print("unexpected launch"); exit(4) }
        func wait(_ s:Double){ RunLoop.main.run(until:Date(timeIntervalSinceNow:s)) }
        func step(_ name:String) {
            guard app.presenting,window.isVisible else {print("interrupted");exit(7)}
            print("capture",window.windowNumber,name)
            fflush(stdout)
            wait(0.42)
        }
        func send(_ type:NSEvent.EventType,_ point:CGPoint) {
            let e = NSEvent.mouseEvent(with:type, location:view.convert(point,to:nil),modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                context:nil,eventNumber:0,clickCount:1,pressure:1)!
            window.sendEvent(e)
        }
        let before = view.library.roots
        let s = view.search
        let p = CGPoint(x:s.frame.midX,y:s.frame.midY)
        print("search",s.frame,s.surface.frame)
        guard !s.expanded, s.surface.frame.width < s.bounds.width/2 else {exit(11)}
        step("Home")
        // Use a disposable layout to also check a partially filled third row.
        let sample = Array(before.filter { !$0.isFolder }.prefix(8))
        guard sample.count == 8 else { exit(22) }
        view.library.move(sample[1],to:0,into:sample[0].id)
        let group = view.library.roots[0]
        for app in sample.dropFirst(2) { view.library.move(app,to:0,into:group.id) }
        view.library.rename(group.id,"常用")
        view.reload()
        wait(0.18)
        guard view.cells[0]?.miniatures?.icons.count == 8,
              view.library.roots[0].children == sample.map({$0.id}) else { exit(23) }
        step("Eight")
        for _ in 0..<8 { view.library.undo() }
        view.reload()
        guard view.library.roots == before else { exit(24) }
        let start = view.grid.center(17)
        let travel = CGPoint(x:start.x-view.bounds.width*0.395,y:start.y)
        send(.leftMouseDown,start)
        send(.leftMouseDragged,travel)
        wait(0.09)
        guard view.gesture == .paging, view.library.roots == before else { exit(21) }
        step("Drag")
        send(.leftMouseUp,travel)
        view.navigate(0,animate:false)
        wait(0.09)
        send(.leftMouseDown,p)
        send(.leftMouseUp,p)
        wait(0.39)
        print("focused",s.expanded,s.surface.frame)
        guard s.expanded, s.surface.frame.width == s.bounds.width, s.input.currentEditor() != nil else {exit(12)}
        step("Focus")
        (s.input.currentEditor() as? NSTextView)?.insertText("微信",replacementRange:NSRange(location:NSNotFound,length:0))
        wait(0.26)
        guard !s.clear.isHidden,view.isSearching else {exit(13)}
        step("Search")
        view.clearSearch()
        wait(0.32)
        guard !s.expanded, s.surface.frame.width < s.bounds.width/2 else {exit(14)}
        var point = view.grid.center(1)
        point.x -= view.grid.iconSize*0.245
        point.y += view.grid.iconSize*0.09
        send(.leftMouseDown,view.grid.center(0))
        wait(0.50)
        send(.leftMouseDragged,point)
        wait(0.34)
        guard view.cells[1]?.receiving == true, view.ghost?.alphaValue == 1 else {exit(15)}
        step("PairPreview")
        send(.leftMouseUp,point)
        wait(0.38)
        guard view.folder == nil, view.cells[0]?.miniatures?.icons.count == 2 else {exit(25)}
        step("Merged")
        let pair = view.grid.center(0)
        send(.leftMouseDown,pair)
        send(.leftMouseUp,pair)
        wait(0.42)
        guard view.folder != nil, !view.defocus.isHidden, !view.glass.isHidden else {exit(16)}
        step("Created")
        view.undoEdit()
        wait(0.19)
        guard view.defocus.isHidden,view.library.roots == before,
              let index = view.items.firstIndex(where: { $0.name == "其他" }) else {exit(17)}
        let folder = view.grid.center(index)
        send(.leftMouseDown,folder)
        send(.leftMouseUp,folder)
        wait(0.4)
        step("Folder")
        view.escape()
        wait(0.31)
        guard view.defocus.isHidden, !s.isHidden, view.library.roots == before else {exit(18)}
        view.startTyping()
        wait(0.36)
        guard s.expanded else { exit(19) }
        view.escape()
        wait(0.32)
        guard !s.expanded,app.presenting else { exit(20) }
        print("GLASS OK")
        app.hide(instant:true)
        exit(0)
    }
}
