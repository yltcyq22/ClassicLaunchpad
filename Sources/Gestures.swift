import AppKit

extension LaunchView {
    // A press starts undecided, even on empty wallpaper. The first significant
    // movement wins over the long-press timer and locks this gesture to paging.
    override func mouseDown(with event:NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with:event); return }
        endFlights()
        if gesture != .idle { releaseDrag(); reload() }
        wasEditing = heading.currentEditor() != nil
        window?.makeFirstResponder(self)
        search.sync()
        down = convert(event.locationInWindow,from:nil)
        lastPoint = down
        held = index(at:down)
        gesture = .pending
        downTime = event.timestamp
        // Catch a moving page on press. During a fling the icon under
        // the pointer may belong to the adjacent page.
        if track || abs(presentedX+CGFloat(page)*pageSpan) > 3 {
            held = nil
            gesture = .paging
            startPageGesture(event.timestamp)
            return
        }
        guard let index = held else { return }
        cells[index]?.pressed = true
        if selection != index { select(nil) }
        if !isSearching {
            let timer = Timer(timeInterval:holdDuration,repeats:false) { [weak self] _ in self?.beginLift() }
            holdTimer = timer
            RunLoop.main.add(timer,forMode:.common)
        }
    }

    func beginLift() {
        guard ready, gesture == .pending, let i = held, items.indices.contains(i), !isSearching else { return }
        holdTimer?.invalidate()
        gesture = .arranging
        moving = items[i]
        sourceFolder = folder
        didMoveIcon = false
        let center = grid.center(i)
        grabOffset = .init(x:center.x-down.x,y:center.y-down.y)
        cells[i]?.pressed = false
        cells[i]?.alphaValue = 0
        let copy = makeCell(items[i],frame:grid.frame(i),floating:true)
        ghost = copy
        addSubview(copy)
        copy.lift()
        #if !TEST_BUILD
        if window?.isKeyWindow == true {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment,performanceTime:.now)
        }
        #endif
        for (index,cell) in cells where index != i && index/grid.count == page { cell.wiggle(index) }
    }

    func cancelMerge() {
        previewTimer?.invalidate()
        previewTimer = nil
        pendingSlot = nil
        if let i = mergeIndex, let cell = cells[i], cell.receiving {
            cell.receiving = false
            cell.layer?.removeAnimation(forKey:"receive")
            cell.wiggle(i)
        }
        mergeIndex = nil
    }

    // The drop target takes effect immediately. Only the visual effect waits
    // briefly, so sweeping across a row does not flash every folder preview.
    func offerFolder(at i:Int) {
        guard i != mergeIndex else { return }
        cancelMerge()
        mergeIndex = i
        let timer = Timer(timeInterval:0.075,repeats:false) { [weak self] _ in
            guard let self, self.gesture == .arranging, self.mergeIndex == i,
                  let cell = self.cells[i] else { return }
            cell.layer?.removeAnimation(forKey:"wiggle")
            cell.receiving = true
            cell.receive()
        }
        previewTimer = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    func offerInsertion(at slot:Int) {
        if pendingSlot == slot { return }
        cancelMerge()
        pendingSlot = slot
        guard previewIndex != slot else { return }
        // Let a moving icon cross a gap without displacing the app ahead.
        let timer = Timer(timeInterval:flights == nil ? 0.115 : 0.29,repeats:false) { [weak self] _ in
            guard let self, self.gesture == .arranging, self.pendingSlot == slot else { return }
            self.previewMove(to:slot)
        }
        previewTimer = timer
        RunLoop.main.add(timer,forMode:.common)
    }
    func releaseDrag() {
        holdTimer?.invalidate()
        holdTimer = nil
        edgeTimer?.invalidate()
        edgeTimer = nil
        edge = 0
        cancelMerge()
        if let i = held { cells[i]?.pressed = false }
        if moving != nil {
            for c in cells.values { c.layer?.removeAnimation(forKey:"wiggle"); c.alphaValue = 1 }
        }
        gesture = .idle
        held = nil
        moving = nil
        sourceFolder = nil
        ghost?.removeFromSuperview()
        ghost = nil
        previewIndex = nil
        didMoveIcon = false
    }

    func pageDrag(_ p:NSPoint,_ t:TimeInterval) {
        if gesture != .paging {
            holdTimer?.invalidate()
            if let i = held { cells[i]?.pressed = false }
            gesture = .paging
            startPageGesture(downTime)
        }
        swipeMotion.move(p.x-down.x,at:t)
        followPage(swipeMotion.origin+swipeMotion.delta)
    }
    func finishPage(_ p:NSPoint, _ time:TimeInterval) {
        if p.x-down.x != swipeMotion.delta { pageDrag(p,time) }
        releaseDrag()
        settlePageGesture(time,wheel:false)
    }
    override func mouseDragged(with event:NSEvent) {
        guard gesture != .idle else { return }
        let p = convert(event.locationInWindow,from:nil)
        if gesture == .pending && hypot(p.x-down.x,p.y-down.y) < 6 { return }
        if gesture == .arranging { carry(to:p) }
        else { pageDrag(p,event.timestamp) }
        lastPoint = p
    }
    override func mouseUp(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        if gesture == .pending && hypot(p.x-down.x,p.y-down.y)>=6 { pageDrag(p,event.timestamp) }
        switch gesture {
        case .idle: return
        case .paging: finishPage(p,event.timestamp)
        case .arranging:
            if lastPoint != p { carry(to:p) }
            drop(at:p)
        case .pending:
            let i = held
            let tooLong = i != nil && !isSearching && event.timestamp-downTime >= holdDuration
            releaseDrag()
            if tooLong { return }
            if let i {
                if i == index(at:p),items.indices.contains(i) { activate(items[i],reveal:event.modifierFlags.contains(.command)) }
            } else if !wasEditing {
                if folder != nil {
                    if !glass.frame.contains(p) { leaveFolder() }
                } else { dismiss?() }
            }
        }
    }
    func handleEdge(_ p:NSPoint) {
        let edgeZone = folder == nil ? bounds : glass.frame
        let limit = max(36,edgeZone.width*0.04)
        let dir = p.x < edgeZone.minX+limit ? -1 : (p.x > edgeZone.maxX-limit ? 1 : 0)
        if dir == edge { return }
        edge = dir
        edgeTimer?.invalidate()
        guard dir != 0 else { return }
        let timer = Timer(timeInterval:0.52,repeats:true) { [weak self] timer in
            guard let self, self.gesture == .arranging, (0..<self.pages).contains(self.page+dir) else { timer.invalidate(); return }
            self.navigate(self.page+dir)
        }
        edgeTimer = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    // Move neighbors out of the way without changing the saved model. The
    // drop commits exactly one edit and Escape discards the preview.
    func previewMove(to position:Int?) {
        guard previewIndex != position else { return }
        previewIndex = position
        guard let held else { return }
        // An item arriving from a folder inserts a new top-level slot.
        let source = sourceFolder == folder ? held : items.count
        let destination = min(position ?? source,sourceFolder == folder ? items.count-1 : items.count)
        for (i,c) in cells where i != source && i/grid.count == page {
            var slot = i
            if source < i && i <= destination { slot -= 1 }
            if source > i && i >= destination { slot += 1 }
            let final = grid.frame(slot).offsetBy(dx:CGFloat(slot/grid.count)*pageSpan,dy:0)
            guard final.origin != c.frame.origin else { continue }
            let old = c.frame.origin
            let a = c.layer?.presentation()?.transform
            c.setFrameOrigin(final.origin)
            if reduceMotion { continue }
            let spring = CASpringAnimation(keyPath:"transform.translation")
            spring.mass = 1
            spring.stiffness = 485
            spring.damping = 39
            spring.fromValue = NSValue(point:NSPoint(x:old.x-final.minX+(a?.m41 ?? 0),y:old.y-final.minY+(a?.m42 ?? 0)))
            spring.toValue = NSValue(point:.zero)
            spring.duration = 0.36
            spring.isAdditive = true
            c.layer?.add(spring,forKey:"move")
        }
    }
    func restorePositions() { previewMove(to:nil) }

    // A neighbor may already have slid into this slot. Aim for the icon
    // the user actually sees and leave the insertion hole empty.
    func occupant(of slot:Int) -> Int? {
        var index = slot
        if let held {
            let source = sourceFolder == folder ? held : items.count
            let hole = min(previewIndex ?? source,sourceFolder == folder ? items.count-1 : items.count)
            if slot == hole { return nil }
            if source <= slot && slot < hole { index += 1 }
            if hole < slot && slot <= source { index -= 1 }
        }
        return items.indices.contains(index) && index/grid.count == page ? index : nil
    }

    func carry(to p:NSPoint) {
        guard let ghost, let tile = moving else { return }
        if !didMoveIcon && hypot(p.x-down.x,p.y-down.y)<5 { return }
        didMoveIcon = true
        // Test overlap at the center of the lifted image even when it was
        // grabbed by a corner or its caption.
        let center = NSPoint(x:p.x+grabOffset.x,y:p.y+grabOffset.y)
        if folder != nil && !glass.frame.contains(center) {
            cancelMerge()
            previewIndex = nil
            edge = 0
            edgeTimer?.invalidate()
            leaveFolder(animated:true)
        }
        handleEdge(p)
        let slot = first+grid.index(center)
        let target = grid.center(slot)
        let dx = center.x-target.x, dy = center.y-target.y
        if folder == nil, !tile.isFolder, edge == 0, let i = occupant(of:slot),
           items[i].id != tile.id,
           hypot(dx,dy) < grid.iconSize * (mergeIndex == i ? 0.38 : 0.345) {
            offerFolder(at:i)
        } else {
            var insert = slot
            // In a gap, choose the side of the icon we are actually on.
            // Keep the destination stable when the neighbors slide over.
            if folder == nil, !tile.isFolder, let held,
               let i = occupant(of:slot), i/grid.cols == slot/grid.cols,
               abs(dx) > abs(dy), abs(dx) >= grid.iconSize*0.345 {
                let source = sourceFolder == nil ? held : items.count
                if i > source && dx < 0 { insert = i-1 }
                else if i < source && dx > 0 { insert = i+1 }
                else { insert = i }
            }
            offerInsertion(at:insert)
        }
        ghost.setFrameOrigin(.init(x:(center.x-ghost.frame.width/2).rounded(),y:(center.y-ghost.iconSize/2).rounded()))
    }

    func drop(at p:NSPoint) {
        guard let tile = moving, let ghost else { releaseDrag(); return }
        let index = pendingSlot ?? (first + grid.index(p))
        var origins = visibleIconRects()
        let lifted = ghost.displayedIcon(in:self)
        var destination: Tile?
        if didMoveIcon {
            if let folder {
                library.sortInside(folder,id:tile.id,at:index)
            } else if let idx = mergeIndex, items.indices.contains(idx) {
                let other = items[idx]
                // Returning to the source folder cancels extraction.
                if other.id != sourceFolder { library.move(tile,to:index,into:other.id) }
                destination = other
            } else if bounds.contains(p) || sourceFolder != nil {
                library.move(tile,to:index)
            }
        }
        let group = folder == nil && !tile.isFolder ?
            library.roots.firstIndex(where:{ $0.children.contains(tile.id) }) : nil
        if let pos = group, let destination {
            let id = library.roots[pos].id
            origins[id] = origins[destination.id]
            if pos/grid.count != page { page = pos/grid.count }
        } else {
            origins[tile.id] = lifted
        }
        releaseDrag()
        reload()
        guard !reduceMotion, window?.isVisible == true else { return }
        for (i,c) in cells where i/grid.count == page {
            guard let start = origins[c.tile.id] else { continue }
            c.land(from:start,in:self)
        }
        if let pos = group, let other = destination, let cell = cells[pos] {
            collect(ghost,from:lifted,into:cell,target:other,origin:origins[other.id])
        }
    }
}
