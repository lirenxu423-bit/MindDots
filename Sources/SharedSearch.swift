import SwiftUI

extension RuleSet {
    var hasFilters:Bool { !filters.isEmpty || scope != "全部资料" }
    var globalQuery:Bool { !query.isEmpty && chosen.isEmpty && filters.isEmpty && scope=="全部资料" }
    var fileQuery:Bool {
        let ext=(query as NSString).pathExtension
        return query.contains("/") || query.contains("\\") ||
            (!ext.isEmpty && ext.count<=10 && ext.allSatisfy{$0.isASCII && ($0.isLetter || $0.isNumber)})
    }
}

extension Entry {
    var searchScope:String {
        let parts=path.split(separator:"/")
        return parts.prefix(isExternal || parts.count<=2 ? 1:2).joined(separator:"/")
    }
}

extension Controller {
    func connectSearch(){
        let m=model,r=relation
        m.searchEngine=r
        r.columnModel=m
        r.resultsChanged={ [weak self] in
            guard let self,!self.browsing,self.model.searchActive,
                  self.model.query==self.relation.rule.query else{return}
            self.model.rebuild()
        }
    }
    func syncColumns(){
        let q=relation.rule.query
        if search.searchField.stringValue != q { search.searchField.stringValue=q }
        if model.query != q {model.highlight=nil}
        model.query=q
        model.filtering=q.isEmpty && relation.rule.hasFilters
        model.scope=relation.columnScope
        model.rebuild()
    }
    func updateSearch(){
        let raw=search.searchField.stringValue
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if text==relation.rule.query && (browsing || text==model.query) {return}
        relation.typing(text)
        model.search(text)
        if !relation.columnScope.isEmpty {model.setSearchScope(relation.columnScope)}
    }
    func submitSearch(){
        let r=relation,q=r.rule
        guard !q.query.isEmpty,!r.searching,!r.authorizing else{return}
        model.learning.reflection.search(browsing)
        if r.autoAnalyze {
            window.makeFirstResponder(nil)
            r.ask()
            if !browsing {syncColumns()}
        } else if !q.asking {
            if browsing {
                if r.graphMode {window.makeFirstResponder(nil)}
                else if let d=r.current {model.act(d.e)}
            }else if let first=model.groups.first?.files.first {model.act(first)}
        }
    }
}

extension Model {
    func setSearchScope(_ value:String){
        scope=value
        if searchEngine?.rule.query==query {searchEngine?.columnScope=value}
        rebuild()
    }
    // Keep directory hits available as navigation targets only in the file browser.
    func matchingEntries()->[Entry]{
        let terms=query.split(whereSeparator:{$0.isWhitespace}).map{normalized(String($0))}
        let engine=searchEngine
        if let r=engine,r.rule.query==query,!r.docs.isEmpty || filtering {
            var matches=r.sharedFiles.compactMap{catalog.lookup[$0.e.path]}
            if !r.rule.asking && r.rule.globalQuery {
                matches += catalog.ordered.filter{entry in
                    entry.type=="dir" && !entry.parent.isEmpty && terms.allSatisfy{normalized(entry.name).contains($0)}
                }
            }
            return matches
        }
        return catalog.ordered.filter{entry in
            let key=entry.type=="dir" ? normalized(entry.name):entry.searchKey
            return terms.allSatisfy{key.contains($0) || (unified && searchable[entry.path]?.contains($0)==true)} && !entry.parent.isEmpty
        }
    }
}

