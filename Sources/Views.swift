import AppKit
import CoreImage
import ImageIO

var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
let white = NSColor.white
let black = NSColor.black

class Flipped: NSView {
    override var isFlipped: Bool { true }
}

func plainField(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSTextField {
    let field = NSTextField()
    field.font = .systemFont(ofSize:size,weight:weight)
    field.isBordered = false
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.textColor = .white
    field.usesSingleLineMode = true
    field.lineBreakMode = .byTruncatingTail
    field.cell?.isScrollable = true
    field.isAutomaticTextCompletionEnabled = false
    return field
}

func roundedFill(_ box: NSRect, _ radius: CGFloat, _ fill: NSColor, edge: NSColor? = nil, width: CGFloat = 1) {
    let path = NSBezierPath(roundedRect:box, xRadius:radius, yRadius:radius)
    fill.setFill()
    path.fill()
    if let edge {
        path.lineWidth = width
        edge.setStroke()
        path.stroke()
    }
}

final class Backdrop: Flipped {
    private let video = CALayer()
    private let tint = CAGradientLayer()
    func present(_ image:CGImage) {
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if video.superlayer == nil {
            video.contentsGravity = .resizeAspectFill
            video.masksToBounds = true
            tint.colors = [black.withAlphaComponent(0.205).cgColor,black.withAlphaComponent(0.285).cgColor]
            layer.addSublayer(video)
            layer.addSublayer(tint)
        }
        if video.frame != bounds { video.frame = bounds; tint.frame = bounds }
        video.contents = image
        CATransaction.commit()
    }
    func removeLiveFrame() {
        video.removeFromSuperlayer()
        tint.removeFromSuperlayer()
        video.contents = nil
    }
    var image: NSImage? { didSet { needsDisplay = true } }
    override var isOpaque: Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        #if TEST_BUILD
        FrameProbe.wallpaperPaints += 1
        #endif
        if let image {
            let scale = max(bounds.width/image.size.width, bounds.height/image.size.height)
            let w = image.size.width*scale, h = image.size.height*scale
            NSGraphicsContext.current?.imageInterpolation = .high
            image.draw(in:NSRect(x:(bounds.width-w)*0.5,y:(bounds.height-h)*0.5,width:w,height:h),from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
        } else {
            NSGradient(starting:NSColor(srgbRed:0.30,green:0.44,blue:0.63,alpha:1),ending:NSColor(srgbRed:0.09,green:0.15,blue:0.23,alpha:1))?.draw(in:bounds,angle:90)
        }
        NSGradient(starting:black.withAlphaComponent(0.205),ending:black.withAlphaComponent(0.285))?.draw(in:bounds,angle:90)
    }
}

final class SearchBox: Flipped {
    let input = plainField(16)
    let clear = NSButton()
    let surface = Lens(frame:.zero,radius:22,interactive:true)
    let symbol = NSImageView()
    let hint = NSTextField(labelWithString:"搜索")
    private(set) var expanded = false
    private var lastSize = NSSize.zero

    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer = true
        input.setAccessibilityLabel("搜索应用")
        symbol.image = NSImage(systemSymbolName:"magnifyingglass",accessibilityDescription:nil)
        symbol.contentTintColor = white.withAlphaComponent(0.91)
        clear.image = NSImage(systemSymbolName:"xmark.circle.fill",accessibilityDescription:"清除搜索")
        clear.isBordered = false
        clear.contentTintColor = white.withAlphaComponent(0.86)
        clear.title = ""
        clear.imagePosition = .imageOnly
        hint.textColor = white.withAlphaComponent(0.90)
        hint.alignment = .center
        [surface,symbol,hint,input,clear].forEach { v in v.wantsLayer = true; addSubview(v) }
    }
    required init?(coder:NSCoder) { fatalError() }
    func sync() {
        guard bounds.height > 0 else { return }
        let writing = !input.stringValue.isEmpty || input.currentEditor() != nil
        let changed = expanded != writing || lastSize != bounds.size
        let animate = expanded != writing && lastSize == bounds.size && !reduceMotion && window?.isVisible == true && !isHidden
        let h = bounds.height
        if lastSize != bounds.size {
            let size:CGFloat = h >= 40 ? 17 : 15
            input.font = .systemFont(ofSize:size,weight:.regular)
            hint.font = .systemFont(ofSize:size,weight:.medium)
            symbol.symbolConfiguration = .init(pointSize:size-1,weight:.semibold)
            hint.sizeToFit()
            lastSize = bounds.size
        }
        expanded = writing
        let compact = (h*2.24).rounded()
        let pill = writing ? bounds : NSRect(x:((bounds.width-compact)/2).rounded(),y:0,width:compact,height:h)
        let symbolSide:CGFloat = h >= 40 ? 20 : 18
        let left = ((bounds.width-hint.frame.width-symbolSide-5)/2).rounded()
        let imageFrame = NSRect(x:writing ? 15 : left,y:((h-symbolSide)/2).rounded(),width:symbolSide,height:symbolSide)
        hint.setFrameOrigin(.init(x:left+symbolSide+5,y:((h-hint.frame.height)/2).rounded()))
        hint.isHidden = writing
        surface.cornerRadius = h/2
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = writing ? 0.32 : 0.25
                context.timingFunction = CAMediaTimingFunction(controlPoints:0.20,0.86,0.24,1)
                surface.animator().frame = pill
                symbol.animator().frame = imageFrame
            }
            let fade = CABasicAnimation(keyPath:"opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.20
            (writing ? input : hint).layer?.add(fade,forKey:"reveal")
        } else if changed {
            if surface.frame != pill { surface.frame = pill }
            if symbol.frame != imageFrame { symbol.frame = imageFrame }
        }
        let textHeight = ceil(input.intrinsicContentSize.height)
        let field = NSRect(x:symbolSide+22,y:((h-textHeight)/2).rounded(),width:bounds.width-symbolSide-64,height:textHeight)
        if input.frame != field { input.frame = field }
        clear.frame = NSRect(x:bounds.width-34,y:((h-22)/2).rounded(),width:22,height:22)
        let reveal = !input.stringValue.isEmpty && clear.isHidden
        clear.isHidden = input.stringValue.isEmpty
        if reveal && !reduceMotion {
            let anim = CASpringAnimation(keyPath:"transform.scale")
            anim.damping = 25
            anim.stiffness = 480
            anim.fromValue = 0.65
            anim.toValue = 1
            anim.duration = 0.24
            clear.layer?.add(anim,forKey:"clear")
        }
    }
    override func hitTest(_ point:NSPoint) -> NSView? {
        let p = convert(point,from:superview)
        guard !isHidden, surface.frame.contains(p) else { return nil }
        if !expanded { return self }
        if !clear.isHidden && clear.frame.contains(p) { return clear }
        return input.frame.contains(p) ? input : self
    }
    override func mouseDown(with event:NSEvent) {
        window?.makeFirstResponder(input)
        sync()
    }
}

