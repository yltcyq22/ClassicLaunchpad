import AppKit
import CoreImage

// Keep the material live in the window compositor, outside the bitmap cache
// for app icons. Only the search pill, folders and their previews get glass.
final class Lens: NSGlassEffectView {
    init(frame:NSRect, radius:CGFloat, interactive:Bool = false) {
        super.init(frame:frame)
        style = .clear
        cornerRadius = radius
        if #available(macOS 27.0, *) { effectIsInteractive = interactive }
        setAccessibilityElement(false)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
}

// In the phone reference the glass is 224 units wide. The visible glyph
// is 46 units wide on a 57-unit pitch, giving a 32-unit perimeter.
struct FolderGrid {
    let box: CGRect
    var unit: CGFloat { min(box.width,box.height)/224 }
    var pitch: CGFloat { unit*57 }
    var side: CGFloat { unit*46 }
    func slot(_ i:Int) -> CGRect {
        let x = box.midX + CGFloat(i%3-1)*pitch
        let y = box.midY + CGFloat(i/3-1)*pitch
        return CGRect(x:x-side/2,y:y-side/2,width:side,height:side)
    }
}

final class Miniatures: Flipped {
    // macOS adds different transparent padding to small and large icon
    // representations. Measure each icon once, leaving the original untouched.
    private struct Artwork {
        let image: CGImage
        let footprint: CGRect
        init?(_ source:NSImage) {
            var proposed = CGRect(x:0,y:0,width:128,height:128)
            guard let cg = source.cgImage(forProposedRect:&proposed,context:nil,hints:nil) else { return nil }
            image = cg
            let n = 96
            var visible = CGRect(x:0,y:0,width:1,height:1)
            if let alpha = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:4*n,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue |
                    CGImageAlphaInfo.premultipliedLast.rawValue),
               let pixels = alpha.data?.assumingMemoryBound(to:UInt8.self) {
                let extent = CGFloat(n)
                alpha.draw(cg,in:CGRect(x:0,y:0,width:extent,height:extent))
                var left=n, top=n, right=0, bottom=0
                for y in 0..<n {
                    for x in 0..<n where pixels[(y*n+x)*4+3] >= 128 {
                        left = min(x,left); top = min(y,top)
                        right = max(x+1,right); bottom = max(y+1,bottom)
                    }
                }
                if max(right-left,bottom-top) >= n/2 {
                    visible = CGRect(x:CGFloat(left)/extent,y:CGFloat(top)/extent,
                                     width:CGFloat(right-left)/extent,height:CGFloat(bottom-top)/extent)
                }
            }
            footprint = visible
        }
        func frame(in slot:CGRect) -> CGRect {
            let size = slot.width / max(footprint.width,footprint.height)
            return CGRect(x:slot.midX-size*footprint.midX,y:slot.midY-size*footprint.midY,width:size,height:size)
        }
    }
    private var artwork = [Artwork?]()
    // In-flight thumbnails are drawn in the animation overlay instead.
    var concealed = Set<Int>() { didSet { needsDisplay = true } }
    func imageRect(_ index:Int, grid:FolderGrid) -> CGRect {
        let slot = grid.slot(index)
        return artwork.indices.contains(index) ? artwork[index]?.frame(in:slot) ?? slot : slot
    }
    var icons: [NSImage] = [] {
        didSet {
            artwork = icons.prefix(9).map { Artwork($0) }
            needsDisplay = true
        }
    }
    // Both the onscreen lens and the defocused home layer use this renderer.
    // The drawing context is Cartesian, while the slots are ordered top down.
    func drawIcons(in context:CGContext, box:CGRect) {
        let grid = FolderGrid(box:box)
        context.saveGState()
        context.interpolationQuality = .high
        for (i,item) in artwork.enumerated() {
            guard let item, !concealed.contains(i) else { continue }
            var rect = item.frame(in:grid.slot(i))
            rect.origin.y = box.midY*2 - rect.maxY
            context.draw(item.image,in:rect)
        }
        context.restoreGState()
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState()
        c.translateBy(x:0,y:bounds.height)
        c.scaleBy(x:1,y:-1)
        drawIcons(in:c,box:bounds)
        c.restoreGState()
    }
}

final class FolderGlass: Flipped {
    let surface = Lens(frame:.zero,radius:0)
    var radius: CGFloat { min(100,bounds.height*0.099) }
    override init(frame:NSRect) {
        super.init(frame:frame)
        surface.frame = bounds
        surface.cornerRadius = radius
        surface.autoresizingMask = [.width,.height]
        addSubview(surface)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        surface.frame = bounds
        surface.cornerRadius = radius
    }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
}

// A low-resolution copy of just our own icon artwork. Leave the region
// between the icons transparent so a moving desktop is still visible.
final class HomeDefocus: Flipped {
    private var softened: CGImage?
    func clear() {
        layer?.removeAllAnimations()
        softened = nil
        isHidden = true
        layer?.contents = nil
    }
    func dissolve(in grid:LaunchView) {
        guard !isHidden, let softened else { return }
        // Keep the old colors behind the returning grid until its fade ends.
        let outgoing = HomeDefocus(frame:frame)
        outgoing.softened = softened
        outgoing.wantsLayer = true
        grid.addSubview(outgoing,positioned:.below,relativeTo:self)
        let fade = CABasicAnimation(keyPath:"opacity")
        fade.fromValue = layer?.presentation()?.opacity ?? 1
        fade.toValue = 0
        fade.duration = 0.205
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        outgoing.layer?.add(fade,forKey:"dissolve")
        DispatchQueue.main.asyncAfter(deadline:.now()+fade.duration) { [weak outgoing] in
            outgoing?.removeFromSuperview()
        }
    }
    func capture(_ grid:LaunchView) {
        frame = grid.bounds
        isHidden = false
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency else {
            softened = nil
            needsDisplay = true
            return
        }
        let scale = min(0.30, 620/max(bounds.width,1))
        let w = Int(ceil(bounds.width*scale)), h = Int(ceil(bounds.height*scale))
        guard let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                                space:CGColorSpace(name:CGColorSpace.sRGB)!,
                                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        c.scaleBy(x:scale,y:scale)
        c.interpolationQuality = .low
        for i in grid.first..<min(grid.first+grid.grid.count,grid.items.count) {
            guard let cell = grid.cells[i], cell.alphaValue > 0 else { continue }
            let frame = grid.grid.frame(i)
            if let texture = cell.artworkForDefocus {
                c.draw(texture,in:CGRect(x:frame.minX,y:bounds.height-frame.maxY,
                                         width:frame.width,height:frame.height))
            }
            if let miniatures = cell.miniatures {
                let box = cell.previewGrid.box.offsetBy(dx:frame.minX,dy:frame.minY)
                miniatures.drawIcons(in:c,box:CGRect(x:box.minX,y:bounds.height-box.maxY,
                                                       width:box.width,height:box.height))
            }
        }
        if let image = c.makeImage() {
            let input = CIImage(cgImage:image)
            let blur = input.applyingGaussianBlur(sigma:grid.grid.iconSize*scale*0.255)
                .applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:1.16])
            softened = Desktop.renderer.createCGImage(blur,from:input.extent)
        }
        needsDisplay = true
    }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect:NSRect) {
        if let softened {
            NSImage(cgImage:softened,size:bounds.size).draw(in:bounds,from:.zero,
                operation:.sourceOver,fraction:0.74,respectFlipped:true,hints:nil)
        }
        black.withAlphaComponent(0.20).setFill()
        bounds.fill()
    }
}
