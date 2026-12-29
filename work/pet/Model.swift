import AppKit
import SceneKit
import Metal
struct FileModel:Decodable {
    struct Mesh:Decodable { struct Primitive:Decodable {let attributes:[String:Int];let indices:Int};let primitives:[Primitive] }
    struct Node:Decodable {let name:String;let mesh:Int;let translation:[CGFloat];let children:[Int]? }
    struct Accessor:Decodable {let count:Int;let bufferView:Int}
    struct View:Decodable {let byteOffset:Int;let byteLength:Int}
    let meshes:[Mesh],nodes:[Node],accessors:[Accessor],bufferViews:[View]
}
final class Cat {
    var sc=SCNScene(),root=SCNNode(),cam=SCNNode(),parts=[String:SCNNode]()
    var base=[String:SCNVector3]()
    init(_ file:URL) throws {
        let b=try Data(contentsOf:file)
        func uint(_ i:Int)->Int { Int(b.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:i,as:UInt32.self)}) }
        guard b.count>28,uint(0)==0x46546c67,uint(8)==b.count,28+uint(12)<=b.count else {throw CocoaError(.fileReadCorruptFile)}
        let end=20+uint(12)
        let doc=try JSONDecoder().decode(FileModel.self,from:b.subdata(in:20..<end))
        let start=end+8
        func block(_ i:Int)->Data{
            let v=doc.bufferViews[doc.accessors[i].bufferView]
            return b.subdata(in:(start+v.byteOffset)..<(start+v.byteOffset+v.byteLength))
        }
        let mat=SCNMaterial();mat.lightingModel = .constant;mat.isDoubleSided=true
        mat.diffuse.contents=NSColor.white
        let nodes=doc.nodes.map { item->SCNNode in
            let p=doc.meshes[item.mesh].primitives[0]
            let pos=p.attributes["POSITION"]!,color=p.attributes["COLOR_0"]!,idx=p.indices
            let count=doc.accessors[pos].count
            let points=SCNGeometrySource(data:block(pos),semantic:.vertex,vectorCount:count,usesFloatComponents:true,componentsPerVector:3,bytesPerComponent:4,dataOffset:0,dataStride:12)
            let colors=SCNGeometrySource(data:block(color),semantic:.color,vectorCount:count,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16)
            let tris=SCNGeometryElement(data:block(idx),primitiveType:.triangles,primitiveCount:doc.accessors[idx].count/3,bytesPerIndex:4)
            let g=SCNGeometry(sources:[points,colors],elements:[tris]);g.materials=[mat]
            let n=SCNNode(geometry:g);n.name=item.name
            n.position=SCNVector3(item.translation[0],item.translation[1],item.translation[2])
            return n
        }
        for (i,item) in doc.nodes.enumerated() {
            let node=nodes[i]
            parts[item.name]=node;base[item.name]=node.position
            for child in item.children ?? [] { node.addChildNode(nodes[child]) }
        }
        for n in nodes where n.parent==nil {root.addChildNode(n)}
        cam.camera=SCNCamera();cam.camera!.usesOrthographicProjection=true;cam.camera!.orthographicScale=0.66;cam.camera!.zNear=0.01;cam.camera!.zFar=10
        cam.position=SCNVector3(0,0,2.4)
        sc.rootNode.addChildNode(root);sc.rootNode.addChildNode(cam)
        sc.background.contents=NSColor.clear
    }
}
