import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct Entry: Identifiable {
    let identity:String
    let path: String
    let type: String
    let id: Int
    let name: String
    let parent: String
    let searchKey: String
    let modified: Date?
    let bytes: Int?
    var externalURL:URL?
    var sourceBase:URL?
    var origin:Origin?
    var created:Date?

}

#if TEST_BUILD
let testing = true
let fixture: URL? = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("build", isDirectory:true)
    .appendingPathComponent("AtlasTests-" + UUID().uuidString, isDirectory: true)
#else
let testing = false
let fixture: URL? = nil
#endif
let root = fixture ?? FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/app.mindmyfiles.mac/Library", isDirectory: true)
let roots = ["01_资料库","02_工程库"]
let allowed = Set("pdf pptx ppt xlsx xls csv doc docx pages keynote key numbers html htm jpg jpeg png gif webp mp4 m4v mov mp3 m4a wav md txt rtf xml heic textclipping".split(separator: " ").map(String.init))
let excluded = Set([".git","node_modules","__pycache__","vendor","venv","dist","build","coverage","backups","data","target","site-packages","DerivedData"])

let manager = FileManager.default
let workspace = NSWorkspace.shared

struct Index {
    var entries: [Entry] = []
    var urls: [URL] = []
    var unreadable = 0
    var details=[Origin:OriginSummary]()
    mutating func add(_ url: URL, type: String, meta: URLResourceValues? = nil) {
        let relative = url.path.dropFirst(root.path.count + 1)
        entries.append(Entry(identity:diskIdentity(url),path:String(relative),type:type,id:urls.count,name:url.lastPathComponent,
                             parent:String(relative.dropLast(url.lastPathComponent.count+1)),
                             searchKey:normalized(String(relative)),modified:meta?.contentModificationDate,bytes:meta?.fileSize,created:meta?.creationDate))
        urls.append(url)
    }
    mutating func scan() {
        let keys: Set<URLResourceKey> = [.isDirectoryKey,.isSymbolicLinkKey,.isAliasFileKey,.isPackageKey,.isRegularFileKey,.creationDateKey,.contentModificationDateKey,.fileSizeKey]
        for name in roots {
            let url = root.appendingPathComponent(name,isDirectory:true)
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                unreadable += 1
                continue
            }
            add(url,type:"dir")
            let engineering = name == roots[1]
            var errors = 0
            let walker = manager.enumerator(at:url, includingPropertiesForKeys: Array(keys),options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,_ in errors += 1; return true})
            while let item = walker?.nextObject() as? URL {
                guard let meta = try? item.resourceValues(forKeys:keys) else { errors += 1; continue }
                let file = item.lastPathComponent
                if meta.isSymbolicLink == true || file.hasPrefix("~$") {continue}
                if meta.isDirectory == true && meta.isPackage != true {
                    if engineering && (excluded.contains(file) || file.hasPrefix("dist-") || file.hasPrefix("build-")) {
                        walker?.skipDescendants()
                        continue
                    }
                    add(item,type:"dir")
                } else if meta.isAliasFile == true {
                    add(item,type:"alias",meta:meta)
                } else if meta.isRegularFile == true || meta.isPackage == true {
                    let suffix=item.pathExtension.lowercased()
                    if engineering && !allowed.contains(suffix) && !["zip","py","js","cjs","mjs","ts","tsx","jsx","swift","css","sh","yml","yaml"].contains(suffix) {continue}
                    add(item,type:allowed.contains(suffix) ? "file" : "reveal",meta:meta)
                }
            }
            unreadable += errors
        }
    }
}

func normalized(_ value:String)->String {
    value.precomposedStringWithCompatibilityMapping.lowercased().filter {
        !$0.isWhitespace && !"_./-".contains($0)
    }
}

func display(_ name:String)->String {
    let s = name.replacingOccurrences(of:"（替身）",with:"")
    return s.count>3 && s.prefix(2).allSatisfy(\.isNumber) && s.dropFirst(2).first=="_" ? String(s.dropFirst(3)) : s
}

