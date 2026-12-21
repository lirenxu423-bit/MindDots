import Foundation
import SQLite3
import CryptoKit
struct AtlasError:LocalizedError{
    var errorDescription:String?
    init(_ s:String){errorDescription=s}
}
final class Ledger {
    private var db:OpaquePointer?
    let base:URL
    init(_ path:URL)throws{
        base=path
        try manager.createDirectory(at:path,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard sqlite3_open_v2(path.appendingPathComponent("index.sqlite").path,&db,SQLITE_OPEN_CREATE|SQLITE_OPEN_READWRITE|SQLITE_OPEN_FULLMUTEX,nil)==SQLITE_OK else{throw AtlasError("本地索引无法打开")}
        sqlite3_busy_timeout(db,3000)
        try sql("PRAGMA journal_mode=WAL; CREATE TABLE IF NOT EXISTS cache(k TEXT PRIMARY KEY,v BLOB NOT NULL);")
    }
    deinit{sqlite3_close(db)}
    func sql(_ s:String)throws{
        guard sqlite3_exec(db,s,nil,nil,nil)==SQLITE_OK else{throw AtlasError("索引更新失败，请检查磁盘空间")}
    }
    func discardAbsent(_ keys:Set<String>) throws {
        var stale=[String]()
        var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,"SELECT k FROM cache WHERE k LIKE 'doc:%'",-1,&stmt,nil)==SQLITE_OK else{return}
        while sqlite3_step(stmt)==SQLITE_ROW {
            let k=String(cString:sqlite3_column_text(stmt,0))
            if !keys.contains(k){stale.append(k)}
        }
        sqlite3_finalize(stmt)
        for key in stale {
            guard sqlite3_prepare_v2(db,"DELETE FROM cache WHERE k=?",-1,&stmt,nil)==SQLITE_OK else{return}
            key.withCString{p in
                sqlite3_bind_text(stmt,1,p,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
                _ = sqlite3_step(stmt)
                sqlite3_finalize(stmt)
            }
        }
    }
    func put<T:Encodable>(_ k:String,_ value:T)throws{
        let data=try JSONEncoder().encode(value)
        var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,"INSERT OR REPLACE INTO cache VALUES (?,?)",-1,&stmt,nil)==SQLITE_OK else{throw AtlasError("索引不可用")}
        defer{sqlite3_finalize(stmt)}
        let result=k.withCString{p in data.withUnsafeBytes{b -> Int32 in
            sqlite3_bind_text(stmt,1,p,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
            sqlite3_bind_blob(stmt,2,b.baseAddress,Int32(data.count),unsafeBitCast(-1,to:sqlite3_destructor_type.self))
            return sqlite3_step(stmt)
        }}
        if result != SQLITE_DONE {throw AtlasError("无法保存索引")}
    }
    func get<T:Decodable>(_ k:String,_ type:T.Type)throws->T?{
        var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,"SELECT v FROM cache WHERE k=?",-1,&stmt,nil)==SQLITE_OK else{throw AtlasError("索引不可用")}
        defer{sqlite3_finalize(stmt)}
        return try k.withCString{p -> T? in
            sqlite3_bind_text(stmt,1,p,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
            let code=sqlite3_step(stmt)
            if code==SQLITE_DONE{return nil}
            guard code==SQLITE_ROW,let bytes=sqlite3_column_blob(stmt,0) else{throw AtlasError("读取索引失败")}
            return try JSONDecoder().decode(type,from:Data(bytes:bytes,count:Int(sqlite3_column_bytes(stmt,0))))
        }
    }
}
func fingerprint(_ u:URL)->String?{
    guard let f=try? FileHandle(forReadingFrom:u) else{return nil}
    defer{try? f.close()}
    var h=SHA256()
    do{while let data=try f.read(upToCount:1024*1024),!data.isEmpty{h.update(data:data)}}
    catch{return nil}
    return h.finalize().map{String(format:"%02x",$0)}.joined()
}
struct Batch {
    var docs=[Clip]()
    var shortcuts=[Clip]()
    var refreshed=0
    var newIDs=Set<String>()
    var changedIDs=Set<String>()
    var missing=0
}
func version(_ e:Entry)->String {String(e.modified?.timeIntervalSince1970 ?? 0)+"/"+String(e.bytes ?? 0)+"/"+(e.name as NSString).pathExtension.lowercased()}
func stillCurrent(_ e:Entry)->Bool{
    let u=e.originalURL
    guard !e.identity.isEmpty,diskIdentity(u)==e.identity,u.resolvingSymlinksInPath().path==u.path,
          let meta=try? u.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey]) else{return false}
    return meta.contentModificationDate==e.modified && meta.fileSize==e.bytes
}
func indexDocs(_ entries:[Entry],_ db:Ledger,_ aliases:[String:String],rebuild:Bool=false,previous:[String:Clip]=[:],progress:((Int,Int)->Void)?=nil)throws->Batch {
    var batch=Batch()
    let started=try db.get("started",Bool.self) ?? false
    // Keep the shortcut itself in this scan's browsing snapshot. Never read or index its target.
    batch.shortcuts=entries.compactMap{e in
        guard e.isShortcut,e.path.hasPrefix(roots[0]+"/") else{return nil}
        return Clip(e:e,raw:Extracted(stamp:"",text:"",prior:e.path),key:e.searchKey)
    }
    let rows=entries.filter{$0.canGraph}
    let sizes=Dictionary(grouping:rows,by:{$0.bytes ?? -1})
    var ids=Set<String>()
    for (i,e) in rows.enumerated(){
        if i%15==0{progress?(i,rows.count)}
        guard ids.insert(e.identity.isEmpty ? e.path:e.identity).inserted else{continue}
        let url=e.originalURL
        if e.isExternal && !e.validExternal(){batch.missing+=1;continue}
        let k="doc:"+(e.identity.isEmpty ? e.path:e.identity)
        let old=try db.get(k,Extracted.self)
        let rec=version(e)
        var raw=old ?? Extracted(stamp:rec,text:"",first:started ? Date():nil,prior:e.path)
        let reparse=old?.stamp != rec || rebuild
        if reparse {
            guard stillCurrent(e) else{batch.missing+=1;continue}
            raw.text=autoreleasepool{extract(url)}
            raw.hash=nil;raw.stamp=rec;batch.refreshed+=1
            if started && old==nil {batch.newIDs.insert(e.identity)}
            else if let old,raw.text != old.text {batch.changedIDs.insert(e.identity)}
        }
        let ext=url.pathExtension.lowercased()
        let migrate=PageIndex.formats.contains(ext) && (reparse || raw.book?.formatVersion != PageIndex.format)
        if migrate {
            guard stillCurrent(e) else{batch.missing+=1;continue}
            raw.book=autoreleasepool{PageIndex.read(url,ext)}
        }else if reparse{raw.book=nil}
        if raw.hash==nil,let bytes=e.bytes,bytes>0,(sizes[bytes]?.count ?? 0)>1 {raw.hash=fingerprint(url)}
        if reparse || migrate || raw.prior != e.path || old?.hash != raw.hash {
            guard stillCurrent(e) else{batch.missing+=1;continue}
            raw.prior=e.path
            try db.put(k,raw)
        }
        var d=Clip(e:e,raw:raw)
        if !migrate,let known=previous[d.id],known.raw.stamp==raw.stamp,
           known.raw.book?.pages.filter({$0.ocr}).count==raw.book?.pages.filter({$0.ocr}).count {
            d.pageText=known.pageText
        }else{d.pageText=raw.book?.searchText ?? PageText()}
        d.local=derive(d,aliases:aliases)
        batch.docs.append(d)
    }
    if !rows.isEmpty && batch.missing==0 {try db.discardAbsent(Set(ids.map{"doc:"+$0}))}
    if !started && !batch.docs.isEmpty {try db.put("started",true)}
    return batch
}
struct RuleSet:Codable,Equatable{
    var filters=[String:Set<String>]()
    var query=""
    var scope="全部资料"
    var chosen=""
    // Present only in saved presets. Older saved searches use the whole library.
    var savedBranch:String?
    var savedSub:String?
    var savedScope:String?
    var reachLimit:Int?  // nil keeps the full association range for legacy favorites.
    var pathOrder:[String]?
    var intent:Bool?
    mutating func toggle(_ a:String,_ v:String){
        if filters[a]?.contains(v)==true {
            filters[a]?.remove(v)
            if filters[a]?.isEmpty==true {filters[a]=nil}
        } else {filters[a,default:[]].insert(v)}
        var order=(pathOrder ?? []).filter{filters[$0] != nil}
        for name in filters.keys.sorted() where !order.contains(name){order.append(name)}
        pathOrder=order.isEmpty ? nil:order
        chosen=""
    }
    func fits(_ d:Clip)->Bool{
        if !filters.allSatisfy({!$0.value.isDisjoint(with:d.values($0.key))}) {return false}
        return query.split(whereSeparator:{$0.isWhitespace}).allSatisfy{let k=normalized(String($0));return d.key.contains(k) || d.pageText.contains(k)}
    }
}
struct PinnedTopic: Codable, Hashable {
    let name: String
    let axis: String?
    var rule: RuleSet {
        if let axis { return RuleSet(filters:[axis:[name]]) }
        return RuleSet(query:name)
    }
}