final class Dots: Flipped {
    var partial:CGFloat = 0 { didSet { if oldValue != partial { needsDisplay = true } } }
    var count = 1 { didSet { isHidden = count <= 1; needsDisplay = true } }
    var current = 0 { didSet { needsDisplay = true; setAccessibilityLabel("第 \(current+1) 页，共 \(count) 页") } }
    var choose: ((Int)->Void)?
    var spacing: CGFloat = 23
    override func draw(_ dirtyRect:NSRect) {
        for i in 0..<count {
            let x = bounds.midX + (CGFloat(i) - CGFloat(count-1)/2)*spacing
            let size: CGFloat = spacing >= 20 ? 8 : 7
            let rect = NSRect(x:x-size/2,y:bounds.midY-size/2,width:size,height:size)
            let emphasis = max(0,1-abs(CGFloat(i-current)-partial))
            white.withAlphaComponent(0.35+0.63*emphasis).setFill()
            NSBezierPath(ovalIn:rect).fill()
        }
    }
    override func mouseDown(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        let index = Int(((p.x-bounds.midX)/spacing+CGFloat(count-1)/2).rounded())
        if (0..<count).contains(index) { choose?(index) }
    }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.pointingHand) }
}

final class Icons {
    private let cache = NSCache<NSString,NSImage>()
    let artwork = NSCache<NSString,CGImage>()
    init() {
        cache.countLimit = 180
        artwork.totalCostLimit = 68*1024*1024
    }
    private(set) var revision = 0
    func flush() { revision += 1; cache.removeAllObjects(); artwork.removeAllObjects() }
    func image(_ path:String) -> NSImage {
        if let icon = cache.object(forKey:path as NSString) { return icon }
        // Resolve Finder links so that Safari and other linked apps have the
        // same clean icon as their actual bundle, without the alias badge.
        let url = URL(fileURLWithPath:path)
        let real = url.resolvingSymlinksInPath()
        let icon = NSWorkspace.shared.icon(forFile:real.pathExtension == "app" ? real.path : path)
        icon.size = NSSize(width:256,height:256)
        cache.setObject(icon,forKey:path as NSString)
        return icon
    }
}

