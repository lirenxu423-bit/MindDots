import AppKit
import SwiftUI
import Darwin

// The read-only scanner never grants mutation rights. Keep authorization device-local,
// separate from imported settings and tied to the configured source directories.
extension Sources {
    func grantScope(_ origin:Origin)->String? {
        guard enabled(origin) else{return nil}
        let paths=rootsForScan().filter{kind,_ in
            kind==origin || (origin.attachment && !kind.attachment && kind != .vault)
        }.map{kind,url in kind.rawValue+"="+url.path+"#"+diskIdentity(url)}.sorted()
        return paths.isEmpty ? nil:paths.joined(separator:"\n")
    }
}

struct DiskUndo {
    let from:URL
    let to:URL
    let identity:String
    let parentID:String
    func restore() throws {
        let parent=to.deletingLastPathComponent()
        guard !identity.isEmpty,diskIdentity(from)==identity,
              from.resolvingSymlinksInPath().path==from.path,
              !parentID.isEmpty,diskIdentity(parent)==parentID,
              parent.resolvingSymlinksInPath().path==parent.path else{
            throw AtlasError("文件或原目录已变化，请在访达中恢复。")
        }
        guard renamex_np(from.path,to.path,UInt32(RENAME_EXCL))==0 else{
            throw AtlasError("无法恢复到原路径，可能已有同名文件。未覆盖任何文件。")
        }
    }
}

