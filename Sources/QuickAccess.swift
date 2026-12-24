import AppKit
import SwiftUI
import QuickLookUI

struct SaveMenu:View {
    @ObservedObject var model:Model
    let entry:Entry
    var body:some View {
        Button(model.shelf.contains(entry.path) ? "取消收藏":"加入收藏"){model.mark(entry)}
        if entry.type != "dir" {
            Button(model.sidebarAction(entry)){model.toggleSidebarFile(entry)}
        }
        Button(model.shelf.pinned(entry.path) ? "取消置顶":"置顶到收藏"){model.mark(entry,pin:true)}
    }
}

struct ShelfPanel:View {
    @ObservedObject var model:Model
    let recent:Bool
    @ObservedObject var relation:Relations
    let selected:[Entry]
    let input:String
    var body:some View {
        let rows=recent ? model.shelf.recent.map{Favorite.item($0,model.catalog.lookup[$0.path])}:model.recentFavoriteFiles
        VStack(spacing:0) {
            HStack {
                Label(recent ? "最近访问":"最近收藏的文件",systemImage:recent ? "clock":"star.fill").font(.headline)
                Spacer()
                if recent && !rows.isEmpty {
                    Button("清空记录"){model.shelf.recent=[]}.buttonStyle(.borderless)
                } else if !recent {
                    Button("查看全部收藏 ›"){model.closeShelf?();model.chooseMenu(NavKey.favorites)}.buttonStyle(.link)
                }
            }.padding(16)
            Divider()
            if !recent {
                FavoriteActions(model:model,relation:relation,selected:selected,input:input)
            }
            if rows.isEmpty {
                ContentUnavailableView(recent ? "还没有访问记录":"还没有可打开的收藏文件",systemImage:recent ? "clock":"star",
                    description:Text(recent ? "这里保留在MindDots中访问的最近 30 项。":"点击文件旁的星标即可加入收藏。主题和文件夹可在「我的收藏」中查看。"))
                    .frame(maxHeight:.infinity)
            } else {
                List {
                    ForEach(rows){row in line(row)}
                }.listStyle(.plain).scrollContentBackground(.hidden).modifier(TransientScrollIndicator())
            }
        }.frame(width:416,height:368)
    }