extension Relations {
    var savedRule:RuleSet {
        var value=rule
        value.chosen=""
        if let m=columnModel,navigationPaths != nil {
            value.savedBranch=m.branch
            value.savedSub=m.sub
        }
        if !columnScope.isEmpty {value.savedScope=columnScope}
        return value
    }
    func restoreFilter(_ preset:RuleSet){
        guard let m=columnModel else{return}
        m.choose(preset.savedBranch ?? m.allKey)
        if let sub=preset.savedSub,sub != m.branch {
            if m.supportsSmart {m.smart=sub.hasPrefix("@分类:")}
            m.choose(sub,subfolder:true)
        }
        var value=preset
        value.savedBranch=nil;value.savedSub=nil;value.savedScope=nil
        rule=value
        columnScope=preset.savedScope ?? ""
        changed?()
    }
    // Only local name/path matches. These rows never enter docs, ingestion or cloud snippets.
    var extraFiles:[Clip] {
        guard let m=columnModel,!rule.asking,rule.globalQuery || (navigationPaths != nil && rule.home) else{return []}
        let terms=rule.terms
        guard !terms.isEmpty || navigationPaths != nil else{return []}
        var known=Set(docs.map(\.id))
        return m.catalog.items.compactMap{e in
            guard navigationPaths?.contains(e.path) != false,terms.allSatisfy(e.searchKey.contains),known.insert(e.identity.isEmpty ? e.path:e.identity).inserted else{return nil}
            return Clip(e:e,raw:Extracted(stamp:"",text:"",prior:""),key:e.searchKey)
        }
    }
    var searchableFiles:[Clip]{docs+extraFiles}
    var canAnalyze:Bool {
        rule.globalQuery && !rule.fileQuery && prefs.askCloud==true && !Inquiry.blocked(rule.query,prefs)
    }
    var autoAnalyze:Bool {
        guard rule.globalQuery,!rule.fileQuery,rule.intent != false,columnScope.isEmpty else{return false}
        if rule.asking{return true}
        guard canAnalyze,rule.query.count>=2 else{return false}
        let q=normalized(rule.query)
        let brand=brands.contains{normalized($0)==q} || facets["品牌"]?.keys.contains{normalized($0)==q}==true
        let direct=network().0
        if direct.contains(where:{normalized($0.e.name)==q || normalized($0.title)==q}) {return false}
        return direct.isEmpty || (brand && direct.count<3)
    }
    // Reuse the board's reach and grouped candidates. The file browser supplies its own sorting.
    var sharedFiles:[Clip] {fullBoardData.list}
    var boardData:BoardData {
        var data=fullBoardData
        if let m=columnModel,navigationPaths != nil,data.focus==nil {
            let title=m.itemTitle(m.sub)
            data.header=rule.home ? title:title+" › "+data.header
        }
        guard !columnScope.isEmpty && !rule.home else{return data}
        data.branches=data.branches.compactMap{branch in
            var b=branch
            b.items.removeAll{$0.e.searchScope != columnScope}
            b.folded.formIntersection(b.items.map(\.id))
            return b.items.isEmpty ? nil:b
        }
        data.total=data.list.count
        data.direct=Set(data.branches.filter{$0.rank==1}.flatMap{$0.items.map(\.id)}).count
        return data
    }
    var displayFindings:SearchResult? {
        guard var a=findings else{return nil}
        let ids=Set(boardData.list.map(\.id))
        a.notes.removeAll{!ids.contains($0.id)}
        return a
    }
    func notifyResults(){
        guard !rule.home,!refreshQueued else{return}
        refreshQueued=true
        DispatchQueue.main.async{[weak self] in
            self?.refreshQueued=false
            self?.resultsChanged?()
        }
    }
    var searchSummary:String {
        if searching {return progress}
        if !progress.isEmpty && findings?.cloudPlan != true {return progress}
        if let a=displayFindings,a.cloudPlan {
            let prefix=progress=="本机缓存" ? "已复用缓存":"DeepSeek 已解析"
            let n=a.notes.filter{$0.grade==1}.count
            return "\(prefix) · 已复核 \(a.reviewed) 份 · 优先推荐 \(n) 份"
        }
        if rule.hasFilters {
            let labels=rule.filters.keys.sorted().compactMap{rule.filters[$0]?.sorted().joined(separator:" 或 ")}
            return "本机筛选 · "+([rule.scope]+labels).joined(separator:" · ")
        }
        if rule.fileQuery {return "本机搜索 · 文件名或路径"}
        if !columnScope.isEmpty || !rule.globalQuery {return "在当前范围内本机搜索"}
        if canAnalyze && autoAnalyze {return "本机匹配 · 回车用 DeepSeek 分析问题和允许的短摘"}
        return "本机匹配"
    }
}

struct ScopeButton:View {
    @ObservedObject var r:Relations
    var body:some View{
        Button{r.columnScope=""}label:{
            Label(display((r.columnScope as NSString).lastPathComponent),systemImage:"xmark.circle")
        }.help("清除目录筛选").fixedSize()
    }
}
struct SearchStatus:View {
    @ObservedObject var r:Relations
    let columns:Bool
    var body:some View{
        HStack(spacing:10){
            if !columns && !r.columnScope.isEmpty {ScopeButton(r:r)}
            if r.searching {ProgressView().controlSize(.small)}
            Text(r.searchSummary).foregroundStyle(.secondary).lineLimit(1).help(r.searchSummary)
            Spacer(minLength:3)
            if columns && r.rule.hasFilters {
                Button("清除筛选"){
                    r.columnScope=""
                    r.show(RuleSet(query:r.rule.query))
                    r.columnModel?.search(r.rule.query)
                }
                    .help(r.rule.title)
            }
            if r.searching {
                Button("停止"){r.stopQuestion();r.progress="保留本机结果"}
            }else if r.canAnalyze && r.columnScope.isEmpty {
                Button(r.findings?.cloudPlan==true ? "重新分析":"询问 DeepSeek"){
                    r.ask(force:r.findings?.cloudPlan==true)
                }.help("分析问题，仅复核符合范围和隐私设置的资料短摘")
            }
            if columns && r.rule.asking {
                Button("按原词搜索"){r.show(RuleSet(query:r.rule.query,intent:false))}
            }
        }.font(.callout).controlSize(.small).padding(.horizontal,20).padding(.vertical,7)
    }
}