struct Location:Equatable {
    var branch:String
    var sub:String
    static var start:Location {
        if !testing, let saved=UserDefaults.standard.stringArray(forKey:"LastLocation"),saved.count==2 {
            return Location(branch:saved[0],sub:saved[1])
        }
        let key=testing ? roots[0]:NavKey.everywhere
        return Location(branch:key,sub:key)
    }
}

struct Group:Identifiable {
    let id:String
    let files:[Entry]
}

struct Catalog {
    var source=Index()
    var folders=[String:Entry]()
    var children=[String:[Entry]]()
    var counts=[String:Int]()
    var items=[Entry]()
    var updates=[RecentUpdate]()
    var todayUpdates=0
    var ordered=[Entry]()
    var lookup=[String:Entry]()
    var identities=[String:Entry]()
    init() {}
    var allCount:Int {items.filter{$0.path.hasPrefix(roots[0]+"/") || $0.isExternal}.count}
    var visibleRoots:[String]{roots+Origin.allCases.map(\.rawValue).filter{folders[$0] != nil}}
    init(scanning:Bool,sources:Sources=Sources.load()) {
        source.scan()
        source.scanExternal(sources)
        ordered=source.entries.sorted{$0.path.localizedStandardCompare($1.path) == .orderedAscending}
        for file in ordered {
            lookup[file.path]=file
            if !file.identity.isEmpty {identities[file.identity]=file}
            if file.type=="dir" {
                folders[file.path]=file
                children[file.parent,default:[]].append(file)
            } else {
                items.append(file)
                var part=file.parent
                while !part.isEmpty {
                    counts[part,default:0]+=1
                    part=(part as NSString).deletingLastPathComponent
                }
            }
        }
        let now=Date(),calendar=Calendar.current
        updates=RecentUpdate.collect(items,now:now,calendar:calendar)
        todayUpdates=updates.prefix{calendar.isDate($0.time,inSameDayAs:now)}.count
        let order=["10_项目","20_经营与职责","30_知识与学习","40_工程入口","00_存入","00_待归位","90_归档"]
        children[roots[0]]?.sort{(order.firstIndex(of:$0.name) ?? 99) < (order.firstIndex(of:$1.name) ?? 99)}
    }
}

