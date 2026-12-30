import AppKit

extension Checks {
    // Drive the local test window only. Use a disposable layout and never
    // dispatch pointer events to the system or open a real application.
    static func motion(_ app:Controller) {
        let v = app.view, w = app.window!
        let before = v.library.roots
        v.launch = { _,_ in exit(13) }
        func wait(_ s:Double) {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:s))
            guard app.presenting && w.isVisible else { exit(12) }
        }
        func send(_ type:NSEvent.EventType,_ point:CGPoint) {
            let e = NSEvent.mouseEvent(with:type,location:v.convert(point,to:nil),modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,
                context:nil,eventNumber:0,clickCount:1,pressure:1)!
            w.sendEvent(e)
        }
        func drag(_ a:CGPoint,_ b:CGPoint,_ duration:Double,arc:CGFloat = 0) {
            let start = CACurrentMediaTime()
            while true {
                let u = min(1,(CACurrentMediaTime()-start)/duration)
                let t = u*u*(3-2*u)
                send(.leftMouseDragged,CGPoint(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t+sin(u*Double.pi)*arc))
                if u == 1 { break }
                wait(1/150)
            }
        }
        guard before.count>18,!before[17].isFolder,!before[18].isFolder else { exit(6) }
        print("demo",w.windowNumber)
        fflush(stdout)
        wait(1.35)
        let a = v.grid.center(18), b = v.grid.center(17)
        let corner = CGPoint(x:b.x+0.24*v.grid.iconSize,y:b.y-0.12*v.grid.iconSize)
        send(.leftMouseDown,a)
        wait(0.62)
        drag(a,corner,0.48,arc:-32)
        wait(0.26)
        guard v.cells[17]?.receiving == true, v.ghost?.alphaValue == 1 else { exit(7) }
        let away = CGPoint(x:b.x+0.73*v.grid.iconSize,y:b.y+0.33*v.grid.iconSize)
        drag(corner,away,0.28)
        drag(away,corner,0.32)
        wait(0.18)
        send(.leftMouseUp,corner)
        wait(0.72)
        guard v.folder == nil, v.flights == nil, v.items[17].children == [before[17].id,before[18].id] else { exit(8) }
        send(.leftMouseDown,b)
        wait(0.085)
        send(.leftMouseUp,b)
        wait(0.78)
        guard v.folder != nil && v.flights == nil else { exit(9) }
        let inside = v.grid.center(1)
        let edge = CGPoint(x:inside.x+0.52*v.grid.iconSize,y:v.glass.frame.minY+14)
        let outside = CGPoint(x:edge.x+65,y:v.glass.frame.minY-75)
        send(.leftMouseDown,inside)
        wait(0.61)
        drag(inside,edge,0.34)
        guard v.folder != nil else { exit(10) }
        drag(edge,outside,0.21)
        guard v.folder == nil, v.ghost != nil, v.gesture == .arranging,
              v.library.roots[17].isFolder, v.cells[17]?.tile == before[17] else { exit(11) }
        let gap = a
        let near = CGPoint(x:b.x+v.grid.width*0.76,y:b.y)
        drag(outside,near,0.76,arc:38)
        wait(0.19)
        let right = CGPoint(x:a.x+v.grid.iconSize*0.47,y:a.y)
        drag(near,right,0.32)
        wait(0.25)
        drag(right,gap,0.20)
        wait(0.15)
        send(.leftMouseUp,gap)
        wait(0.75)
        guard v.library.roots == before && v.flights == nil && v.ghost == nil else {
            print("unexpected position",v.library.roots.firstIndex(of:before[18]) ?? -1)
            fflush(stdout)
            wait(0.4)
            exit(14)
        }
        print("motion checks passed")
        fflush(stdout)
        wait(0.4)
        app.hide(instant:true)
        exit(0)
    }
}
