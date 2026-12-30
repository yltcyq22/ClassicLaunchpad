import AppKit
import ScreenCaptureKit
import CoreMedia
import CoreImage

// Only an independent wallpaper surface may be passed to ScreenCaptureKit.
// A display-wide capture with a list of exclusions would also include future
// windows. Do not use it, even if the OS hides its desktop surface.
enum WallpaperWindow {
    static func matches(owner:String?,level:Int,frame:CGRect,display:CGRect) -> Bool {
        guard let owner, !display.isEmpty,
              abs(frame.minX-display.minX)<2,abs(frame.minY-display.minY)<2,
              abs(frame.width-display.width)<2,abs(frame.height-display.height)<2 else { return false }
        let desktop = Int(CGWindowLevelForKey(.desktopWindow))
        guard level >= desktop-2, level <= desktop+1 else { return false }
        switch owner.lowercased() {
        case "com.apple.windowmanager","com.apple.wallpaper.agent","com.apple.dock": return true
        default: return owner.lowercased().hasPrefix("com.apple.wallpaper.extension.")
        }
    }
}

final class LiveWallpaper: NSObject, SCStreamDelegate, SCStreamOutput {
    let queue = DispatchQueue(label:"local.launchpad.wallpaper.frames",qos:.userInitiated)
    private var active: SCStream?
    private var token = 0
    private var accepting = false
    private let pending = DispatchSemaphore(value:1)
    var onImage: ((CGImage)->Void)?
    var onEnd: (() -> Void)?
    private(set) var received = false
    private(set) var reason = "idle"

    func start(_ screen:WallpaperScreen) {
        stop()
        guard CGPreflightScreenCaptureAccess() else { reason = "permission"; return }
        let attempt = token
        reason = "starting"
        SCShareableContent.getExcludingDesktopWindows(false,onScreenWindowsOnly:true) { [weak self] content,_ in
            DispatchQueue.main.async {
                guard let self, self.token == attempt else { return }
                guard let content, let display = content.displays.first(where:{ $0.displayID == screen.id }) else {
                    self.reason = "no-display"; return
                }
                guard let surface = content.windows.first(where:{ w in
                    w.isOnScreen && WallpaperWindow.matches(owner:w.owningApplication?.bundleIdentifier,
                       level:w.windowLayer,frame:w.frame,display:display.frame)
                }) else { self.reason = "no-surface"; return }
                self.attach(surface,screen:screen,attempt:attempt)
            }
        }
    }
    private func attach(_ window:SCWindow,screen:WallpaperScreen,attempt:Int) {
        let filter = SCContentFilter(desktopIndependentWindow:window)
        let spec = SCStreamConfiguration()
        let ratio = min(1,800/max(screen.size.width,screen.size.height))
        spec.width = max(2,2*Int((screen.size.width*ratio/2).rounded()))
        spec.height = max(2,2*Int((screen.size.height*ratio/2).rounded()))
        spec.pixelFormat = kCVPixelFormatType_32BGRA
        spec.minimumFrameInterval = CMTime(value:1,timescale:60)
        spec.queueDepth = 3
        spec.showsCursor = false
        spec.showMouseClicks = false
        spec.capturesAudio = false
        spec.captureMicrophone = false
        spec.ignoreShadowsSingleWindow = true
        spec.ignoreGlobalClipSingleWindow = true
        // This is a single window. Leave the non-owning backgroundColor at its default.
        let stream = SCStream(filter:filter,configuration:spec,delegate:self)
        do {
            try stream.addStreamOutput(self,type:.screen,sampleHandlerQueue:queue)
            active = stream
            accepting = true
            stream.startCapture { [weak self,weak stream] error in
                DispatchQueue.main.async {
                    guard let stream else { return }
                    guard let self, self.token == attempt, self.active === stream else {
                        if error == nil { stream.stopCapture(completionHandler:nil) }
                        return
                    }
                    if error != nil { self.fail("start-error") }
                }
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+2.0) { [weak self] in
                guard let self, self.token == attempt, !self.received else { return }
                self.fail("no-frame")
            }
        } catch { fail("output-error") }
    }
    func stop() {
        token += 1
        accepting = false
        let old = active
        active = nil
        received = false
        reason = "idle"
        if let old {
            try? old.removeStreamOutput(self,type:.screen)
            old.stopCapture(completionHandler:nil)
        }
    }
    private func fail(_ why:String) {
        stop()
        reason = why
        onEnd?()
    }
    func stream(_ stream:SCStream,didStopWithError error:Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self,self.active === stream else { return }
            self.fail("ended")
        }
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer sample:CMSampleBuffer,of type:SCStreamOutputType) {
        guard type == .screen,sample.isValid,
              let props = CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]],
              let status = props.first?[.status] as? Int,status == SCFrameStatus.complete.rawValue,
              let buffer = sample.imageBuffer, pending.wait(timeout:.now()) == .success else { return }
        // At most one filtered image waits for the UI, never a queue of old frames.
        let gate = pending
        guard let image = autoreleasepool(invoking:{ Desktop.blur(CIImage(cvPixelBuffer:buffer)) }) else {
            gate.signal(); return
        }
        DispatchQueue.main.async { [weak self,weak stream] in
            defer { gate.signal() }
            guard let self,let stream,self.accepting,self.active === stream else { return }
            if !self.received && !Self.visible(image) { return }
            self.received = true
            self.reason = "live"
            self.onImage?(image)
        }
    }
    // Some macOS builds publish an empty, transparent host window. Keep the
    // static preview when the host supplies no actual wallpaper pixels.
    static func visible(_ image:CGImage) -> Bool {
        var bytes = [UInt8](repeating:0,count:8*8*4)
        return bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data:raw.baseAddress,width:8,height:8,bitsPerComponent:8,
                bytesPerRow:32,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image,in:CGRect(x:0,y:0,width:8,height:8))
            let samples = raw.bindMemory(to:UInt8.self)
            return stride(from:0,to:samples.count,by:4).contains { i in
                samples[i+3]>170 && max(samples[i],samples[i+1],samples[i+2])>4
            }
        }
    }
}