    private func line(_ row:Favorite)->some View {
        HStack(spacing:8) {
            Button{
                if recent,case .item(_,let e?)=row.target {model.openSaved?(e)}
                else {model.openFavorite(row)}
            }label:{
                HStack(spacing:10) {
                    FavoriteIcon(row:row)
                    VStack(alignment:.leading,spacing:3){
                        Text(row.title).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                        Text(row.subtitle).lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(row.unavailable).help(row.subtitle)
            if recent,case .item(let item,_)=row.target {
                Text(item.seen.formatted(.relative(presentation:.numeric))).font(.caption).foregroundStyle(.secondary)
            }else{
                Button{model.pinFavorite(row)} label:{
                    Image(systemName:row.pinned ? "pin.fill":"pin").foregroundStyle(row.pinned ? Color.accentColor:Color.secondary)
                }.buttonStyle(.borderless).help(row.pinned ? "取消置顶":"置顶")
            }
            Button{
                if recent,case .item(let item,_)=row.target {model.shelf.recent.removeAll{$0.path==item.path}}
                else{model.removeFavorite(row)}
            }label:{Image(systemName:"xmark.circle").foregroundStyle(.secondary)}
                .buttonStyle(.borderless).help(recent ? "移除此条记录":"取消收藏")
        }.frame(height:42)
        .contextMenu {
            if !recent {FavoriteMenu(model:model,row:row)}
            if case .item(_,let e?)=row.target {
                if e.previewable {Button("快速查看"){model.preview?(e)}}
                if recent {
                    SaveMenu(model:model,entry:e)
                    Button("在访达中显示"){model.act(e,reveal:true)}
                }
            }
        }
    }
}
extension Entry {
    var isShortcut:Bool {type=="alias"}
    var previewable:Bool {type != "dir" && !isShortcut}
}
@MainActor final class FilePreview:NSObject,NSWindowDelegate {
    var panel:NSPanel?
    var quick:QLPreviewView?
    var html:HTMLPreview?
    var current:URL?
    var afterClose:(()->Void)?
    func show(_ url:URL,parent:NSWindow,book:PageIndex?,open:@escaping ()->Void){
        if current==url && panel?.isVisible==true {close();return}
        if panel==nil {
            let area=parent.screen?.visibleFrame ?? parent.frame
            let rect=NSRect(x:0,y:0,width:min(960,area.width*0.8),height:min(690,area.height*0.8))
            let win=NSPanel(contentRect:rect,styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
            win.isReleasedWhenClosed=false;win.delegate=self;win.hidesOnDeactivate = !testing
            win.minSize=NSSize(width:420,height:280)
            win.setFrameOrigin(NSPoint(x:area.midX-win.frame.width/2,y:area.midY-win.frame.height/2))
            panel=win
        }
        current=url
        panel?.title=url.lastPathComponent
        html?.stop()
        html=nil
        if ["html","htm"].contains(url.pathExtension.lowercased()),let panel {
            quick?.close()
            quick=nil
            let view=HTMLPreview(file:url,frame:panel.contentView?.bounds ?? .zero,open:open)
            html=view
            panel.contentView=view
            panel.makeFirstResponder(view.web)
        } else if ["ppt","pptx"].contains(url.pathExtension.lowercased()){
            quick?.close()
            quick=nil
            panel?.contentView=NSHostingView(rootView:PresentationPreview(original:url,book:book,open:open))
        } else {
            if quick==nil {
                let q=QLPreviewView(frame:panel?.contentView?.bounds ?? .zero,style:.normal)!
                q.shouldCloseWithWindow=false
                q.autostarts=false
                panel?.contentView=q
                quick=q
            }
            quick?.previewItem=url as NSURL
        }
        panel?.makeKeyAndOrderFront(nil)
    }
    func close(){panel?.close()}
    func windowWillClose(_ notification:Notification){
        html?.stop();html=nil
        current=nil;quick?.close();quick=nil
        panel?.contentView=nil
        panel=nil
        afterClose?()
    }
}

// The standard Edit menu sends copy: through the responder chain. Text editors
// keep their own Copy action, even when a file remains highlighted behind them.
extension Controller:NSMenuItemValidation {
    private var canCopyInWindow:Bool {window != nil && window.isKeyWindow && canUseFileCommands}
    func validateMenuItem(_ item:NSMenuItem)->Bool {
        if item.action == #selector(copySelectedFiles(_:)) {return canCopyInWindow && !copyTargets().isEmpty}
        return true
    }
    @objc(copy:) func copySelectedFiles(_ sender:Any?) {
        guard canCopyInWindow else{return}
        copySelection(paths:false)
    }
}

extension Controller {
    func configureTools(){
        model.scopeFiles={ [weak self] visible in self?.selectionScope(visible:visible) ?? [] }
        model.singleEntry={ [weak self] in self?.singleSelection() }
        previewer.afterClose={ [weak self] in self?.model.learning.schedule() }
        model.preview={ [weak self] entry in self?.showPreview(entry) }
        model.closeShelf={ [weak self] in self?.popover.performClose(nil) }
        model.openTopic={ [weak self] topic in
            guard let self else{return}
            self.popover.performClose(nil)
            self.relation.restoreFilter(topic.rule)
        }
        model.openSaved={ [weak self] e in
            guard let self else{return}
            self.popover.performClose(nil)
            guard e.type=="dir" else{self.model.act(e);return}
            self.showColumns()
            self.model.navigate(e)
        }
        keyMonitor=NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.leftMouseDown]){[weak self] event in
            guard let self else{return event}
            if event.type == .leftMouseDown {return self.modifiedRowClick(event) ? nil:event}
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
    private var canUseFileCommands:Bool {
        window.attachedSheet==nil && NSApp.modalWindow==nil && !popover.isShown &&
        !(window.firstResponder is NSText) && relation.pane==nil && previewer.panel?.isVisible != true
    }
    private func shortcutTarget()->Entry? {
        let target:Entry?
        if model.inUpdates {
            target=model.updateSelection(model.hoveredFile ?? model.highlight)
        }else if model.inFavoriteLibrary {
            target=model.favoriteSelection(model.hoveredFile ?? model.highlight)
        }else if browsing {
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
        return target
    }
    private func copyTargets()->[Entry] {
        if model.batch.active {return model.batch.files}
        // Keep the selected row even if the pointer crosses another file on the way out.
        guard let file=singleSelection() ?? shortcutTarget(),file.previewable else{return []}
        return [file]
    }
    @discardableResult private func copySelection(paths:Bool)->Bool {
        let files=copyTargets()
        guard !files.isEmpty else{return model.batch.active}
        if model.batch.active {model.copyFiles(files,paths:paths,board:fileCopyBoard)}
        else if paths {model.copyLocation(files[0],to:fileCopyBoard)}
        else {model.copyFile(files[0],to:fileCopyBoard)}
        return true
    }
    func handleKey(_ event:NSEvent)->Bool{
        if let html=previewer.html,event.window===previewer.panel {
            if event.keyCode==49 {return false} // Native page scrolling and slide navigation.
            if html.shortcut(event) {return true}
        }
        let mods=event.modifierFlags.intersection([.command,.option,.control,.shift])
        if mods.contains(.command) {
            let copy=event.keyCode==8 && (mods == .command || mods == [.command,.option])
            guard event.window===window || (copy && event.window==nil && window.isKeyWindow),
                  canUseFileCommands else{return false}
            if copy {return copySelection(paths:mods.contains(.option))}
            if handleSelectionCommand(event,mods){return true}
            let target=shortcutTarget()
            guard let entry=target,entry.previewable,model.validURL(entry) != nil else{return false}
            guard mods == .command else{return false}
            switch event.keyCode{
            case 15:model.act(entry,reveal:true)
            case 31:model.act(entry)
            default:return false
            }
            return true
        }
        guard mods.isEmpty else{return false}
        if previewer.panel?.isVisible==true && (event.keyCode==49 || event.keyCode==53) {
            if !event.isARepeat {previewer.close()}
            return true
        }
        if event.keyCode==53,event.window===window,model.batch.active,relation.pane==nil,
           !(window.firstResponder is NSTextView),!popover.isShown,window.attachedSheet==nil,NSApp.modalWindow==nil {
            model.finishSelection();return true
        }
        if event.keyCode==53,event.window===window,relation.pane==nil,
           !(window.firstResponder is NSTextView),!popover.isShown,window.attachedSheet==nil,NSApp.modalWindow==nil {
            if (!browsing || model.inUpdates || model.inFavoriteLibrary),model.highlight != nil {model.highlight=nil;return true}
            if browsing,!relation.graphMode,!relation.listPick.isEmpty {relation.listPick="";return true}
        }
        if event.keyCode==53,event.window===window,browsing,relation.graphMode,
           relation.pane==nil,!popover.isShown,window.attachedSheet==nil,NSApp.modalWindow==nil {
            if relation.board.inspectID != nil {relation.board.inspectID=nil;return true}
            if relation.board.pick != nil {relation.board.pick=nil;return true}
        }
        guard event.window===window,event.keyCode==49,!(window.firstResponder is NSTextView),!popover.isShown else{return false}
        if model.inUpdates || model.inFavoriteLibrary {
            guard let entry=shortcutTarget(),entry.previewable else{return false}
            if !event.isARepeat {showPreview(entry)}
            return true
        }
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
        let book=model.insights.byPath[e.path]?.raw.book
        previewer.show(url,parent:window,book:book){[weak self] in self?.model.act(e)}
        model.visit(e,preview:true)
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
        let files=recent ? [] : model.batch.active ? model.batch.files : singleSelection().map{[$0]} ?? []
        let input=search.searchField.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        popover.contentViewController=NSHostingController(rootView:ShelfPanel(model:model,recent:recent,relation:relation,selected:files,input:input))
        popover.contentSize=NSSize(width:416,height:368)
        popover.show(relativeTo:anchor.bounds,of:anchor,preferredEdge:.minY)
    }
}
