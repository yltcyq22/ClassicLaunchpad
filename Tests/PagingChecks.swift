import AppKit

extension Checks {
    static func checkPinned(_ win:LaunchWindow, _ view:LaunchView, _ check:(Bool,String)->Void) {
        let full = win.frame, old = view.library.roots
        check(!win.isMovable && !win.isMovableByWindowBackground && !win.styleMask.contains(.resizable) &&
              win.minSize == full.size && win.maxSize == full.size && win.collectionBehavior.contains(.fullScreenDisallowsTiling),"fixed full-screen window")
        var cropped = full
        cropped.size.width = full.width * 1948 / 2560
        win.setFrame(cropped, display:true)
        win.setContentSize(cropped.size)
        win.setFrameOrigin(.init(x:full.minX+120,y:full.minY-90))
        win.setFrame(cropped,display:false,animate:true)
        check(win.frame == full && view.bounds.size == full.size && view.viewport.frame.size == full.size,"reject crop, move, content resize and animated resize")
        let w = full.width, h = full.height
        let points:[(String,CGPoint)] = [
            ("left",.init(x:0.5,y:h/2)),("right",.init(x:w-0.5,y:h/2)),
            ("top",.init(x:w/2,y:0.5)),("bottom",.init(x:w/2,y:h-0.5)),
            ("top left",.init(x:0.5,y:0.5)),("bottom left",.init(x:0.5,y:h-0.5)),
            ("top right",.init(x:w-0.5,y:0.5)),("bottom right",.init(x:w-0.5,y:h-0.5))
        ]
        let ts = ProcessInfo.processInfo.systemUptime
        func send(_ type:NSEvent.EventType,_ p:CGPoint,_ dt:Double) {
            win.sendEvent(NSEvent.mouseEvent(with:type,location:view.convert(p,to:nil),modifierFlags:[],timestamp:ts+dt,
                windowNumber:win.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
        }
        for (side,p) in points {
            let from = p.x < w/2 ? 1 : 0
            view.navigate(from,animate:false)
            let dx:CGFloat = from == 0 ? -min(w*0.37,612) : min(w*0.37,612)
            let dest = CGPoint(x:p.x+dx,y:p.y < h/2 ? p.y+36 : p.y-36)
            send(.leftMouseDown,p,0)
            send(.leftMouseDragged,dest,0.135)
            let follows = view.gesture == .paging && abs(view.strip.frame.minX+CGFloat(from)*view.pageSpan-dx)<1
            send(.leftMouseUp,dest,0.14)
            check(follows && view.page == 1-from && win.frame == full && view.wallpaper.frame.size == full.size &&
                  view.search.frame.midX.rounded() == view.safe.midX.rounded() && view.library.roots == old,"edge follows, never resizes: "+side)
        }
        view.navigate(0,animate:false)
        let p = CGPoint(x:w/2,y:1), q = CGPoint(x:w/2+2,y:300)
        send(.leftMouseDown,p,0)
        send(.leftMouseDragged,q,0.1)
        send(.leftMouseUp,q,0.12)
        check(view.page == 0 && win.frame == full && view.gesture == .idle,"vertical pull at top never resizes or dismisses")
        view.navigate(0,animate:false)
    }

    static func pagePhysics(_ view:LaunchView, _ check:(Bool,String)->Void) {
        var drag = PageGesture()
        func land(_ t:Double)->Int { drag.destination(page:0,pages:3,span:2300,at:t,wheel:false) }
        drag.begin(offset:0,at:0)
        drag.move(-88,at:0.37)
        check(land(0.385)==0,"a slow, short pull snaps back")
        drag.begin(offset:0,at:0)
        drag.move(-88,at:0.055)
        check(land(0.057)==1 && land(0.19)==0,"flick advances, pause releases momentum")
        drag.begin(offset:0,at:0)
        drag.move(-460,at:0.15)
        drag.move(-190,at:0.24)
        check(land(0.245)==0,"reversing cancels the flip")
        drag.begin(offset:0,at:0)
        drag.move(-22,at:0.005)
        check(land(0.006)==0,"tiny motion does not overshoot")
        let span = view.pageSpan
        let d = PageGesture.rubber(270,span:span)
        check(d > 0 && d < 135 && abs(PageGesture.unRubber(d,span:span)-270)<0.01,"elastic edge can be grabbed without a jump")
        view.preciseScroll(dx:-7,dy:1,phase:.began,time:1)
        view.preciseScroll(dx:-75,dy:97,phase:.changed,time:1.03)
        check(abs(view.strip.frame.minX+82)<1,"diagonal movement keeps the initial trackpad axis")
        view.preciseScroll(dx:0,dy:0,phase:.ended,time:1.035)
        check(view.page==1 && !view.track,"trackpad flick commits once")
        view.navigate(1,animate:false)
        view.preciseScroll(dx:6,dy:0,phase:.began,time:2)
        view.preciseScroll(dx:380,dy:0,phase:.changed,time:2.1)
        view.preciseScroll(dx:0,dy:0,phase:.cancelled,time:2.106)
        check(view.page==1 && !view.track,"cancelled trackpad gesture returns to its page")
        view.navigate(0,animate:false)
    }
}
