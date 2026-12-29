import AppKit
import SceneKit
import UniformTypeIdentifiers
import AVFoundation

private func now()->CGFloat {CGFloat(ProcessInfo.processInfo.systemUptime)}
final class DesktopView:SCNView {
    weak var owner:PetApp?
    var anchor:NSPoint?, previous:NSPoint?, dragged=false
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func mouseDown(with e:NSEvent){
        if e.modifierFlags.contains(.control){rightMouseDown(with:e);return}
        anchor=NSEvent.mouseLocation;previous=window?.frame.origin;dragged=false
    }
    override func mouseDragged(with e:NSEvent){
        guard let a=anchor,let p=previous else{return}
        let q=NSEvent.mouseLocation
        if hypot(q.x-a.x,q.y-a.y)>3 {dragged=true}
        guard dragged else{return}
        if e.modifierFlags.contains(.option){
            owner?.turn((q.x-a.x)/205)
            anchor=q
        } else {
            window?.setFrameOrigin(NSPoint(x:p.x+q.x-a.x,y:p.y+q.y-a.y))
        }
    }
    override func mouseUp(with e:NSEvent){
        guard anchor != nil else{return}
        anchor=nil
        if dragged {owner?.fit();owner?.save();return}
        if owner?.overBall()==true {owner?.returnBall();return}
        owner?.interact()
    }
    override func scrollWheel(with e:NSEvent) {
        if e.momentumPhase != [] {return}
        let v=abs(e.scrollingDeltaX)>abs(e.scrollingDeltaY) ? e.scrollingDeltaX:e.scrollingDeltaY
        owner?.turn(v*(e.hasPreciseScrollingDeltas ? 0.003:0.035))
    }
    override func rightMouseDown(with e:NSEvent) {
        anchor=nil
        if let menu=owner?.makeMenu(){NSMenu.popUpContextMenu(menu,with:e,for:self)}
    }
}
private enum VoiceImport {
    static let maxSeconds = 30
    static func accepts(_ duration:TimeInterval)->Bool {
        duration > 0 && duration <= TimeInterval(maxSeconds)
    }
}

private enum VoiceMode:String,CaseIterable {
    case personal, recording, builtIn
    var label:String {
        switch self {
        case .personal:return "专属生成"
        case .recording:return "原声回放"
        case .builtIn:return "内置叫声"
        }
    }
}

