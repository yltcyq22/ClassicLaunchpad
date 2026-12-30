import AppKit

// Exercise only the isolated test window. Sample main-run-loop cadence,
// event cost, and changes in the presentation layer on this Mac's display.
final class FrameProbe: NSObject {
    static var paints = 0, wallpaperPaints = 0
    let owner:Controller
    var v:LaunchView { owner.view }
    var link:CADisplayLink!
    var epoch = 0.0
    var steps = 0
    var name = ""
    let runs = ["forward","back","forward2","back2","arrange"]
    var previous = 0.0
    var costs = [Double]()
    var gaps = [Double]()
    var snapshots = [Double]()
    var updates = [Double]()
    var lastPosition = CGFloat.nan
    var lastChange = 0.0
    var prevTarget = 0.0
    var tickms = 0.0
    var tracking = false
    var startPoint = NSPoint.zero
    var initial: [Tile] = []
    var eventBurst = 5
    init(_ c:Controller) { owner = c; super.init() }
    func start() {
        owner.view.launch = { _,_ in print("Unexpected launch"); exit(2) }
        initial = v.library.roots
        let rate = Float(owner.currentDesktop.maximumFramesPerSecond)
        link = v.displayLink(target:self,selector:#selector(tick(_:)))
        link.preferredFrameRateRange = .init(minimum:rate,maximum:rate,preferred:rate)
        link.add(to:.main,forMode:.common)
        print("maximum FPS",rate)
        tickms = 1000/Double(rate)
        epoch = CACurrentMediaTime()+0.55
        DispatchQueue.main.asyncAfter(deadline:.now()+17) { [weak self] in
            if let self, self.steps < self.runs.count { self.owner.hide(instant:true); exit(5) }
        }
    }
    func send(_ type:NSEvent.EventType,_ p:CGPoint) {
        let e = NSEvent.mouseEvent(with:type,location:v.convert(p,to:nil),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:owner.window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        switch type {
        case .leftMouseDown: v.mouseDown(with:e)
        case .leftMouseDragged: v.mouseDragged(with:e)
        default: v.mouseUp(with:e)
        }
    }
    func stats(_ xs:[Double])->String {
        let a = xs.sorted()
        guard !a.isEmpty else { return "-" }
        return String(format:"%.3f/%.3f/%.3f/%.3f",a[a.count/2],a[a.count*95/100],a[min(a.count-1,a.count*99/100)],a.last!)
    }
    @objc func tick(_ dl:CADisplayLink) {
        let now = CACurrentMediaTime()
        let t = now-epoch
        if !owner.presenting { print("test app lost focus");exit(4) }
        guard t>=0 else { return }
        if steps==runs.count {
            link.invalidate()
            if v.library.canUndo { v.undoEdit() }
            print("layout restored",initial==v.library.roots)
            owner.hide(instant:true)
            exit(0)
        }
        let lift = steps == 4
        let delay = lift ? 0.55 : 0.035
        let duration = lift ? 0.96 : 0.60
        if !tracking {
            name = runs[steps]
            startPoint = v.grid.center(lift ? 8 : (steps%2 == 0 ? 19 : 15))
            send(.leftMouseDown,startPoint)
            tracking = true
            gaps = []; costs = []; snapshots = []; updates = []
            lastPosition = .nan
            lastChange = 0
            Self.paints = 0; Self.wallpaperPaints = 0
            return
        }
        if t<delay { previous = now; prevTarget = dl.targetTimestamp; return }
        if previous>0 { gaps.append((now-previous)*1000) }
        if prevTarget>0 { snapshots.append((dl.targetTimestamp-prevTarget)*1000) }
        previous = now
        prevTarget = dl.targetTimestamp
        let layer:CALayer? = lift ? v.ghost?.layer : v.strip.layer
        if let shown = layer?.presentation() {
            let pos = shown.frame.minX
            if pos != lastPosition {
                if lastChange>0 { updates.append((now-lastChange)*1000) }
                lastChange=now
                lastPosition=pos
            }
        }
        var p = startPoint
        let cpu = CACurrentMediaTime()
        for j in 0..<eventBurst {
            let progress = max(0,min(1,(t-delay-Double(eventBurst-j-1)*tickms/1000/Double(eventBurst))/duration))
            if lift {
                p.x += v.grid.width*4.8*progress
                p.y += v.grid.height*(2.0*progress+0.62*sin(progress*5.2))
            } else { p.x += v.bounds.width*(steps%2==0 ? -0.58 : 0.58)*progress }
            send(.leftMouseDragged,p)
            if j+1 != eventBurst { p = startPoint }
        }
        costs.append((CACurrentMediaTime()-cpu)*1000)
        if t-delay<duration { return }
        let before = CACurrentMediaTime()
        send(.leftMouseUp,p)
        let releaseMS = (CACurrentMediaTime()-before)*1000
        let misses = snapshots.reduce(0) { $0 + max(0,Int(($1/tickms).rounded())-1) }
        print("icon and backdrop repaints",Self.paints,Self.wallpaperPaints)
        print(name,"ticks",costs.count,"missed callback slots",misses,"position changes",updates.count,"page",v.page)
        print("  p50/95/99/max ms: CPU",stats(costs),"cadence",stats(gaps),"target",stats(snapshots),"presentation",stats(updates),String(format:"first %.3f up %.3f",costs.first!,releaseMS))
        fflush(stdout)
        if (lift && v.library.roots==initial) || (!lift && (v.page != (steps%2==0 ? 1 : 0) || v.library.roots != initial)) { print("gesture failed"); exit(3) }
        steps += 1
        epoch = now + (lift ? 0.26 : 0.585)
        previous = 0
        prevTarget = 0
        tracking = false
    }
}
