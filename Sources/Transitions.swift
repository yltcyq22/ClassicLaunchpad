import AppKit

extension Geometry {
    func folderBox(_ index:Int) -> CGRect {
        let f = frame(index)
        let d = iconSize * 0.81
        return CGRect(x:f.midX-d/2, y:f.minY+(iconSize-d)/2, width:d,height:d)
    }
}

extension Cell {
    func thumbnailRects(in canvas:NSView) -> [CGRect] {
        guard let miniatures else { return [] }
        return images.indices.map { convert(miniatures.imageRect($0,grid:previewGrid),to:canvas) }
    }
    // Track the last displayed transform, including a still-moving neighbor.
    // The model frame already includes the most recent pointer event.
    func displayedIcon(in canvas:NSView) -> CGRect {
        var center = NSPoint(x:bounds.midX,y:iconSize/2)
        var side = iconSize
        if let layer, let t = layer.presentation()?.transform {
            let x = center.x - layer.anchorPoint.x*bounds.width
            let y = center.y - layer.anchorPoint.y*bounds.height
            center.x += x*(t.m11-1) + y*t.m21 + t.m41
            center.y += y*(t.m22-1) + x*t.m12 + t.m42
            side *= hypot(t.m11,t.m12)
        }
        let p = convert(center,to:canvas)
        return CGRect(x:p.x-side/2,y:p.y-side/2,width:side,height:side)
    }
    func land(from origin:CGRect,in canvas:NSView) {
        let end = convert(CGPoint(x:bounds.midX,y:iconSize/2),to:canvas)
        let dx = origin.midX-end.x, dy = origin.midY-end.y
        guard abs(dx)>0.6 || abs(dy)>0.6 || abs(origin.width-iconSize)>1 else { return }
        var t = scaleAtIconCenter(origin.width/iconSize)
        t.m41 += dx
        t.m42 += dy
        layer?.add(settle(from:t,duration:0.36),forKey:"land")
    }
}

private func settle(from transform:CATransform3D,duration:Double) -> CASpringAnimation {
    let spring = CASpringAnimation(keyPath:"transform")
    spring.mass = 1
    spring.stiffness = 510
    spring.damping = 36
    spring.duration = duration
    spring.fromValue = NSValue(caTransform3D:transform)
    spring.toValue = NSValue(caTransform3D:CATransform3DIdentity)
    return spring
}

// Map the panel rectangle onto the actual thumbnail, including corner cells.
// AppKit owns the backing layer's anchor point. Do not change it.
func folderMotion(_ view:NSView,panel:CGRect,icon:CGRect,opening:Bool) -> CABasicAnimation {
    let anchor = view.layer?.anchorPoint ?? .zero
    let x = view.frame.minX+anchor.x*view.frame.width
    let y = view.frame.minY+anchor.y*view.frame.height
    let sx = icon.width/panel.width, sy = icon.height/panel.height
    var compressed = CATransform3DMakeScale(sx,sy,1)
    compressed.m41 = icon.midX-x - sx*(panel.midX-x)
    compressed.m42 = icon.midY-y - sy*(panel.midY-y)
    if opening { return settle(from:compressed,duration:0.38) }
    let animation = CABasicAnimation(keyPath:"transform")
    animation.fromValue = NSValue(caTransform3D:CATransform3DIdentity)
    animation.toValue = NSValue(caTransform3D:compressed)
    animation.duration = 0.285
    animation.timingFunction = CAMediaTimingFunction(controlPoints:0.32,0.01,0.15,1)
    animation.fillMode = .forwards
    animation.isRemovedOnCompletion = false
    return animation
}

extension LaunchView {
    func visibleIconRects() -> [String:CGRect] {
        guard !reduceMotion, window?.isVisible == true else { return [:] }
        var rects = [String:CGRect]()
        for (i,c) in cells where i/grid.count == page && c.alphaValue > 0 {
            let rect = c.displayedIcon(in:self)
            rects[c.tile.id] = rect
            rects[items[i].id] = rect
        }
        return rects
    }

