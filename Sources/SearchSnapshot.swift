import Foundation

// Value-only snapshot. Never read an observable model or call AppKit on the search worker.
struct SearchSnapshot {
    var rule:RuleSet
    let docs:[Clip]
    let shortcuts:[Clip]
    let items:[Entry]
    var navigationPaths:Set<String>?
    let insights:Insights
    let copies:[String:Int]
    let marked:Set<String>
    var similarity:[String:Float]
    var findings:SearchResult?

    func inNavigation(_ d:Clip)->Bool {navigationPaths?.contains(d.e.path) ?? true}
    func typedRule(_ text:String,known:[String])->RuleSet {
        var next=rule
        let brandTask=Intent.brandTask(text,known:known)
        if text.isEmpty {next=RuleSet()}
        // Changing the query never silently discards an explicit filter.
        next.intent=brandTask && !Intent.looksLike(text) ? true:nil
        next.chosen="";next.query=text
        if next.asking {
            let key=normalized(text)
            if items.contains(where:{normalized(($0.name as NSString).deletingPathExtension)==key}) {
                next.intent=false
            }
        }
        return next
    }
    // Only local name/path matches. These rows never enter docs, ingestion or cloud snippets.
    var extraFiles:[Clip] {
        if (rule.home && navigationPaths==nil) || rule.scope=="已选资料" {return shortcuts}
        guard !rule.asking,rule.globalQuery || (navigationPaths != nil && rule.home) else{return []}
        let terms=rule.terms
        guard !terms.isEmpty || navigationPaths != nil else{return []}
        var known=Set(docs.map(\.id))
        return items.compactMap{e in
            guard navigationPaths?.contains(e.path) != false,terms.allSatisfy(e.searchKey.contains),known.insert(e.identity.isEmpty ? e.path:e.identity).inserted else{return nil}
            return Clip(e:e,raw:Extracted(stamp:"",text:"",prior:""),key:e.searchKey)
        }
    }
    var searchableFiles:[Clip]{docs+extraFiles}
    var visible:[Clip] {
        var reasons=[String:String]()
        return matches(reasons:&reasons)
    }
    func matches(reasons:inout [String:String])->[Clip]{
        if rule.asking {
            let map=Dictionary(uniqueKeysWithValues:docs.map{($0.id,$0)})
            return findings?.notes.compactMap{map[$0.id]}.filter(inNavigation) ?? []
        }
        let result=searchableFiles.filter{d in
            if Task.isCancelled{return false}
            guard inNavigation(d) else{return false}
            switch rule.scope {
            case "最近加入":if d.raw.first==nil{return false}
            case "待核对":if !d.needsReview{return false}
            case "相同内容":if d.raw.hash.map({(copies[$0] ?? 0)<2}) ?? true {return false}
            case "已选资料":if !marked.contains(d.id){return false}
            case "智能分析":if !d.hasAI{return false}
            default:break
            }
            return rule.fits(d)
        }
        if rule.scope=="相同内容" {return result.sorted{($0.raw.hash ?? "")<($1.raw.hash ?? "")}}
        let terms=rule.terms
        if terms.isEmpty{return result}
        var scored=[(Clip,Float)]()
        for d in result {
            if Task.isCancelled {return []}
            let (score,reason)=d.matchInfo(terms)
            reasons[d.id]=reason
            scored.append((d,Float(score)+(rule.chosen.isEmpty ? (similarity[d.id] ?? 0)*4:0)))
        }
        return scored.sorted{$0.1>$1.1}.map{$0.0}
    }
    func network()->GraphData {
        var reasons=[String:String]()
        return network(reasons:&reasons)
    }
    func network(reasons:inout [String:String])->GraphData {
        let list=matches(reasons:&reasons)
        let file=list.first{$0.id==rule.chosen}
        let related=rule.asking ? []:recommendations(list,file)
        return (list,file,related,Neighbourhood(rule,list,file,related))
    }
    func recommendations(_ direct:[Clip],_ file:Clip?)->[Suggestion]{
        if file==nil && (rule.home || rule.scope != "全部资料" || (!rule.filters.isEmpty && rule.filters["品牌"]==nil && rule.query.isEmpty)) {return []}
        let exclude=Set(file.map{[$0.id]} ?? direct.map(\.id))
        let shared=file?.business ?? []
        let weights:[String:Float]=["品牌":5,"项目":7,"渠道":3,"材料类型":3,"品类":3,"主题":2,"部门":2]
        let query=normalized(rule.query)
        // Candidate expansion needs a concrete word or concept as well as a vector.
        let domains=[["儿童营养","婴幼儿","儿童营养品","儿童食品","儿科","儿童酸奶","配方奶粉"],["奶酪","乳制品","芝士","酸奶"],["投放","种草","ugc","达人营销"],["复盘","结案","效果回顾"],["人工智能","ai","大模型","智能体"],["目标管理","okr","绩效管理"]]
        let expansions=domains.filter{$0.contains(where:{query.contains($0)})}.flatMap{$0}.filter{!query.contains($0)}
        let anchors=Set(rule.terms.filter{$0.count>=2}+expansions)
        // For a brand, follow two grounded edges through the SAME source document.
        var bridges=[(String,String,String,String)]()
        if file==nil {
            for d in direct where !d.values("材料类型").contains("索引") {
                guard d.values("品牌").contains(where:{normalized($0)==query || rule.filters["品牌"]?.contains($0)==true}) else{continue}
                for ch in d.values("渠道"){
                    for kind in d.values("材料类型") where ["复盘","方案","报告","需求"].contains(kind){
                        bridges.append((ch,kind,d.title,d.id))
                    }
                }
            }
        }
        let priority=["复盘","方案","需求","报告"]
        bridges.sort{(priority.firstIndex(of:$0.1) ?? 9)<(priority.firstIndex(of:$1.1) ?? 9)}
        if file==nil && (anchors.isEmpty || !rule.filters.isEmpty) && bridges.isEmpty{return []}
        let candidates=docs.compactMap{c -> Suggestion? in
            guard inNavigation(c) else{return nil}
            if exclude.contains(c.id) || c.values("材料类型").contains("索引") || c.title.contains("资料库导航"){return nil}
            let cos=max(0,similarity[c.id] ?? 0)
            if let file {
                if let h=file.raw.hash,c.raw.hash==h {return nil}
                let common=shared.filter{e in weights[e.axis] != nil && c.tags.contains(where:{$0.id==e.id})}
                let kinds=Set(common.map(\.axis))
                let strong=kinds.contains("品牌") || kinds.contains("项目")
                guard strong || kinds.count>=2 || (cos>0.65 && !common.isEmpty) else{return nil}
                var points=kinds.reduce(Float.zero){$0+(weights[$1] ?? 0)}
                if kinds.contains("渠道") && kinds.contains("材料类型"){points+=6}
                if let a=insights.promoted[file.e.path],let b=insights.promoted[c.e.path],!a.isDisjoint(with:b){points+=1}
                return Suggestion(doc:c,reason:common.map{$0.axis+" · "+$0.value}.joined(separator:"，"),score:points+cos*2)
            }
            if !bridges.isEmpty,let b=bridges.first(where:{c.values("渠道").contains($0.0) && c.values("材料类型").contains($0.1)}){
                return Suggestion(doc:c,reason:"同为"+b.0+" · "+b.1+"，参照《"+b.2+"》",score:2+cos,via:b.3)
            }
            guard !query.isEmpty,rule.filters.isEmpty else{return nil}
            let evidence=normalized(c.title+" "+c.business.map(\.value).joined(separator:" ")+" "+c.summary+" "+String(c.raw.text.prefix(300)))
            let clues=anchors.sorted().filter{evidence.contains($0)}
            guard !clues.isEmpty,cos>=0.19 || clues.contains(where:expansions.contains) else{return nil}
            return Suggestion(doc:c,reason:(cos>=0.19 ? "本地语义相近，匹配":"相关词匹配")+"「"+clues.joined(separator:"、")+"」",score:Float(clues.count)*0.25+cos)
        }
        return Array(candidates.sorted{$0.score==$1.score ? $0.doc.e.path<$1.doc.e.path:$0.score>$1.score})
    }
}

extension Relations {
    func snapshot()->SearchSnapshot {
        SearchSnapshot(rule:rule,docs:docs,shortcuts:shortcuts,items:columnModel?.catalog.items ?? [],
                       navigationPaths:navigationPaths,insights:insights,copies:copies,marked:marked,
                       similarity:similarity,findings:findings)
    }
}
