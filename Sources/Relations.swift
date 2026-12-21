import SwiftUI
import AppKit
enum Pane:String,Identifiable {case settings,review,edit,save,cleanup,coverage,editions,policy;var id:String{rawValue}}
@MainActor final class Relations:ObservableObject {
    weak var columnModel:Model?
    var resultsChanged:(()->Void)?
    var refreshQueued=false
    @Published var readingImages=false
    @Published var progressOCR=""
    @Published var columnScope=""
    @Published var navigationPaths:Set<String>? {didSet{networkCache=nil}}
    func inNavigation(_ d:Clip)->Bool {navigationPaths?.contains(d.e.path) ?? true}
    private var sortedList:(order:Int,scope:String,items:[Clip])?
    var rendered:(String,Int,BoardData)? {didSet{sortedList=nil}}
    var networkCache:GraphData? {didSet{rendered=nil}}
    let board=BoardState()
    var searchRevision=0
    @Published var insights=Insights(){didSet{searchRevision+=1;networkCache=nil}}
    var versionPath=""
    @Published var cleaning=false
    @Published var recommend=false
    @Published var findings:SearchResult? {didSet{networkCache=nil;notifyResults()}}
    @Published var searching=false
    @Published var progress=""
    var cached=[String:SearchResult](){didSet{searchRevision+=1}}
    var searchID=UUID()
    var inquiry:Task<Void,Never>?
    var indexID=""
    var onMemberships:(([Clip])->Void)?
    weak var reflection:Reflection?
    var onIndexReady:(()->Void)?
    var pageWords=[String]()
    var hitCache=[String:[PageHit]]()
    private(set) var shortcuts=[Clip]()
    var libraryCount:Int {docs.count+shortcuts.count}
    @Published var docs=[Clip](){didSet{searchRevision+=1;networkCache=nil;hitCache.removeAll()}}
    var installingSearch=false
    @Published var rule=RuleSet(){didSet{if oldValue != rule { if rule.home || !rule.chosen.isEmpty || (oldValue.query != rule.query && rule.query.isEmpty) {columnScope=""};networkCache=nil;listPick="";board.transition(oldValue,rule);if !installingSearch {resetQuestion();requestScores()} }}}
    @Published var listPick=""
    @Published var graphMode=true {didSet{if oldValue != graphMode {board.pick=nil;board.inspectID=nil;listPick=""}}}
    @Published var vectorCount = -1
    @Published var similarity=[String:Float](){didSet{networkCache=nil;notifyResults()}}
    var generation=0
    let semantic=SemanticWorker()
    var debounce:DispatchWorkItem?
    var navChanged:(()->Void)?
    @Published var notes=Notes()
    @Published var needsAccess=false
    @Published var authorizing=false
    @Published var prefs=Preferences(){didSet{searchRevision+=1}}
    @Published var pane:Pane?
    var showSources=false
    @Published var notice=""
    @Published var status="等待目录"
    @Published var report="尚未连接"
    @Published var processing=false
    @Published var marked=Set<String>(){didSet{if rule.scope=="已选资料" {networkCache=nil}}}
    @Published var queue=[RequestItem]()
    @Published var facets=[String:[String:Int]]()
    @Published var stack=[RuleSet](); @Published var forward=[RuleSet]()
    @Published var selectedSheetID=""
    @Published var undoNotes:Notes?
    var visible:[Clip] { networkCache?.0 ?? snapshot().visible }
    var fullBoardData:BoardData {
        let o=board.options, reach=Int(o.reach.rounded())
        if let (a,n,data)=rendered,a==o.axis+String(o.order) && n==reach{return data}
        let data=BoardData(rule,network(),o,rule.asking ? findings:nil,insights)
        rendered=(o.axis+String(o.order),reach,data)
        return data
    }
    var listFiles:[Clip] {
        if !graphMode && board.options.order != 3 {
            let data=boardData
            if let sortedList,sortedList.order==board.options.order,sortedList.scope==columnScope {return sortedList.items}
            let files=data.list
            let index=Dictionary(files.map{($0.e.path,$0)},uniquingKeysWith:{a,_ in a})
            let ordered=insights.sorted(files.map(\.e),board.options.order).compactMap{index[$0.path]}
            sortedList=(board.options.order,columnScope,ordered)
            return ordered
        }
        if rule.chosen.isEmpty && (rule.scope=="相同内容" || rule.scope=="最近加入") {
            let ids=Set(boardData.list.map(\.id))
            return visible.filter{ids.contains($0.id)}
        }
        return boardData.list
    }
    var current:Clip? {
        if !graphMode {
            let items=listFiles
            return items.first{$0.id==listPick} ?? items.first{$0.id==rule.chosen} ?? items.first
        }
        let v=visible;return v.first{$0.id==rule.chosen} ?? v.first
    }
    var copies=[String:Int]()
    var answers=[String:Answer]()
    var pending:[Entry]?
    var busy=false
    var needRebuild=false
    var worker=DispatchQueue(label:"app.mindmyfiles.index",qos:.utility)
    var storage:Ledger?
    var task:Task<Void,Never>?
    var runID=UUID()
    var changed:(()->Void)?
    var onLoaded:(()->Void)?
    var lastRefresh=0
    let folder:URL
    init(){
        folder=testing ? (fixture ?? manager.temporaryDirectory.appendingPathComponent("MapTests-"+UUID().uuidString)).appendingPathComponent("db"):manager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/app.mindmyfiles.mac")
        do{
            let db=try Ledger(folder);storage=db
            if let n=try db.get("notes",Notes.self){notes=n}
            else if let data=try? Data(contentsOf:folder.appendingPathComponent("corrections.json")) {notes=try JSONDecoder().decode(Notes.self,from:data)}
            let oldCount = notes.saved.count
            notes.removeDefaultExample()
            if oldCount != notes.saved.count { try db.put("notes",notes) }
            if let a=try db.get("answers", [String:Answer].self){answers=a}
            if let p=try db.get("prefs", Preferences.self){prefs=p}
            prefs.rollover()
            cached=(try? db.get("intent-cache-v1",[String:SearchResult].self)) ?? [:]
        }catch{storage=nil;notice="本地索引无法读取，已暂停智能分析。"+error.localizedDescription}
    }
    @discardableResult func write<T:Encodable>(_ key:String,_ value:T)->Bool{
        guard let storage else{notice="无法访问本地数据库";return false}
        do {try storage.put(key,value);return true}
        catch{notice=error.localizedDescription;return false}
    }
    func update(_ rows:[Entry],rebuild:Bool=false){
        guard storage != nil else{return}
        if busy {pending=rows;needRebuild=needRebuild || rebuild;return}
        busy=true;status="更新索引…"
        let base=folder,aliases=notes.aliases
        let previous=Dictionary(uniqueKeysWithValues:docs.map{($0.id,$0)})
        worker.async {
            do {
                let other=try Ledger(base)
                let result=try indexDocs(rows,other,aliases,rebuild:rebuild,previous:previous){a,b in
                    DispatchQueue.main.async{self.status="本地索引  \(a) / \(b)"}
                }
                DispatchQueue.main.async{self.finish(result)}
            }catch{DispatchQueue.main.async{self.busy=false;self.status="索引失败";self.notice=error.localizedDescription}}
        }
    }
    func finish(_ result:Batch){
        busy=false;lastRefresh=result.refreshed
        shortcuts=result.shortcuts
        docs=result.docs.sorted{a,b in
            let t=a.raw.first ?? .distantPast,u=b.raw.first ?? .distantPast
            if t != u{return t>u}
            return (a.e.modified ?? .distantPast) > (b.e.modified ?? .distantPast)
        }
        marked.formIntersection(Set((docs+shortcuts).map(\.id)))
        recompute()
        status="\(libraryCount) 项 · \(docs.filter{!$0.raw.text.isEmpty}.count) 份有正文 · \(shortcuts.count) 个快捷方式"
        if result.missing>0 {status+=" · \(result.missing) 暂不可读"}
        if prefs.automatic && prefs.enabled && !testing && !rebuildPending {
            var ids=Set(result.newIDs)
            if prefs.automaticEdits {ids.formUnion(result.changedIDs)}
            let new=docs.filter{d in ids.contains(d.id) && !d.hasAI && d.inScope(prefs) && (d.e.modified ?? .distantPast)>(prefs.from ?? .distantFuture)}
            if !new.isEmpty {schedule(new.map(RequestItem.init))}
        }
        if let next=pending {
            pending=nil;let again=needRebuild;needRebuild=false;update(next,rebuild:again)
        }else{onIndexReady?();onLoaded?()}
    }
    var rebuildPending:Bool {needRebuild}
    func recompute(rederive:Bool=false){
        var counts=[String:[String:Int]](),dups=[String:Int]()
        let a=answers,n=notes
        let known = Dictionary(grouping:docs.flatMap{d in d.local.filter{$0.axis=="项目"}.map{($0.value,d.local.first{$0.axis=="收录于"}?.value ?? "")}},by:{$0.0}).mapValues{Set($0.map{$0.1})}
        docs=docs.map{source in
            var d=source
            if rederive{d.local=derive(d,aliases:n.aliases)}
            d.apply(n,a.isEmpty || d.raw.text.isEmpty ? nil:(a[d.token] ?? a[d.pilotKey]))
            if d.values("项目").isEmpty && d.values("参考项目").isEmpty {
                let title=normalized(d.title+" "+String(d.raw.text.prefix(135)))
                let matches=known.keys.filter{v in
                    let key=normalized(v)
                    return key.count>=4 && title.contains(key)
                }
                if matches.count==1,let project=matches.first,let owners=known[project],owners.count==1{
                    let edge=Edge("项目",project,"标题包含完整项目名，匹配本地项目")
                    if !(n.minus[d.id] ?? []).contains(edge.id) && !d.suggestions.contains(where:{$0.id==edge.id}){
                        if !owners.isDisjoint(with:d.values("品牌")){d.tags.append(edge);d.key+=normalized(project)}
                        else {d.suggestions.append(edge)}
                    }
                }
            }
            for e in d.tags {counts[e.axis,default:[:]][e.value,default:0]+=1}
            if let h=d.raw.hash {dups[h,default:0]+=1}
            return d
        }
        copies=dups;facets=counts
        onMemberships?(docs)
        let old=indexID
        indexID=signature(docs.map{ d -> String in
            let ocr=d.raw.book?.pages.filter{$0.ocr}.count ?? 0
            return [d.id,d.raw.stamp,String(ocr),d.e.path,d.summary,d.tags.map(\.id).joined(separator:"/")].joined(separator:"|")
        }.sorted().joined(separator:"\n"))
        if old != indexID && rule.asking {resetQuestion()}
        refreshVectors()
    }
    func show(_ r:RuleSet){
        if rule != r {stack.append(rule);if stack.count>100{stack.removeFirst()};forward=[];rule=r;changed?()}
    }
    func history(_ back:Bool){
        if back,let r=stack.popLast(){forward.append(rule);rule=r}
        else if !back,let r=forward.popLast(){stack.append(rule);rule=r}
        changed?()
    }
    func choose(_ id:String){listPick=id}
    func jump(_ e:Edge){show(RuleSet(filters:[e.axis:[e.value]]))}
    func related(_ d:Clip,other:Bool)->[Clip]{
        let brands=Set(d.values("品牌")),projects=Set(d.values("项目"))
        let list=docs.compactMap{c -> (Clip,Int)? in
            guard c.id != d.id else{return nil}
            let sameBrand = !brands.isDisjoint(with:c.values("品牌"))
            let sameProject = !projects.isDisjoint(with:c.values("项目"))
            let sameChannel = !Set(d.values("渠道")).isDisjoint(with:c.values("渠道"))
            let sameType = !Set(d.values("材料类型")).isDisjoint(with:c.values("材料类型"))
            if other {return !sameBrand && !sameProject && sameChannel && sameType ? (c,1):nil}
            return sameBrand || sameProject ? (c,(sameProject ? 4:0)+(sameBrand ? 2:0)+(sameChannel ? 1:0)):nil
        }
        return list.sorted{$0.1>$1.1}.prefix(5).map{$0.0}
    }
    func commit(_ next:Notes){
        let redo=notes.aliases != next.aliases
        guard write("notes",next) else{return}
        undoNotes=notes;notes=next
        do{try JSONEncoder().encode(notes).write(to:folder.appendingPathComponent("corrections.json"),options:.atomic)}
        catch{notice="已保存，但独立备份失败"}
        recompute(rederive:redo)
    }
    func edit(_ id:String,_ edge:Edge,accept:Bool){
        var n=notes
        n.plus[id]?.removeAll{$0.id==edge.id}
        if accept {
            n.minus[id]?.remove(edge.id)
            n.plus[id,default:[]].append(Edge(edge.axis,edge.value,"手动确认"))
        }else {n.minus[id,default:[]].insert(edge.id)}
        commit(n)
    }
    func transfer(importing:Bool){
        do{
            if importing{
                let p=NSOpenPanel();p.allowedContentTypes=[.json]
                guard p.runModal() == .OK,let url=p.url else{return}
                let n=try JSONDecoder().decode(Notes.self,from:Data(contentsOf:url))
                let ask=NSAlert();ask.messageText="恢复修正、别名和动态文件夹？";ask.informativeText="当前设置将被所选备份替换。不会改变文件或云端权限。";ask.addButton(withTitle:"恢复");ask.addButton(withTitle:"取消")
                if ask.runModal() == .alertFirstButtonReturn {commit(n)}
            }else{
                let p=NSSavePanel();p.nameFieldStringValue="MindDots-关联修正.json"
                guard p.runModal() == .OK,let url=p.url else{return}
                try JSONEncoder().encode(notes).write(to:url,options:.atomic)
            }
        }catch{notice="导入或导出失败，请检查所选文件。"}
    }
    func review(_ items:[Clip]){
        let valid=items.filter{$0.blocked(prefs)==nil && !$0.hasAI}
        guard !valid.isEmpty else{notice="没有可发送的资料。请检查正文、敏感排除规则或已有分析。";return}
        guard valid.count<=prefs.limit else{notice="超过单批上限 \(prefs.limit)，请减少选择。";return}
        queue=valid.map(RequestItem.init)
        report="待预览 \(valid.count) 份，跳过 \(items.count-valid.count) 份"
        pane = .review
    }
    var delayed=[RequestItem]()
    var delay:Task<Void,Never>?
    func schedule(_ items:[RequestItem]){
        delayed+=items;delay?.cancel()
        delay=Task{
            try? await Task.sleep(nanoseconds:3_000_000_000)
            if Task.isCancelled{return};self.drain()
        }
    }
    func drain(){
        guard !authorizing,!searching,!processing,!delayed.isEmpty else{return}
        let batch=delayed;delayed=[]
        guard batch.count<=prefs.limit else{notice="自动分析超过单批上限，已暂停本批。请从最近加入手动选择。";return}
        send(batch,automatic:true)
    }
    func pause(){
        reflection?.enable(false)
        needsAccess=false
        stopQuestion();prefs.askCloud=false
        runID=UUID();task?.cancel();delay?.cancel();delayed=[];queue=[];processing=false
        prefs.enabled=false;prefs.automatic=false;prefs.from=nil
        write("prefs",prefs);report="已停止新请求。已发出的请求无法撤回。"
    }
    func send(_ items:[RequestItem],automatic:Bool=false){
        guard !authorizing,!searching,!processing,!items.isEmpty,items.count<=prefs.limit else{return}
        let sample=items.count==1 && items[0].id.isEmpty
        guard sample || prefs.enabled && (!automatic || prefs.automatic) else{report="请在设置中允许手动分析";return}
        do{try Vault.check();needsAccess=false}catch{needsAccess=true;report=error.localizedDescription;return}
        let run=UUID();runID=run;processing=true
        task=Task{
            var completed=0
            defer{if runID==run{processing=false;drain()}}
            for item in items {
                if runID != run || Task.isCancelled{return}
                if !sample {
                    if answers[item.token] != nil {continue}
                    guard let d=docs.first(where:{$0.id==item.id}),d.e.path==item.path,d.token==item.token,stillCurrent(d.e),d.blocked(prefs)==nil,prefs.enabled,!automatic || d.inScope(prefs) else{continue}
                }
                prefs.rollover()
                if prefs.cost+item.reserve>prefs.monthly {report="月度预算不足，停止本批";notice=report;delayed=[];return}
                prefs.cost+=item.reserve;prefs.calls+=1
                guard write("prefs",prefs) else{return}
                report="分析 \(completed+1) / \(items.count)"
                do{
                    let result=try await Deep.run(item)
                    if runID != run{return}
                    prefs.cost=max(0,prefs.cost-item.reserve+result.charge);prefs.tokens+=result.input+result.output
                    guard write("prefs",prefs) else{return}
                    if !sample {
                        answers[item.token]=result.answer
                        write("answers",answers)
                        recompute()
                    }
                    completed+=1
                } catch{
                    guard runID==run else{return}
                    report=(error is AtlasError ? error.localizedDescription:"网络请求中断")+" · 本批已停，保留费用预估"
                    notice=report;delayed=[];return
                }
            }
            report=sample ? "连接成功，示例分析通过":"已分析 \(completed) 份，复用或跳过 \(items.count-completed) 份"
            notice=report
        }
    }
}
