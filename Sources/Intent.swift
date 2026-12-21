import Foundation

extension RuleSet {
    var asking:Bool {!fileQuery && intent != false && chosen.isEmpty && filters.isEmpty && scope=="全部资料" && (intent==true || Intent.looksLike(query)) && !query.isEmpty}
}
struct TaskPlan:Codable {
    var goal:String
    var terms:[String]
    var checks:[String]
    var priority:[String]?=nil
}
struct MatchNote:Codable {
    let id:String
    var group:String
    var grade:Int
    var weight:Int
    var why:String
    var quote:String
    var judged=false
    var theme:String?
    var revision:String?
}
struct SearchResult:Codable {
    var goal:String
    var terms:[String]
    var checks:[String]
    var notes:[MatchNote]
    var cloudPlan=false
    var sent=0
    var priority:[String]?=nil
    var reviewReasons:[String:Int]?=nil
    var planHint:String?=nil
    var pendingReview:Int?=nil
    var reviewLine:String {
        if !cloudPlan{return "本机检索"}
        if let n=pendingReview{return "DeepSeek 已解析问题 · \(n) 份短摘未确认复核结果"}
        if sent==0{return "DeepSeek 已解析问题 · 本机匹配 \(notes.count) 份 · 未发送正文"}
        return "DeepSeek 已解析问题 · 复核 \(reviewed) 份短摘 · 其余 \(notes.count-reviewed) 份本机匹配"
    }
    var reviewDetail:String {
        var parts=[String]()
        if sent>0{parts.append("已发送 \(sent) 份短摘，\(reviewed) 份通过原文校验")}
        let counts=reviewReasons ?? [:]
        for label in counts.keys.sorted() {parts.append(label+" "+String(counts[label] ?? 0)+" 份")}
        return parts.joined(separator:" · ")
    }
    var reviewed:Int {notes.filter{$0.judged}.count}
    var groups:[String] {notes.reduce(into:[String]()){if !$0.contains($1.group){$0.append($1.group)}}}
    mutating func sort(){
        notes.sort{a,b in
            if a.grade != b.grade{return a.grade<b.grade}
            if a.weight != b.weight{return a.weight>b.weight}
            return a.id<b.id
        }
    }
}
struct Intent {
    static let example="我要给青岚咖啡做一份2027年的小红书全域营销方案，帮我找一下有哪些材料值得参考。"
    static let roles=["需求与目标","本期沟通材料","方案与策略","历史复盘","品牌与产品","对比分析","跨品牌参考","核心资料"]
    static let tasks=["方案","提案","复盘","策略","介绍","投放","报告","规划","需求","案例","种草","营销","推广","产品","分析","合作","对比","费用"]
    static func brandTask(_ s:String,known:[String]=brands)->Bool {
        guard s.count<=80,(s as NSString).pathExtension.isEmpty else{return false}
        let q=normalized(s)
        guard tasks.contains(where:q.contains) else{return false}
        return known.contains{let k=normalized($0);return k.count>=2 && q.contains(k) && q != k}
    }
    static func looksLike(_ s:String)->Bool{
        if brandTask(s){return true}
        return s.count>=4 && ( ["帮我","哪些","我想","我要","需要","准备","想看","帮忙","怎么","如何","有没有","请找","推荐","找一下","做一","整理","查找","看看","适合","找出","类似的","可以用","参考","搜一下","适用","策划","制定","明年","写一","想做","想给","准备","？","?"].contains(where:s.contains))
    }
    static func unique(_ values:[String])->[String]{
        var seen=Set<String>()
        return values.filter{!$0.isEmpty && seen.insert(normalized($0)).inserted}
    }
    static func passage(_ doc:Clip,_ cues:[String])->String{
        let lines=doc.raw.text.split(separator:"\n").map{String($0)}
        let best=lines.prefix(44).enumerated().map{n,s -> (Int,String) in
            let text=normalized(s)
            return (cues.reduce(0){$0+(text.contains($1) ? 5:0)}-(n/5),s)
        }.max{$0.0<$1.0}?.1 ?? ""
        return String(squash(best).prefix(108))
    }
    static func grams(_ input:String)->Set<String>{
        let ignore=Set(["我要","一份","帮我","一下","文件","材料","资料","哪些","什么","怎么","有没有","参考","方案","一下","可以","有哪","值得","关于","之前","一个","适合","整理","需要","想看","寻找","查找","推荐","类似","找到","看看","准备","今年","明年","帮忙","相关","所有"])
        let a=Array(input)
        return Set(zip(a,a.dropFirst()).compactMap{l,r -> String? in
            if !l.isLetter || !r.isLetter || "我的了一给帮做请有哪些吗找想要".contains(l) || "的了一给吗".contains(r){return nil}
            let s=String([l,r]);return ignore.contains(s) ? nil:s
        })
    }
    static func retrieve(_ question:String,_ docs:[Clip],_ scores:[String:Float],_ plan:TaskPlan?=nil)->SearchResult {
        let q=normalized(question)
        let acts=["营销","种草","投放","提案","推广","传播","全域","合作","方案","策略"]
        let marketing=acts.contains(where:q.contains)
        let wantsPlan=["方案","提案","策划案"].contains(where:q.contains)
        let finance=["费用","分账","报表","测算","财务","预算","成本","账单","营收"].contains(where:q.contains)
        let priority=unique(plan?.priority ?? []).filter{roles.contains($0)}
        let library=unique(brands+docs.flatMap{$0.values("品牌")})
        let owners=library.filter{q.contains(normalized($0))}.sorted{$0.count>$1.count}
        let ownerKeys=owners.map(normalized)
        let concise = !owners.isEmpty && q.count<=10 && !q.contains("案例") && !q.contains("参考")
        var directPlans=0
        func localTerms(_ a:String)->[String]{
            (dictionaries.first{$0.0==a}?.1 ?? []).filter{q.contains(normalized($0))}
        }
        let channels=localTerms("渠道")
        let year=Calendar.current.component(.year,from:Date())
        let years=yearHints(question).sorted()+(q.contains("明年") ? [String(year+1)]:q.contains("今年") ? [String(year)]:[])
        let types=localTerms("材料类型")
        let topics=localTerms("主题")+localTerms("品类")+localTerms("部门")
        let explicit=unique(owners+channels+years+topics+types)
        let extras=unique(plan?.terms ?? []).filter{(2...18).contains($0.count)}.prefix(10)
        let terms=unique(explicit+extras)
        let cues=terms.map(normalized)
        let pairs=grams(q)
        let exactTopics=(topics+types+channels).map(normalized)
        let context=docs.filter{d in (d.values("品牌")+d.values("收录于")).contains{ownerKeys.contains(normalized($0))}}
        let domains=[["乳制品","奶酪","芝士","酸奶","牛奶","乳品"],["婴幼儿","母婴","奶粉","儿科","儿童营养"],["投放","种草","推广","ugc","达人"],["人工智能","ai","大模型","智能体"],["复盘","结案","总结"],["激励","考核","绩效","okr"]]
        let domainTerms=domains.filter{words in words.contains{w in q.contains(w) || context.contains{d in normalized(d.title).contains(w)}}}.flatMap{$0}
        var rows=[MatchNote]()
        let needHistory=["复盘","历史","结案","做过","以前"].contains(where:q.contains)
        for d in docs {
            if Task.isCancelled {break}
            let t=normalized(d.title),path=normalized(d.e.parent)
            if d.title.contains("项目索引") || d.title=="资料库导航" || t.contains("preview") {continue}
            let fields=normalized(d.business.map(\.value).joined(separator:"|"))
            let hints=t+"|"+fields
            let tags=(d.values("品牌")+d.values("收录于")).map(normalized)
            let titled=ownerKeys.contains(where:t.contains)
            let named=titled || ownerKeys.contains(where:tags.contains)
            let incidental = !finance && ["费用分账","费用汇总","分账汇总","账单","资源用量","费用明细","费用报表","营收测算"].contains(where:t.contains)
            let auxiliary=["xml","textclipping"].contains(d.ext) && d.raw.text.isEmpty
            let comparison=titled && ["对位","竞品","对标","对比","比较"].contains(where:t.contains)
            let pageMention=ownerKeys.contains{d.pageText.contains($0)}
            let mention=pageMention || ownerKeys.contains{d.key.contains($0)}
            let ch=channels.first{hints.contains(normalized($0))}
            let history=t.contains("复盘") || t.contains("结案") || t.contains("report") || path.contains("历史案例") || d.values("材料类型").contains("复盘")
            let intro=t.contains("介绍") || t.contains("简介")
            let brief=["需求","brief","任务书"].contains(where:t.contains)
            let pitch=acts.contains(where:t.contains) || t.contains("沟通") || t.contains("审阅")
            let yearMatch=years.contains{path.contains($0) || t.contains($0)}
            let hits=exactTopics.filter{hints.contains($0)}
            let alt=extras.filter{hints.contains(normalized($0))}
            let overlap=pairs.filter{t.contains($0)}
            let family=domainTerms.first{hints.contains($0)}
            let sim=max(0,scores[d.id] ?? 0)
            let inBody=exactTopics.filter{d.key.contains($0) || d.pageText.contains($0)}
            var points=hits.count*10+min(21,alt.count*6)+min(overlap.count*6,24)+Int(sim*26)
            if yearMatch {points+=18}
            if ch != nil {points+=16}
            if family != nil {points+=5}
            var grade=1, group="",reason=""
            if !owners.isEmpty && (incidental || auxiliary) {
                guard named || mention else{continue}
                group="其他提及";grade=3;points-=30
                reason=auxiliary ? "仅目录或文件属性匹配，未提取到正文。":"报表中提到品牌，未作为业务材料优先推荐。"
            }else if comparison {
                group="对比分析";grade=2;points+=28
                reason="可参考项目差异和可复用的方法，需区分对比双方的实际成果。"
            }else if pageMention && !named && ["pptx","pdf"].contains(d.ext) {
                let pages=d.pageMatches(ownerKeys)
                let visible=pages.filter{!$0.page.hidden}
                let strongest=visible.first?.score ?? 0
                if strongest<117 || ["账号提报","名单","通讯录","费用","账单"].contains(where:t.contains) {
                    grade=3;group="其他提及";reason="正文提及品牌，未确认有可复用的项目内容。"
                }
                else {
                    grade=2;group="引用案例"
                    points=strongest-110+(history || pitch ? 6:0)+(t.contains("案例") ? 8:0)
                    if d.e.isExternal {points-=6}
                    if !tags.isEmpty && !named {points-=4}
                    reason="可参考命中页的做法和表述。该文件仅在正文提及目标品牌，引用前请核对项目归属与时间。"
                }
            }else if !owners.isEmpty && !named {
                let useful=history || pitch || brief
                let isCase=d.e.path.contains("/10_项目/") && useful && !tags.isEmpty
                if !concise && isCase && (ch != nil || channels.isEmpty && (family != nil || hits.count>0)) && (marketing || needHistory || !channels.isEmpty) {
                    group="跨品牌参考";grade=2
                    if history{points+=9}
                    let similarCategory=domains.prefix(2).first{words in words.contains(where:domainTerms.contains) && words.contains(where:hints.contains)}
                    if similarCategory != nil {points+=34}
                    let peer=family.map{"涉及"+$0+"，"} ?? ""
                    reason=(ch.map{"同为"+$0+"材料，"} ?? "相关案例，")+peer+(history ? "可对照复盘指标和内容表现。":"可参考提案结构和渠道打法。")+"不作为目标品牌的业绩依据。"
                }else if mention && (hits.count>0 || !marketing || concise){
                    grade=3;group="其他提及";reason="正文或标签出现相关品牌，未确认是主项目。"
                }else{continue}
            }else{
                if named{points+=50}
                if !named {
                    if hits.isEmpty && overlap.isEmpty && !t.contains(q) && !yearMatch {
                        guard inBody.count>0 || (sim>0.37 && (!alt.isEmpty || family != nil)) else{continue}
                        grade=3
                    } else if hits.isEmpty && overlap.count<2 && !t.contains(q) && !(yearMatch && exactTopics.isEmpty && pairs.isEmpty){grade=2}
                    if channels.count>0 && ch==nil && !inBody.contains(where:{v in channels.contains{normalized($0)==v}}) && overlap.count<2 {continue}
                    if needHistory && !history && !marketing {grade=max(grade,2)}
                }
                if t.contains(q){points+=30}
                if brief{
                    group="需求与目标";points+=marketing && !needHistory ? 66:8
                    reason="先核对需求、交付范围和待确认事项。"+(yearMatch ? "年份与任务一致。":"")
                }else if history {
                    group="历史复盘";points+=needHistory ? 46:marketing ? 24:5
                    reason=(ch.map{"同为"+$0+"，"} ?? "")+"可回看执行方式和结果口径，历史数据需核对适用时间。"
                }else if (intro || t.contains("企业全景") || t.contains("品牌概况") || t.contains("产品结构")) && (named || marketing) && !t.contains("方案") {
                    group="品牌与产品";points+=marketing ? 28:6
                    reason="用于核对品牌背景和产品表述，使用前确认版本。"
                }else if pitch && (marketing || named){
                    group=yearMatch ? "本期沟通材料":"方案与策略"
                    points+=yearMatch ? 48:10
                    reason=(yearMatch ? "与目标年份一致，可对照现有沟通结构。":"可参考策略思路和内容安排。")+"方案稿不等于执行结果。"
                }else{
                    group=grade==1 ? "核心资料":grade==2 ? "相关案例":"延伸阅读"
                    let words=terms.filter{d.key.contains(normalized($0)) || d.pageText.contains(normalized($0))}
                    let clues=words.isEmpty ? overlap.sorted():words
                    reason=clues.isEmpty ? "语义相近，请查看原文确认。":"匹配「"+clues.prefix(4).joined(separator:"、")+"」，可核对原文。"
                }
            }
            if wantsPlan && !owners.isEmpty && grade==1 && named && !comparison && !incidental && !auxiliary && !history && !brief && ["方案","提案","策划案"].contains(where:t.contains) {
                directPlans+=1
                points+=concise ? 70:8
                group="方案与策略"
                reason="标题匹配方案或提案，请核对版本、适用年份与客户范围。"
            }
            if group != "引用案例",let rank=priority.firstIndex(of:group){points+=max(0,5-rank)*6}
            if group=="本期沟通材料" {
                if t.contains("审阅") {reason="审阅用稿，适合对照版本差异。请核对定稿后再对外引用。"}
                else{reason="先看当前项目的沟通结构和已有案例，再决定新方案沿用哪些章节。"}
            }
            if group=="历史复盘", let cue=["KOC","素人","达人","内容选题","互动","阅读量"].first(where:d.raw.text.contains) {
                reason="可对照"+(ch ?? "")+cue+"相关做法与复盘指标。历史数据需核对适用时间。"
            }
            if t.contains("审阅") || t.contains("草稿") {points-=8}
            if d.raw.text.isEmpty && d.pageText.isEmpty {points-=12;reason+=" 仅依据名称与属性。"}
            if !owners.isEmpty && named && grade==1 && wantsPlan && !comparison && history {
                points+=24
                reason="可复用历史执行方法和指标口径。历史复盘不代表本期承诺。"
            }
            rows.append(MatchNote(id:d.id,group:group,grade:grade,weight:points,why:reason,quote:passage(d,cues)))
        }
        var checks=[String]()
        if marketing {
            if !rows.contains(where:{$0.group=="需求与目标"}){checks.append("确认最新客户需求")}
            if !rows.contains(where:{$0.group=="历史复盘"}){checks.append("补充可比的历史复盘")}
            checks+=["目标人群与渠道分工","核实项目指标和资源上限"]
        }
        if let plan {checks=unique(plan.checks+checks)}
        let title=explicit.isEmpty ? String(question.prefix(42)):explicit.prefix(5).joined(separator:" · ")
        var result=SearchResult(goal:plan?.goal ?? title,terms:terms,checks:Array(checks.prefix(4)),notes:rows,cloudPlan:plan != nil)
        if !priority.isEmpty{result.priority=priority}
        if wantsPlan && !owners.isEmpty && directPlans==0 && !rows.isEmpty {
            result.planHint="未找到标题明确匹配的"+owners.prefix(2).joined(separator:"、")+"方案，以下是可供参考的材料。"
        }
        result.sort()
        return result
    }
}
