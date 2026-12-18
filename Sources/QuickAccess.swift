import AppKit
import SwiftUI
import QuickLookUI

struct SaveMenu:View {
    @ObservedObject var model:Model
    let entry:Entry
    var body:some View {
        if entry.type=="dir" {
            let on=model.focus.contains(entry.path)
            Button(on ? "取消核心关注":"固定到核心关注"){model.setPinned(entry.path,!on)}
        }
        Button(model.shelf.contains(entry.path) ? "取消收藏":"加入收藏"){model.mark(entry)}
        Button(model.shelf.pinned(entry.path) ? "取消置顶":"置顶到收藏"){model.mark(entry,pin:true)}
    }
}

struct ShelfPanel:View {
    @ObservedObject var model:Model
    let recent:Bool
    var items:[SavedItem] {recent ? model.shelf.recent:model.shelf.stars}
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Label(recent ? "最近访问":"我的收藏",systemImage:recent ? "clock":"star.fill")
                    .font(.headline)
                Spacer()
                if recent && !items.isEmpty {
                    Button("清空记录"){model.shelf.recent=[]}.buttonStyle(.borderless)
                } else {
                    Text("\(items.count) 项").foregroundStyle(.secondary)
                }
            }.padding(16)
            Divider()
            if items.isEmpty {
                ContentUnavailableView(recent ? "还没有访问记录":"还没有收藏",systemImage:recent ? "clock":"star",
                    description:Text(recent ? "这里保留在MindMyFiles中访问的最近 30 项。":"右键点文件或文件夹，选择「加入收藏」或「置顶到收藏」。"))
                    .frame(maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing:1) {
                        ForEach(items) {item in
                            let e=model.catalog.lookup[item.path]
                            HStack(spacing:8) {
                                Button {if let e {model.openSaved?(e)}} label:{
                                    HStack(spacing:10) {
                                        Image(systemName:e==nil ? "exclamationmark.triangle":e?.type=="dir" ? "folder.fill":"doc.text")
                                            .font(.system(size:17)).foregroundStyle(e==nil ? Color.orange:Color.accentColor).frame(width:22)
                                        VStack(alignment:.leading,spacing:3){
                                            Text(e?.type=="dir" ? display(e!.name):e?.name ?? (item.path as NSString).lastPathComponent)
                                                .lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                                            Text(e==nil ? "暂时找不到原文件":(e!.parent.split(separator:"/").map{display(String($0))}.joined(separator:" › ")))
                                                .lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer(minLength:2)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain).disabled(e==nil).help(item.path)
                                if recent {
                                    Text(item.seen.formatted(.relative(presentation:.numeric))).font(.caption).foregroundStyle(.secondary)
                                } else if let e {
                                    Button{model.mark(e,pin:true)} label:{
                                        Image(systemName:item.pinned ? "pin.fill":"pin")
                                            .foregroundStyle(item.pinned ? Color.accentColor:Color.secondary)
                                    }.buttonStyle(.borderless).help(item.pinned ? "取消置顶":"置顶")
                                }
                                Button {
                                    if recent {model.shelf.recent.removeAll{$0.path==item.path}}
                                    else {model.shelf.remove(item.path)}
                                } label:{Image(systemName:"xmark.circle").foregroundStyle(.secondary)}
                                .buttonStyle(.borderless).help(recent ? "移除此条记录":"取消收藏")
                            }.padding(.horizontal,10).frame(height:49)
                            .contextMenu {
                                if let e {
                                    if e.previewable {Button("快速查看"){model.preview?(e)}}
                                    SaveMenu(model:model,entry:e)
                                    Button("在访达中显示"){model.act(e,reveal:true)}
                                }
                            }
                            Divider().padding(.leading,43)
                        }
                    }.padding(.horizontal,6)
                }
            }
        }.frame(width:416,height:368)
    }
}
extension Entry {
    var previewable:Bool {type != "dir" && type != "alias"}
}
@MainActor final class FilePreview:NSObject,NSWindowDelegate {
    var panel:NSPanel?
    var quick:QLPreviewView?
    var current:URL?
    func show(_ url:URL,parent:NSWindow){
        if current==url && panel?.isVisible==true {close();return}
        if panel==nil {
            let area=parent.screen?.visibleFrame ?? parent.frame
            let rect=NSRect(x:0,y:0,width:min(960,area.width*0.8),height:min(690,area.height*0.8))
            let win=NSPanel(contentRect:rect,styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
            win.isReleasedWhenClosed=false;win.delegate=self;win.hidesOnDeactivate = !testing
            win.minSize=NSSize(width:420,height:280)
            win.setFrameOrigin(NSPoint(x:area.midX-win.frame.width/2,y:area.midY-win.frame.height/2))
            let q=QLPreviewView(frame:rect,style:.normal)!
            q.autostarts=false
            win.contentView=q;quick=q;panel=win
        }
        current=url
        panel?.title=url.lastPathComponent
        quick?.previewItem=url as NSURL
        panel?.makeKeyAndOrderFront(nil)
    }
    func close(){panel?.close()}
    func windowWillClose(_ notification:Notification){current=nil;quick=nil;panel=nil}
}

extension Controller {
    func configureTools(){
        model.preview={ [weak self] entry in self?.showPreview(entry) }
        model.openSaved={ [weak self] e in
            guard let self else{return}
            self.popover.performClose(nil)
            guard e.type=="dir" else{self.model.act(e);return}
            self.showColumns()
            self.model.navigate(e)
        }
        keyMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] event in
            guard let self else{return event}
            return self.handleKey(event) ? nil:event
        }
        if !testing || fixture != nil {
            model.sourcesChanged={ [weak self] in
                guard let self else{return}
                self.model.watching=self.watcher.start(self.model.watchURLs)
            }
            model.sourcesChanged?()
            if !model.watching || !testing {
                fallbackTimer=Timer.scheduledTimer(withTimeInterval:model.watching ? 300:15,repeats:true){[weak self] _ in
                    DispatchQueue.main.async {self?.model.refresh()}
                }
            }
        }
    }
    func handleKey(_ event:NSEvent)->Bool{
        let mods=event.modifierFlags.intersection([.command,.option,.control,.shift])
        if mods.contains(.command) {
            guard event.window===window,window.attachedSheet==nil,NSApp.modalWindow==nil,!popover.isShown,
                  !(window.firstResponder is NSTextView),relation.pane==nil,previewer.panel?.isVisible != true else{return false}
            let target:Entry?
            if browsing {
                let inspected=relation.graphMode ? relation.board.inspectID:nil
                let fallback=relation.graphMode ? relation.board.pick?.id:relation.listPick
                target=relation.searchableFiles.first{d in
                    if let inspected,!relation.recommend{return d.id==inspected}
                    if let hover=model.hoveredFile{return d.e.path==hover}
                    return fallback==d.id && !relation.recommend
                }?.e
            }else{
                let path=model.hoveredFile ?? model.highlight
                target=path.flatMap{model.catalog.lookup[$0]}
            }
            guard let entry=target,entry.previewable,model.validURL(entry) != nil else{return false}
            if mods == [.command,.option],event.keyCode==8 {model.copyLocation(entry);return true}
            guard mods == .command else{return false}
            switch event.keyCode{
            case 8:model.copyFile(entry)
            case 15:model.act(entry,reveal:true)
            case 31:model.act(entry)
            case 51:
                guard LibraryDisk.allowed(entry.path),!entry.isExternal,!event.isARepeat else{return false}
                model.trashOriginal(entry)
            default:return false
            }
            return true
        }
        guard mods.isEmpty else{return false}
        if previewer.panel?.isVisible==true && (event.keyCode==49 || event.keyCode==53) {
            if !event.isARepeat {previewer.close()}
            return true
        }
        if event.keyCode==53,event.window===window,browsing,relation.graphMode,
           relation.pane==nil,!popover.isShown,window.attachedSheet==nil,NSApp.modalWindow==nil {
            if relation.board.inspectID != nil {relation.board.inspectID=nil;return true}
            if relation.board.pick != nil {relation.board.pick=nil;return true}
        }
        guard event.window===window,event.keyCode==49,!(window.firstResponder is NSTextView),!popover.isShown else{return false}
        if browsing {
            if relation.rule.asking && relation.recommend {
                guard let d=relation.searchableFiles.first(where:{$0.e.path==model.hoveredFile}) else{return false}
                if !event.isARepeat {showPreview(d.e)}
                return true
            }
            let picked=relation.board.inspectID
            let graphFile=relation.searchableFiles.first{picked != nil ? $0.id==picked:(model.hoveredFile != nil ? $0.e.path==model.hoveredFile:$0.id==relation.board.pick?.id)} ?? relation.network().1
            guard relation.pane==nil,let d=(relation.graphMode ? graphFile:(relation.searchableFiles.first{$0.e.path==model.hoveredFile} ?? relation.current)) else{return false}
            if !event.isARepeat {showPreview(d.e)}
            return true
        }
        let path=model.hoveredFile ?? model.highlight
        guard let path,let entry=model.catalog.lookup[path],entry.previewable else{return false}
        if !event.isARepeat {showPreview(entry)}
        return true
    }
    func showPreview(_ e:Entry) {
        popover.performClose(nil)
        guard e.previewable,let url=model.validURL(e) else{model.refresh();return}
        previewer.show(url,parent:window)
        model.visit(e)
    }
    @objc func favorites(_ sender:Any?){showShelf(false)}
    @objc func recents(_ sender:Any?){showShelf(true)}
    func showShelf(_ recent:Bool){
        if popover.isShown {
            popover.performClose(nil)
            if shelfRecent==recent {return}
        }
        shelfRecent=recent
        let target=recent ? recentButton:starButton
        let anchor:NSView=target.window==nil ? mode:target
        popover.behavior = .transient
        popover.animates=false
        popover.contentViewController=NSHostingController(rootView:ShelfPanel(model:model,recent:recent))
        popover.contentSize=NSSize(width:416,height:368)
        popover.show(relativeTo:anchor.bounds,of:anchor,preferredEdge:.minY)
    }
}
