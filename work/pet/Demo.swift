import AppKit
import SceneKit
@main struct Demo {
 static func main() throws {
    let here=URL(fileURLWithPath:"work")
    let pet=try Companion(folder:here)
    let cat=pet.cat
    let r=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil);r.scene=cat.sc;r.pointOfView=cat.cam
    let movie=CommandLine.arguments.contains("movie")
    cat.sc.background.contents = movie ? NSColor(srgbRed:0.89,green:0.91,blue:0.87,alpha:1):NSColor.clear
    let size=NSSize(width:movie ? 960:800,height:movie ? 720:600)
    func frame(_ time:CGFloat,_ title:String)throws{
        pet.update(time)
        let image=r.snapshot(atTime:time,with:size,antialiasingMode:.multisampling4X)
        let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!
        try rep.representation(using:.png,properties:[:])!.write(to:here.appendingPathComponent(title+".png"))
    }
    if movie {
        try FileManager.default.createDirectory(at:here.appendingPathComponent("v05check"),withIntermediateDirectories:true)
        for j in 0..<460{
          try autoreleasepool {
            let t=CGFloat(j)/24
            let cues:[Int:Action]=[12:.nose,51:.chin,120:.paw,174:.tail,235:.stretch,330:.rest,344:.play,438:.rest]
            if let a=cues[j]{pet.start(a,t)}
            pet.yaw=0.09*sin(t*1.1)
            try frame(t,"v05check/frame"+String(format:"%04d",j))
          }
        }
    } else {
        let acts:[(Action,CGFloat)]=[(.nose,0.24),(.chin,0.8),(.tail,0.62),(.paw,0.39),(.stretch,1.45),(.rest,0.7),(.pet,1.1),(.food,1.95),(.play,1.12),(.nap,3.1)]
        for (mode,t) in acts {pet.start(mode,0); try frame(t,"test-"+mode.rawValue)}
    }
 }
}
