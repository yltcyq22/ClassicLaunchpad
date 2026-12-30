import AppKit

// All coordinates are in points, timestamps in seconds. Filter by elapsed
// time so 60 Hz, ProMotion and high-rate mice share the same response.
struct PageGesture {
    private var sample: (x:CGFloat,t:TimeInterval)?
    private var speed: CGFloat = 0
    private var input = CGPoint.zero
    private var horizontal: Bool?
    private(set) var origin: CGFloat = 0
    private(set) var delta: CGFloat = 0

    mutating func begin(offset:CGFloat, at time:TimeInterval) {
        self = PageGesture()
        origin = offset
        sample = (0,time)
    }
    mutating func move(_ x:CGFloat, at t:TimeInterval) {
        delta = x
        guard let last = sample else { sample = (x,t); return }
        let dt = t-last.t
        guard dt > 0.0005 else { return }
        let instant = max(-8000,min(8000,(x-last.x)/CGFloat(dt)))
        let blend = dt > 0.10 || speed == 0 ? 1 : CGFloat(1-exp(-dt/0.023))
        speed += (instant-speed)*blend
        sample = (x,t)
    }
    mutating func wheel(x:CGFloat,y:CGFloat, at time:TimeInterval) {
        input.x += x
        input.y += y
        if horizontal == nil {
            guard max(abs(input.x),abs(input.y)) >= 2 else { return }
            horizontal = abs(input.x) >= abs(input.y)
        }
        move(horizontal == true ? input.x : input.y,at:time)
    }
    func velocity(at time:TimeInterval) -> CGFloat {
        guard let sample else { return 0 }
        return speed * min(1,max(0,CGFloat((0.090-(time-sample.t))/0.069)))
    }
    // The resistance curve has an inverse so re-grabbing a bouncing edge
    // cannot compress it a second time and cause a visible discontinuity.
    static func rubber(_ distance:CGFloat, span:CGFloat) -> CGFloat {
        let cap = span*0.135
        return cap*(0.46*distance)/(cap+0.46*distance)
    }
    static func unRubber(_ visible:CGFloat, span:CGFloat) -> CGFloat {
        let cap = span*0.135
        return cap*visible/(0.46*max(1,cap-visible))
    }
    func destination(page:Int, pages:Int, span:CGFloat, at t:TimeInterval, wheel:Bool) -> Int {
        let v = velocity(at:t)
        let distance = origin+delta
        let threshold = wheel ? min(145,max(65,span*0.066)) : min(300,max(98,span*0.145))
        let projected = distance+max(-span*0.46,min(span*0.46,v*0.205))
        guard abs(delta) >= (wheel ? 14 : 24) else { return page }
        let flick = abs(v) > (wheel ? 460 : 620) && v*delta > 0
        let direction:CGFloat
        if flick {
            direction = v
        } else {
            // A tap that interrupts motion settles on the nearest page.
            // Pulling back before release cancels a short swipe.
            guard abs(projected) >= threshold,
                  projected*distance > 0 else { return page }
            direction = projected
        }
        return min(pages-1,max(0,page+(direction < 0 ? 1 : -1)))
    }
}

extension LaunchView {
    // Keep the next page just outside the viewport. In a folder the glass,
    // not the width of the entire display, determines travel.
    var pageSpan:CGFloat {
        if folder != nil { return max(1,glass.frame.width) }
        return max(1,min(bounds.width,max(grid.box.maxX,bounds.width-grid.box.minX)+grid.width*0.17))
    }
    func startPageGesture(_ time:TimeInterval) {
        let span = pageSpan
        let offset = freezePage()
        let absolute = CGFloat(page)*span-offset
        let nearest = min(pages-1,max(0,Int((absolute/span).rounded())))
        if page != nearest {
            page = nearest
            populate(page)
            dots.current = page
        }
        var start = CGFloat(page)*span-absolute
        if (start > 0 && page == 0) || (start < 0 && page == pages-1) {
            start = (start > 0 ? 1 : -1)*PageGesture.unRubber(abs(start),span:span)
        }
        swipeMotion.begin(offset:start,at:time)
        followPage(start)
    }
    func settlePageGesture(_ time:TimeInterval, wheel:Bool, cancelled:Bool = false) {
        let target = cancelled ? page : swipeMotion.destination(page:page,pages:pages,span:pageSpan,at:time,wheel:wheel)
        let velocity = swipeMotion.velocity(at:time)
        let offset = swipeMotion.origin+swipeMotion.delta
        let edge = (offset > 0 && page == 0) || (offset < 0 && page == pages-1)
        let slope = edge ? 0.46 / pow(1+0.46*abs(offset)/(0.135*pageSpan),2) : 1
        navigate(target,speed:cancelled ? 0 : velocity*slope)
    }

    override func scrollWheel(with event:NSEvent) {
        guard gesture == .idle, pages > 1 else { return }
        let t = event.timestamp
        if !event.momentumPhase.isEmpty {
            if track { endSwipe(at:t) }
            return
        }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas {
            let delta = abs(dx) >= abs(dy) ? dx : dy
            guard delta != 0, t-lastWheel > 0.19 else { return }
            lastWheel = t
            navigate(page+(delta < 0 ? 1 : -1))
            return
        }
        preciseScroll(dx:dx, dy:dy, phase:event.phase, time:t)
    }
    func preciseScroll(dx:CGFloat, dy:CGFloat, phase:NSEvent.Phase, time:TimeInterval) {
        if phase.contains(.mayBegin) { return }
        if !track || phase.contains(.began) {
            guard dx != 0 || dy != 0 || phase.contains(.began) else { return }
            startPageGesture(time)
            track = true
        }
        if dx != 0 || dy != 0 {
            swipeMotion.wheel(x:dx,y:dy,at:time)
            followPage(swipeMotion.origin+swipeMotion.delta)
        }
        releaseTimer?.invalidate()
        if phase.contains(.cancelled) { settlePageGesture(time,wheel:true,cancelled:true) }
        else if phase.contains(.ended) { endSwipe(at:time) }
        else if phase.isEmpty {
            // Devices without phases need a short inactivity fallback. A
            // trackpad that sends phases can pause without dropping the page.
            let timer = Timer(timeInterval:0.095,repeats:false) { [weak self] _ in self?.endSwipe(at:time) }
            releaseTimer = timer
            RunLoop.main.add(timer,forMode:.common)
        }
    }
    func endSwipe(at time:TimeInterval) {
        if track { settlePageGesture(time,wheel:true) }
    }
}