    // Transient icon layers sit above the clipped page so they can travel
    // between a corner of the home grid and the inside of the glass pane.
    func endFlights() {
        flights?.removeFromSuperview()
        flights = nil
        finishFlights?()
        finishFlights = nil
    }
    private func beginFlights(duration:Double,finish:@escaping () -> Void) -> CALayer {
        endFlights()
        let overlay = Passthrough(frame:bounds)
        overlay.wantsLayer = true
        overlay.setAccessibilityElement(false)
        if let ghost { addSubview(overlay,positioned:.below,relativeTo:ghost) }
        else { addSubview(overlay) }
        flights = overlay
        finishFlights = finish
        // Also finish while AppKit is in its mouse-tracking run loop.
        let timer = Timer(timeInterval:duration,repeats:false) { [weak self,weak overlay] _ in
            guard let self, let overlay, self.flights === overlay else { return }
            self.endFlights()
        }
        RunLoop.main.add(timer,forMode:.common)
        return overlay.layer!
    }
    private func fly(_ image:NSImage,from start:CGRect,to end:CGRect,on host:CALayer,
                     duration:Double,fadeOut:Bool = false) {
        let icon = CALayer()
        var rect = CGRect(x:0,y:0,width:256,height:256)
        icon.contents = image.cgImage(forProposedRect:&rect,context:nil,hints:nil)
        icon.contentsGravity = .resizeAspect
        icon.minificationFilter = .trilinear
        icon.frame = end
        host.addSublayer(icon)
        let s = start.width/end.width
        var t = CATransform3DMakeScale(s,s,1)
        t.m41 = start.midX-end.midX
        t.m42 = start.midY-end.midY
        let motion = settle(from:t,duration:duration)
        if s > 1 {
            // A very small destination magnifies any scale overshoot.
            motion.stiffness = 690
            motion.damping = 45
        }
        icon.add(motion,forKey:"fly")
        if fadeOut {
            let fade = CABasicAnimation(keyPath:"opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = duration*0.55
            fade.beginTime = CACurrentMediaTime()+duration*0.40
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            icon.add(fade,forKey:"overflow")
        }
    }
    func collect(_ lifted:Cell, from start:CGRect, into cell:Cell,target:Tile,origin:CGRect?) {
        guard let miniatures = cell.miniatures, let image = lifted.images.first,
              let index = cell.tile.children.firstIndex(of:lifted.tile.id) else { return }
        let slots = cell.thumbnailRects(in:self)
        let duration = 0.31
        let host = beginFlights(duration:duration) { [weak miniatures] in miniatures?.concealed = [] }
        if !target.isFolder, let origin, let first = slots.first, let stationary = cell.images.first {
            miniatures.concealed.insert(0)
            fly(stationary,from:origin,to:first,on:host,duration:duration)
        }
        if slots.indices.contains(index) {
            miniatures.concealed.insert(index)
            fly(image,from:start,to:slots[index],on:host,duration:duration)
        } else {
            // Keep the first nine thumbnails intact when adding app ten.
            let body = cell.convert(cell.previewGrid.box,to:self)
            let end = body.insetBy(dx:body.width*0.43,dy:body.height*0.43)
            fly(image,from:start,to:end,on:host,duration:duration,fadeOut:true)
        }
        if cell.layer?.animation(forKey:"land") == nil { cell.receive() }
    }
    func retract(_ returning:[String:CGRect],into cell:Cell) {
        guard !returning.isEmpty else { return }
        let duration = 0.285
        let slots = cell.thumbnailRects(in:self)
        let host = beginFlights(duration:duration) { [weak cell] in
            cell?.layer?.removeAnimation(forKey:"survivor")
            cell?.miniatures?.concealed = []
        }
        if let miniatures = cell.miniatures {
            for (i,end) in slots.enumerated() {
                guard let start = returning[cell.tile.children[i]] else { continue }
                miniatures.concealed.insert(i)
                fly(cell.images[i],from:start,to:end,on:host,duration:duration)
            }
        } else if let start = returning[cell.tile.id], let image = cell.images.first {
            // The two-item folder dissolves directly into one full-sized icon.
            let reveal = CABasicAnimation(keyPath:"opacity")
            reveal.fromValue = 0
            reveal.toValue = 1
            reveal.beginTime = CACurrentMediaTime()+duration-0.06
            reveal.duration = 0.06
            reveal.fillMode = .backwards
            cell.layer?.add(reveal,forKey:"survivor")
            let end = cell.convert(CGRect(x:cell.bounds.midX-cell.iconSize/2,y:0,
                                          width:cell.iconSize,height:cell.iconSize),to:self)
            fly(image,from:start,to:end,on:host,duration:duration)
        }
    }
    func spread(_ thumbnails:[CGRect]) {
        guard !thumbnails.isEmpty else { return }
        let duration = 0.36
        let destinations = thumbnails.indices.compactMap { cells[$0] }
        let host = beginFlights(duration:duration) {
            for cell in destinations { cell.layer?.removeAnimation(forKey:"caption") }
        }
        let reveal = CABasicAnimation(keyPath:"opacity")
        reveal.fromValue = 0
        reveal.toValue = 1
        reveal.duration = 0.08
        reveal.beginTime = CACurrentMediaTime()+duration-reveal.duration
        reveal.fillMode = .backwards
        for (start,c) in zip(thumbnails,destinations) {
            guard let image = c.images.first else { continue }
            let end = c.convert(CGRect(x:c.bounds.midX-c.iconSize/2,y:0,width:c.iconSize,height:c.iconSize),to:self)
            c.layer?.add(reveal,forKey:"caption")
            fly(image,from:start,to:end,on:host,duration:duration)
        }
    }
}
