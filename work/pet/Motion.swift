import AppKit
import SceneKit

func bound(_ a:CGFloat,_ lo:CGFloat=0,_ hi:CGFloat=1)->CGFloat { min(hi,max(lo,a)) }
func ease(_ a:CGFloat)->CGFloat { let x=bound(a); return x*x*(3-2*x) }
func bump(_ a:CGFloat,_ center:CGFloat,_ width:CGFloat)->CGFloat { let x=(a-center)/width; return exp(-x*x) }
enum Action: String {case rest,pet,food,play,nap,chin,nose,tail,paw,stretch
    var duration:CGFloat {
        switch self {
        case .pet:return 2.8
        case .food:return 4.45
        case .play:return 3.45
        case .chin:return 2.75
        case .nose:return 1.35
        case .tail:return 2.15
        case .paw:return 1.95
        case .stretch:return 3.65
        default:return .infinity
        }
    }
}
final class Companion {
    let cat:Cat
    var action=Action.rest, started:CGFloat = -50
    var yaw:CGFloat=0, look=CGPoint.zero
    let lids=SCNNode(), bowl=SCNNode(), ball=SCNNode(), snacks=SCNNode(), heart=SCNNode()
    var blinks=[SCNGeometry](),motion=[[CGFloat]]()
    var otherPaw=false
    var lastLid=0
    var head:SCNNode {cat.parts["Head"]!}
    init(folder:URL)throws {
        cat=try Cat(folder.appendingPathComponent("cat.glb"))
        cat.cam.camera!.orthographicScale=0.359
        cat.cam.position.y=0.008
        motion=try JSONDecoder().decode([[CGFloat]].self,from:Data(contentsOf:folder.appendingPathComponent("Motion.json")))
        let b=try Data(contentsOf:folder.appendingPathComponent("Lids.bin"))
        var i=0
        func readInt()->Int {defer{i+=4};return Int(b.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:i,as:UInt32.self)})}
        func chunk(_ n:Int)->Data {defer{i+=n};return b.subdata(in:i..<(i+n))}
        for _ in 1...12 {
            let n=readInt(),m=readInt()
            let points=SCNGeometrySource(data:chunk(n*12),semantic:.vertex,vectorCount:n,usesFloatComponents:true,componentsPerVector:3,bytesPerComponent:4,dataOffset:0,dataStride:12)
            let colors=SCNGeometrySource(data:chunk(n*16),semantic:.color,vectorCount:n,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16)
            let elem=SCNGeometryElement(data:chunk(m*4),primitiveType:.triangles,primitiveCount:m/3,bytesPerIndex:4)
            let geo=SCNGeometry(sources:[points,colors],elements:[elem])
            geo.materials=head.geometry!.materials;blinks.append(geo)
        }
        head.addChildNode(lids)
        for node in [bowl,ball,heart] {cat.sc.rootNode.addChildNode(node)}
        props()
        update(0)
    }
    func start(_ act:Action,_ time:CGFloat){action=act;started=time}
    func sampleMotion(_ time:CGFloat)->[CGFloat] {
        let n=motion.count
        let phase=time.truncatingRemainder(dividingBy:motion[n-1][0]+0.41)
        let i=motion.lastIndex{$0[0]<=phase} ?? 0
        let a=motion[i], b=motion[(i+1)%n]
        let f=ease((phase-a[0])/(i==n-1 ? 0.41:b[0]-a[0]))
        return (1...3).map{a[$0]+f*(b[$0]-a[$0])}
    }
    func update(_ t:CGFloat){
        let u=t-started
        if u>action.duration {action = .rest}
        func pulse(_ a:Action,_ rise:CGFloat,_ fall:CGFloat)->CGFloat {
            action == a ? ease(u/rise)*ease((a.duration-u)/fall):0
        }
        let chin=pulse(.chin,0.52,0.84)
        let boop=pulse(.nose,0.13,0.94)
        let tail=pulse(.tail,0.32,0.8)
        let pawTap=pulse(.paw,0.3,0.55)
        let stretch=pulse(.stretch,1.12,1.48)
        let reach=stretch*(0.85+0.15*sin(3.5*u))
        let touch=chin+boop+tail+pawTap+stretch
        let nap:CGFloat=action == .nap ? ease(u/1.45):0
        let pet:CGFloat=action == .pet ? ease(u/0.32)*ease((2.8-u)/1.05):0
        let eat:CGFloat=action == .food ? ease((u-0.30)/0.77)*ease((3.88-u)/0.8):0
        let play:CGFloat=action == .play ? ease(u/0.42)*ease((3.35-u)/1.0):0
        let attentive=(1-touch)*(1-nap)*(1-pet)*(1-eat)*(1-play)
        let hit=play*(bump(u,1.12,0.20)+bump(u,2.28,0.20))
        let wave=sin(t*2.04+0.17*sin(t*0.84))
        let breath=(0.5+0.5*wave)*(1-0.45*nap)
        let flick=bump(t.truncatingRemainder(dividingBy:7.43),3.04,0.13)
        let twitch=bump(u,0.24,0.13)
        let tiny=sampleMotion(t)
        let lick=eat*max(0,sin(7.65*u))
        let dn:CGFloat=0.101*eat+0.022*lick+0.057*nap
        let yawNow=yaw*(1-max(play,eat))
        cat.root.eulerAngles.y=yawNow
        let focus=0.22*look.x+0.06*sin(t*0.84)+tiny[1]*1.35
        let turn=attentive*focus + 0.25*pet*sin(2.85*u-0.85) + play*(0.48-0.23*hit)
        let tilt=attentive*(-tiny[0]+0.026*sin(t*0.58))+0.23*pet*sin(2.85*u-1.5)-0.16*nap-0.08*play
        let pitch=attentive*(tiny[2]*1.3-0.14*look.y) + eat*0.45 + lick*0.09 + 0.26*nap - 0.14*pet + 0.20*play
        SCNTransaction.begin();SCNTransaction.animationDuration=0
        let glance=turn+0.48*tail+0.24*pawTap+chin*0.08*sin(u*4)
        let nod=pitch-0.31*chin-0.13*boop+0.19*pawTap+0.21*reach
        let roll=tilt+0.12*chin*sin(4*u)-0.16*boop+0.085*tail
        head.eulerAngles=SCNVector3(nod,glance,roll)
        head.position.x=cat.base["Head"]!.x+0.018*pet*sin(2.85*u)+0.027*play
        head.position.y=cat.base["Head"]!.y+0.005*breath+0.016*pet-dn
        head.position.z=cat.base["Head"]!.z+0.057*eat+0.047*nap+0.012*play
        head.position.y += 0.024*chin+0.012*boop-0.036*reach
        head.position.z += 0.025*chin-0.032*boop+0.049*reach
        head.position.x += 0.022*tail-0.018*reach
        let fold=0.13*boop+0.11*chin+0.12*pet+0.14*nap
        cat.parts["EarL"]!.eulerAngles=SCNVector3(-0.055*wave+0.10*pet,0.12*flick,-fold-0.22*flick-0.24*twitch)
        cat.parts["EarR"]!.eulerAngles=SCNVector3(0.035*wave,0,fold+0.13*twitch+0.19*bump(u,0.47,0.09))
        let blinkT=t.truncatingRemainder(dividingBy:8.65)
        let blink=max(bump(blinkT,2.5,0.135),bump(blinkT,7.27,0.19))
        let squint=max(0.98*chin,boop*bump(u,0.22,0.17),0.95*stretch)
        let eye=Int((12*bound(max(blink,nap,pet*ease((u-0.16)/0.45),0.75*lick,squint))).rounded())
        if eye != lastLid {lids.geometry=eye>0 ? blinks[eye-1]:nil;lastLid=eye}
        cat.parts["Ruff"]!.position.y=cat.base["Ruff"]!.y-0.048*eat-0.021*nap+0.013*chin-0.022*reach
        cat.parts["Ruff"]!.scale=SCNVector3(1+0.012*breath,1+0.022*breath-0.12*nap-0.20*eat,1+0.012*breath)
        cat.parts["Body"]!.scale=SCNVector3(1,1+0.023*breath,1+0.022*breath)
        cat.parts["Tail"]!.eulerAngles=SCNVector3(0.021*wave+pet*0.04*sin(5*u),0.055*sin(t*1.32)*(1-nap),0.048*sin(t*1.52)+play*0.12*sin(6*u))
        let swish=tail*sin(u*7.8)
        cat.parts["Tail"]!.eulerAngles.y += 0.21*swish
        cat.parts["Tail"]!.eulerAngles.x -= 0.10*tail+0.055*stretch
        cat.parts["Body"]!.eulerAngles.z=0.046*stretch
        let paw=cat.parts["PawL"]!
        paw.eulerAngles.z=hit*0.23+pet*0.05
        paw.eulerAngles.x=hit * -0.12
        paw.position.z=cat.base["PawL"]!.z+0.038*hit
        let beat=pawTap*(0.57+0.43*cos(7*u-2.7))
        let pat:CGFloat=otherPaw ? 0:beat
        paw.eulerAngles.x -= 0.29*pat+0.20*reach
        paw.eulerAngles.z += 0.12*pat-0.10*reach
        paw.position.z += 0.034*pat+0.058*reach
        paw.position.y=cat.base["PawL"]!.y+0.027*pat-0.022*reach
        let right=cat.parts["PawR"]!
        right.position.z=cat.base["PawR"]!.z+0.098*stretch
        right.position.y=cat.base["PawR"]!.y-0.069*stretch
        right.eulerAngles.z = -0.10*stretch
        right.eulerAngles.x = otherPaw ? -0.19*beat:0
        if otherPaw {right.position.z += 0.045*beat; right.position.y += 0.013*beat}
        heart.isHidden=action != .pet && action != .food && action != .chin
        if !heart.isHidden {
            let progress=action != .food ? (u-0.24)/1.65:(u-3.12)/1.29
            let factor=ease(progress*5)*ease((1-progress)*3)
            heart.isHidden=factor<0.01
            heart.position=SCNVector3(-0.048+0.024*sin(4*progress),0.12+0.15*progress,0.44)
            heart.eulerAngles.z=0.13*sin(7*progress)
            heart.scale=SCNVector3(factor,factor,factor)
        }
        bowl.isHidden=action != .food
        if !bowl.isHidden {
            let f=ease(u/0.50)*ease((4.4-u)/0.55)
            bowl.position=SCNVector3(-0.205,-0.199-0.26*(1-f),0.364)
            let amount=1-ease((u-1.15)/2.04)
            snacks.position.y = -0.031*(1-amount)
            snacks.scale=SCNVector3(0.9+0.10*amount,0.2+0.80*amount,0.9+0.10*amount)
        }
        ball.isHidden=action != .play
        if !ball.isHidden {
            let progress=bound((u-1.12)/1.16), jump=4*progress*(1-progress)
            var x:CGFloat
            if u<1.12 {x=0.57-0.489*(u/1.12)} else if u<2.28 {x=0.081+0.24*jump} else { x=0.081+0.55*(u-2.28) }
            let air:CGFloat
            if u<1.12 { let v=bound(u/0.86);air=0.10*4*v*(1-v) }
            else if u<2.28 {air=0.067*jump}
            else {let v=bound((u-2.28)/0.72);air=0.124*4*v*(1-v)}
            ball.position=SCNVector3(x,-0.227+air,0.36)
            ball.eulerAngles=SCNVector3(0.14,0.27,-x/0.057)
        }
        SCNTransaction.commit()
    }
    func props(){
        func light(_ type:SCNLight.LightType,_ intensity:CGFloat,_ pos:SCNVector3){
            let n=SCNNode();n.light=SCNLight();n.light!.type=type;n.light!.intensity=intensity
            n.position=pos;cat.sc.rootNode.addChildNode(n)
        }
        light(.ambient,440,SCNVector3Zero)
        light(.omni,660,SCNVector3(-0.57,1.03,1.34))
        func add(_ parent:SCNNode,_ g:SCNGeometry,_ rgb:Int,_ pos:SCNVector3=SCNVector3Zero)->SCNNode {
            let mat=SCNMaterial()
            mat.diffuse.contents=NSColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
            mat.lightingModel = .lambert;mat.isDoubleSided=true
            g.firstMaterial=mat
            let n=SCNNode(geometry:g);n.position=pos;parent.addChildNode(n);return n
        }
        let p=NSBezierPath()
        p.move(to:NSPoint(x:0,y:-0.031))
        p.curve(to:NSPoint(x:0,y:0.016),controlPoint1:NSPoint(x:-0.065,y:0.014),controlPoint2:NSPoint(x:-0.022,y:0.048))
        p.curve(to:NSPoint(x:0,y:-0.031),controlPoint1:NSPoint(x:0.022,y:0.048),controlPoint2:NSPoint(x:0.065,y:0.014));p.close()
        p.flatness=0.0003
        let heartShape=SCNShape(path:p,extrusionDepth:0.005);heartShape.chamferRadius=0.001
        _=add(heart,heartShape,0xff657a)
        bowl.eulerAngles.x=0.25
        _=add(bowl,SCNCone(topRadius:0.109,bottomRadius:0.083,height:0.068),0x559f9b)
        _=add(bowl,SCNTorus(ringRadius:0.107,pipeRadius:0.0085),0xf9ebc8,SCNVector3(0,0.034,0))
        _=add(bowl,SCNTorus(ringRadius:0.079,pipeRadius:0.006),0x396c72,SCNVector3(0,-0.033,0))
        _=add(bowl,SCNCylinder(radius:0.101,height:0.003),0x335d60,SCNVector3(0,0.034,0))
        bowl.addChildNode(snacks)
        for i in 0..<36 {
            let a=CGFloat(i)*2.4,r=0.088*sqrt(CGFloat(i)/36)
            let v=SCNVector3(cos(a)*r,0.047+0.018*(1-r/0.09),r*sin(a))
            let n=add(snacks,SCNSphere(radius:0.016),[0xc98241,0x934c25,0xdd9954][i%3],v)
            n.scale.y=0.72
        }
        _=add(ball,SCNSphere(radius:0.055),0xd96e38)
        for i in 0..<19{
            let n=add(ball,SCNTorus(ringRadius:0.055,pipeRadius:0.0027),[0xffac5c,0xe27a3a,0xf9914a][i%3])
            n.eulerAngles=SCNVector3(CGFloat(i/6)*0.88,0.5,CGFloat(i%6)*0.24+CGFloat(i/6)*0.36)
        }
        let size=NSSize(width:256,height:64)
        let image=NSImage(size:size,flipped:false){rect in
            NSGradient(starting:NSColor.black.withAlphaComponent(0.43),ending:NSColor.black.withAlphaComponent(0))!.draw(in:rect,relativeCenterPosition:.zero)
            return true
        }
        for (x,y,w,h) in [(0.01,-0.166,0.83,0.154),(-0.114,-0.25,0.235,0.063),(0.165,-0.224,0.38,0.08)] {
            let plane=SCNPlane(width:w,height:h)
            let m=SCNMaterial();m.lightingModel = .constant;m.diffuse.contents=image;m.writesToDepthBuffer=false;plane.firstMaterial=m
            let n=SCNNode(geometry:plane);n.position=SCNVector3(x,y,-0.52);n.renderingOrder = -5
            cat.sc.rootNode.addChildNode(n)
        }
    }
}
