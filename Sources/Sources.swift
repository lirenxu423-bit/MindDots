import SwiftUI
import AppKit
import Darwin

enum Origin:String,CaseIterable,Codable,Identifiable {
    case wechat="微信附件",feishu="飞书附件",vault="Obsidian",downloads="下载",desktop="桌面",documents="文稿"
    var id:String{rawValue}
    var key:String{"@来源:"+rawValue}
    var icon:String{
        switch self{
        case .wechat:return "bubble.left.and.bubble.right"
        case .feishu:return "paperplane"
        case .vault:return "book.closed"
        case .downloads:return "arrow.down.circle"
        case .desktop:return "desktopcomputer"
        case .documents:return "doc.on.doc"
        }
    }
    var attachment:Bool{self == .wechat || self == .feishu}
    var defaultURL:URL? {
        let home=manager.homeDirectoryForCurrentUser
        switch self{
        case .vault:return home.appendingPathComponent("Documents/Obsidian Vault")
        case .downloads:return home.appendingPathComponent("Downloads")
        case .desktop:return home.appendingPathComponent("Desktop")
        case .documents:return home.appendingPathComponent("Documents")
        default:return nil
        }
    }
    static func identify(_ url:URL,under base:URL)->Origin? {
        let names=Set(String(url.deletingLastPathComponent().path.dropFirst(base.path.count)).lowercased().split(separator:"/").map(String.init))
        if !names.isDisjoint(with:["wechat files","微信文件","微信下载","微信附件","wechat","微信","weixin","xwechat_files"]){return .wechat}
        if !names.isDisjoint(with:["飞书下载","飞书文件","飞书附件","飞书","feishu","lark","lark downloads"]){return .feishu}
        // Only the local download agent is used. URLs and quarantine values are never saved.
        let attr="com.apple.quarantine"
        var bytes=[UInt8](repeating:0,count:1024)
        let n=bytes.withUnsafeMutableBytes{getxattr(url.path,attr,$0.baseAddress,1024,0,XATTR_NOFOLLOW)}
        if n>0 {
            let parts=String(decoding:bytes.prefix(n),as:UTF8.self).lowercased().components(separatedBy:";")
            if parts.count>2{
                if ["wechat","微信","weixin","com.tencent.xinwechat"].contains(parts[2]){return .wechat}
                if ["feishu","lark","飞书","com.bytedance.macos.feishu"].contains(parts[2]){return .feishu}
            }
        }
        return nil
    }
}
struct Sources:Codable,Equatable {
    var excludedNames=Set<String>()
    var hiddenFiles:Set<String>?
    var paths=[String:String]()
    var bookmarks=[String:Data]()
    static let storageKey="external-sources-v1"
    static func load()->Sources{
        if testing{return Sources(excludedNames:Set(Origin.allCases.map(\.rawValue)))}
        if let data=UserDefaults.standard.data(forKey:storageKey),let stored=try? JSONDecoder().decode(Sources.self,from:data){return stored}
        return Sources(excludedNames:Set(Origin.allCases.map(\.rawValue)))
    }
    func enabled(_ origin:Origin)->Bool{!excludedNames.contains(origin.rawValue)}
    func url(_ origin:Origin)->URL?{
        if let path=paths[origin.rawValue]{
            if let data=bookmarks[origin.rawValue]{
                var stale=false
                if let selected=try? URL(resolvingBookmarkData:data,options:[.withoutUI,.withoutMounting],relativeTo:nil,bookmarkDataIsStale:&stale),selected.path==path{return selected}
            }
            return URL(fileURLWithPath:path,isDirectory:true)
        }
        return origin.defaultURL
    }
    func rootsForScan()->[(Origin,URL)]{
        Origin.allCases.compactMap{kind in
            guard enabled(kind),let base=url(kind),Self.validRoot(base,kind) else{return nil}
            return (kind,base)
        }
    }
    static func validRoot(_ u:URL,_ kind:Origin)->Bool {
        let path=u.standardizedFileURL.path,home=manager.homeDirectoryForCurrentUser.path
        guard u.isFileURL,path==u.path,path==u.resolvingSymlinksInPath().path,
              path != "/",path != home,path != root.path,!root.path.hasPrefix(path+"/"),
              !path.hasPrefix(root.path+"/") || (testing && fixture != nil && !roots.contains(where:{path.hasPrefix(root.path+"/"+$0)})),
              !path.split(separator:"/").contains(where:{$0.hasPrefix(".")}),
              !["/System","/Library","/private","/Applications","/usr","/opt","/var","/etc"].contains(where:{path==$0 || path.hasPrefix($0+"/")}) else{return false}
        if path==home+"/Library" || path.hasPrefix(home+"/Library/"){
            let p=path.lowercased()
            let expected=kind == .wechat ? "com.tencent.xinwechat":"com.bytedance.macos.feishu"
            let folder=u.lastPathComponent.lowercased()
            return kind.attachment && p.contains(expected) && (p.hasSuffix("/msg/file") || p.hasSuffix("/filestorage/file") || ["downloads","download","file","files","附件","下载"].contains(folder)) && !p.contains("/cache/") && !p.contains("/library/caches/")
        }
        let parts=path.lowercased().split(separator:"/").map(String.init)
        return !parts.contains(where:{["cache","caches","tmp","node_modules","credentials","secrets","db_storage","聊天数据库","db","database","databases","openclaw","xwechat_files","wechat files"].contains($0) || $0.hasSuffix(".app") || $0.hasSuffix(".photoslibrary")})
    }
    static func skipDirectory(_ url:URL,under base:URL)->Bool{
        let name=url.lastPathComponent.lowercased()
        let blocked=Set(["cache","caches","database","databases","db","db_storage","sql","sqlite","log","logs","tmp","temp","thumbnail","thumbnails","imagecache","filecache","备份","缓存","聊天记录","聊天数据库","系统","node_modules","vendor","__pycache__","deriveddata","dist","build","venv","pods","openclaw","secrets","credentials","keystore","钥匙串","tsstubbingsessions","tencentmeeting","wechat files","xwechat_files","message","messages","library"])
        if blocked.contains(name) || name.hasPrefix(".") || name.contains("配置文件") || name.hasSuffix(".app") || name.hasSuffix(".photoslibrary") {return true}
        let parts=url.path.dropFirst(base.path.count).split(separator:"/").map(String.init)
        if parts.first=="Codex" {
            if parts.count>=4 && !["outputs","output"].contains(parts[3]){return true}
            if parts.count>4 && ["assets","public","src","qa","screenshots","tests","before-site","images","static","client","server","node_modules"].contains(name){return true}
        }
        return false
    }
    static func accept(_ u:URL)->Bool {
        let name=u.lastPathComponent.lowercased()
        if u.path.contains("/Documents/Codex/"){
            let pieces=u.path.components(separatedBy:"/Documents/Codex/").last?.split(separator:"/") ?? []
            if pieces.count>5 && ["png","jpg","jpeg","webp","gif","heic"].contains(u.pathExtension.lowercased()){return false}
        }
        guard allowed.contains(u.pathExtension.lowercased()),!name.hasPrefix("~$"),!name.hasPrefix("."),
              !["password","凭证","密码","口令","secret","private_key","api_key","apikey","密钥","token.","聊天记录","credentials","access_key"].contains(where:name.contains)
        else{return false}
        return true
    }
}