@MainActor final class Model:ObservableObject {
    let learning=Learning()
    var loaded88=false
    @Published var insights=Insights()
    @Published var smart = testing ? args.contains("--sources-test") : !UserDefaults.standard.bool(forKey:"sourceSections88")
    var smartKeys:[String] { categoryCounts.keys.sorted{a,b in
        if a.contains("未索引") != b.contains("未索引"){return b.contains("未索引")}
        if a.contains("其他资料") != b.contains("其他资料"){return b.contains("其他资料")}
        return categoryCounts[a]==categoryCounts[b] ? a<b : categoryCounts[a]!>categoryCounts[b]!
    }}
    @Published var sources=Sources.load()
    var sourcesChanged:(()->Void)?
    weak var searchEngine:Relations?
    var searchable=[String:String]()
    func receiveIndex(_ docs:[Clip]){
        searchable=Dictionary(docs.map{($0.e.path,$0.key)},uniquingKeysWith:{a,_ in a})
        updateTopics(docs)
        if searchActive{rebuild()}
        learning.schedule()
    }
    var unified:Bool{!testing || args.contains("--sources-test")}
    var allKey:String{unified ? NavKey.everywhere:roots[0]}
    @Published var focus=NavKey.initial {
        didSet{if !testing && oldValue != focus {UserDefaults.standard.set(focus,forKey:NavKey.defaultsKey)}}
    }
    @Published var topics=TopicIndex()
    @Published var moreTopics=false
    @Published var collapsedGroups=Set<String>()
    var categoryCounts=[String:Int]()
    var lastGroupsKey=[String]()
    @Published var location=Location.start {
        didSet {
            if !testing && location != oldValue {
                UserDefaults.standard.set([location.branch,location.sub],forKey:"LastLocation")
            }
        }
    }
    @Published var updateFilter=UpdateFilter(){
        didSet {
            guard oldValue != updateFilter,branch==NavKey.updates else{return}
            if batch.active {finishSelection()}
            hoveredFile=nil
            highlight=nil
        }
    }
    @Published var favoriteView=FavoriteViewState(){
        didSet {
            guard oldValue != favoriteView else{return}
            if batch.active {finishSelection()}
            hoveredFile=nil
            highlight=nil
        }
    }
    var recordingPreview=false
    @Published var shelf:Shelf = testing ? Shelf():Shelf.read(.standard) {
        didSet {
            guard shelf != oldValue else{return}
            if !testing {shelf.write(.standard)}
            if !applyingScan && shelf.stars != oldValue.stars {
                let removed=Set(oldValue.stars.map(\.path)).subtracting(shelf.stars.map(\.path))
                if !removed.isEmpty {
                    let keys=Set(oldValue.stars.filter{removed.contains($0.path)}.map{NavKey.tag("文件",$0.identity)})
                    let remaining=focus.filter{!removed.contains($0) && !keys.contains($0)}
                    if remaining != focus {focus=remaining}
                }
            }
            if !applyingScan && !recordingPreview && (oldValue.recent != shelf.recent || oldValue.stars != shelf.stars) {
                DispatchQueue.main.async{[weak self] in self?.refreshTopics?()}
            }
            if !applyingScan && !searchActive && [NavKey.favorites,NavKey.recent].contains(branch){rebuild()}
        }
    }
    var refreshTopics:(()->Void)?
    var preview:((Entry)->Void)?
    var closeShelf:(()->Void)?
    var openTopic:((FavoriteTopic)->Void)?
    var openSaved:((Entry)->Void)?
    var toGraph:((Entry)->Void)?
    var toColumns:((Entry)->Void)?
    @Published var batch=FileSelection()
    @Published var editingFiles=false
    @Published var fileUndo:FileUndo?
    @Published var trashGrants:[String:String]=testing ? [:]:(UserDefaults.standard.dictionary(forKey:"explicitTrashSources.v1") as? [String:String] ?? [:])
    let rowViews=NSHashTable<FileTarget>.weakObjects()
    var taskRowsExpanded=false
    var scopeFiles:((Bool)->[Entry])?
    var singleEntry:(()->Entry?)?
    @Published var highlight:String?
    @Published var revealSerial=0
    var hoveredFile:String?
    var pendingRefresh=false
    var applyingScan=false
    var watching=false
    @Published var busy=false
    @Published var filtering=false
    @Published var query="" {didSet{filtering=false}}
    @Published var scope=""
    @Published var groups:[Group]=[]
    @Published var actionHint=""
    @Published var message=""
    var onError:((String)->Bool)?
    func report(_ text:String) {
        if onError?(text) != true {message=text}
    }
    @Published var changed=Date()
    @Published var order=0
    var catalog=Catalog()
    var count=0
    var scopes=[String:Int]()
    var stack=[Location]()
    var future=[Location]()
    var updateToolbar:(()->Void)?
    var indexed:(([Entry])->Void)?
    var complete:(()->Void)?
    var tests:[String]=[]
    var searchActive:Bool {!query.isEmpty || filtering}
    var cancelSearchInput:(()->Void)?
    func exitFilter(){
        cancelSearchInput?()
        if let r=searchEngine {
            r.rule=RuleSet()
            r.columnScope=""
            r.board.pick=nil
            r.board.inspectID=nil
        }
    }
    var branch:String {location.branch}
    var sub:String {location.sub}
    var heading:String {
        if searchActive {return scope.isEmpty ? "搜索结果" : display(catalog.folders[scope]?.name ?? "")}
        if useSmart || (virtual && sub==branch){return shortcutLabel}
        return display(catalog.folders[sub]?.name ?? "MindDots")
    }
    func refresh(){
        guard !busy else{pendingRefresh=true;return}
        busy=true
        let configuration=sources
        DispatchQueue.global(qos:.userInitiated).async {
            let next=Catalog(scanning:true,sources:configuration)
            DispatchQueue.main.async {
                if self.sources != configuration{self.busy=false;self.pendingRefresh=false;self.refresh();return}
                var delta=[String:String]()
                for old in self.catalog.ordered where next.lookup[old.path]?.identity != old.identity {
                    if let moved=next.identities[old.identity],old.path != moved.path {delta[old.path]=moved.path}
                }
                if let path=self.highlight,let replacement=delta[path]{self.highlight=replacement}
                self.applyingScan=true
                if let path=self.highlight,next.lookup[path]?.identity != self.catalog.lookup[path]?.identity {self.highlight=nil}
                if self.batch.active && !self.editingFiles && self.batch.rows.values.contains(where:{file in
                    guard let fresh=next.lookup[file.path] else{return true}
                    return fresh.identity != file.identity || fresh.originalURL.path != file.originalURL.path
                }) {self.finishSelection()}
                self.catalog=next
                if let day=self.updateFilter.day,!next.updates.contains(where:{$0.day==day}){
                    self.updateFilter.day=nil
                }
                var saved=self.shelf
                saved.reconcile(next)
                // Mirror legacy file and folder shortcuts so every star and bulk
                // operation sees them. Keep unresolved references for later scans.
                for key in self.focus {
                    let entry=key.hasPrefix("@文件:") ? next.identities[NavKey.title(key)]:next.folders[delta[key] ?? key]
                    if let entry,!saved.contains(entry.path) {saved.star(entry)}
                }
                if saved != self.shelf {self.shelf=saved}
                if !delta.isEmpty {
                    func moved(_ loc:Location)->Location {
                        let sub=delta[loc.sub] ?? loc.sub
                        let base=delta[loc.branch] ?? loc.branch
                        if base.hasPrefix("@") || sub==base || sub.hasPrefix(base+"/"){return Location(branch:base,sub:sub)}
                        return Location(branch:sub.split(separator:"/").prefix(2).joined(separator:"/"),sub:sub)
                    }
                    let pins=self.focus.map{delta[$0] ?? $0}
                    if pins != self.focus {self.focus=pins}
                    self.location=moved(self.location)
                    self.stack=self.stack.map(moved);self.future=self.future.map(moved)
                }
                if !self.virtual {
                    if next.folders[self.branch]==nil {
                        let first=next.folders[roots[0]] == nil ? roots[1]:self.allKey
                        self.location=Location(branch:first,sub:first)
                    } else if next.folders[self.sub]==nil {self.location.sub=self.branch}
                }
                self.changed=Date()
                self.busy=false
                self.rebuild()
                self.applyingScan=false
                self.indexed?(next.items)
                self.complete?()
                if self.pendingRefresh {self.pendingRefresh=false;self.refresh()}
            }
        }
    }
    func choose(_ path:String, subfolder:Bool=false){
        exitFilter()
        if path==NavKey.updates && !subfolder {updateFilter=UpdateFilter();hoveredFile=nil}
        if path==NavKey.favorites && !subfolder {resetFavorites()}
        highlight=nil
        let next=Location(branch:subfolder ? branch : path,sub:path)
        if next != location {stack.append(location);future.removeAll()}
        location=next
        if !virtual,let e=catalog.folders[path] {visit(e)}
        query=""
        scope=""
        rebuild()
    }
    func history(back:Bool){
        cancelSearchInput?()
        if searchActive {search("");return}
        var list=back ? stack : future
        while let next=list.popLast() {
            guard next.branch.hasPrefix("@") || catalog.folders[next.sub] != nil else{continue}
            if back {future.append(location);stack=list}
            else {stack.append(location);future=list}
            location=next
            rebuild()
            return
        }
        if back {stack=[]} else {future=[]}
        updateToolbar?()
    }
    func search(_ input:String) {
        if input.isEmpty {exitFilter()}
        highlight=nil
        query=input.trimmingCharacters(in:.whitespacesAndNewlines)
        scope=""
        rebuild()
    }
    func scopeKey(_ entry:Entry)->String {entry.searchScope}
    func resetGroupSelection(){
        let key=[branch,sub,query,scope]
        if key != lastGroupsKey {
            collapsedGroups=[];lastGroupsKey=key
            if batch.active && searchEngine?.rule.scope != "已选资料" {finishSelection()}
        }
    }
    func rebuild(){
        scopes=[:]
        // Finder-style directory browsing has always allowed a fresh global search.
        // A virtual topic, favorite list or source remains an explicit constraint.
        let constrained = (virtual || query.isEmpty) && ((branch != NavKey.everywhere && branch != allKey) || sub != branch)
        let base = virtual ? virtualItems():catalog.items.filter{$0.path.hasPrefix(sub+"/")}
        let paths:Set<String>? = constrained ? Set(base.map(\.path)):nil
        if let r=searchEngine,r.navigationPaths != paths {r.navigationPaths=paths}
        var results=base
        if searchActive {
            results=matchingEntries()
            if let paths {results.removeAll{!paths.contains($0.path)}}
            for entry in results {scopes[scopeKey(entry), default:0]+=1}
            if scopes[scope]==nil && searchEngine?.rule.query != query {scope=""}
            if !scope.isEmpty {results=results.filter{scopeKey($0)==scope}}
        }
        resetGroupSelection()
        count=results.count
        var arranged=groupEntries(results,order:order,insights:insights)
        if !searchActive && order==0 && [NavKey.favorites,NavKey.recent].contains(branch){
            var positions=[String:Int]()
            for (i,file) in results.enumerated() where positions[file.parent]==nil{positions[file.parent]=i}
            arranged.sort{positions[$0.id]! < positions[$1.id]!}
        }
        groups=arranged
        updateToolbar?()
    }
    // The system "Reveal in Finder" service can time out even when Finder
    // itself is responsive. Select directly, without re-sending that service.
    func showInFinder(_ url:URL) -> String {
        if testing { tests.append("reveal"); return "" }
        if let finder=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder").first {
            NSApp.yieldActivation(to:finder)
        }
        if workspace.selectFile(url.path, inFileViewerRootedAtPath:"") { return "" }
        if workspace.open(url.deletingLastPathComponent()) {
            return "已打开所在文件夹，访达未能选中「"+url.lastPathComponent+"」。"
        }
        return "无法打开访达，请检查原始位置。\n"+url.path
    }
    func act(_ item:Entry,reveal:Bool=false) {
        if reveal && item.type != "alias" {
            guard let file=originalLocation(item) else {
                report("原文件已移动、被替换或无法访问，正在刷新目录。")
                refresh()
                return
            }
            let error=showInFinder(file)
            if !error.isEmpty { report(error) }
            else if !testing { visit(item) }
            return
        }
        guard let real=validURL(item) else {
            report("文件已移动或不在库内，正在刷新目录。");refresh();return
        }
        let info=try? real.resourceValues(forKeys:[.isDirectoryKey,.isPackageKey])
        let directory=info?.isDirectory==true && info?.isPackage != true
        let locate=reveal || (!directory && !allowed.contains(real.pathExtension.lowercased()))
        if testing {
            tests.append(locate ? "reveal" : directory ? "folder" : workspace.urlForApplication(toOpen:real) != nil ? "file" : "no-app")
        } else if locate || !workspace.open(real) {
            let error=showInFinder(real)
            if error.isEmpty { visit(item) } else { report(error) }
        } else {visit(item)}
    }
    func folder(_ path:String){
        if let entry=catalog.folders[path] {act(entry)}
    }
}

extension Model {
    func originalLocation(_ entry:Entry) -> URL? {
        guard !entry.identity.isEmpty, let url=validURL(entry),
              url.standardizedFileURL.path == entry.originalURL.standardizedFileURL.path,
              diskIdentity(url) == entry.identity else { return nil }
        return url
    }
}

func groupEntries(_ results:[Entry],order:Int,insights:Insights)->[Group] {
    let byFolder=Dictionary(grouping:results,by:{$0.parent})
    var arranged=byFolder.map{key,files in
        Group(id:key,files:order==0 ? files : insights.sorted(files,order))
    }
    arranged.sort{
        if order==2 {
            let a=$0.files.first?.bytes ?? 0,b=$1.files.first?.bytes ?? 0
            if a != b{return a>b}
        }
        if order==3 {
            let a=insights.scores[$0.files.first?.path ?? ""] ?? 0,b=insights.scores[$1.files.first?.path ?? ""] ?? 0
            if a != b{return a>b}
        }
        if order==1 || order==3 {
            let first=$0.files.first?.modified ?? .distantPast,second=$1.files.first?.modified ?? .distantPast
            if first != second {return first>second}
        }
        return $0.id.localizedStandardCompare($1.id) == .orderedAscending
    }
    return arranged
}