final class PetApp:NSObject,NSApplicationDelegate,NSMenuDelegate {
    private let start=now()
    private var t:CGFloat {now()-start}
    var pet:Companion!
    private var panel:NSPanel!,view:DesktopView!,item:NSStatusItem!
    private var timer:Timer?,last:CGFloat = -2
    private let prefs=UserDefaults.standard
    private let testing=CommandLine.arguments.contains("--check")
    private var size:CGFloat=340,disabled=false,quiet=true,paused=false
    private var player:AVAudioPlayer?,soundURL:URL?,lastSound:CGFloat = -30
    private var synth:MeowSynth?
    private var voiceMode=VoiceMode.builtIn
    private var parked=false
    private var inMenu=false, tracking=false
    private var yaw:CGFloat=0
    private var hits=0
    private let resource=Bundle.main.resourceURL!
    private var portrait:PetPhoto?
    private var processing=false
    private var petName:String { prefs.string(forKey:"petName") ?? "" }
    private var photoFile:URL {audioFile.deletingLastPathComponent().appendingPathComponent("portrait.png")}
    private func showPhoto(_ photo:PetPhoto?) {
        portrait?.removeFromSuperview()
        portrait=photo
        view.scene = photo == nil ? pet.cat.sc:nil
        view.pointOfView = photo == nil ? pet.cat.cam:nil
        if let photo {
            photo.frame=view.bounds
            view.addSubview(photo)
        }
        view.setAccessibilityLabel(photo == nil ? "desktop pet，点击摸头，右键打开互动菜单":"desktop pet，点击互动，右键更换照片")
        view.needsDisplay=true
    }
    private func importPhoto(){
        guard !processing else{return}
        NSApp.activate(ignoringOtherApps:true)
        let picker=NSOpenPanel()
        picker.allowedContentTypes=[.jpeg,.png,.heic]
        picker.message="选择一张单只宠物的照片，或使用透明 PNG。仅在本机处理。"
        guard picker.runModal() == .OK,let url=picker.url else{return}
        processing=true
        item.button?.title="处理中…"
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result { try Portrait.extract(url) }
            DispatchQueue.main.async {
                self.processing=false
                self.item.button?.title=""
                NSApp.activate(ignoringOtherApps:true)
                do {
                    let data=try result.get()
                    guard let pet=PetPhoto(data,frame:NSRect(x:0,y:0,width:280,height:175)) else {throw CocoaError(.fileReadCorruptFile)}
                    let alert=NSAlert()
                    alert.messageText="使用这张宠物剪影？"
                    alert.informativeText="请检查边缘和背景。仅保存这张剪影，替换之前的照片副本。照片支持点击、拖动和叫声，移除后恢复内置 3D 互动。"
                    alert.accessoryView=pet
                    alert.addButton(withTitle:"使用照片")
                    alert.addButton(withTitle:"取消")
                    guard alert.runModal() == .alertFirstButtonReturn else{return}
                    try FileManager.default.createDirectory(at:self.photoFile.deletingLastPathComponent(),withIntermediateDirectories:true)
                    try data.write(to:self.photoFile,options:.atomic)
                    alert.accessoryView=nil
                    self.showPhoto(pet)
                    self.disabled=false
                    self.parked=false
                    self.panel.orderFrontRegardless()
                    self.save()
                } catch {
                    let alert=NSAlert(error:error)
                    alert.messageText="未能处理照片，请尝试透明 PNG"
                    alert.runModal()
                }
            }
        }
    }
    private var audioFile:URL {
        let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        return base.appendingPathComponent("MewLife/voice.audio")
    }
    func applicationDidFinishLaunching(_ n:Notification) {
        do {pet=try Companion(folder:resource)}
        catch {NSAlert(error:error).runModal();NSApp.terminate(nil);return}
        if !testing {
            size=bound(prefs.double(forKey:"size")==0 ? 340:prefs.double(forKey:"size"),225,520)
            quiet = !prefs.bool(forKey:"voice")
            disabled = prefs.bool(forKey:"pass")
        }
        if !testing && FileManager.default.fileExists(atPath:audioFile.path) {
            soundURL=audioFile
            do {
                synth=MeowSynth(try CatVoice(url:audioFile))
                voiceMode=VoiceMode(rawValue:prefs.string(forKey:"voiceMode") ?? "") ?? .personal
            } catch {
                NSLog("无法分析猫叫录音，保留原声模式。%@",error.localizedDescription)
                voiceMode=prefs.string(forKey:"voiceMode")==VoiceMode.builtIn.rawValue ? .builtIn:.recording
            }
        }
        let r=NSScreen.main!.visibleFrame
        let p=NSPoint(x:r.maxX-size-28,y:r.minY+9)
        panel=NSPanel(contentRect:NSRect(origin:p,size:NSSize(width:size,height:size*0.75)),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title="desktop pet";panel.level = .floating
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
        panel.hidesOnDeactivate=false;panel.isOpaque=false;panel.hasShadow=false;panel.backgroundColor = .clear
        panel.isReleasedWhenClosed=false;panel.ignoresMouseEvents=true
        view=DesktopView(frame:panel.contentView!.bounds,options:nil)
        view.scene=pet.cat.sc;view.pointOfView=pet.cat.cam;view.owner=self
        view.backgroundColor = .clear;view.wantsLayer=true
        view.layer?.isOpaque=false;view.layer?.backgroundColor=NSColor.clear.cgColor
        view.antialiasingMode = .multisampling2X;view.preferredFramesPerSecond=30
        view.rendersContinuously=false;view.isPlaying=false
        view.autoresizingMask=[.width,.height];view.allowsCameraControl=false
        view.setAccessibilityLabel("desktop pet，点击摸头，右键打开互动菜单")
        panel.contentView=view
        if !testing,let data=try? Data(contentsOf:photoFile){showPhoto(PetPhoto(data,frame:view.bounds))}
        if !testing, let p=prefs.string(forKey:"origin"){panel.setFrameOrigin(NSPointFromString(p))}
        fit()
        panel.orderFrontRegardless()
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"pawprint.fill",accessibilityDescription:"desktop pet")
        item.button?.toolTip="desktop pet · 互动与设置"
        let m=NSMenu();m.delegate=self;item.menu=m
        NotificationCenter.default.addObserver(self,selector:#selector(fit),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let clock=Timer(timeInterval:1.0/30,repeats:true){[weak self] _ in self?.step()}
        clock.tolerance=0.004
        RunLoop.main.add(clock,forMode:.common);timer=clock
        if !testing && !prefs.bool(forKey:"welcomed") {
            DispatchQueue.main.async {
                let alert=NSAlert()
                alert.messageText="欢迎使用 desktop pet"
                alert.informativeText="拖动宠物可以换位置，右键或点击菜单栏爪印可以取名、导入照片和叫声。内置猫咪可摸头、喂食和接球。照片形象支持点击和声音。所有资料仅保存在本机。"
                alert.addButton(withTitle:"开始使用")
                alert.addButton(withTitle:"导入宠物照片…")
                NSApp.activate(ignoringOtherApps:true)
                let choice=alert.runModal()
                self.prefs.set(true,forKey:"welcomed")
                if choice == .alertSecondButtonReturn {self.importPhoto()}
            }
        }
        if testing {DispatchQueue.main.asyncAfter(deadline:.now()+0.65){self.selfTest()}}
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        parked=false;panel.orderFrontRegardless();fit();return true
    }
    func applicationWillTerminate(_ notification:Notification){timer?.invalidate();save()}
    func save(){
        if testing{return}
        prefs.set(size,forKey:"size");prefs.set(NSStringFromPoint(panel.frame.origin),forKey:"origin")
        prefs.set(!quiet,forKey:"voice");prefs.set(disabled,forKey:"pass")
        prefs.set(voiceMode.rawValue,forKey:"voiceMode")
    }
    @objc func fit(){
        let p=panel.frame,center=NSPoint(x:p.midX,y:p.midY)
        guard let r=(NSScreen.screens.first{$0.frame.contains(center)} ?? panel.screen ?? NSScreen.main)?.visibleFrame else{return}
        panel.setFrameOrigin(NSPoint(x:bound(p.minX,r.minX,r.maxX-p.width),y:bound(p.minY,r.minY,r.maxY-p.height)))
    }
    func turn(_ delta:CGFloat){yaw=bound(yaw+delta,-0.46,0.4);last = -1}
    private func point()->NSPoint{
        let f=panel.frame,loc=NSEvent.mouseLocation,scale=0.718/f.height
        return NSPoint(x:(loc.x-f.midX)*scale,y:(loc.y-f.midY)*scale+0.008)
    }
    func overBall()->Bool{
        let p=point(),q=pet.ball.position
        return portrait == nil && !pet.ball.isHidden && hypot(q.x-p.x,q.y-p.y)<0.069
    }
    func returnBall(){
        let x=pet.ball.position.x
        let moment=bound((0.57-x)/0.489)*1.12
        hits+=1;pet.start(.play,t-moment)
    }
    // Project anatomical landmarks with the current head, limb and torso transforms.
    private func touch(at p:NSPoint)->Action? {
        func near(_ part:String,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat,_ w:CGFloat,_ h:CGFloat)->Bool {
            let v=pet.cat.parts[part]!.convertPosition(SCNVector3(x,y,z),to:nil)
            return hypot((p.x-v.x)/w,(p.y-v.y)/h)<1
        }
        if near("Head",0.011,0.007,0.131,0.030,0.021){return .nose}
        if near("Head",0.009,-0.039,0.093,0.056,0.029){return .chin}
        if near("Head",0,0.033,0.045,0.110,0.098){return .pet}
        if near("PawR",-0.066,-0.08,0.10,0.058,0.04) || near("PawL",0.026,-0.08,0.058,0.052,0.073) || near("PawL",0.063,-0.178,0.14,0.052,0.068){return .paw}
        if near("Tail",0.127,-0.134,0.206,0.052,0.067) || near("Tail",0.102,-0.112,0.135,0.046,0.055) || near("Tail",0.042,-0.181,0.304,0.086,0.054) || near("Tail",-0.027,-0.198,0.337,0.072,0.064){return .tail}
        return nil
    }
    private func isOpaque(at p:NSPoint)->Bool{
        if abs(p.x)>0.479 || abs(p.y-0.008)>0.359{return false}
        if overBall() || touch(at:p) != nil {return true}
        // Transformed collision volumes keep transparent corners free of mouse events.
        func near(_ name:String,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat,_ w:CGFloat,_ h:CGFloat)->Bool{
            let v=pet.cat.parts[name]!.convertPosition(SCNVector3(x,y,z),to:nil)
            let a=(p.x-v.x)/w,b=(p.y-v.y)/h
            return a*a+b*b<1
        }
        if near("Ruff",0,0.012,0.04,0.147,0.115) {return true}
        if near("EarL",0.015,0.051,0,0.027,0.054) || near("EarR",-0.015,0.051,0,0.027,0.054){return true}
        if near("Body",0.017,0.094,0,0.247,0.122) {return true}
        return !pet.bowl.isHidden && abs(p.x+0.205)<0.100 && abs(p.y+0.192)<0.061
    }
    private func step(){
        if parked || inMenu || !panel.isVisible{return}
        let p=point(),inside=portrait?.containsPet(view.convert(panel.mouseLocationOutsideOfEventStream,from:nil)) ?? isOpaque(at:p)
        let ignore=disabled || (!inside && view.anchor==nil)
        if ignore != panel.ignoresMouseEvents {panel.ignoresMouseEvents=ignore}
        if paused || portrait != nil{return}
        let close=hypot(p.x+0.21,p.y-0.058)<0.64
        let active=pet.action != .rest && pet.action != .nap || t-pet.started<1.6
        let interval:CGFloat=active || close ? 0.028 : (pet.action == .nap ? 0.17:0.085)
        if t-last<interval{return}
        let f=ease(min(1,(t-last)*4.1));last=t
        let nx:CGFloat=close ? bound((p.x+0.21)*2.8,-1,1):0
        let ny:CGFloat=close ? bound((p.y-0.069)*4.0,-1,1):0
        pet.look.x+=(nx-pet.look.x)*f;pet.look.y+=(ny-pet.look.y)*f
        pet.yaw+=(yaw-pet.yaw)*f
        pet.update(t);view.needsDisplay=true
    }
    private func makeSound(_ intent:Calling,mode:VoiceMode)throws -> AVAudioPlayer {
        switch mode {
        case .personal:
            guard let samples=synth?.synthesize(intent) else {throw CatVoice.Failure.noCalls}
            return try AVAudioPlayer(data:MeowSynth.wav(samples))
        case .recording:
            guard let url=soundURL else {throw CatVoice.Failure.invalidAudio}
            return try AVAudioPlayer(contentsOf:url)
        case .builtIn:
            return try AVAudioPlayer(contentsOf:resource.appendingPathComponent("Chirp.wav"))
        }
    }
    private func voice(_ intent:Calling = .pet,force:Bool=false,preview:Bool=false) {
        guard !testing && (preview || !quiet) else{return}
        let mode:VoiceMode=preview ? .personal:voiceMode
        let cooldown:CGFloat=mode == .personal ? 0.5:4
        guard preview || force || (t-lastSound>cooldown && player?.isPlaying != true) else{return}
        do{
            let sound=try makeSound(intent,mode:mode)
            sound.volume=0.37
            player?.stop()
            player=sound
            guard sound.play() else {throw CocoaError(.fileReadUnknown)}
            lastSound=t
        }catch{
            if !preview {quiet=true;save()}
            NSAlert(error:error).runModal()
        }
    }
    private func wake(){
        pet.start(.rest,t)
        if voiceMode == .personal {voice(.wake)}
    }
    func interact(){
        if let photo=portrait {
            voice()
            let heart=NSTextField(labelWithString:"♥")
            heart.font = .systemFont(ofSize:32)
            heart.textColor = .systemPink
            heart.sizeToFit()
            heart.frame.origin=NSPoint(x:photo.bounds.midX-13,y:photo.bounds.midY)
            photo.addSubview(heart)
            NSAnimationContext.runAnimationGroup({ context in
                context.duration=0.72
                heart.animator().setFrameOrigin(NSPoint(x:photo.bounds.midX-13,y:photo.bounds.midY+55))
                heart.animator().alphaValue=0
            },completionHandler:{heart.removeFromSuperview()})
            return
        }
        paused=false
        if pet.action == .nap {wake();return}
        let pos=point(), action=touch(at:pos) ?? .pet
        command(action.rawValue)
        if action == .paw {
            let right=pet.cat.parts["PawR"]!.convertPosition(SCNVector3(-0.066,-0.08,0.10),to:nil)
            pet.otherPaw=hypot(pos.x-right.x,pos.y-right.y)<0.066
        }
    }
    private func voiceMenus(_ menu:NSMenu){
        func item(_ title:String,_ key:String)->NSMenuItem{
            let option=NSMenuItem(title:title,action:#selector(chosen(_:)),keyEquivalent:"")
            option.target=self;option.representedObject=key
            return option
        }
        let modes=NSMenu()
        for m in VoiceMode.allCases {
            if m == .personal && synth == nil {continue}
            if m == .recording && soundURL == nil {continue}
            let option=item(m.label,"mode."+m.rawValue)
            if voiceMode==m {option.state = .on}
            modes.addItem(option)
        }
        let modeMenu=NSMenuItem(title:"叫声模式 · "+voiceMode.label,action:nil,keyEquivalent:"")
        modeMenu.submenu=modes;menu.addItem(modeMenu)
        if let synth=synth {
            let samples=NSMenu()
            let caption=NSMenuItem(title:"从 "+String(synth.profile.calls.count)+" 声猫叫中提取了特征",action:nil,keyEquivalent:"")
            samples.addItem(caption)
            samples.addItem(.separator())
            for intent in Calling.allCases {samples.addItem(item(intent.title,"preview."+intent.rawValue))}
            let root=NSMenuItem(title:"试听专属叫声",action:nil,keyEquivalent:"")
            root.image=NSImage(systemSymbolName:"speaker.wave.2",accessibilityDescription:nil)
            root.submenu=samples;menu.addItem(root)
        }
    }
    func menuNeedsUpdate(_ menu:NSMenu){populate(menu)}
    func menuWillOpen(_ menu:NSMenu){inMenu=true}
    func menuDidClose(_ menu:NSMenu){inMenu=false}
    func makeMenu()->NSMenu{let m=NSMenu();populate(m);return m}
    private func populate(_ m:NSMenu){
        m.removeAllItems()
        func add(_ key:String,_ title:String,_ icon:String?=nil,_ mark:Bool=false){
            let a=NSMenuItem(title:title,action:#selector(chosen(_:)),keyEquivalent:"");a.representedObject=key;a.target=self
            if let icon=icon{a.image=NSImage(systemSymbolName:icon,accessibilityDescription:nil)}
            if mark {a.state = .on};m.addItem(a)
        }
        let label=NSMenuItem(title:"desktop pet",action:nil,keyEquivalent:"");m.addItem(label)
        add("name",petName.isEmpty ? "给宠物取名…" : "宠物名字 · "+petName,"pencil")
        if !processing {add("photo",portrait == nil ? "导入宠物照片…" : "更换宠物照片…","photo")}
        if portrait != nil {add("removePhoto","移除照片并恢复 3D 猫咪…")}
        m.addItem(.separator())
        if parked {add("toggle","显示宠物","eye")}else if portrait != nil {
            add("greet","打个招呼","heart")
            add("toggle","暂时隐藏","eye.slash")
        }else{
            add("pet","摸摸头","hand.raised.fill");add("eat","喂一碗猫粮","fish.fill");add("play","玩毛线球","tennisball.fill")
            let gestures=NSMenu()
            for (key,title) in [("chin","挠下巴"),("nose","碰鼻尖"),("tail","逗尾巴"),("paw","击个掌"),("stretch","伸懒腰")] {
                let entry=NSMenuItem(title:title,action:#selector(chosen(_:)),keyEquivalent:"")
                entry.target=self;entry.representedObject=key;gestures.addItem(entry)
            }
            let more=NSMenuItem(title:"更多互动",action:nil,keyEquivalent:"")
            more.submenu=gestures;m.addItem(more)
            add("nap",pet.action == .nap ? "叫醒它":"睡个小觉",pet.action == .nap ? "sun.max.fill":"moon.zzz.fill")
            m.addItem(.separator())
            add("pause",paused ? "继续动画":"暂停动画",paused ? "play.fill":"pause.fill")
            add("toggle","暂时隐藏","eye.slash")
        }
        m.addItem(.separator())
        add("pass","鼠标穿透",nil,disabled)
        add("voice","开启叫声",nil,!quiet)
        voiceMenus(m)
        add("import","选择自己的猫叫录音（最长 \(VoiceImport.maxSeconds) 秒）…","waveform")
        if soundURL != nil {add("resetAudio","移除导入的录音…")}
        m.addItem(.separator())
        for (value,title) in [(235,"小"),(340,"标准"),(475,"大")]{add(String(value),title,nil,Int(size)==value)}
        add("reset","回到右下角","arrow.counterclockwise")
        m.addItem(.separator());add("help","使用说明","questionmark.circle");add("quit","退出 desktop pet","power")
    }
    @objc private func chosen(_ sender:NSMenuItem){
        guard let key=sender.representedObject as? String else{return}
        command(key)
    }
    func command(_ key:String){
        if key.hasPrefix("preview."),let intent=Calling(rawValue:String(key.dropFirst(8))) {
            voice(intent,preview:true)
            return
        }
        if key.hasPrefix("mode."),let mode=VoiceMode(rawValue:String(key.dropFirst(5))) {
            guard mode != .personal || synth != nil, mode != .recording || soundURL != nil else{return}
            player?.stop();voiceMode=mode;save()
            return
        }
        if let a=Action(rawValue:key),[Action.chin,.nose,.tail,.paw,.stretch].contains(a) {
            paused=false;pet.otherPaw=false;pet.start(a,t)
            if a != .stretch {voice(a == .chin ? .wake:.play)}
            return
        }
        if ["pet","eat","play","nap"].contains(key){paused=false}
        switch key{
        case "name":
            NSApp.activate(ignoringOtherApps:true)
            let alert=NSAlert()
            alert.messageText="给宠物取名"
            alert.informativeText="最多 20 个字符，留空可清除名字。"
            let field=NSTextField(string:petName)
            field.frame.size=NSSize(width:260,height:26)
            alert.accessoryView=field
            alert.window.initialFirstResponder=field
            alert.addButton(withTitle:"保存")
            alert.addButton(withTitle:"取消")
            if alert.runModal() == .alertFirstButtonReturn {
                prefs.set(String(field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).prefix(20)),forKey:"petName")
            }
        case "photo":importPhoto()
        case "greet":interact()
        case "removePhoto":
            let alert=NSAlert()
            alert.messageText="移除本机保存的剪影？"
            alert.informativeText="原始照片、名字和声音会保留。"
            alert.addButton(withTitle:"取消")
            alert.addButton(withTitle:"移除")
            if alert.runModal() == .alertSecondButtonReturn {
                do {
                    try FileManager.default.removeItem(at:photoFile)
                    paused=false
                    pet.start(.rest,t)
                    showPhoto(nil)
                } catch {NSAlert(error:error).runModal()}
            }
        case "pet":pet.start(.pet,t);voice()
        case "eat":pet.start(.food,t);voice(.food)
        case "play":pet.start(.play,t);hits=0;if voiceMode == .personal {voice(.play)}
        case "nap":if pet.action == .nap {wake()}else{pet.start(.nap,t)}
        case "pause":paused.toggle()
        case "toggle":
            parked.toggle()
            if parked{panel.orderOut(nil);player?.stop()}else{panel.orderFrontRegardless();fit()}
        case "voice":quiet.toggle();if quiet{player?.stop()}else{voice(force:true)}
        case "pass":disabled.toggle();panel.ignoresMouseEvents=disabled
        case "reset":
            let r=NSScreen.main!.visibleFrame
            yaw=0;pet.yaw=0;pet.look = .zero;paused=false;parked=false
            panel.setFrameOrigin(NSPoint(x:r.maxX-size-28,y:r.minY+9));panel.orderFrontRegardless()
        case "import":
            let a=NSOpenPanel();a.allowedContentTypes=[.audio];a.canChooseDirectories=false;a.allowsMultipleSelection=false
            a.message="选择一段 \(VoiceImport.maxSeconds) 秒以内的纯猫叫。多声之间留一点停顿。音频只在本机保存和分析，导入后会试听一声。"
            NSApp.activate(ignoringOtherApps:true)
            guard a.runModal() == .OK,let url=a.url else{return}
            do{
                let audio=try AVAudioPlayer(contentsOf:url)
                guard VoiceImport.accepts(audio.duration) else{let x=NSAlert();x.messageText="请选一段 \(VoiceImport.maxSeconds) 秒以内的录音";x.runModal();return}
                var imported:MeowSynth?
                do {imported=MeowSynth(try CatVoice(url:url))}
                catch {
                    let notice=NSAlert()
                    notice.messageText="这段录音暂时无法生成专属叫声"
                    notice.informativeText=error.localizedDescription+" 也可以只保留原声回放。"
                    notice.addButton(withTitle:"取消")
                    notice.addButton(withTitle:"仅导入原声")
                    guard notice.runModal() == .alertSecondButtonReturn else{return}
                }
                try FileManager.default.createDirectory(at:audioFile.deletingLastPathComponent(),withIntermediateDirectories:true)
                try Data(contentsOf:url).write(to:audioFile,options:.atomic)
                synth=imported;voiceMode=imported == nil ? .recording:.personal
                soundURL=audioFile;quiet=false;voice(force:true)
            }catch{NSAlert(error:error).runModal()}
        case "resetAudio":
            let notice=NSAlert()
            notice.messageText="移除这只猫的录音和专属叫声？"
            notice.informativeText="只移除应用保存的副本，原文件保留。若想暂时换一种声音，请使用「叫声模式」。"
            notice.addButton(withTitle:"取消")
            notice.addButton(withTitle:"移除")
            guard notice.runModal() == .alertSecondButtonReturn else{return}
            do {
                try FileManager.default.removeItem(at:audioFile)
                player?.stop();soundURL=nil;synth=nil;voiceMode = .builtIn
            }catch{NSAlert(error:error).runModal()}
        case "help":
            let x=NSAlert();x.messageText="desktop pet · 使用说明"
            x.informativeText="照片形象可点击、拖动和发声。移除照片后恢复内置 3D 猫咪。\n\n内置猫咪可以试试点额头、鼻尖、下巴、前爪或尾巴，右键「更多互动」还能伸懒腰。拖动可以换位置。滚动或按住 ⌥ 拖动，可转动视角。\n\n右键选择喂食、玩球或打盹。点击滚动中的毛线球，可以把球传回去。\n\n菜单栏的爪印可以找回猫咪、关闭鼠标穿透或退出。声音默认关闭，可导入最长 \(VoiceImport.maxSeconds) 秒的纯猫叫。\n\n在「叫声模式」选择「专属生成」，每次发声都会在本机重新合成。「试听专属叫声」可以单独试听四种情境，静音时也能主动试听。"
            NSApp.activate(ignoringOtherApps:true);x.runModal()
        case "quit":NSApp.terminate(nil)
        default:
            if let v=Int(key){
                let center=panel.frame
                size=CGFloat(v)
                panel.setFrame(NSRect(x:center.midX-size/2,y:center.midY-size*0.375,width:size,height:size*0.75),display:true);fit()
            }
        }
        save()
    }
    func selfTest(){
        func verify(_ ok:Bool,_ msg:String){if !ok{print("FAIL "+msg);exit(2)};print("PASS "+msg)}
        verify(panel.isVisible && !panel.isOpaque && !panel.hasShadow && view.scene != nil,"transparent window")
        verify(isOpaque(at:NSPoint(x:-0.22,y:0.07)) && !isOpaque(at:NSPoint(x:0.41,y:0.30)),"collision and pass-through bounds")
        let image=view.snapshot()
        if let data=image.tiffRepresentation,let rep=NSBitmapImageRep(data:data){
            let out=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("desktop-test.png")
            try? rep.representation(using:.png,properties:[:])?.write(to:out)
            verify((rep.colorAt(x:3,y:3)?.alphaComponent ?? 1)<0.02,"transparent corner")
        }
        verify((try? AVAudioPlayer(contentsOf:resource.appendingPathComponent("Chirp.wav"))) != nil,"audio decode")
        verify(VoiceImport.accepts(15) && VoiceImport.accepts(30),"voice accepts 15 and 30 seconds")
        verify(!VoiceImport.accepts(0) && !VoiceImport.accepts(30.01),"voice rejects empty or over 30 seconds")
        verify(makeMenu().items.count>12,"context menu")
        if let path=ProcessInfo.processInfo.environment["PET_TEST_IMAGE"] {
            guard let data=try? Portrait.extract(URL(fileURLWithPath:path)),let photo=PetPhoto(data,frame:view.bounds) else{print("FAIL photo");exit(2)}
            showPhoto(photo)
            verify(view.scene == nil && makeMenu().items.contains{$0.title=="打个招呼"},"photo mode")
            verify(photo.containsPet(NSPoint(x:view.bounds.midX,y:view.bounds.midY)) && !photo.containsPet(.zero),"photo alpha")
            interact()
            showPhoto(nil)
            verify(view.scene != nil && portrait == nil,"restore 3D")
        }
        if let original=synth {
            let count=original.profile.calls.count
            verify(count>0,"personal voice profile ("+String(count)+" calls)")
            let saved=voiceMode
            command("mode.personal")
            verify(voiceMode == .personal && makeMenu().items.contains{$0.title=="试听专属叫声"},"personal voice menu")
            var samples=Set<Data>()
            for intent in Calling.allCases {
                for _ in 0..<2 {
                    let p=try? makeSound(intent,mode:.personal)
                    if let sound=p,let wav=sound.data,sound.duration<2.3 && sound.duration>0.30 {samples.insert(wav)}
                }
            }
            verify(samples.count==8,"eight different decodable calls")
            command("mode.recording")
            verify(voiceMode == .recording && (try? makeSound(.pet,mode:.recording)) != nil,"original recording retained")
            command("mode.builtIn")
            verify(voiceMode == .builtIn && synth != nil,"switching modes keeps profile")
            voiceMode=saved
        }
        for angle:CGFloat in [-0.46,0,0.40] {
            pet.yaw=angle;pet.start(.rest,0);pet.update(0.5)
            for (name,offset,a) in [("Head",SCNVector3(0.011,0.007,0.131),Action.nose),("Head",SCNVector3(0.009,-0.039,0.093),.chin),("Head",SCNVector3(0,0.09,0.08),.pet),("PawR",SCNVector3(-0.066,-0.08,0.10),.paw),("Tail",SCNVector3(-0.027,-0.198,0.337),.tail),("PawL",SCNVector3(0.063,-0.178,0.14),.paw)] {
                let v=pet.cat.parts[name]!.convertPosition(offset,to:nil)
                verify(touch(at:NSPoint(x:v.x,y:v.y))==a,"touch "+a.rawValue+" "+String(describing:angle))
            }
        }
        pet.yaw=0
        for a in [Action.chin,.nose,.tail,.paw,.stretch] {
            command(a.rawValue);pet.update(pet.started+0.45);verify(pet.action==a,a.rawValue)
            pet.update(pet.started+a.duration+0.1);verify(pet.action == .rest,"return to idle")
        }
        for (key,act) in [("pet",Action.pet),("eat",.food),("play",.play),("nap",.nap)]{
            command(key);pet.update(t+1.12);verify(pet.action==act,key)
        }
        interact();verify(pet.action == .rest,"wake")
        command("475");verify(panel.frame.width==475,"resize")
        command("pass");verify(panel.ignoresMouseEvents,"pass through")
        command("toggle");verify(!panel.isVisible,"hide")
        command("toggle");verify(panel.isVisible,"restore")
        NSApp.terminate(nil)
    }
}
@main struct Launch {
    static func main(){
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate=PetApp();app.delegate=delegate
        withExtendedLifetime(delegate){app.run()}
    }
}