struct OriginSummary {
    var count=0
    var issue=""
    var mainPath:String?
    var verified=false
}
extension Entry {
    var originalURL:URL{externalURL ?? root.appendingPathComponent(path)}
    var isExternal:Bool{externalURL != nil}
    func validExternal()->Bool{
        guard let u=externalURL,let base=sourceBase,u.isFileURL,
              (u.path==base.path || u.path.hasPrefix(base.path+"/")),
              u.path==u.resolvingSymlinksInPath().path,!identity.isEmpty,diskIdentity(u)==identity else{return false}
        return true
    }
}
extension Index{
    mutating func scanExternal(_ settings:Sources){
        let locations=settings.rootsForScan()
        for kind in Origin.allCases where settings.enabled(kind) && settings.url(kind) != nil && !locations.contains(where:{$0.0==kind}){
            details[kind]=OriginSummary(issue:"请重选文件夹")
        }
        var seen=Set(entries.filter{$0.previewable}.map(\.identity))
        var reserved=Set(Origin.allCases.compactMap{settings.url($0)?.standardizedFileURL.path})
        reserved.insert(root.path)
        var visited=Set<String>()
        for (kind,base) in locations {
            guard visited.insert(base.path).inserted else{details[kind]=OriginSummary(issue:"目录重复");continue}
            var status=OriginSummary(mainPath:base.path)
            var failed=false
            do{_ = try manager.contentsOfDirectory(atPath:base.path)}
            catch{status.issue=manager.fileExists(atPath:base.path) ? "需要授权":"目录不可用";details[kind]=status;continue}
            let keys:Set<URLResourceKey>=[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.isAliasFileKey,.isPackageKey,.creationDateKey,.contentModificationDateKey,.fileSizeKey,.ubiquitousItemDownloadingStatusKey]
            guard let walker=manager.enumerator(at:base,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,_ in failed=true;return true}) else{status.issue="需要授权";details[kind]=status;continue}
            status.verified=true
            var dirs=Set<String>()
            func add(_ source:URL,_ path:String,_ type:String,_ meta:URLResourceValues?,_ label:Origin,_ index:inout Index){
                let dir=path==kind.rawValue ? "":(path as NSString).deletingLastPathComponent
                index.entries.append(Entry(identity:diskIdentity(source),path:path,type:type,id:index.urls.count,name:path==kind.rawValue ? kind.rawValue:source.lastPathComponent,parent:dir,searchKey:normalized(label.rawValue+" "+path),modified:meta?.contentModificationDate,bytes:meta?.fileSize,externalURL:source,sourceBase:base,origin:label,created:meta?.creationDate))
                index.urls.append(source)
            }
            add(base,kind.rawValue,"dir",nil,kind,&self)
            dirs.insert(kind.rawValue)
            while let file=walker.nextObject() as? URL{
                guard let v=try? file.resourceValues(forKeys:keys) else{failed=true;continue}
                if v.isSymbolicLink==true || v.isAliasFile==true || v.isPackage==true {walker.skipDescendants();continue}
                if v.isDirectory==true{
                    if reserved.contains(file.path) || Sources.skipDirectory(file,under:base){walker.skipDescendants()}
                    continue
                }
                guard v.isRegularFile==true,Sources.accept(file),v.ubiquitousItemDownloadingStatus != .notDownloaded,
                      (v.fileSize ?? 0)>0,file.path==file.resolvingSymlinksInPath().path else{continue}
                let id=diskIdentity(file)
                guard !id.isEmpty,settings.hiddenFiles?.contains(id) != true,seen.insert(id).inserted else{continue}
                let label=(kind.attachment || kind == .vault) ? kind:(Origin.identify(file,under:base) ?? kind)
                guard settings.enabled(label) else{continue}
                let parts=file.path.dropFirst(base.path.count).split(separator:"/").map(String.init)
                var folder=base,logical=kind.rawValue
                for part in parts.dropLast(){
                    folder=folder.appendingPathComponent(part);logical+="/"+part
                    if dirs.insert(logical).inserted{add(folder,logical,"dir",nil,kind,&self)}
                }
                add(file,logical+"/"+file.lastPathComponent,"file",v,label,&self)
            }
            if failed{status.issue="部分目录不可读"}
            details[kind]=status
        }
        for file in entries where file.previewable {
            if let label=file.origin{details[label,default:OriginSummary()].count+=1}
        }
    }
}

