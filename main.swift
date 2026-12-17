import Cocoa
import ImageIO

func fail(_ s:String) -> Never { FileHandle.standardError.write(Data((s+"\n").utf8)); exit(1) }
func check(_ ok:Bool,_ msg:String) { if !ok { fail(msg) } }
func png(_ image:CGImage,_ url:URL) throws {
    let b = NSBitmapImageRep(cgImage:image)
    try b.representation(using:.png,properties:[:])!.write(to:url)
}
// Trim and align each cell to the same baseline. Never stretch a pose.
func normalize(_ path:String,_ output:String) throws {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath:path) as CFURL,nil),
          let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
          let w = props[kCGImagePropertyPixelWidth] as? Int,
          let h = props[kCGImagePropertyPixelHeight] as? Int,
          (512...4096).contains(w), abs(h-w)<w/12,
          let image = CGImageSourceCreateImageAtIndex(source,0,nil) else { fail("请使用近正方形、512–4096 像素的透明动作图") }
    func context(_ x:Int,_ y:Int)->CGContext {
        CGContext(data:nil,width:x,height:y,bitsPerComponent:8,bytesPerRow:x*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
    let input=context(w,h), out=context(1024,1024)
    input.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
    let bytes=input.data!.assumingMemoryBound(to:UInt8.self)
    func opaque(_ x:Int,_ y:Int)->Bool { bytes[(y*w+x)*4+3]>90 }
    var boxes=[CGRect]()
    for row in 0..<4 {
        for col in 0..<4 {
            let x0=col*w/4,x1=(col+1)*w/4,y0=row*h/4,y1=(row+1)*h/4
            var l=x1,r=x0,t=y1,b=y0,count=0
            for y in y0..<y1 {
                for x in x0..<x1 where opaque(x,y) {
                    count += 1; l=min(x,l);r=max(x,r);t=min(y,t);b=max(y,b)
                }
            }
            check(count>w*h/1200 && count<w*h/19 && l>x0 && t>y0 && r<x1-1 && b<y1-1,"第\(row+1)行第\(col+1)格为空、背景不透明或角色碰边，请重新留白排版")
            boxes.append(CGRect(x:l-1,y:t-1,width:r-l+3,height:b-t+3))
        }
    }
    let factor=236 / boxes.map{max($0.width,$0.height)}.max()!
    out.interpolationQuality = .high
    for (i,box) in boxes.enumerated() {
        let width=box.width*factor,height=box.height*factor
        let dest=CGRect(x:CGFloat(i%4*256+128)-width/2,y:CGFloat((3-i/4)*256+8),width:width,height:height)
        out.draw(image.cropping(to:box)!,in:dest)
    }
    try png(out.makeImage()!,URL(fileURLWithPath:output))
}
let args=CommandLine.arguments
if args.count==4 && args[1]=="--normalize" {try normalize(args[2],args[3]);exit(0)}
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
let baseNames=["自动","待机","散步","工作","休息"]
func action(_ active:Bool,_ elapsed:Double)->Int {
    if active { return 2 }
    if elapsed>=300 { return 3 }
    return elapsed.truncatingRemainder(dividingBy:18)<5 ? 1 : 0
}
func desktop(_ preferred:NSScreen? = nil)->CGRect {
    guard let screen = preferred ?? NSScreen.main ?? NSScreen.screens.first else {
        fail("请在有可用显示器的 Mac 桌面会话中运行桌宠")
    }
    return screen.visibleFrame
}
final class PetView: NSImageView {
    private var dragOffset: NSPoint?
    var isDragging: Bool { dragOffset != nil }
    var onDragEnded: (() -> Void)?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let w = window else { return }
        let loc = NSEvent.mouseLocation
        dragOffset = NSPoint(x: loc.x - w.frame.origin.x, y: loc.y - w.frame.origin.y)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let w = window, let offset = dragOffset else { return }
        let loc = NSEvent.mouseLocation
        w.setFrameOrigin(NSPoint(x: loc.x - offset.x, y: loc.y - offset.y))
    }
    override func mouseUp(with event: NSEvent) {
        let wasDragging = dragOffset != nil
        dragOffset = nil
        if wasDragging { onDragEnded?() }
    }
}
final class Buddy {
    let window:NSPanel
    let view:PetView
    var frames=[NSImage]()
    var mirrored=[NSImage]()
    var direction:CGFloat
    init(_ url:URL,_ index:Int){
        guard let img=NSImage(contentsOf:url)?.cgImage(forProposedRect:nil,context:nil,hints:nil),img.width==1024,img.height==1024 else {fail("缺少动作图")}
        for i in 0..<16 {
            let frame=img.cropping(to:CGRect(x:i%4*256,y:i/4*256,width:256,height:256))!
            guard let ctx=CGContext(data:nil,width:256,height:256,bitsPerComponent:8,
                bytesPerRow:1024,space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {fail("无法创建镜像画布")}
            ctx.translateBy(x:256,y:0)
            ctx.scaleBy(x:-1,y:1)
            ctx.draw(frame,in:CGRect(x:0,y:0,width:256,height:256))
            guard let flipped=ctx.makeImage() else {fail("无法生成镜像帧")}
            mirrored.append(NSImage(cgImage:flipped,size:NSSize(width:128,height:128)))
            frames.append(NSImage(cgImage:frame,size:NSSize(width:128,height:128)))
        }
        direction=index==0 ? 1 : -1
        let screen=desktop()
        window=NSPanel(contentRect:NSRect(x:screen.midX-148+CGFloat(index*168),y:screen.minY+36,width:128,height:128),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        window.isOpaque=false;window.backgroundColor = .clear;window.hasShadow=false
        window.level = .floating;window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        window.isMovableByWindowBackground=false
        view=PetView(frame:NSRect(x:0,y:0,width:128,height:128));view.isEditable=false;window.contentView=view
    }
    func draw(_ row:Int,_ time:Double){
        let frame=Int(time*[1.5,6,5,1][row])%4
        if row==1 && !view.isDragging && NSEvent.pressedMouseButtons==0 {
            let bounds=desktop(window.screen)
            var p=window.frame.origin
            if p.x<=bounds.minX {direction=1}
            if p.x+128>=bounds.maxX {direction = -1}
            p.x=max(bounds.minX,min(bounds.maxX-128,p.x+direction*3))
            window.setFrameOrigin(p)
        }
        view.image=(direction < 0 ? mirrored : frames)[4*row+frame]
    }
}
final class KissScene {
    let window:NSPanel
    let view:PetView
    var frames=[NSImage]()
    init?(_ url:URL) {
        guard let img=NSImage(contentsOf:url)?.cgImage(forProposedRect:nil,context:nil,hints:nil),img.width==1024,img.height==512 else { return nil }
        for i in 0..<4 {
            let col=i%2, row=i/2
            guard let f=img.cropping(to:CGRect(x:col*512,y:row*256,width:512,height:256)) else { return nil }
            frames.append(NSImage(cgImage:f,size:NSSize(width:256,height:128)))
        }
        let screen=desktop()
        window=NSPanel(contentRect:NSRect(x:screen.midX-128,y:screen.minY+36,width:256,height:128),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        window.isOpaque=false;window.backgroundColor = .clear;window.hasShadow=false
        window.level = .floating;window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        window.isMovableByWindowBackground=false
        view=PetView(frame:NSRect(x:0,y:0,width:256,height:128));view.isEditable=false;window.contentView=view
    }
    func draw(_ elapsed:Double) {
        // Gentle expressive rhythm: 0 -> 1 -> 2 -> 2 -> 3 -> 0 (about 3.6s per sweet cycle)
        let seq=[0, 1, 2, 2, 3, 3]
        let idx=seq[Int(elapsed * 1.8) % seq.count]
        view.image=frames[idx]
    }
}
func agentRunning()->Bool {
    let task=Process(),pipe=Pipe()
    task.executableURL=URL(fileURLWithPath:"/bin/ps")
    task.arguments=["-A","-o","comm="];task.standardOutput=pipe
    do { try task.run() } catch {return false}
    let data=pipe.fileHandleForReading.readDataToEndOfFile();task.waitUntilExit()
    return String(decoding:data,as:UTF8.self).split(separator:"\n").contains{
        ["codex","claude"].contains(String($0).trimmingCharacters(in:.whitespaces).split(separator:"/").last.map(String.init) ?? "")
    }
}
final class Controller:NSObject {
    let status=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    let menu=NSMenu()
    var pets=[Buddy](), kiss:KissScene?
    // mode: 0=自动, 1=待机, 2=散步, 3=工作, 4=休息, 5=亲亲(手动持续)
    var mode=0, visible=0, active=false
    var last=ProcessInfo.processInfo.systemUptime
    var kissStart:Double = 0
    var timedKissUntil:Double = 0
    var kissCooldownUntil:Double = 0
    var isKissing:Bool {
        guard kiss != nil, pets.count == 2, visible == 0 else { return false }
        return mode == 5 || ProcessInfo.processInfo.systemUptime < timedKissUntil
    }
    func begin(){
        for i in 0..<2 {
            if let url=Bundle.main.url(forResource:"pet\(i)",withExtension:"png"){pets.append(Buddy(url,i))}
        }
        check(!pets.isEmpty,"没有可用角色")
        if pets.count == 2, let kurl=Bundle.main.url(forResource:"kiss",withExtension:"png") {
            kiss = KissScene(kurl)
        }
        for pet in pets {
            pet.view.onDragEnded = { [weak self] in self?.checkProximityKiss() }
        }
        status.button?.title="◉ 伴"
        status.menu=menu
        refresh()
        Timer.scheduledTimer(withTimeInterval:3,repeats:true){ _ in
            self.active = self.mode==0 && agentRunning()
            if self.active {self.last=ProcessInfo.processInfo.systemUptime}
        }
        Timer.scheduledTimer(withTimeInterval:1/15,repeats:true){ _ in
            let now=ProcessInfo.processInfo.systemUptime
            if self.timedKissUntil > 0 && now >= self.timedKissUntil {
                self.finishTimedKiss(now)
            }
            if self.isKissing, let k = self.kiss {
                k.draw(max(0, now - self.kissStart))
                return
            }
            let row=self.mode==0 ? action(self.active,now-self.last) : min(self.mode-1, 3)
            for pet in self.pets where pet.window.isVisible {pet.draw(row,now)}
        }
    }
    func checkProximityKiss() {
        guard kiss != nil, pets.count == 2, visible == 0, mode != 5 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= kissCooldownUntil else { return }
        let f0 = pets[0].window.frame, f1 = pets[1].window.frame
        let dx = abs(f0.midX - f1.midX), dy = abs(f0.midY - f1.midY)
        if dx < 100 && dy < 60 {
            startKissAt(midX: (f0.midX + f1.midX)/2, minY: (f0.minY + f1.minY)/2, timedDuration: 4.5)
        }
    }
    func startKissAt(midX: CGFloat, minY: CGFloat, timedDuration: Double?) {
        guard let k = kiss else { return }
        let now = ProcessInfo.processInfo.systemUptime
        kissStart = now
        if let dur = timedDuration { timedKissUntil = now + dur }
        let bounds = desktop(pets.first?.window.screen)
        let x = max(bounds.minX, min(bounds.maxX - 256, midX - 128))
        let y = max(bounds.minY, min(bounds.maxY - 128, minY))
        k.window.setFrameOrigin(NSPoint(x: x, y: y))
        k.draw(0)
        refresh()
    }
    func finishTimedKiss(_ now: Double) {
        timedKissUntil = 0
        kissCooldownUntil = now + 6.0
        if let k = kiss, pets.count == 2 {
            let kf = k.window.frame
            let bounds = desktop(k.window.screen)
            let leftX = max(bounds.minX, kf.midX - 134)
            let rightX = min(bounds.maxX - 128, kf.midX + 6)
            pets[0].window.setFrameOrigin(NSPoint(x: leftX, y: kf.minY))
            pets[1].window.setFrameOrigin(NSPoint(x: rightX, y: kf.minY))
            pets[0].direction = 1
            pets[1].direction = -1
        }
        refresh()
    }
    @objc func choose(_ item:NSMenuItem){
        if item.tag < 6 {
            let wasKissMode = (mode == 5)
            timedKissUntil = 0
            mode = item.tag
            last = ProcessInfo.processInfo.systemUptime
            if mode == 5 {
                visible = 0
                if pets.count == 2 {
                    let f0 = pets[0].window.frame, f1 = pets[1].window.frame
                    startKissAt(midX: (f0.midX + f1.midX)/2, minY: (f0.minY + f1.minY)/2, timedDuration: nil)
                    return
                }
            } else if wasKissMode, let k = kiss, pets.count == 2 {
                let kf = k.window.frame
                pets[0].window.setFrameOrigin(NSPoint(x: kf.midX - 134, y: kf.minY))
                pets[1].window.setFrameOrigin(NSPoint(x: kf.midX + 6, y: kf.minY))
            }
        } else {
            timedKissUntil = 0
            if mode == 5 { mode = 0 }
            visible = item.tag - 6
        }
        refresh()
    }
    func refresh(){
        let kissing = isKissing
        if let k = kiss {
            if kissing { k.window.orderFrontRegardless() } else { k.window.orderOut(nil) }
        }
        for (i,pet) in pets.enumerated(){
            if !kissing && (visible==0 || visible==i+1) {pet.window.orderFrontRegardless()} else {pet.window.orderOut(nil)}
        }
        menu.removeAllItems()
        let modeTitles = baseNames + (kiss != nil ? ["亲亲 💕"] : [])
        for (i,title) in modeTitles.enumerated(){
            let item=menu.addItem(withTitle:title,action:#selector(choose(_:)),keyEquivalent:"")
            item.target=self;item.tag=i;item.state=(i==mode) ? .on : .off
        }
        if pets.count==2 {
            menu.addItem(.separator())
            for (j,title) in ["双人同屏","只看主角","只看搭档"].enumerated() {
                let item=menu.addItem(withTitle:title,action:#selector(choose(_:)),keyEquivalent:"")
                item.target=self;item.tag=6+j;item.state=(j==visible) ? .on : .off
            }
        }
        menu.addItem(.separator())
        menu.addItem(withTitle:"退出桌宠",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
    }
}
let controller=Controller()
controller.begin()
if args.contains("--test") {
    check(action(true,500)==2 && action(false,300)==3 && action(false,1)==1 && action(false,8)==0,"状态错误")
    for i in 0..<5 {
        controller.choose(controller.menu.items.first{$0.tag==i && !$0.isSeparatorItem}!)
        for pet in controller.pets {
            check(pet.view.acceptsFirstMouse(for:nil),"拖拽首击未启用")
            check(pet.window.isVisible,"单双人显示错误")
            for sign:CGFloat in [-1,1] {
                for (row,fps) in [1.5,6,5,1].enumerated() {
                    for col in 0..<4 {
                        pet.direction=sign
                        pet.draw(row,(Double(col)+0.25)/fps)
                        let expected=(sign < 0 ? pet.mirrored : pet.frames)[4*row+col]
                        check(pet.view.image === expected && pet.view.frame == CGRect(x:0,y:0,width:128,height:128)
                            && (pet.view.layer?.affineTransform().isIdentity ?? true),"朝向或显示区域错误")
                    }
                }
            }
        }
    }
    if let k = controller.kiss {
        check(k.frames.count == 4, "亲亲帧数错误")
        controller.choose(controller.menu.items.first{$0.tag==5}!)
        check(controller.isKissing && k.window.isVisible && !controller.pets[0].window.isVisible && !controller.pets[1].window.isVisible, "亲亲模式显示错误")
        check(k.view.acceptsFirstMouse(for:nil), "亲亲窗口拖拽未启用")
        controller.choose(controller.menu.items.first{$0.tag==0}!)
        check(!controller.isKissing && !k.window.isVisible && controller.pets[0].window.isVisible && controller.pets[1].window.isVisible, "退出亲亲模式恢复错误")
    }
    print("PASS: \(controller.pets.count) pets, 16 frames each, drag + kiss(\(controller.kiss != nil ? "4 frames" : "off")) OK")
    exit(0)
}
app.run()
