import AppKit
import CoreServices

// Event delivery and coalescing are on the main queue. Scans run off it.
final class LibraryWatcher {
    private var stream:FSEventStreamRef?
    private var pending:DispatchWorkItem?
    private var first:Date?
    let change:()->Void
    init(_ change:@escaping ()->Void) {self.change=change}
    func start(_ urls:[URL])->Bool {
        stop()
        var context=FSEventStreamContext(version:0,info:Unmanaged.passUnretained(self).toOpaque(),retain:nil,release:nil,copyDescription:nil)
        let flags=kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagUseCFTypes
        let callback:FSEventStreamCallback={_,ptr,_,raw,_,_ in
            guard let ptr else{return}
            let watcher=Unmanaged<LibraryWatcher>.fromOpaque(ptr).takeUnretainedValue()
            let paths=Unmanaged<NSArray>.fromOpaque(raw).takeUnretainedValue() as? [String] ?? []
            if paths.isEmpty || paths.contains(where:watcher.relevant) {watcher.schedule()}
        }
        guard let s=FSEventStreamCreate(nil,callback,&context,urls.map{$0.path} as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.22,FSEventStreamCreateFlags(flags)) else{return false}
        FSEventStreamSetDispatchQueue(s,.main)
        if !FSEventStreamStart(s) {FSEventStreamInvalidate(s);FSEventStreamRelease(s);return false}
        stream=s
        return true
    }
    private func relevant(_ path:String)->Bool{
        // Only apply library exclusions below our own root. An external source
        // or an ancestor of the library can itself be named 02_工程库.
        let prefix=root.path+"/"
        guard path.hasPrefix(prefix) else{return true}
        let parts=path.dropFirst(prefix.count).split(separator:"/").map(String.init)
        guard let branch=parts.first,roots.contains(branch) else{return true}
        let engineering=branch==roots[1]
        for name in parts.dropFirst() {
            if name.hasPrefix(".") || name.hasPrefix("~$") {return false}
            if engineering && (excluded.contains(name) || name.hasPrefix("dist-") || name.hasPrefix("build-")) {return false}
        }
        return true
    }
    private func schedule(){
        pending?.cancel()
        if first == nil {first=Date()}
        let work=DispatchWorkItem{[weak self] in
            self?.first=nil;self?.pending=nil;self?.change()
        }
        pending=work
        DispatchQueue.main.asyncAfter(deadline:.now()+min(0.4,max(0,2+(first?.timeIntervalSinceNow ?? 0))),execute:work)
    }
    func stop(){
        pending?.cancel();pending=nil;first=nil
        if let s=stream {
            FSEventStreamStop(s);FSEventStreamInvalidate(s);FSEventStreamRelease(s);stream=nil
        }
    }
    deinit{stop()}
}

func diskIdentity(_ url:URL)->String {
    var s=stat()
    guard url.withUnsafeFileSystemRepresentation({ lstat($0!,&s) })==0 else{return ""}
    return String(s.st_dev)+"-"+String(s.st_ino)+"-"+String(s.st_birthtimespec.tv_sec)+"-"+String(s.st_birthtimespec.tv_nsec)
}