extension Relations {
    func openSources(){showSources=true;pane = .settings}
}
extension Model {
    var watchURLs:[URL]{
        let all=roots.map{root.appendingPathComponent($0,isDirectory:true)}+sources.rootsForScan().map{$0.1}.filter{manager.fileExists(atPath:$0.path)}
        return all.filter{url in !all.contains(where:{url.path.hasPrefix($0.path+"/")})}
    }
    func updateSource(_ kind:Origin,_ on:Bool,chosen:URL?=nil,reset:Bool=false){
        var next=sources
        if let u=chosen{
            guard Sources.validRoot(u,kind),!Origin.allCases.contains(where:{$0 != kind && next.enabled($0) && next.url($0)?.path==u.path}) else{
                let alert=NSAlert();alert.messageText="请选择单独的资料文件夹"
                alert.informativeText="请勿选择整个应用目录、系统目录、资料库或已接入的目录。可选择下载目录中的附件子文件夹。";alert.runModal()
                return
            }
            next.paths[kind.rawValue]=u.path
            next.bookmarks[kind.rawValue]=try? u.bookmarkData(options:.minimalBookmark,includingResourceValuesForKeys:nil,relativeTo:nil)
        }
        if reset {next.paths[kind.rawValue]=nil;next.bookmarks[kind.rawValue]=nil}
        if on {next.excludedNames.remove(kind.rawValue)}else{next.excludedNames.insert(kind.rawValue)}
        if !testing{UserDefaults.standard.set(try? JSONEncoder().encode(next),forKey:Sources.storageKey)}
        if !on || reset || chosen != nil {setTrashGrant(kind,false)}
        sources=next
        if !on && branch==kind.key {choose(allKey)}
        sourcesChanged?()
        refresh()
    }
    func selectFolder(_ kind:Origin){
        let panel=NSOpenPanel()
        panel.title=kind.rawValue+" · 只读索引"
        panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.allowsMultipleSelection=false;panel.canCreateDirectories=false
        panel.resolvesAliases=false
        panel.message=kind.attachment ? "选择已下载的附件文件夹。请勿选择聊天记录、缓存或应用根目录。":"请选择要在本机检索的工作资料目录。"
        panel.prompt="只读接入"
        panel.directoryURL=sources.url(kind) ?? Origin.downloads.defaultURL
        if panel.runModal() == .OK,let u=panel.url{updateSource(kind,true,chosen:u)}
    }
}
struct SourceBadge:View {
    let entry:Entry
    var body:some View{
        if let origin=entry.origin{
            Text(origin.rawValue).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize().help("外部来源 · "+entry.originalURL.path)
        }
    }
}
struct SourcePanel:View{
    @ObservedObject var model:Model
    var body:some View{
        VStack(alignment:.leading,spacing:8){
            Text("左侧开关控制收录。删除原件需按来源单独授权，默认关闭。外部文件不会自动删除或发送给 DeepSeek。").font(.callout).fixedSize(horizontal:false,vertical:true)
            ForEach(Origin.allCases){kind in
                let summary=model.catalog.source.details[kind] ?? OriginSummary()
                let enabled=model.sources.enabled(kind)
                let url=model.sources.url(kind)
                HStack(spacing:10){
                    Toggle("",isOn:Binding(get:{model.sources.enabled(kind)},set:{model.updateSource(kind,$0)})).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    Image(systemName:kind.icon).foregroundStyle(.tint).frame(width:19)
                    VStack(alignment:.leading,spacing:2){
                        Text(kind.rawValue).fontWeight(.medium)
                        Text(url?.path ?? "按接收文件夹名或下载标记识别").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }.help(url?.path ?? "可以选择单独的本地接收目录")
                    Spacer()
                    Text(!enabled ? "已关闭":model.busy ? "扫描中":(!summary.issue.isEmpty ? summary.issue:(summary.verified ? "\(summary.count) 份":"\(summary.count) 份 · 未选专用目录"))).font(.caption).foregroundStyle(.secondary)
                    if kind.attachment || kind == .vault || !summary.issue.isEmpty || model.sources.paths[kind.rawValue] != nil {
                        Button("选择…"){model.selectFolder(kind)}.controlSize(.small)
                    }
                    Toggle("允许删除原件",isOn:Binding(get:{model.trashEnabled(kind)},set:{model.toggleGrant(kind,$0)}))
                        .toggleStyle(.checkbox).controlSize(.small).fixedSize()
                        .disabled(!enabled || model.sources.grantScope(kind)==nil || model.editingFiles)
                        .help("仅授权删除「"+kind.rawValue+"」的原件，每次仍需确认")
                    if model.sources.paths[kind.rawValue] != nil{
                        Button{model.updateSource(kind,enabled,reset:true)}label:{Image(systemName:"arrow.uturn.backward")}.buttonStyle(.plain).help("恢复默认来源")
                    }
                }
            }
            Divider()
            if let ids=model.sources.hiddenFiles,!ids.isEmpty {
                Button("重新收录已排除的 \(ids.count) 项"){model.setHiddenFiles([])}
            }
            Text("微信、飞书只读取已保存的文件。按来源计数，每份只计一次。无标记文件按所在目录归类。聊天数据库、应用缓存、隐藏文件、链接及未下载的云文件不参与。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
}
