import AppKit
import Vision
import CoreImage
import ImageIO

enum Portrait {
    static func extract(_ url:URL) throws -> Data {
        let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:1536]
        guard let source=CGImageSourceCreateWithURL(url as CFURL,nil),
              let image=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let rep=NSBitmapImageRep(cgImage:image)
        if rep.hasAlpha {
            let visible = stride(from:0,to:image.height,by:max(1,image.height/128)).contains { y in
                stride(from:0,to:image.width,by:max(1,image.width/128)).contains { x in
                    (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.08
                }
            }
            if !visible {throw CocoaError(.fileReadCorruptFile)}
        }
        // Preserve pre-cut transparent images, including hand-prepared artwork.
        let corners=[(0,0),(0,image.height-1),(image.width-1,0),(image.width-1,image.height-1)]
        if rep.hasAlpha && corners.allSatisfy({ (rep.colorAt(x:$0.0,y:$0.1)?.alphaComponent ?? 1)<0.02 }),
           let data=rep.representation(using:.png,properties:[:]) {return data}
        let request=VNGenerateForegroundInstanceMaskRequest()
        let handler=VNImageRequestHandler(cgImage:image)
        try handler.perform([request])
        guard let result=request.results?.first, !result.allInstances.isEmpty else {
            throw NSError(domain:"Portrait",code:1,userInfo:[NSLocalizedDescriptionKey:"没有识别到主体。请换一张背景简单、宠物完整的照片，或使用透明 PNG。"])
        }
        let buffer=try result.generateMaskedImage(ofInstances:result.allInstances,from:handler,croppedToInstancesExtent:true)
        let cut=CIImage(cvPixelBuffer:buffer)
        guard let cg=CIContext().createCGImage(cut,from:cut.extent),
              let data=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])
        else {throw CocoaError(.fileReadCorruptFile)}
        return data
    }
}

final class PetPhoto:NSImageView {
    let pixels:NSBitmapImageRep
    init?(_ data:Data, frame:NSRect) {
        guard let rep=NSBitmapImageRep(data:data),let picture=NSImage(data:data) else{return nil}
        pixels=rep
        super.init(frame:frame)
        image=picture
        imageScaling = .scaleProportionallyUpOrDown
        autoresizingMask=[.width,.height]
    }
    required init?(coder:NSCoder){nil}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    func containsPet(_ point:NSPoint)->Bool {
        let w=CGFloat(pixels.pixelsWide),h=CGFloat(pixels.pixelsHigh)
        let factor=min(bounds.width/w,bounds.height/h)
        let x=Int(floor((point.x-bounds.midX)/factor+w/2))
        let y=Int(floor((bounds.midY-point.y)/factor+h/2))
        guard x>=0,y>=0,x<Int(w),y<Int(h) else{return false}
        return (pixels.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.08
    }
}
