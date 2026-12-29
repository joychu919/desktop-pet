import AppKit
import SceneKit
@main struct Icon {
 static func main()throws{
    let folder=URL(fileURLWithPath:"work")
    let cat=try Cat(folder.appendingPathComponent("cat.glb"))
    cat.cam.position=SCNVector3(-0.226,0.108,2.4)
    cat.cam.camera!.orthographicScale=0.204
    let r=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil);r.scene=cat.sc;r.pointOfView=cat.cam
    let pic=r.snapshot(atTime:1,with:NSSize(width:1024,height:1024),antialiasingMode:.multisampling4X)
    for a in [16,32,128,256,512]{
      for scale in [1,2]{
        let q=a*scale
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:q,pixelsHigh:q,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.current!.imageInterpolation = .high
        let s=CGFloat(q)/1024
        NSGraphicsContext.current!.cgContext.scaleBy(x:s,y:s)
        let path=NSBezierPath(roundedRect:NSRect(x:72,y:72,width:880,height:880),xRadius:202,yRadius:202)
        path.addClip()
        NSGradient(starting:NSColor(srgbRed:0.13,green:0.26,blue:0.28,alpha:1),ending:NSColor(srgbRed:0.56,green:0.77,blue:0.68,alpha:1))!.draw(in:path,angle:75)
        pic.draw(in:NSRect(x:72,y:35,width:880,height:880))
        NSColor.white.withAlphaComponent(0.38).setStroke();path.lineWidth=8;path.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let name="icon_\(a)x\(a)"+(scale==2 ? "@2x":"")+".png"
        try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("Pet.iconset/"+name))
      }
    }
 }
}
