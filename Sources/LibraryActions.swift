import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum LibraryDisk {
    static func allowed(_ path:String)->Bool {
        let pieces=path.components(separatedBy:"/")
        return pieces.first==roots[0] && !pieces.contains(where:{$0.isEmpty || $0.hasPrefix(".") || $0=="40_工程入口"})
    }
    static func relative(_ url:URL)->String? {
        let prefix=root.path+"/"
        let absolute=url.standardizedFileURL.path
        return absolute.hasPrefix(prefix) ? String(absolute.dropFirst(prefix.count)):nil
    }
    static func name(_ raw:String)throws->String {
        let n=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !n.isEmpty,!n.hasPrefix("."),!n.hasPrefix("~$"),!n.contains("/"),!n.contains(":"),
              n.rangeOfCharacter(from:.controlCharacters)==nil,n.utf8.count<=255 else{throw AtlasError("请使用有效名称，不能包含路径或隐藏文件前缀。")}
        return n
    }
    static func checked(_ item:Entry,dir:Bool=false)throws->URL {
        let url=root.appendingPathComponent(item.path)
        guard allowed(item.path),relative(url)==item.path,url.resolvingSymlinksInPath().path==url.path,
              !item.identity.isEmpty,diskIdentity(url)==item.identity else{throw AtlasError("位置或文件身份已改变，请刷新。仅可管理资料库原件。")}
        let attrs=try url.resourceValues(forKeys:[.isAliasFileKey,.isDirectoryKey,.isRegularFileKey,.isPackageKey])
        guard attrs.isAliasFile != true,dir ? (item.type=="dir" && attrs.isDirectory==true && attrs.isPackage != true) : (item.previewable && attrs.isRegularFile==true)
        else{throw AtlasError("请选择普通资料文件或真实目录。")}
        return url
    }
    static func destination(_ folder:Entry,_ raw:String)throws->URL{
        let path=try checked(folder,dir:true).appendingPathComponent(name(raw))
        guard diskIdentity(path).isEmpty else{throw AtlasError("「"+path.lastPathComponent+"」已存在，没有覆盖。请更换名称或目标目录。")}
        return path
    }
    static func create(_ dir:Entry,_ raw:String)throws->URL {
        let path=try destination(dir,raw)
        guard allowed(relative(path) ?? "") else{throw AtlasError("该名称为工程入口保留。")}
        try manager.createDirectory(at:path,withIntermediateDirectories:false)
        return path
    }
    static func move(_ file:Entry,to folder:Entry,renamed:String?=nil)throws->URL {
        let from=try checked(file)
        let to=try destination(folder,renamed ?? file.name)
        guard from.pathExtension==to.pathExtension else{throw AtlasError("请保留原扩展名。")}
        guard renamex_np(from.path,to.path,UInt32(RENAME_EXCL))==0 else{throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO)}
        return to
    }
    static func importCopy(_ source:URL,to folder:Entry)throws->URL{
        guard source.isFileURL,source.standardizedFileURL.path==source.resolvingSymlinksInPath().path,
            relative(source)==nil, !source.lastPathComponent.hasPrefix(".") else{throw AtlasError("请从库外选择普通文件，不支持链接或工程文件。")}
        let info=try source.resourceValues(forKeys:[.isRegularFileKey,.isAliasFileKey])
        guard info.isRegularFile==true,info.isAliasFile != true else{throw AtlasError("仅支持导入普通文件。")}
        let to=try destination(folder,source.lastPathComponent)
        try manager.copyItem(at:source,to:to)
        return to
    }
    static func pasteCopy(_ source:URL,identity:String,to folder:Entry)throws->URL {
        guard source.isFileURL,!identity.isEmpty,diskIdentity(source)==identity else{throw AtlasError("源文件已改变。")}
        guard let relative=relative(source) else{return try importCopy(source,to:folder)}
        guard allowed(relative),source.standardizedFileURL.path==source.resolvingSymlinksInPath().path else{throw AtlasError("仅可复制资料库内普通文件。")}
        let attrs=try source.resourceValues(forKeys:[.isRegularFileKey,.isAliasFileKey])
        guard attrs.isRegularFile==true,attrs.isAliasFile != true else{throw AtlasError("不复制目录或快捷方式目标。")}
        let dest=try destination(folder,source.lastPathComponent)
        try manager.copyItem(at:source,to:dest)
        return dest
    }
    static func trash(_ file:Entry)throws->URL?{
        let path=try checked(file)
        var trashed:NSURL?
        try manager.trashItem(at:path,resultingItemURL:&trashed)
        return trashed as URL?
    }
}

