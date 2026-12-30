import AppKit

// Draw the original release icon and Finder backdrop at their native scales.
// The DMG contains real Finder icons. Only the arrow and captions are painted.
func rgb(_ hex:Int, _ alpha:CGFloat = 1) -> NSColor {
    NSColor(srgbRed:CGFloat(hex>>16)/255, green:CGFloat((hex>>8)&255)/255,
            blue:CGFloat(hex&255)/255, alpha:alpha)
}

func render(_ filename:String,_ w:Int,_ h:Int,_ scale:CGFloat,
            _ draw:(CGContext) -> Void) throws {
    let pixels = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(CGFloat(w)*scale),
        pixelsHigh:Int(CGFloat(h)*scale),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,
        isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx = NSGraphicsContext(bitmapImageRep:pixels)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x:scale,y:scale)
    draw(ctx.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    try pixels.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:filename))
}

func glow(_ c:CGContext,_ x:CGFloat,_ y:CGFloat,_ radius:CGFloat,_ color:NSColor) {
    let center = CGPoint(x:x,y:y)
    let gradient = NSGradient(starting:color,ending:color.withAlphaComponent(0))!
    gradient.draw(fromCenter:center,radius:0,toCenter:center,radius:radius,options:[])
}

func icon(_ c:CGContext) {
    let shape = NSBezierPath(roundedRect:CGRect(x:99,y:99,width:826,height:826),xRadius:194,yRadius:194)
    c.saveGState()
    c.setShadow(offset:CGSize(width:0,height:-13),blur:23,color:rgb(0x071527,0.36).cgColor)
    rgb(0x17264F).setFill()
    shape.fill()
    c.restoreGState()
    c.saveGState()
    shape.addClip()
    NSGradient(colors:[rgb(0x365489),rgb(0x1C2C55),rgb(0x0C1132)])!.draw(in:shape,angle:-65)
    glow(c,95,850,690,rgb(0x16D8FB,0.67))
    glow(c,825,150,550,rgb(0x7355F2,0.62))
    rgb(0xD0F7FF,0.44).setStroke()
    shape.lineWidth = 9
    shape.stroke()
    c.restoreGState()
    let colors = [(0x9EFFF8,0x14DAC6),(0x86EFFF,0x16ABF6),(0xBADEFF,0x5788FF),
                  (0x92E9FF,0x209CFF),(0xFFFFFF,0xD9F4FF),(0xD6B8FF,0x9258FB),
                  (0xADC3FF,0x6575FF),(0xE7AEFF,0xAB57ED),(0xFFBFE9,0xFB6AB5)]
    for (i,pair) in colors.enumerated() {
        let x = 512+CGFloat(i%3-1)*209, y = 512-CGFloat(i/3-1)*209
        let box = CGRect(x:x-83,y:y-83,width:166,height:166)
        let tile = NSBezierPath(roundedRect:box,xRadius:44,yRadius:44)
        c.saveGState()
        c.setShadow(offset:CGSize(width:0,height:-8),blur:14,color:rgb(0x071130,0.39).cgColor)
        rgb(pair.1).setFill()
        tile.fill()
        c.restoreGState()
        NSGradient(starting:rgb(pair.0),ending:rgb(pair.1))!.draw(in:tile,angle:-75)
        c.saveGState()
        tile.addClip()
        rgb(0xFFFFFF,0.39).setStroke()
        tile.lineWidth = 7
        tile.stroke()
        c.restoreGState()
    }
}

func backdrop(_ c:CGContext) {
    let entire = CGRect(x:0,y:0,width:680,height:404)
    NSGradient(starting:rgb(0xF7FAFF),ending:rgb(0xF2F1FF))!.draw(in:entire,angle:-77)
    glow(c,76,342,325,rgb(0x9FE6FF,0.60))
    glow(c,591,250,319,rgb(0xB8BCFF,0.59))
    glow(c,396,0,285,rgb(0xFFDFF6,0.61))
    glow(c,301,198,270,rgb(0xFFFFFF,0.90))
    func title(_ string:String,_ top:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight,_ color:Int) {
        let text = string as NSString
        let attr: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:size,weight:weight),
            .foregroundColor:rgb(color)]
        let s = text.size(withAttributes:attr)
        text.draw(at:NSPoint(x:round((680-s.width)/2),y:round(404-top-s.height/2)),withAttributes:attr)
    }
    title("ClassicLaunchpad",56,28,.bold,0x202748)
    let arrow = NSBezierPath()
    arrow.move(to:NSPoint(x:291,y:217))
    arrow.line(to:NSPoint(x:388,y:217))
    arrow.move(to:NSPoint(x:365,y:240))
    arrow.line(to:NSPoint(x:388,y:217))
    arrow.line(to:NSPoint(x:365,y:194))
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth = 6.5
    rgb(0x516DE5).setStroke()
    arrow.stroke()
    title("将「启动台」拖到「应用程序」文件夹",328,17,.semibold,0x27304F)
    title("Drag the app to the Applications folder.",355,15,.regular,0x4C587A)
}

let root = "build/Artwork"
let folder = root + "/AppIcon.iconset"
try FileManager.default.createDirectory(atPath:folder,withIntermediateDirectories:true)
for n in [16,32,128,256,512] {
    for scale in [1,2] {
        let suffix = scale == 1 ? "" : "@2x"
        try render("\(folder)/icon_\(n)x\(n)\(suffix).png",1024,1024,CGFloat(n*scale)/1024,icon)
    }
}
try render(root+"/Install.png",680,404,1,backdrop)
try render(root+"/Install@2x.png",680,404,2,backdrop)
