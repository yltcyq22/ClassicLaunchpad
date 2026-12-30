import AppKit

// The model frame always ends on an exact page. During a spring, the
// presentation transform is also the starting point for the next drag.
extension LaunchView {
    var presentedX: CGFloat {
        guard let layer = strip.layer, layer.animation(forKey:"page") != nil else { return strip.frame.minX }
        if let live = layer.presentation() { return live.frame.minX }
        let start = (layer.animation(forKey:"page") as? CASpringAnimation)?.fromValue as? CGFloat
        return strip.frame.minX + (start ?? 0)
    }
    func freezePage() -> CGFloat {
        endFlights()
        transition += 1
        releaseTimer?.invalidate()
        track = false
        let actual = presentedX
        strip.layer?.removeAnimation(forKey:"page")
        strip.setFrameOrigin(.init(x:actual,y:0))
        return actual+CGFloat(page)*pageSpan
    }
    func followPage(_ distance:CGFloat) {
        let width = pageSpan
        let dir = distance < 0 ? 1 : -1
        let target = page+dir
        let allowed = (0..<pages).contains(target)
        if allowed { populate(target) }
        let movement = allowed ? min(width,abs(distance)) : PageGesture.rubber(abs(distance),span:width)
        let offset = -CGFloat(dir)*movement
        if dots.layer?.animation(forKey:"settle") != nil { dots.layer?.removeAnimation(forKey:"settle") }
        dots.partial = allowed ? CGFloat(dir)*movement/width : 0
        // Direct manipulation remains one-to-one even with Reduce Motion.
        strip.setFrameOrigin(.init(x:-CGFloat(page)*width + offset,y:0))
    }
    func navigate(_ number: Int, select target: Int? = nil, animate: Bool = true, speed:CGFloat = 0) {
        let dest = min(pages-1,max(0,number))
        let original = page
        let start = freezePage() - CGFloat(original)*pageSpan
        let token = transition
        if animate && !reduceMotion && (dest != original || abs(dots.partial)>0.05) {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.19
            fade.timingFunction = CAMediaTimingFunction(name:.easeOut)
            dots.layer?.add(fade,forKey:"settle")
        }
        dots.partial = 0
        if dest != page {
            cancelMerge()
            restorePositions()
            populate(dest)
            if abs(dest-page) > 1 { for p in (min(page,dest)+1)..<max(page,dest) { populate(p) } }
            page = dest
            for (i,c) in cells {
                c.setAccessibilityElement(i/grid.count == page)
                if moving != nil && i/grid.count == page { c.wiggle(i) }
            }
            dots.current = page
        }
        select(target ?? (isSearching && items.indices.contains(first) ? first : nil))
        let x = -CGFloat(page)*pageSpan
        let settle = { [weak self] in
            guard let self, token == self.transition else { return }
            for i in Array(self.cells.keys) where self.pages>3 && abs(i/self.grid.count-self.page)>1 {
                self.cells.removeValue(forKey:i)?.removeFromSuperview()
            }
            self.warmNeighbors()
        }
        strip.setFrameOrigin(.init(x:x,y:0))
        let travel = x-start
        if animate && !reduceMotion && abs(travel)>1 {
            let spring = CASpringAnimation(keyPath:"transform.translation.x")
            spring.mass = 1
            let returning = dest == original
            spring.stiffness = returning ? 530 : 368
            spring.damping = returning ? 41 : 38.4
            spring.fromValue = -travel
            spring.toValue = 0
            spring.initialVelocity = min(19,max(-6,speed/travel))
            spring.duration = min(0.56,spring.settlingDuration)
            strip.layer?.add(spring,forKey:"page")
            DispatchQueue.main.asyncAfter(deadline:.now()+spring.duration,execute:settle)
        } else { settle() }
    }
    // Scale about a point in the parent without changing AppKit's layer anchors.
    private func scale(_ view:NSView, from:CGFloat, to:CGFloat, around pivot:CGPoint, duration:Double, entering:Bool) {
        guard let layer = view.layer, !reduceMotion else { return }
        let x = pivot.x - view.frame.minX - layer.anchorPoint.x*view.bounds.width
        let y = pivot.y - view.frame.minY - layer.anchorPoint.y*view.bounds.height
        func value(_ amount:CGFloat) -> NSValue {
            var matrix = CATransform3DMakeScale(amount,amount,1)
            matrix.m41 = x*(1-amount)
            matrix.m42 = y*(1-amount)
            return NSValue(caTransform3D:matrix)
        }
        let a = CABasicAnimation(keyPath:"transform")
        if !entering, let live = layer.presentation() {
            a.fromValue = NSValue(caTransform3D:live.transform)
            layer.removeAnimation(forKey:"arrive")
        } else { a.fromValue = value(from) }
        a.toValue = value(to)
        a.duration = duration
        a.timingFunction = entering ? CAMediaTimingFunction(controlPoints:0.16,0.86,0.21,1) : CAMediaTimingFunction(controlPoints:0.3,0,0.8,0.4)
        if !entering { a.fillMode = .forwards; a.isRemovedOnCompletion = false }
        layer.add(a,forKey:entering ? "arrive" : "depart")
    }
    func zoom(_ start:CGFloat) {
        scale(viewport,from:start,to:1,around:NSPoint(x:safe.midX,y:safe.midY),duration:0.29,entering:true)
    }
    func expandOut() {
        scale(viewport,from:1,to:1.092,around:NSPoint(x:safe.midX,y:safe.midY),duration:0.18,entering:false)
    }
    func fadeIn(_ views:[NSView], duration:Double) {
        guard !reduceMotion else { return }
        for view in views {
            let fade = CABasicAnimation(keyPath:"opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = duration
            view.layer?.add(fade,forKey:"appear")
        }
    }
    func unfold(from icon:CGRect,thumbnails:[CGRect]) {
        guard !reduceMotion, window?.isVisible == true else { return }
        let panel = glass.frame
        glass.layer?.add(folderMotion(glass,panel:panel,icon:icon,opening:true),forKey:"unfold")
        viewport.layer?.add(folderMotion(viewport,panel:panel,icon:icon,opening:true),forKey:"unfold")
        fadeIn([defocus],duration:0.22)
        fadeIn([glass],duration:0.09)
        fadeIn([viewport],duration:0.20)
        let title = CABasicAnimation(keyPath:"opacity")
        title.fromValue = 0
        title.toValue = 1
        title.beginTime = CACurrentMediaTime()+0.13
        title.fillMode = .backwards
        title.duration = 0.16
        heading.layer?.add(title,forKey:"title")
        dots.layer?.add(title,forKey:"title")
        spread(thumbnails)
    }
    func retireGrid(toward icon:CGRect,closing:Bool,excluding:Int? = nil,returning:Set<String> = []) {
        guard !reduceMotion, window?.isVisible == true else { return }
        // Reuse the old icon views briefly so open and close are spatially
        // continuous, without rasterizing a full-screen bitmap.
        let previous = Passthrough(frame:bounds)
        previous.wantsLayer = true
        previous.setAccessibilityElement(false)
        if closing {
            defocus.dissolve(in:self)
            let pane = FolderGlass(frame:glass.frame)
            previous.addSubview(pane)
            let title = NSTextField(labelWithString:heading.stringValue)
            title.alignment = heading.alignment
            title.textColor = .white
            title.font = heading.font
            title.frame = heading.frame
            previous.addSubview(title)
        }
        for (i,c) in cells where i/grid.count == page {
            c.removeFromSuperview()
            c.setAccessibilityElement(false)
            if i == excluding || returning.contains(c.tile.id) || c.alphaValue == 0 { continue }
            c.layer?.removeAllAnimations()
            c.frame = grid.frame(i)
            previous.addSubview(c)
        }
        cells = cells.filter { $0.key/grid.count != page }
        addSubview(previous,positioned:closing ? .above : .below,relativeTo:closing ? dots : glass)
        let duration = closing ? 0.285 : 0.19
        if closing {
            previous.layer?.add(folderMotion(previous,panel:glass.frame,icon:icon,opening:false),forKey:"fold")
        } else {
            scale(previous,from:1,to:0.95,around:CGPoint(x:icon.midX,y:icon.midY),duration:duration,entering:false)
        }
        let fade = CABasicAnimation(keyPath:"opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = closing ? duration-0.065 : duration
        if closing { fade.beginTime = CACurrentMediaTime()+0.065 }
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        previous.layer?.add(fade,forKey:"disappear")
        DispatchQueue.main.asyncAfter(deadline:.now()+duration) { [weak previous] in previous?.removeFromSuperview() }
    }
}

extension Cell {
    func pressEffect(_ held:Bool) {
        guard let layer, !reduceMotion else { return }
        let a = CASpringAnimation(keyPath:"transform")
        let from = layer.presentation()?.transform ?? CATransform3DIdentity
        a.fromValue = NSValue(caTransform3D:from)
        a.toValue = NSValue(caTransform3D:scaleAtIconCenter(held ? 0.965 : 1))
        a.mass = 1
        a.stiffness = held ? 1050 : 500
        a.damping = held ? 57 : 32
        a.duration = held ? 0.14 : 0.26
        a.fillMode = .forwards
        a.isRemovedOnCompletion = !held
        layer.add(a,forKey:"press")
    }
    func scaleAtIconCenter(_ size:CGFloat) -> CATransform3D {
        var t = CATransform3DMakeScale(size,size,1)
        t.m41 = (bounds.midX - (layer?.anchorPoint.x ?? 0)*bounds.width)*(1-size)
        t.m42 = (iconSize/2 - (layer?.anchorPoint.y ?? 0)*bounds.height)*(1-size)
        return t
    }
    func lift(from size:CGFloat = 0.965) {
        guard !reduceMotion else { return }
        let pop = CASpringAnimation(keyPath:"transform")
        pop.mass = 1
        let shade = CABasicAnimation(keyPath:"opacity")
        shade.fromValue = 0.72
        shade.toValue = 1
        shade.duration = 0.17
        layer?.add(shade,forKey:"liftShade")
        pop.stiffness = 450
        pop.damping = 25
        pop.fromValue = NSValue(caTransform3D:scaleAtIconCenter(size))
        pop.toValue = NSValue(caTransform3D:scaleAtIconCenter(1.14))
        pop.duration = pop.settlingDuration
        pop.isRemovedOnCompletion = false
        pop.fillMode = .forwards
        layer?.add(pop,forKey:"lift")
    }
    func receive() {
        guard !reduceMotion, let layer else { return }
        let spring = CASpringAnimation(keyPath:"transform")
        spring.mass = 1
        spring.stiffness = 610
        spring.damping = 29
        spring.fromValue = NSValue(caTransform3D:scaleAtIconCenter(0.87))
        spring.toValue = NSValue(caTransform3D:CATransform3DIdentity)
        spring.duration = 0.28
        layer.add(spring,forKey:"receive")
    }

    func wiggle(_ index:Int) {
        guard !reduceMotion, layer?.animation(forKey:"wiggle") == nil else { return }
        let period = 0.21 + Double(index%4)*0.009
        let tilt = 0.018 + Double(index%3)*0.002
        // Offset the rotation about the icon center, regardless of the underlying
        // NSView layer's anchor. Different phases avoid a synchronized pulse.
        let x = bounds.midX - (layer?.anchorPoint.x ?? 0)*bounds.width
        let y = iconSize/2 - (layer?.anchorPoint.y ?? 0)*bounds.height
        let a = CAKeyframeAnimation(keyPath:"transform")
        a.values = [-tilt,0,tilt,0,-tilt].map { angle -> NSValue in
            var t = CATransform3DMakeRotation(angle,0,0,1)
            t.m41 = x-x*t.m11-y*t.m21
            t.m42 = y-x*t.m12-y*t.m22
            return NSValue(caTransform3D:t)
        }
        a.calculationMode = .cubic
        a.duration = period
        a.timeOffset = Double((index*19)%29)/29*period
        a.repeatCount = .infinity
        layer?.add(a,forKey:"wiggle")
    }
}
