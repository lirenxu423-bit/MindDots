import AppKit

struct PreparedSearch {
    let rule:RuleSet
    let scores:[String:Float]
    let findings:SearchResult?
    let graph:GraphData
    let board:BoardData
    let cached:Bool
}

struct SearchColumns {
    let groups:[Group]
    let count:Int
    var scopes=[String:Int]()

    init(_ result:PreparedSearch,catalog:Catalog,paths:Set<String>?,scope:String,order:Int,insights:Insights) async {
        let terms=result.rule.query.split(whereSeparator:{$0.isWhitespace}).map{normalized(String($0))}
        var matches=catalog.columnMatches(result.board.list,rule:result.rule,terms:terms)
        if let paths {matches.removeAll{!paths.contains($0.path)}}
        for entry in matches {scopes[entry.searchScope,default:0]+=1}
        if !scope.isEmpty {matches.removeAll{$0.searchScope != scope}}
        count=matches.count
        groups=groupEntries(matches,order:order,insights:insights)
    }
}

extension Model {
    func installColumns(_ columns:SearchColumns,query text:String,scope folder:String) {
        highlight=nil
        query=text
        scope=folder
        resetGroupSelection()
        scopes=columns.scopes
        count=columns.count
        groups=columns.groups
        updateToolbar?()
    }
}

extension SearchSnapshot {
    // A nonisolated async function runs off the main actor and inherits cancellation.
    func prepare(_ options:BoardOptions,cached:SearchResult?) async throws -> PreparedSearch {
        try Task.checkCancellation()
        var input=self
        input.findings=nil
        if rule.asking {
            input.findings=cached ?? Intent.retrieve(rule.query,docs.filter(inNavigation),similarity)
        }
        try Task.checkCancellation()
        var reasons=[String:String]()
        let graph=input.network(reasons:&reasons)
        try Task.checkCancellation()
        let board=BoardData(rule,graph,options,input.findings,insights,reasons:reasons)
        try Task.checkCancellation()
        return PreparedSearch(rule:rule,scores:similarity,findings:input.findings,graph:graph,
                              board:board,cached:cached != nil)
    }
    func resolve(_ text:String,known:[String]) async -> RuleSet {
        typedRule(text,known:known)
    }
}

extension Relations {
    func install(_ result:PreparedSearch,paths:Set<String>?) {
        installingSearch=true
        defer { installingSearch=false }
        debounce?.cancel()
        stopQuestion()
        if navigationPaths != paths {navigationPaths=paths}
        board.searchStarted = .now
        applyTypedRule(result.rule)
        recommend=rule.asking
        findings=result.findings
        progress=result.cached ? "本机缓存":""
        similarity=result.scores
        networkCache=result.graph
        let o=board.options
        rendered=(o.axis+String(o.order),Int(o.reach.rounded()),result.board)
    }
}

extension Controller {
    func cancelTyping() {
        typingTask?.cancel()
        typingTask=nil
    }
    func scheduleSearch(submit:Bool=false) {
        cancelTyping()
        guard !composingText else{return}
        let text=search.searchField.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        if text.isEmpty || text==relation.rule.query {
            updateSearch()
            if submit {submitSearch()}
            return
        }
        typingTask=Task { [weak self] in
            do {
                if !submit {try await Task.sleep(for:.milliseconds(250))}
                guard let self else{return}
                try await self.runSearch(text,submit:submit)
            } catch { /* A newer edit or navigation superseded this request. */ }
        }
    }

    private func runSearch(_ text:String,submit:Bool) async throws {
        let r=relation,m=model
        let previous=r.rule,location=m.location
        defer {if !Task.isCancelled {typingTask=nil}}
        while !Task.isCancelled {
            let generation=r.generation,version=m.changed,vectors=r.vectorCount
            let revision=r.searchRevision
            let order=m.order,scope=r.columnScope
            let snapshot=r.snapshot()
            var input=snapshot
            // Searches from physical directories are global; virtual scopes remain pinned.
            if !m.virtual {input.navigationPaths=nil}
            input.rule=await input.resolve(text,known:Array(r.facets["品牌"]?.keys ?? [:].keys))
            try Task.checkCancellation()
            var options=r.board.previous.count>100 ? BoardOptions() : (r.board.previous[input.rule.boardID] ?? BoardOptions())
            options.reach=Double(input.rule.reachLimit ?? 3)
            let key=input.rule.asking ? r.digest(for:input.rule,paths:input.navigationPaths):nil
            let cached=key.flatMap{r.cached[$0]}
            input.similarity=[:]
            if vectors>0 && !input.rule.terms.isEmpty {
                input.similarity=await r.semantic.scores(for:text)
            }
            let result=try await input.prepare(options,cached:cached)
            let columns=await SearchColumns(result,catalog:m.catalog,paths:input.navigationPaths,
                                            scope:scope,order:order,insights:m.insights)
            try Task.checkCancellation()
            guard !composingText,search.searchField.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)==text,
                  r.rule==previous,m.location==location else{return}
            // Retry if an index refresh, a source change or a new vector table raced the search.
            if revision != r.searchRevision || order != m.order || scope != r.columnScope ||
                generation != r.generation || version != m.changed || vectors != r.vectorCount ||
                snapshot.navigationPaths != r.navigationPaths || snapshot.marked != r.marked {continue}
            typingTask=nil
            r.install(result,paths:input.navigationPaths)
            if r.docs.isEmpty {
                m.search(text)
                if !scope.isEmpty {m.setSearchScope(scope)}
            } else {
                m.installColumns(columns,query:text,scope:scope)
            }
            m.learning.reflection.typed(browsing)
            if submit {submitSearch()}
            return
        }
    }
}