struct Geometry {
    // Match 2.3 for the resting grid, search results and folder return target.
    static func home(in area:NSRect) -> Geometry {
        let span = min(area.width*0.75,area.height*1.37)
        let box = NSRect(x:area.midX-span/2,y:area.minY+area.height*0.076,
                         width:span,height:area.height*0.831)
        return Geometry(box:box,cols:7,rows:5)
    }
    var box: NSRect
    var cols: Int
    var rows: Int
    var width: CGFloat { box.width/CGFloat(cols) }
    var height: CGFloat { box.height/CGFloat(rows) }
    var count: Int { cols*rows }
    var fontSize: CGFloat { min(17,max(13,(height*0.096).rounded())) }
    var iconSize: CGFloat { min(154,min(width*0.68,height*0.685)).rounded() }
    func center(_ index: Int) -> NSPoint {
        let i = index % count
        return NSPoint(x: (box.minX+width*(CGFloat(i%cols)+0.5)).rounded(),
                       y: (box.minY+height*(CGFloat(i/cols)+0.5)-fontSize*0.53).rounded())
    }
    func frame(_ index:Int) -> NSRect {
        let p = center(index)
        let w = min(304,(width*0.96).rounded())
        let h = iconSize+fontSize+12
        return NSRect(x:(p.x-w/2).rounded(),y:(p.y-iconSize/2).rounded(),width:w,height:h)
    }
    func index(_ point:NSPoint) -> Int {
        let x = max(0,min(cols-1,Int((point.x-box.minX)/width)))
        let y = max(0,min(rows-1,Int((point.y-box.minY)/height)))
        return y*cols+x
    }
}

final class Cell: NSView {
    var tile: Tile!
    var images = [NSImage]()
    var label = ""
    var iconSize:CGFloat = 96
    var labelSize:CGFloat = 14
    // One backing image per layout/scale, including the label and shadows.
    // A layer update during paging reuses the same backing without drawing.
    private var normal: CGImage?
    private var alternate: CGImage?
    private var scale: CGFloat = 1
    override var wantsUpdateLayer: Bool { true }
    var chosen = false { didSet { if chosen != oldValue { invalidateStyle() } } }
    private var dim: CALayer?
    var pressed = false {
        didSet {
            guard pressed != oldValue else { return }
            pressEffect(pressed)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if pressed, let layer {
                let shade = CALayer()
                shade.frame = NSRect(x:(bounds.width-iconSize)/2,y:0,width:iconSize,height:iconSize).insetBy(dx:iconSize*0.096,dy:iconSize*0.096)
                shade.cornerRadius = iconSize*0.18
                shade.cornerCurve = .continuous
                shade.backgroundColor = black.withAlphaComponent(0.20).cgColor
                layer.addSublayer(shade)
                dim = shade
            } else {
                dim?.removeFromSuperlayer()
                dim = nil
            }
            CATransaction.commit()
        }
    }
    private var folderSurface: Lens?
    private(set) var miniatures: Miniatures?
    var artworkForDefocus: CGImage? { normal }