struct SavedItem:Codable,Equatable,Identifiable {
    var id:String {path}
    var path:String
    var identity:String
    var pinned=false
    var seen:Date=Date()
    var inSidebar:Bool?
    var isFolder:Bool?
    init(_ e:Entry){path=e.path;identity=e.identity;isFolder=e.type=="dir"}
}
struct Shelf:Codable,Equatable {
    var stars=[SavedItem]()
    var recent=[SavedItem]()
    // Optional so pre-topic shelves still decode with their files and pins intact.
    private var savedTopics:[FavoriteTopic]?
    var favoriteOrder:[String]?
    var pinnedLinks:Set<String>?
    var linkDates:[String:Date]?
    mutating func dateLink(_ id:String){
        if linkDates==nil {linkDates=[:]}
        linkDates?[id]=Date()
    }
    var topics:[FavoriteTopic] {savedTopics ?? []}
    mutating func saveTopic(_ rule:RuleSet){
        guard !rule.query.isEmpty,rule.scope != "已选资料",!topics.contains(where:{$0.rule==rule}) else{return}
        savedTopics=[FavoriteTopic(rule:rule)]+topics
        dateLink(rule.favoriteID)
    }
    mutating func removeRule(_ id:String){
        linkDates?[id]=nil
        savedTopics=topics.filter{$0.rule.favoriteID != id}
    }
    static let key="LocalShelf4"
    static func read(_ defaults:UserDefaults)->Shelf {
        guard let data=defaults.data(forKey:key),let shelf=try? JSONDecoder().decode(Self.self,from:data) else{return Self()}
        return shelf
    }
    func write(_ defaults:UserDefaults){
        if let data=try? JSONEncoder().encode(self){defaults.set(data,forKey:Self.key)}
    }
    func contains(_ path:String)->Bool {stars.contains{$0.path==path}}
    func pinned(_ path:String)->Bool {stars.first{$0.path==path}?.pinned ?? false}
    mutating func remove(_ path:String){stars.removeAll{$0.path==path}}
    mutating func star(_ e:Entry){
        if contains(e.path){remove(e.path)} else {stars.append(SavedItem(e))}
    }
    mutating func pin(_ e:Entry){
        var record=stars.first{$0.path==e.path} ?? SavedItem(e);record.pinned.toggle()
        remove(e.path)
        if record.pinned {stars.insert(record,at:0)} else {stars.append(record)}
    }
    mutating func visit(_ e:Entry){
        recent.removeAll{$0.path==e.path}
        recent.insert(SavedItem(e),at:0)
        if recent.count>30 {recent.removeLast(recent.count-30)}
    }
    mutating func reconcile(_ catalog:Catalog) {
        func fix(_ array:[SavedItem])->[SavedItem]{
            var seen=Set<String>()
            return array.compactMap { old in
                var item=old
                if let e=catalog.resolve(old.path,old.identity) {
                    item.path=e.path;item.identity=e.identity;item.isFolder=e.type=="dir"
                }
                return seen.insert(item.path).inserted ? item:nil
            }
        }
        stars=fix(stars);recent=fix(recent)
    }
}
extension Catalog {
    func resolve(_ path:String,_ identity:String)->Entry? {
        if let same=lookup[path],same.identity==identity {return same}
        if !identity.isEmpty,let moved=identities[identity] {return moved}
        return lookup[path]
    }
}
extension Model {
    func mark(_ item:Entry,pin:Bool=false) {
        guard let e=catalog.resolve(item.path,item.identity) else{report("找不到这项资料，请刷新后再试。");return}
        if pin {
            if let row=favorites.first(where:{$0.id==Favorite.item(SavedItem(e),e).id}){
                pinFavorite(row)
            } else {
                shelf.pin(e)
            }
        } else {
            shelf.star(e)
            notifyUser(shelf.contains(e.path) ? "已加入收藏" : "已取消收藏")
        }
    }
    func visit(_ e:Entry,preview:Bool=false){
        // Record recents immediately. Let scheduled learning consume the visit
        // without invalidating the entire graph while Quick Look opens.
        recordingPreview=preview
        defer{recordingPreview=false}
        if !testing || fixture != nil {shelf.visit(e);learning.logFile(e);learning.reflection.visit(e)}
    }
    func navigate(_ e:Entry) {
        if let origin=e.origin,e.path==origin.rawValue{chooseMenu(origin.key);return}
        let parts=e.path.split(separator:"/")
        let next=Location(branch:parts.prefix(2).joined(separator:"/"),sub:e.path)
        if location != next {stack.append(location);future.removeAll()}
        exitFilter();location=next;query="";scope="";rebuild()
        visit(e)
    }
    func validURL(_ item:Entry)->URL? {
        guard let e=catalog.resolve(item.path,item.identity),e.path==item.path,
              catalog.source.urls.indices.contains(e.id) else{return nil}
        if e.isExternal{return e.validExternal() && e.identity==item.identity ? e.originalURL:nil}
        var url=catalog.source.urls[e.id]
        if e.type=="alias" {
            guard let alias=try? URL(resolvingAliasFileAt:url,options:[.withoutUI,.withoutMounting]) else{return nil}
            url=alias
        }
        let real=url.resolvingSymlinksInPath()
        guard roots.contains(where:{real.path.hasPrefix(root.path+"/"+$0+"/") || real.path==root.path+"/"+$0}),
              manager.fileExists(atPath:real.path) else{return nil}
        return real
    }
}

extension Model {
    var syncText:String {
        if busy {return "正在更新"}
        if catalog.source.unreadable>0 {return "部分目录不可读"}
        return (watching || testing ? "自动同步 ":"定时刷新 ")+changed.formatted(date:.omitted,time:.shortened)
    }
    func dragItem(_ entry:Entry,at point:NSPoint)->NSDraggingItem? {
        guard entry.type != "dir",!entry.identity.isEmpty,diskIdentity(entry.originalURL)==entry.identity else{return nil}
        let url=entry.originalURL
        let item=NSDraggingItem(pasteboardWriter:url as NSURL)
        item.setDraggingFrame(NSRect(x:point.x-16,y:point.y-16,width:32,height:32),contents:workspace.icon(forFile:url.path))
        return item
    }
}
extension Model {
    func copyFile(_ file:Entry,to board:NSPasteboard = .general) {
        guard file.previewable else{return}
        guard let url=originalLocation(file) else{report("文件已移动、被替换或暂时无法读取，请刷新后重试。");return}
        board.clearContents()
        guard board.writeObjects([url as NSURL]) else{report("无法拷贝文件，请在访达中查看。");return}
        if board === NSPasteboard.general {notifyUser("已拷贝文件 · "+file.name)}
    }
}
