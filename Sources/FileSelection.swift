import SwiftUI
import AppKit

extension Entry {
    var selectionID:String {identity.isEmpty ? path:identity}
}
func uniqueFiles(_ input:[Entry])->[Entry]{
    var ids=Set<String>()
    return input.filter{$0.type != "dir" && ids.insert($0.selectionID).inserted}
}
func selectionSize(_ files:[Entry])->String{
    let bytes=files.reduce(0){$0+($1.bytes ?? 0)}
    return files.contains{$0.bytes==nil} ? (bytes==0 ? "大小未知":byteText(bytes)+"（已知）"):byteText(bytes)
}

struct FileSelection {
    var active=false
    var anchor:String?
    var rows=[String:Entry]()
    var files:[Entry]{rows.values.sorted{$0.path.localizedStandardCompare($1.path) == .orderedAscending}}
    func has(_ file:Entry)->Bool {rows[file.selectionID] != nil}
    mutating func set(_ files:[Entry],adding:Bool=false){
        if !adding {rows.removeAll()}
        for e in files where e.type != "dir"{rows[e.selectionID]=e}
        active=true
    }
    mutating func select(_ file:Entry,_ flags:NSEvent.ModifierFlags,order:[Entry]){
        let id=file.selectionID
        if flags.contains(.shift),let anchor,
           let i=order.firstIndex(where:{$0.selectionID==anchor}),let j=order.firstIndex(where:{$0.selectionID==id}){
            set(Array(order[min(i,j)...max(i,j)]),adding:flags.contains(.command))
            return
        }
        if !active,flags.contains(.command),let anchor,let first=order.first(where:{$0.selectionID==anchor}) {rows[anchor]=first}
        active=true;anchor=id
        if rows.removeValue(forKey:id)==nil {rows[id]=file}
    }
}
struct FileUndo {
    let title:String
    let apply:@MainActor (Model)->Void
}
@MainActor extension Model {
    func remember(_ title:String,_ apply:@escaping @MainActor (Model)->Void){
        fileUndo=FileUndo(title:title,apply:apply)
        notifyUser("已完成"+title+"，按 ⌘Z 撤销")
    }
    func undoFiles(){
        guard !editingFiles,let last=fileUndo else{return}
        fileUndo=nil
        finishSelection()
        last.apply(self)
    }
    func finishSelection(){
        batch=FileSelection()
        highlight=nil
        if let r=searchEngine {
            r.board.pick=nil;r.board.inspectID=nil;r.listPick=""
            if !r.marked.isEmpty {r.marked=[]}
            if r.rule.scope=="已选资料" {r.show(RuleSet())}
        }
    }
    func setSelection(_ next:FileSelection){
        batch=next
        highlight=nil
        if let r=searchEngine {
            r.board.pick=nil;r.board.inspectID=nil;r.listPick=""
            let keys=Set(next.rows.keys)
            if r.marked != keys {r.marked=keys}
        }
    }
    func beginSelection(){
        var next=batch
        if let one=singleEntry?(){next.set([one]);next.anchor=one.selectionID}
        next.active=true
        setSelection(next)
    }
    func selectFile(_ e:Entry,flags:NSEvent.ModifierFlags=[]){
        var next=batch
        if !next.active {next.anchor=singleEntry?()?.selectionID}
        let order=flags.contains(.shift) || !next.active ? (scopeFiles?(true) ?? []):[]
        next.select(e,flags,order:order)
        setSelection(next)
    }
    func selectFiles(_ entries:[Entry],asGroup:Bool=false){
        let files=uniqueFiles(entries)
        var next=batch
        if asGroup && !files.isEmpty && files.allSatisfy(next.has){
            for e in files {next.rows[e.selectionID]=nil}
        }else{next.set(files,adding:asGroup)}
        next.anchor=files.first?.selectionID
        setSelection(next)
    }
    func copyFiles(_ files:[Entry],paths:Bool=false,board:NSPasteboard = .general){
        guard !files.isEmpty else{return}
        let urls=files.map(\.originalURL)
        guard files.allSatisfy({!$0.identity.isEmpty && diskIdentity($0.originalURL)==$0.identity}) else{report("部分文件已移动，请重新选择。");return}
        board.clearContents()
        if paths {board.setString(urls.map(\.path).joined(separator:"\n"),forType:.string)}
        else if !board.writeObjects(urls.map{$0 as NSURL}) {report("无法拷贝所选文件。");return}
        if board === NSPasteboard.general {notifyUser(paths ? "已复制 \(files.count) 个路径":"已拷贝 \(files.count) 个文件")}
    }
    func starFiles(_ files:[Entry]){
        let before=shelf.stars
        let remove=files.allSatisfy{shelf.contains($0.path)}
        var next=shelf
        for file in files {
            if remove {next.remove(file.path)}
            else if !next.contains(file.path){next.star(file)}
        }
        shelf=next
        finishSelection()
        notifyUser(remove ? "已取消收藏 \(files.count) 项":"已收藏 \(files.count) 项")
        remember(remove ? "取消收藏":"加入收藏"){m in
            guard m.shelf.stars==next.stars else{m.report("收藏已变化，未覆盖新操作。");return}
            m.shelf.stars=before
        }
    }
    func classifyFiles(_ files:[Entry],as name:String?){
        let ids=files.map(\.selectionID)
        guard files.allSatisfy({insights.byPath[$0.path]?.id==$0.selectionID}) else{report("仅已索引的资料能指定分类，请取消选择快捷方式和工程文件。");return}
        let old=insights.policy.locked
        change88{p in for id in ids {p.locked[id]=name}}
        guard ids.allSatisfy({insights.policy.locked[$0]==name}) else{return}
        finishSelection()
        remember("指定分类"){m in
            guard ids.allSatisfy({m.insights.policy.locked[$0]==name}) else{m.report("分类已变化，未覆盖新操作。");return}
            m.change88{p in for id in ids {p.locked[id]=old[id]}}
        }
    }
    func tagFiles(_ files:[Entry],edge:Edge,add:Bool){
        guard let r=searchEngine,files.allSatisfy({insights.byPath[$0.path]?.id==$0.selectionID}) else{report("仅已索引的资料可编辑关联。");return}
        let old=r.notes
        var new=old
        let ids=files.map(\.selectionID)
        for id in ids {
            new.plus[id]?.removeAll{$0.id==edge.id}
            if add {new.minus[id]?.remove(edge.id);new.plus[id,default:[]].append(Edge(edge.axis,edge.value,"手动确认"))}
            else {new.minus[id,default:[]].insert(edge.id)}
        }
        r.commit(new)
        guard ids.allSatisfy({r.notes.plus[$0]==new.plus[$0] && r.notes.minus[$0]==new.minus[$0]}) else{return}
        finishSelection()
        remember(add ? "添加关联":"移除关联"){m in
            guard let r=m.searchEngine,ids.allSatisfy({r.notes.plus[$0]==new.plus[$0] && r.notes.minus[$0]==new.minus[$0]}) else{m.report("关联已变化，未覆盖新操作。");return}
            var restored=r.notes
            for id in ids {restored.plus[id]=old.plus[id];restored.minus[id]=old.minus[id]}
            r.commit(restored)
        }
    }
    func tagPanel(_ files:[Entry]){
        let alert=NSAlert(),axis=NSPopUpButton(frame:NSRect(x:0,y:0,width:100,height:28))
        let field=NSTextField(frame:NSRect(x:112,y:1,width:240,height:26))
        let area=NSView(frame:NSRect(x:0,y:0,width:352,height:30))
        axis.addItems(withTitles:["主题","品牌","项目","渠道","品类","部门","材料类型","年度"])
        field.placeholderString="输入标签名称"
        area.addSubview(axis);area.addSubview(field)
        alert.messageText="编辑 \(files.count) 项的关联"
        alert.informativeText="以下操作只更改标签，不移动或删除原件。"
        alert.accessoryView=area
        alert.addButton(withTitle:"取消");alert.addButton(withTitle:"添加关联");alert.addButton(withTitle:"移除关联")
        alert.window.initialFirstResponder=field
        let answer=alert.runModal(),value=field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard answer == .alertSecondButtonReturn || answer == .alertThirdButtonReturn else{return}
        guard !value.isEmpty,let title=axis.titleOfSelectedItem else{report("请填写标签名称。");return}
        tagFiles(files,edge:Edge(title,value,""),add:answer == .alertSecondButtonReturn)
    }
    func setHiddenFiles(_ ids:Set<String>){
        sources.hiddenFiles=ids
        if !testing {UserDefaults.standard.set(try? JSONEncoder().encode(sources),forKey:Sources.storageKey)}
        refresh()
    }
    func hideExternal(_ files:[Entry]){
        guard !files.isEmpty,files.allSatisfy(\.isExternal),
              confirmChange("排除 \(files.count) 项","仅从 MindDots 收录范围移除，磁盘原件保留。可在「设置 → 资料来源」中恢复。") else{return}
        let before=sources.hiddenFiles ?? []
        setHiddenFiles(before.union(files.map(\.identity)))
        finishSelection()
        remember("排除外部文件"){$0.setHiddenFiles(before)}
    }
}

