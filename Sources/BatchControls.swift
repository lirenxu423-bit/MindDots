import SwiftUI
import AppKit

struct BatchToggle:View {
    @ObservedObject var model:Model
    var body:some View{
        HStack(spacing:6){
            if let undo=model.fileUndo {
                Button{model.undoFiles()}label:{Image(systemName:"arrow.uturn.backward")}.help("撤销"+undo.title+" · ⌘Z")
            }
            Button{if model.batch.active{model.finishSelection()}else{model.beginSelection()}}label:{
                Label(model.batch.active ? "完成":"多选",systemImage:model.batch.active ? "checkmark":"checklist")
            }.fixedSize().help("空白处拖动框选 · ⌘ 追加 · ⇧ 连选 · ⌘A 全选当前范围 · Esc 退出")
        }.disabled(model.editingFiles)
    }
}
struct SelectGroup:View {
    @ObservedObject var model:Model
    let files:[Entry]
    var body:some View{
        if model.batch.active {
            let all=files.allSatisfy(model.batch.has)
            Button{model.selectFiles(files,asGroup:true)}label:{
                Image(systemName:all ? "checkmark.square.fill":files.contains(where:model.batch.has) ? "minus.square":"square")
                    .foregroundStyle(Color.accentColor)
            }.buttonStyle(.plain).help(all ? "取消选择本组":"选择整组（含折叠项目）")
        }
    }
}
struct BatchToolbar:View {
    @ObservedObject var model:Model
    var body:some View{
        if model.batch.active {
            let files=model.batch.files
            HStack(spacing:11){
                Text("已选 \(files.count) 项").fontWeight(.semibold).foregroundStyle(Color.accentColor).fixedSize()
                if files.isEmpty {
                    Text("点选或框选文件，⇧ 连选").foregroundStyle(.secondary).lineLimit(1)
                }else{
                    Text(selectionSize(files)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength:2)
                Button("全选"){model.selectFiles(model.scopeFiles?(false) ?? [])}.help("选择当前范围，含折叠项 · ⌘A")
                if !files.isEmpty {
                    ViewThatFits(in:.horizontal){
                        HStack(spacing:9){
                            Button("拷贝"){model.copyFiles(files)}.help("拷贝所选文件 · ⌘C")
                            Button(files.allSatisfy{model.shelf.contains($0.path)} ? "取消收藏":"收藏"){model.starFiles(files)}
                            Button("标签"){model.tagPanel(files)}
                            Button("移动"){model.chooseBatchFolder(files)}
                            Menu("更多"){
                                Menu("分类"){ClassifyMenu(model:model,files:files)}
                                ExtraBatchActions(model:model,files:files)
                            }.fixedSize()
                        }.fixedSize()
                        Menu("编辑"){BatchActions(model:model,files:files,includeTrash:false)}.fixedSize()
                    }
                    Button{model.requestDiskChange(files)}label:{Label("删除",systemImage:"trash").foregroundStyle(.red)}
                        .help("移到废纸篓 · ⌘⌫")
                }
                Button("完成"){model.finishSelection()}.buttonStyle(.link).help("退出多选 · Esc")
            }.disabled(model.editingFiles).controlSize(.small).padding(.horizontal,17).frame(height:39)
            .background(Color.accentColor.opacity(0.07))
        }
    }
}
struct ClassifyMenu:View {
    let model:Model,files:[Entry]
    var body:some View{
        Button("恢复自动分类"){model.classifyFiles(files,as:nil)}
        ForEach(model.choices,id:\.self){name in
            Button(name){model.classifyFiles(files,as:name)}
        }
        Button("新建分类…"){
            if let name=model.inputName("指定分类，不移动文件","")?.trimmingCharacters(in:.whitespacesAndNewlines),!name.isEmpty,name.count<=24,!name.contains("/") {model.classifyFiles(files,as:name)}
        }
    }
}
struct ExtraBatchActions:View {
    let model:Model,files:[Entry]
    var body:some View{
        Button("复制路径"){model.copyFiles(files,paths:true)}
        if files.allSatisfy(\.isExternal){Button("从收录范围排除…"){model.hideExternal(files)}}
        if let r=model.searchEngine,files.allSatisfy({model.insights.byPath[$0.path] != nil && !$0.isExternal}){
            Button("预览并分析 \(files.count) 份"){
                if r.prefs.enabled {r.review(files.compactMap{model.insights.byPath[$0.path]})}
                else {r.pane = .settings}
            }.disabled(r.processing)
        }
    }
}
struct BatchActions:View {
    let model:Model,files:[Entry]
    var includeTrash=true
    var body:some View{
        Button("拷贝 \(files.count) 项"){model.copyFiles(files)}
        Button(files.allSatisfy{model.shelf.contains($0.path)} ? "取消收藏":"加入收藏"){model.starFiles(files)}
        Menu("指定分类"){ClassifyMenu(model:model,files:files)}
        Button("编辑标签…"){model.tagPanel(files)}
        Button("移动到…"){model.chooseBatchFolder(files)}
        ExtraBatchActions(model:model,files:files)
        if includeTrash {
            Divider()
            Button("将 \(files.count) 项移到废纸篓…",role:.destructive){model.requestDiskChange(files)}
        }
    }
}

// Track in document coordinates. SwiftUI recycles rows while scrolling and switching
// to the batch toolbar changes the layout, so commit the selection only on release.
struct SelectionCanvas:NSViewRepresentable {
    let model:Model
    func makeNSView(context:Context)->SelectionBox {SelectionBox()}
    func updateNSView(_ v:SelectionBox,context:Context){v.model=model}
    static func dismantleNSView(_ view:SelectionBox,coordinator:()){view.stop()}
}

struct MarqueeRows {
    var frames=[String:(Entry,NSRect)]()
    mutating func record(_ file:Entry,_ frame:NSRect) {
        // Keep distinct placements of a file that appears in multiple branches.
        let key="\(file.selectionID):\(frame.minX.rounded()):\(frame.minY.rounded())"
        frames[key]=(file,frame)
    }
    func selection(in area:NSRect,seed:FileSelection)->FileSelection {
        var next=seed
        let hits=frames.values.filter{$0.1.intersects(area)}.sorted{
            $0.1.minY == $1.1.minY ? $0.1.minX < $1.1.minX : $0.1.minY < $1.1.minY
        }
        next.set(hits.map{$0.0},adding:true)
        next.anchor=hits.first?.0.selectionID ?? seed.anchor
        return next
    }
}

final class SelectionBox:NSView {
    weak var model:Model?
    private var monitor:Any?
    private var timer:Timer?
    private weak var scroll:NSScrollView?
    private var start:NSPoint?
    private var pointer=NSPoint.zero
    private var physicalPress=false
    private var seed=FileSelection()
    private var rows=MarqueeRows()
    private var area:NSRect?
    private var highlights=[NSRect]()
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    private func reset(){
        timer?.invalidate();timer=nil
        scroll=nil;start=nil;area=nil;seed=FileSelection();rows=MarqueeRows()
        highlights=[];needsDisplay=true
    }
    func stop(){
        if let monitor {NSEvent.removeMonitor(monitor)}
        monitor=nil;reset()
    }
    override func viewDidMoveToWindow(){
        super.viewDidMoveToWindow()
        stop()
        if window != nil {
            monitor=NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.leftMouseDragged,.leftMouseUp,.keyDown]){[weak self] event in
                self?.trackEvent(event) == true ? nil:event
            }
        }
    }
    private func canTrack(_ model:Model)->Bool {
        window?.attachedSheet==nil && NSApp.modalWindow==nil && !isHiddenOrHasHiddenAncestor &&
        !model.editingFiles && model.searchEngine?.pane==nil && model.searchEngine?.board.inspectID==nil
    }
    private func trackEvent(_ event:NSEvent)->Bool {
        guard let model,event.window===window,canTrack(model) else{if start != nil {reset()};return false}
        if event.type == .keyDown {
            guard start != nil,event.keyCode==53 else{return false}
            reset();return true
        }
        pointer=convert(event.locationInWindow,from:nil)
        if event.type == .leftMouseDown {
            reset()
            guard bounds.intersection(visibleRect).contains(pointer),!event.modifierFlags.contains(.control) else{return false}
            for v in model.rowViews.allObjects where v.window===window && !v.isHiddenOrHasHiddenAncestor {
                let frame=convert(v.bounds.intersection(v.visibleRect),from:v).intersection(bounds)
                guard !frame.isEmpty else{continue}
                // A press on a file belongs to its click, buttons or native file drag.
                if frame.contains(pointer){return false}
                if scroll==nil {scroll=v.enclosingScrollView}
            }
            guard let scroll,let doc=scroll.documentView,
                  convert(scroll.contentView.bounds,from:scroll.contentView).contains(pointer) else{return false}
            if event.modifierFlags.contains(.command) {
                seed=model.batch
                if !seed.active,let single=model.singleEntry?(){seed.set([single])}
            }
            physicalPress=NSEvent.pressedMouseButtons & 1 != 0
            start=doc.convert(pointer,from:self)
        }else if let start,let doc=scroll?.documentView {
            let point=doc.convert(pointer,from:self)
            if area==nil && hypot(point.x-start.x,point.y-start.y)>4 {
                window?.makeFirstResponder(nil)
                let tick=Timer(timeInterval:1.0/40,repeats:true){[weak self] timer in
                    MainActor.assumeIsolated {
                        guard let self else{timer.invalidate();return}
                        self.autoScroll()
                    }
                }
                timer=tick;RunLoop.main.add(tick,forMode:.common)
            }
            if timer != nil {updateArea(doc)}
            if event.type == .leftMouseUp {
                defer{reset()}
                if let area {
                    let next=rows.selection(in:area,seed:seed)
                    if next.rows.isEmpty {model.finishSelection()}
                    else {model.setSelection(next)}
                }
            }
        }
        return false
    }
    private func updateArea(_ doc:NSView){
        guard let start,let model else{return}
        let p=doc.convert(pointer,from:self)
        let box=NSRect(x:min(start.x,p.x),y:min(start.y,p.y),width:max(1,abs(start.x-p.x)),height:max(1,abs(start.y-p.y)))
        area=box;highlights.removeAll(keepingCapacity:true)
        for v in model.rowViews.allObjects where v.window===window && !v.isHiddenOrHasHiddenAncestor && v.enclosingScrollView===scroll {
            guard let file=v.file,!v.bounds.intersection(v.visibleRect).isEmpty else{continue}
            let frame=doc.convert(v.bounds,from:v)
            rows.record(file,frame)
            if box.intersects(frame){highlights.append(convert(frame,from:doc))}
        }
        needsDisplay=true
    }
    private func autoScroll(){
        guard let model,canTrack(model),let scroll,let doc=scroll.documentView,
              !physicalPress || NSEvent.pressedMouseButtons & 1 != 0 else{reset();return}
        let clip=scroll.contentView
        let p=clip.convert(pointer,from:self)
        func speed(_ value:CGFloat,_ lo:CGFloat,_ hi:CGFloat)->CGFloat {
            if value<lo+24 {return max(-18,(value-lo-24)*0.65)}
            if value>hi-24 {return min(18,(value-hi+24)*0.65)}
            return 0
        }
        let r=clip.bounds
        let x=speed(p.x,r.minX,r.maxX),y=speed(p.y,r.minY,r.maxY)
        guard x != 0 || y != 0 else{return}
        let target=clip.constrainBoundsRect(r.offsetBy(dx:x,dy:y))
        if target.origin != r.origin {
            clip.scroll(to:target.origin)
            scroll.reflectScrolledClipView(clip)
        }
        updateArea(doc)
    }
    override func draw(_ dirtyRect:NSRect){
        guard let area,let doc=scroll?.documentView else{return}
        let rect=convert(area,from:doc).intersection(bounds)
        NSColor.controlAccentColor.withAlphaComponent(0.16).setFill()
        for row in highlights {NSBezierPath(roundedRect:row,xRadius:6,yRadius:6).fill()}
        NSColor.controlAccentColor.withAlphaComponent(0.10).setFill();rect.fill()
        NSColor.controlAccentColor.setStroke();NSBezierPath(rect:rect).stroke()
    }
}

struct SelectionMark:View {
    let selected:Bool
    var body:some View{
        Image(systemName:selected ? "checkmark.circle.fill":"circle")
            .foregroundStyle(selected ? Color.accentColor:Color.secondary.opacity(0.65))
            .frame(width:16)
    }
}