@MainActor extension Model {
    static let grantKey="explicitTrashSources.v1"
    func trashEnabled(_ origin:Origin)->Bool {
        guard let saved=trashGrants[origin.rawValue] else{return false}
        return sources.grantScope(origin)==saved
    }
    func setTrashGrant(_ origin:Origin,_ enabled:Bool){
        trashGrants[origin.rawValue]=enabled ? sources.grantScope(origin):nil
        if !testing {UserDefaults.standard.set(trashGrants,forKey:Self.grantKey)}
    }
    func toggleGrant(_ origin:Origin,_ enabled:Bool){
        if enabled && !confirmChange("允许删除「"+origin.rawValue+"」的原件",
            "以后可在 MindDots 中手动将该来源的文件移到系统废纸篓。同步盘的变更可能同步到其他设备。每次删除仍需确认。"){return}
        setTrashGrant(origin,enabled)
    }
    func trashURL(_ e:Entry)throws->URL {
        let u=e.originalURL
        if e.isExternal {
            guard let origin=e.origin,trashEnabled(origin) else{throw AtlasError("未授权删除外部原件。")}
        }
        guard let current=catalog.lookup[e.path],current.identity==e.identity,
              current.originalURL.path==u.path,current.origin==e.origin,current.type==e.type,
              !e.identity.isEmpty,diskIdentity(u)==e.identity,
              u.standardizedFileURL.path==u.path,u.resolvingSymlinksInPath().path==u.path else{
            throw AtlasError("文件位置或身份已变化，请重新选择。")
        }
        let attrs=try URL(fileURLWithPath:u.path).resourceValues(forKeys:[.isRegularFileKey,.isAliasFileKey,.isSymbolicLinkKey,.isPackageKey,.fileSizeKey,.contentModificationDateKey])
        guard attrs.isRegularFile==true,attrs.isSymbolicLink != true,attrs.isPackage != true,
              (attrs.isAliasFile==true)==e.isShortcut else{throw AtlasError("不支持删除目录、应用或链接目标。")}
        if e.isShortcut {
            guard !e.isExternal,e.path.hasPrefix(roots[0]+"/"),LibraryDisk.relative(u)==e.path else{throw AtlasError("受保护的快捷方式。")}
            return u // Never call validURL, which resolves a Finder alias to its target.
        }
        guard attrs.fileSize==e.bytes,attrs.contentModificationDate==e.modified else{throw AtlasError("选中后文件已修改，请重新选择。")}
        if !e.isExternal {return try LibraryDisk.checked(e)}
        guard let origin=e.origin,e.validExternal(),let base=e.sourceBase,
              let (kind,_)=sources.rootsForScan().first(where:{$0.1.path==base.path}),
              u.path.hasPrefix(base.path+"/"),!u.path.hasPrefix(root.path+"/"+roots[1]+"/"),
              Sources.accept(u),sources.hiddenFiles?.contains(e.identity) != true else{throw AtlasError("外部来源已变化或文件不在收录范围内。")}
        let actual=(kind.attachment || kind == .vault) ? kind:(Origin.identify(u,under:base) ?? kind)
        guard actual==origin else{throw AtlasError("来源已变化，请重新选择。")}
        return u
    }
    func diskStep(_ e:Entry,to folder:Entry?)throws->DiskUndo {
        let original=e.originalURL
        let parentID=diskIdentity(original.deletingLastPathComponent())
        let destination:URL
        if let folder {
            destination=try LibraryDisk.move(e,to:folder)
        }else{
            let source=try trashURL(e)
            var bin:NSURL?
            try manager.trashItem(at:source,resultingItemURL:&bin)
            guard let bin else{throw AtlasError("已移到废纸篓，请从访达恢复。")}
            destination=bin as URL
        }
        return DiskUndo(from:destination,to:original,identity:e.identity,parentID:parentID)
    }
    func diskPlan(_ files:[Entry],folder:Entry?=nil) -> (eligible:[Entry],blocked:[String]) {
        var eligible=[Entry](),blocked=[String](),names=Set<String>()
        for e in files {
            do{
                if let folder {
                    _=try LibraryDisk.checked(e)
                    _=try LibraryDisk.destination(folder,e.name)
                    guard names.insert(e.name.lowercased()).inserted else{throw AtlasError("同批文件重名。")}
                } else {_=try trashURL(e)}
                eligible.append(e)
            }catch{blocked.append(e.path+"  ·  "+error.localizedDescription)}
        }
        return (eligible,blocked)
    }
    func requestDiskChange(_ items:[Entry],folder:Entry?=nil){
        guard !items.isEmpty,!editingFiles else{return}
        let files=uniqueFiles(items)
        let plan=diskPlan(files,folder:folder)
        let active=plan.eligible
        let external=active.filter(\.isExternal).count,aliases=active.filter(\.isShortcut).count
        let alert=NSAlert()
        alert.alertStyle = .warning
        let verb=folder==nil ? "移到废纸篓":"移动原件"
        alert.messageText=active.isEmpty ? "所选项目无法操作":"将 \(active.count) 项"+(folder==nil ? "移到废纸篓？":"移到「"+folder!.name+"」？")
        let size=selectionSize(active)
        let folders=Set(active.map{$0.originalURL.deletingLastPathComponent().path}).count
        var detail="共选中 \(files.count) 项，跳过 \(plan.blocked.count) 项。"
        if !active.isEmpty {
            detail+="\n将处理 \(folders) 个目录中的 \(active.count-aliases) 个原件、\(aliases) 个快捷方式，\(size)。"
            if let folder {detail+="\n目标目录："+folder.originalURL.path}
            else {detail+="\n原件可从系统废纸篓恢复。删除快捷方式不会删除目标。"}
            if external>0 {detail+="\n包含 \(external) 个外部原件，同步盘可能将删除同步到其他设备。"}
        }
        if files.contains(where:{$0.origin.map{!trashEnabled($0)} ?? false}) && folder==nil {
            detail+="\n外部删除权限可在「设置 → 资料来源」中按来源开启。"
        }
        alert.informativeText=detail
        let rows=active.map{e in (e.isShortcut ? "快捷方式":e.origin?.rawValue ?? "库内原件")+"  ·  "+e.originalURL.path}
        let lines=rows+(plan.blocked.isEmpty ? []:["","以下项目将跳过"]+plan.blocked)
        let scroll=NSScrollView(frame:NSRect(x:0,y:0,width:485,height:min(240,CGFloat(lines.count)*37+18)))
        scroll.hasVerticalScroller=true;scroll.borderType = .bezelBorder
        let body=NSTextView(frame:scroll.contentView.bounds)
        body.isEditable=false;body.isSelectable=true;body.isVerticallyResizable=true
        body.autoresizingMask = [.width];body.textContainer?.widthTracksTextView=true
        body.font = .systemFont(ofSize:12);body.textContainerInset=NSSize(width:4,height:5)
        body.string=lines.joined(separator:"\n");scroll.documentView=body
        alert.accessoryView=scroll
        alert.addButton(withTitle:active.isEmpty ? "好":"取消")
        if !active.isEmpty {alert.addButton(withTitle:verb+"（\(active.count) 项）").hasDestructiveAction=folder==nil}
        guard alert.runModal() == .alertSecondButtonReturn,!active.isEmpty else{return}
        editingFiles=true
        Task { @MainActor in
            var done=[DiskUndo](),errors=[String]()
            for (index,e) in active.enumerated(){
                do{done.append(try diskStep(e,to:folder))}
                catch{errors.append(e.name+" · "+error.localizedDescription)}
                if index%12==11 {await Task.yield()}
            }
            editingFiles=false
            finishSelection()
            if !done.isEmpty {rememberDisk(verb,done)}
            refresh()
            if !errors.isEmpty {report("完成 \(done.count) 项，失败 \(errors.count) 项。\n"+errors.prefix(5).joined(separator:"\n"))}
        }
    }
    func rememberDisk(_ title:String,_ records:[DiskUndo]){
        remember(title+" · \(records.count) 项"){m in
            var pending=[DiskUndo](),errors=[String]()
            for record in records {
                do{try record.restore()}
                catch{pending.append(record);errors.append(record.to.lastPathComponent+" · "+error.localizedDescription)}
            }
            m.refresh()
            if !pending.isEmpty {m.rememberDisk(title,pending);m.report(errors.prefix(5).joined(separator:"\n"))}
        }
    }
    func chooseBatchFolder(_ files:[Entry]){
        let picker=NSOpenPanel()
        picker.canChooseFiles=false;picker.canChooseDirectories=true;picker.canCreateDirectories=false
        picker.directoryURL=root.appendingPathComponent(roots[0]);picker.prompt="选择目录"
        picker.message="选择资料库中的目标文件夹"
        guard picker.runModal() == .OK,let url=picker.url else{return}
        guard let key=LibraryDisk.relative(url),let dir=catalog.folders[key],(try? LibraryDisk.checked(dir,dir:true)) != nil else{report("请选择资料库内的真实目录。");return}
        requestDiskChange(files,folder:dir)
    }
}