@MainActor extension Controller {
    // SwiftUI can deliver a single tap after Command/Shift has already been released.
    // Capture the flags on the actual mouse-down instead of reading global keyboard state.
    func modifiedRowClick(_ event:NSEvent)->Bool {
        let flags=event.modifierFlags.intersection([.command,.shift])
        guard browsing,!flags.isEmpty,event.window===window,window.attachedSheet==nil,
              NSApp.modalWindow==nil,!popover.isShown,relation.pane==nil,relation.board.inspectID==nil,
              !model.editingFiles else{return false}
        let point=event.locationInWindow
        guard let view=model.rowViews.allObjects.first(where:{
            $0.batchOnly && $0.window===window && !$0.isHiddenOrHasHiddenAncestor &&
            $0.bounds.intersection($0.visibleRect).contains($0.convert(point,from:nil))
        }),let file=view.file else{return false}
        window.makeFirstResponder(view)
        model.selectFile(file,flags:flags)
        return true
    }
    func selectionScope(visible:Bool)->[Entry]{
        if model.inUpdates {return model.updateRows().map(\.file)}
        if model.inFavoriteLibrary {return model.favoriteResults.compactMap(\.file)}
        let r=relation
        if !browsing {
            if r.rule.asking && !r.shortlist.isEmpty && !model.taskRowsExpanded {return []}
            return uniqueFiles(model.groups.filter{!visible || !model.collapsedGroups.contains($0.id)}.flatMap(\.files))
        }
        if r.rule.asking && r.recommend {return []}
        if !r.graphMode {return r.listFiles.map(\.e)}
        let scene=BoardScene(r.boardData,r.board.options,r.board.pick)
        return uniqueFiles(scene.data.branches.flatMap{branch in
            branch.items.prefix(visible ? branch.count(scene.options):branch.items.count).map(\.e)
        })
    }
    func singleSelection()->Entry?{
        if model.inUpdates {return model.updateSelection(model.highlight)}
        if model.inFavoriteLibrary {return model.favoriteSelection(model.highlight)}
        if !browsing {return model.highlight.flatMap{model.catalog.lookup[$0]}}
        let r=relation
        guard !(r.rule.asking && r.recommend) else{return nil}
        let id=r.graphMode ? (r.board.inspectID ?? r.board.pick?.id):r.listPick
        guard let id,!id.isEmpty else{return nil}
        return r.listFiles.first{$0.id==id}?.e
    }
    func handleSelectionCommand(_ event:NSEvent,_ mods:NSEvent.ModifierFlags)->Bool{
        let m=model
        if mods == .command && event.keyCode==9 {
            if event.isARepeat || m.editingFiles {return true}
            let urls=NSPasteboard.general.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
            guard !urls.isEmpty else{return false}
            let folder = browsing || m.virtual || m.searchActive ? nil:m.catalog.folders[m.sub]
            m.pasteFiles(urls,suggested:folder)
            return true
        }
        if mods == .command && event.keyCode==0 {
            let files=selectionScope(visible:false)
            if !files.isEmpty {m.selectFiles(files)}
            return true
        }
        if mods == .command && event.keyCode==6 && m.fileUndo != nil {m.undoFiles();return true}
        if mods == .command && (event.keyCode==51 || event.keyCode==117) {
            if !event.isARepeat {
                let files=m.batch.active ? m.batch.files:singleSelection().map{[$0]} ?? []
                m.requestDiskChange(files)
            }
            return true
        }
        if m.batch.active && [15,31].contains(event.keyCode) {return true}
        return false
    }
}
