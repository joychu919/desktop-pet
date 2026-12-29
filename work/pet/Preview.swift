import AppKit
import SceneKit
@main struct Preview{
 static func main()throws{
    let cat=try Cat(URL(fileURLWithPath:"work/cat.glb"))
    let r=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil);r.scene=cat.sc;r.pointOfView=cat.cam
    for a in [0,29,-39,90,180]{
        cat.root.eulerAngles.y=CGFloat(a)*CGFloat.pi/180
        cat.cam.camera!.orthographicScale = a==0 ? 0.336 : 0.40
        let size=NSSize(width:a==0 ? 1000:600,height:a==0 ? 752:450)
        cat.sc.background.contents = a==0 ? NSColor.clear : NSColor(srgbRed:0.82,green:0.82,blue:0.80,alpha:1)
        let snap=r.snapshot(atTime:1,with:size,antialiasingMode:.multisampling4X)
        let rep=NSBitmapImageRep(data:snap.tiffRepresentation!)!
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"work/angle\(a).png"))
    }
 }
}