struct Notes:Codable {
    // Optional so existing ledgers and exported corrections still decode.
    var pinnedTopics: [PinnedTopic]?
    var pins: [PinnedTopic] { pinnedTopics ?? [] }
    mutating func pinTopic(_ value:String, axis:String? = nil) {
        let name = squash(value)
        guard !name.isEmpty, !pins.contains(where: {
            $0.axis == axis && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }) else { return }
        pinnedTopics = pins + [PinnedTopic(name:name, axis:axis)]
    }
    mutating func removeDefaultExample() {
        // Filters created with the picker also have pathOrder. Keep user rules.
        if saved["小红书复盘"] == RuleSet(filters:["渠道":["小红书"],"材料类型":["复盘"]]) {
            saved["小红书复盘"] = nil
        }
    }
    var plus=[String:[Edge]]()
    var minus=[String:Set<String>]()
    var saved=[String:RuleSet]()
    var aliases=[String:String]()
}
struct Answer:Codable {
    var summary:String
    var edges:[Edge]
}
struct Preferences:Codable {
    var folder=""
    var excluded=""
    var monthly=10.0
    var limit=10
    var from:Date?
    var month=""
    var calls=0
    var tokens=0
    var cost=0.0
    var automatic=false
    var automaticEdits=false
    var enabled=false
    var askCloud:Bool?
    var askFolder:String?
    mutating func rollover(){
        let c=Calendar(identifier:.gregorian).dateComponents([.year,.month],from:Date())
        let t=String(c.year ?? 0)+"-"+String(c.month ?? 0)
        if month != t {month=t;calls=0;tokens=0;cost=0}
    }
}
extension Clip {
    mutating func apply(_ notes:Notes,_ ai:Answer?) {
        tags=[];suggestions=[];summary=ai?.summary ?? "";hasAI=ai != nil
        let skip=notes.minus[id] ?? []
        for edge in (notes.plus[id] ?? [])+local {
            if !skip.contains(edge.id) && !tags.contains(where:{$0.id==edge.id}) {tags.append(edge)}
        }
        for var edge in ai?.edges ?? [] {
            guard !skip.contains(edge.id),!tags.contains(where:{$0.id==edge.id}) else{continue}
            edge.why="DeepSeek · "+edge.why
            if ["项目","品牌","部门","提及"].contains(edge.axis) || !tags.filter({$0.axis==edge.axis}).isEmpty {suggestions.append(edge)}
            else {tags.append(edge)}
        }
        conflict = !values("提及").isEmpty && values("品牌").isEmpty
        key=normalized(([e.path,summary,raw.text]+tags.map(\.value)).joined(separator:" "))
    }
}
