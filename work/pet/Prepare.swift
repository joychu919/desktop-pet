import Foundation
import ImageIO
import CoreGraphics
@main struct Prepare {
 static func main() async throws {
    let root=URL(fileURLWithPath:"work/maps")
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    for (i,item) in CommandLine.arguments.dropFirst().enumerated(){
        let clip=try await analyze(URL(fileURLWithPath:item))
        let shot = clip.shots[i==2 ? 3 : 0]
        let image=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(shot.jpeg as CFData,nil)!,0,nil)!
        let w=image.width,h=image.height
        let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        try Data(bytes:ctx.data!,count:w*h*4).write(to:root.appendingPathComponent("\(i).rgba"))
        try JSONEncoder().encode(shot.frame).write(to:root.appendingPathComponent("\(i).json"))
        print(i,w,h)
    }
 }
}