    var previewGrid: FolderGrid {
        let icon = NSRect(x:((bounds.width-iconSize)/2).rounded(),y:0,width:iconSize,height:iconSize)
        return FolderGrid(box:icon.insetBy(dx:iconSize*0.095,dy:iconSize*0.095))
    }
    private func syncFolderSurface() {
        let box = previewGrid.box
        if !tile.isFolder {
            folderSurface?.removeFromSuperview()
            folderSurface = nil
            guard receiving else { return }
            // This well is only a hint. Keep the target at app scale until
            // the user actually drops the moving image.
            let body = box.insetBy(dx:-iconSize*0.092,dy:-iconSize*0.092)
            let lens = Lens(frame:body,radius:body.width*0.262)
            lens.tintColor = black.withAlphaComponent(0.23)
            let image = NSImageView(frame:lens.bounds.insetBy(dx:iconSize*0.05,dy:iconSize*0.05))
            image.imageScaling = .scaleProportionallyUpOrDown
            image.image = images.first
            image.alphaValue = 0.68
            image.setAccessibilityElement(false)
            addSubview(lens)
            lens.addSubview(image)
            folderSurface = lens
            return
        }
        guard folderSurface == nil else { return }
        let lens = Lens(frame:box,radius:box.width*0.247)
        lens.tintColor = NSColor(srgbRed:0.07,green:0.07,blue:0.095,alpha:0.26)
        let miniature = Miniatures(frame:lens.bounds)
        miniature.autoresizingMask = [.width,.height]
        miniature.icons = images
        lens.contentView = miniature
        addSubview(lens)
        folderSurface = lens
        miniatures = miniature
    }
    var revision = 0
    var backingScale:CGFloat { scale }
    var receiving = false {
        didSet { if receiving != oldValue { syncFolderSurface(); invalidateStyle() } }
    }
    func prepareTexture(in cache:Icons, scale:CGFloat) {
        self.scale = scale
        if tile.isFolder { syncFolderSurface() }
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        let key = ([tile.id, label, "\(scale)-\(bounds.width)-\(iconSize)-\(labelSize)-\(floating)"] + tile.children.prefix(9)).joined(separator:"\u{0}") as NSString
        if let image = cache.artwork.object(forKey:key) {
            normal = image
        } else if let image = rasterize() {
            normal = image
            cache.artwork.setObject(image,forKey:key,cost:image.bytesPerRow*image.height)
        }
        updateLayer()
    }
    private func invalidateStyle() {
        alternate = nil
        needsDisplay = true
    }
    override func updateLayer() {
        guard let layer else { return }
        let styled = chosen || receiving
        if styled && alternate == nil { alternate = rasterize() }
        let newImage = styled ? alternate : normal
        if let newImage, (layer.contents as AnyObject?) !== newImage { layer.contents = newImage }
    }
    private func rasterize() -> CGImage? {
        let w = Int((bounds.width*scale).rounded()), h = Int((bounds.height*scale).rounded())
        guard w>0,h>0,let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.translateBy(x:0,y:CGFloat(h))
        ctx.scaleBy(x:scale,y:-scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:true)
        draw(bounds)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
    var floating = false
    var onPress: (() -> Void)?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func accessibilityPerformPress() -> Bool { onPress?(); return true }
    override func hitTest(_ point:NSPoint) -> NSView? { nil } // The grid handles dragging between cells.
    override func draw(_ dirtyRect:NSRect) {
        #if TEST_BUILD
        FrameProbe.paints += 1
        #endif
        let side = iconSize
        let icon = NSRect(x:((bounds.width-side)/2).rounded(),y:0,width:side,height:side)
        NSGraphicsContext.current?.imageInterpolation = .high
        if receiving && tile.isFolder {
            let ring = icon.insetBy(dx:side*0.005,dy:side*0.005)
            roundedFill(ring,side*0.22,white.withAlphaComponent(0.09),
                        edge:white.withAlphaComponent(0.46),width:1)
        } else if chosen {
            roundedFill(icon.insetBy(dx:1,dy:1),side*0.21,white.withAlphaComponent(0.18),edge:white.withAlphaComponent(0.34))
        }
        if !tile.isFolder && !receiving {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = black.withAlphaComponent(floating ? 0.47 : 0.225)
            shadow.shadowOffset = NSSize(width:0,height:floating ? -7 : -2)
            shadow.shadowBlurRadius = floating ? 9 : 4
            shadow.set()
            images.first?.draw(in:icon,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        if floating { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let shade = NSShadow()
        shade.shadowColor = black.withAlphaComponent(0.64)
        shade.shadowBlurRadius = 3
        shade.shadowOffset = .init(width:0,height:-1)
        let style:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:labelSize,weight:.regular), .foregroundColor:white, .paragraphStyle:paragraph,.shadow:shade]
        let box = NSRect(x:1,y:side - max(1,side*0.028).rounded(),width:bounds.width-2,height:labelSize+11)
        (label as NSString).draw(with:box,options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine],attributes:style)
    }
}

final class Passthrough: Flipped {
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
}