enum LibraryDrop {
    case folder(Entry), tag(String), pin, star
    var hint:String{
        switch self {
        case .folder(let e):return "移到 "+e.name+" · 库外文件复制导入"
        case .tag(let key):return "关联到 "+NavKey.title(key)+" · 不移动原件"
        case .pin:return "固定文件 · 不移动原件"
        case .star:return "加入收藏 · 不移动原件"
        }
    }
}
@MainActor extension Model {
    func itemTitle(_ key:String)->String {
        key.hasPrefix("@文件:") ? catalog.identities[NavKey.title(key)]?.name ?? "文件暂不可用":NavKey.title(key)
    }
    func link(_ file:Entry,_ key:String,_ yes:Bool=true)throws{
        if file.isExternal {guard file.validExternal() else{throw AtlasError("文件已移动，请刷新")}}else{_=try LibraryDisk.checked(file)}
        guard let r=learning.relation,let d=r.docs.first(where:{$0.id==file.identity}),
              ["品牌","项目","主题","品类","渠道","部门","搭配"].contains(NavKey.axis(key)) else{throw AtlasError("请等待索引完成，再拖入品牌、项目或主题。")}
        let edge=Edge(NavKey.axis(key),NavKey.title(key),"")
        r.edit(d.id,edge,accept:yes)
        let recorded=yes ? (r.notes.plus[d.id]?.contains{$0.id==edge.id}==true):(r.notes.minus[d.id]?.contains(edge.id)==true)
        if !recorded{throw AtlasError("关联保存失败，请检查本地索引。")}
    }
    func editFileLinks(_ file:Entry){
        guard let r=learning.relation,r.docs.contains(where:{$0.id==file.identity}) else{report("请等待资料索引完成。");return}
        r.selectedSheetID=file.identity
        r.pane = .edit
    }
    func confirmChange(_ action:String,_ detail:String)->Bool {
        let panel=NSAlert()
        panel.messageText=action
        panel.informativeText=detail
        panel.addButton(withTitle:"取消");panel.addButton(withTitle:action)
        return panel.runModal() == .alertSecondButtonReturn
    }
    func inputName(_ prompt:String,_ value:String)->String?{
        let box=NSAlert();box.messageText=prompt
        let field=NSTextField(string:value);field.frame=NSRect(x:0,y:0,width:330,height:25)
        box.accessoryView=field;box.window.initialFirstResponder=field
        box.addButton(withTitle:"确定");box.addButton(withTitle:"取消")
        return box.runModal() == .alertFirstButtonReturn ? field.stringValue:nil
    }
    func finishDisk(_ operation:()throws->URL?){
        do{
            let url=try operation()
            highlight=url.flatMap(LibraryDisk.relative)
            refresh()
        }catch{report(error.localizedDescription);refresh()}
    }
    func newDirectory(_ dir:Entry){
        guard let n=inputName("在「"+dir.name+"」中新建文件夹","未命名文件夹") else{return}
        finishDisk{try LibraryDisk.create(dir,n)}
    }
    func renameOriginal(_ file:Entry){
        let ns=file.name as NSString
        guard let n=inputName("重命名原件 · 保留扩展名",ns.deletingPathExtension),let dir=catalog.folders[file.parent] else{return}
        finishDisk{
            let base=try LibraryDisk.name(n)
            return try LibraryDisk.move(file,to:dir,renamed:base+(ns.pathExtension.isEmpty ? "":"."+ns.pathExtension))
        }
    }
    func trashOriginal(_ file:Entry){
        requestDiskChange([file])
    }
    func chooseDestination(_ file:Entry){
        let picker=NSOpenPanel();picker.canChooseFiles=false;picker.canChooseDirectories=true
        picker.directoryURL=root.appendingPathComponent(roots[0]);picker.canCreateDirectories=false
        picker.message="为「"+file.name+"」选择资料库中的真实文件夹";picker.prompt="移动原件"
        guard picker.runModal() == .OK,let url=picker.url else{return}
        guard let key=LibraryDisk.relative(url),let dir=catalog.folders[key] else{report("请在资料库中选择已有文件夹。");return}
        finishDisk{try LibraryDisk.move(file,to:dir)}
    }
    func pasteFiles(_ urls:[URL],suggested:Entry?) {
        guard !urls.isEmpty,!editingFiles else{return}
        let picker=NSOpenPanel()
        picker.canChooseFiles=false;picker.canChooseDirectories=true;picker.canCreateDirectories=false
        picker.directoryURL=suggested.flatMap{try? LibraryDisk.checked($0,dir:true)} ?? root.appendingPathComponent(roots[0])
        picker.prompt="粘贴副本"
        picker.message="为 \(urls.count) 个文件选择资料库中的真实文件夹。保留原件，不覆盖同名文件。"
        guard picker.runModal() == .OK,let url=picker.url else{return}
        guard let key=LibraryDisk.relative(url),let dir=catalog.folders[key],
              (try? LibraryDisk.checked(dir,dir:true)) != nil else{report("请选择资料库内的真实目录。");return}
        let sources=urls.map{($0,diskIdentity($0))}
        editingFiles=true
        DispatchQueue.global(qos:.userInitiated).async{
            var errors=[String]()
            for (u,id) in sources {
                let scoped=u.startAccessingSecurityScopedResource()
                defer{if scoped{u.stopAccessingSecurityScopedResource()}}
                do{_=try LibraryDisk.pasteCopy(u,identity:id,to:dir)}
                catch{errors.append(u.lastPathComponent+" · "+error.localizedDescription)}
            }
            let failures=errors
            DispatchQueue.main.async {
                self.editingFiles=false
                self.refresh()
                let message="已粘贴 \(sources.count-failures.count) 项到「\(dir.name)」"
                if failures.isEmpty {self.notifyUser(message)}
                else {self.report(message+"，\(failures.count) 项未完成。\n"+failures.prefix(4).joined(separator:"\n"))}
            }
        }
    }
    func importPanel(_ folder:Entry){
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=true;panel.prompt="复制导入"
        panel.message="复制到 "+folder.path+"，保留库外原件"
        if panel.runModal() == .OK {receive(panel.urls,.folder(folder),externalOnly:true)}
    }
    func receive(_ urls:[URL],_ target:LibraryDrop,externalOnly:Bool=false){
        guard !urls.isEmpty else{return}
        if case .star=target {
            let indexed=Dictionary(catalog.ordered.map{($0.originalURL.standardizedFileURL.path,$0)},uniquingKeysWith:{first,_ in first})
            var next=shelf
            for url in urls {
                guard let item=indexed[url.standardizedFileURL.path],!item.identity.isEmpty,
                      item.identity==diskIdentity(url) else{report("仅支持收藏已收录的文件或文件夹。");return}
                if !next.contains(item.path){next.star(item)}
            }
            shelf=next
            notifyUser("已加入我的收藏")
            return
        }
        var files=[Entry](),outside=[URL]()
        for u in urls {
            if case .folder=target,LibraryDisk.relative(u)==nil{outside.append(u);continue}
            if let source=catalog.items.first(where:{$0.externalURL?.path==u.path && $0.validExternal()}){files.append(source);continue}
            if let key=LibraryDisk.relative(u){
                guard !externalOnly,let entry=catalog.lookup[key],entry.previewable,LibraryDisk.allowed(key),!entry.identity.isEmpty,entry.identity==diskIdentity(u) else{report("仅支持资料库普通文件。复制导入请选择库外原件。");return}
                files.append(entry)
            }else{outside.append(u)}
        }
        if case .folder(let dir)=target {
            guard files.isEmpty || outside.isEmpty else{report("请分开操作库内移动和库外导入。");return}
            if files.count>1 {requestDiskChange(files,folder:dir);return}
            if !files.isEmpty && !confirmChange("移动原件",files.prefix(4).map(\.name).joined(separator:"\n")+"\n共 \(files.count) 项，移到 "+dir.path+"。原路径将改变。"){return}
            let count=urls.count
            DispatchQueue.global(qos:.userInitiated).async{[files,outside] in
                var errors=[String]()
                for item in files{
                    do{_=try LibraryDisk.move(item,to:dir)}catch{errors.append(item.name+" · "+error.localizedDescription)}
                }
                for u in outside{
                    let scoped=u.startAccessingSecurityScopedResource()
                    defer{if scoped{u.stopAccessingSecurityScopedResource()}}
                    do{_=try LibraryDisk.importCopy(u,to:dir)}catch{errors.append(u.lastPathComponent+" · "+error.localizedDescription)}
                }
                let result=errors
                DispatchQueue.main.async{
                    self.refresh()
                    if !result.isEmpty {self.report("已完成 \(count-result.count) 项，\(result.count) 项未完成。\n"+result.prefix(4).joined(separator:"\n"))}
                    else{self.notifyUser((files.isEmpty ? "已复制导入 ":"已移动 ")+String(count)+" 项 · "+dir.name)}
                }
            }
            return
        }
        guard outside.isEmpty else{report("标签只修改库内关联。请先把外部文件拖到「全部资料」复制导入。");return}
        do{
            for file in files {
                switch target {
                case .tag(let key):try link(file,key)
                case .pin:setPinned(NavKey.tag("文件",file.identity),true)
                case .star,.folder:break
                }
            }
            notifyUser(target.hint)
        }catch{report(error.localizedDescription)}
    }
    func notifyUser(_ message:String){
        actionHint=message
        DispatchQueue.main.asyncAfter(deadline:.now()+2.4){[weak self] in
            if self?.actionHint==message{self?.actionHint=""}
        }
    }
}
struct LibraryTarget:ViewModifier {
    let model:Model
    let target:LibraryDrop?
    @VState var over=false
    @ViewBuilder func body(content:Content)->some View {
        if let target {
            content.contentShape(Rectangle())
                .background(over ? Color.accentColor.opacity(0.18):Color.clear,in:RoundedRectangle(cornerRadius:6))
                .onDrop(of:[UTType.fileURL],delegate:AtlasDropDelegate(model:model,target:target,over:$over))
        }else{content}
    }
}
extension View{
    func libraryDrop(_ model:Model,_ target:LibraryDrop?)->some View{
        modifier(LibraryTarget(model:model,target:target))
    }
}
struct FolderActions:View {
    let model:Model,dir:Entry
    var body:some View {
        if LibraryDisk.allowed(dir.path){
            Button("新建文件夹…"){model.newDirectory(dir)}
            Button("复制导入文件…"){model.importPanel(dir)}
        }
    }
}
struct OriginalActions:View{
    let model:Model,file:Entry
    var body:some View {
        if file.previewable && LibraryDisk.allowed(file.path){
            Divider()
            Button("重命名原件…"){model.renameOriginal(file)}
            Button("移动原件到…"){model.chooseDestination(file)}
        }
        if file.isExternal || file.isShortcut || LibraryDisk.allowed(file.path) {
            Button(file.isShortcut ? "删除快捷方式…":"移到废纸篓…",role:.destructive){model.trashOriginal(file)}
        }
    }
}

struct AtlasDropDelegate:DropDelegate{
    let model:Model
    let target:LibraryDrop
    @Binding var over:Bool
    func dropEntered(info:DropInfo){over=true}
    func dropUpdated(info:DropInfo)->DropProposal?{DropProposal(operation:.copy)}
    func dropExited(info:DropInfo){over=false}
    func performDrop(info:DropInfo)->Bool{
        over=false
        let providers=info.itemProviders(for:[UTType.fileURL])
        guard !providers.isEmpty else{return false}
        Task{@MainActor in
            var urls=[URL]()
            for provider in providers{
                let url:URL?=await withCheckedContinuation{resume in
                    provider.loadDataRepresentation(forTypeIdentifier:UTType.fileURL.identifier){data,_ in
                        resume.resume(returning:data.flatMap{URL(dataRepresentation:$0,relativeTo:nil)})
                    }
                }
                guard let url,url.isFileURL else{model.report("无法识别文件。请拖入访达中的普通文件。");return}
                urls.append(url)
            }
            model.receive(urls,target)
        }

        return true
    }
}
