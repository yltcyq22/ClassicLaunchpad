import AppKit
import CoreImage
import ImageIO

struct WallpaperScreen {
    let id: CGDirectDisplayID
    let size: CGSize
    let scale: CGFloat
    let url: URL?
    let uuid: String?
    init(_ screen: NSScreen) {
        id = (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
        size = screen.frame.size
        scale = screen.backingScaleFactor
        url = NSWorkspace.shared.desktopImageURL(for:screen)
        if let u = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() {
            uuid = CFUUIDCreateString(nil,u) as String
        } else { uuid = nil }
    }
}

// A noncapturing first frame for opening the grid, and a fallback when a
// wallpaper provider has no shareable surface. Never modify system files.
struct WallpaperSource: Equatable {
    let url: URL?
    let revision: Date?
    let kind: String

    init(_ url:URL?,_ kind:String) {
        self.url = url
        self.kind = kind
        revision = url.flatMap { Self.date($0) }
    }
    private static func date(_ u:URL) -> Date? {
        (try? u.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate
    }
    private static func dictionary(_ data:Data?) -> [String:Any]? {
        guard let data else { return nil }
        return (try? PropertyListSerialization.propertyList(from:data,format:nil)) as? [String:Any]
    }
    static func current(_ screen:WallpaperScreen, library:URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")) -> Self {
        let root = library.appendingPathComponent("Application Support/com.apple.wallpaper")
        let info = dictionary(try? Data(contentsOf:root.appendingPathComponent("Store/Index.plist")))
        typealias Dict = [String:Any]
        let common = info?["AllSpacesAndDisplays"] as? Dict
        let displays = info?["Displays"] as? Dict
        let display = displays?[screen.uuid ?? ""] as? Dict
        let config = display ?? common ?? info?["SystemDefault"] as? Dict
        let desktop = config?["Desktop"] as? Dict ?? config?["Linked"] as? Dict
        let content = desktop?["Content"] as? Dict
        let choice = (content?["Choices"] as? [Dict])?.first
        let provider = choice?["Provider"] as? String
        let values = dictionary(choice?["Configuration"] as? Data)
        let api = screen.url
        let concrete = api != nil && api?.lastPathComponent != "DefaultDesktop.heic" && api?.lastPathComponent != "DefaultAerial.heic"
        if let api,concrete,api.isFileURL,
           ["png","jpg","jpeg","tiff","bmp","heic","heif","webp","gif"].contains(api.pathExtension.lowercased()),
           provider != "com.apple.wallpaper.choice.aerials" { return Self(api,"image") }

        if provider == "com.apple.wallpaper.choice.aerials", let asset = values?["assetID"] as? String,
           let uuid = UUID(uuidString:asset) {
            let id = uuid.uuidString
            let mov = root.appendingPathComponent("aerials/videos/\(id).mov")
            let thumbnail = root.appendingPathComponent("aerials/thumbnails/\(id).png")
            let folder = library.appendingPathComponent("Containers/com.apple.wallpaper.agent/Data/Library/Caches/com.apple.wallpaper.caches/extension-com.apple.wallpaper.extension.aerials")
            if let stamp = date(mov), let file = matchingFrame(in:folder,screen:screen,stamp:stamp) {
                return Self(file,"aerial-frame")
            }
            if date(thumbnail) != nil { return Self(thumbnail,"aerial-thumbnail") }
        }
        if let api,api.isFileURL { return Self(api,"workspace") }
        return Self(nil,"unavailable")
    }
    // macOS on this machine keys an aerial frame by the movie's modification
    // time and the output resolution. Ignore frames from other movies.
    static func matchingFrame(in folder:URL, screen:WallpaperScreen, stamp:Date) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.contentModificationDateKey],options:.skipsHiddenFiles)) ?? []
        let logical = screen.size
        let pixels = CGSize(width:logical.width*screen.scale,height:logical.height*screen.scale)
        var matches = [(URL,Int,Date)]()
        for u in files where u.pathExtension.lowercased() == "bmp" {
            let parts = u.deletingPathExtension().lastPathComponent.split(separator:"-")
            guard parts.count >= 5, let bits = UInt64(parts.last!,radix:16),
                  abs(Double(bitPattern:bits)-stamp.timeIntervalSinceReferenceDate)<0.0001,
                  let w = Int(parts[1]),let h = Int(parts[2]),w>0,h>0, let date = date(u) else { continue }
            let size = CGSize(width:w,height:h)
            let priority = size == pixels ? 3 : size == logical ? 2 : abs(size.width/size.height-logical.width/logical.height)<0.01 ? 1 : 0
            if priority>0 { matches.append((u,priority,date)) }
        }
        return matches.max { a,b in a.1==b.1 ? a.2<b.2 : a.1<b.1 }?.0
    }
}

enum Desktop {
    static let renderer = CIContext(options:[.cacheIntermediates:false])
    static func blur(_ input:CIImage) -> CGImage? {
        guard input.extent.width > 1, input.extent.height > 1 else { return nil }
        let radius = max(input.extent.width,input.extent.height)*12.5/800
        let result = input.clampedToExtent()
            .applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:radius])
            .applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:1.22])
            .cropped(to:input.extent)
        return renderer.createCGImage(result,from:input.extent,format:.BGRA8,colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!,deferred:false)
    }
    static func backdrop(_ url:URL?) -> NSImage? {
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:800
              ] as CFDictionary),let image = blur(CIImage(cgImage:cg)) else { return nil }
        return NSImage(cgImage:image,size:NSSize(width:image.width,height:image.height))
    }
}
