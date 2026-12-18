import Foundation

// Raw topics stay in the local policy. Only aggregate rows with opaque IDs
// and a short built-in vocabulary are ever encoded for the model.
struct ReflectRule:Codable,Equatable {
    let action:String, key:String
    var target:String=""
    var description:String {
        let label=NavKey.title(key)
        switch action {
        case "merge": return "合并「"+label+"」至「"+NavKey.title(target)+"」"
        case "split": return "从宽泛分类提取「"+label+"」"
        case "promote":return "优先展示「"+label+"」并提高关联权重"
        default:return "淡出「"+label+"」"
        }
    }
}
struct ReflectPolicy:Codable,Equatable {
    var rules=[ReflectRule]()
    static let broad:Set<String>=["其他资料","知识与学习","AI 与技术","图片与音视频"]
    func available(_ rule:ReflectRule,_ pins:[String],_ hidden:[String])->Bool {
        ![rule.key,rule.target].contains{!$0.isEmpty && (pins+hidden).map(NavKey.title).contains(NavKey.title($0))}
    }
    func order(_ topics:inout TopicIndex,_ pins:[String],_ hidden:[String]) {
        for rule in rules where available(rule,pins,hidden) {
            let k=rule.key
            guard let paths=topics.paths[k],!paths.isEmpty else{continue}
            if rule.action=="merge" {
                guard let dest=topics.paths[rule.target],!dest.isEmpty,
                      paths.intersection(dest).count*5>=4*max(paths.count,dest.count) else{continue}
                topics.paths[rule.target]=dest.union(paths)
                topics.ranked.removeAll{$0==k}
                if !topics.ranked.contains(rule.target){topics.ranked.append(rule.target)}
            }else if rule.action=="fade" {
                if paths.count<=5{topics.ranked.removeAll{$0==k}}
            }else if paths.count>=3 {
                topics.ranked.removeAll{$0==k}
                if rule.action=="promote"{topics.ranked.insert(k,at:0)}else{topics.ranked.append(k)}
            }
        }
    }
    func apply(_ info:inout Insights,_ topics:TopicIndex,_ pins:[String],_ hidden:[String]) {
        var assigned=Set<String>()
        for rule in rules.reversed() where available(rule,pins,hidden) {
            let key=rule.key
            guard let paths=topics.paths[key] else{continue}
            let title=NavKey.title(key)
            if rule.action=="promote" && paths.count>=3 {
                for path in paths{info.promoted[path,default:[]].insert(key)}
            }
            if rule.action=="merge" {
                guard topics.paths[rule.target]?.isSuperset(of:paths)==true,!topics.ranked.contains(key) else{continue}
            }else if rule.action=="split" {
                guard paths.count>=4 else{continue}
            }else if rule.action=="fade" {
                guard paths.count<=5 else{continue}
            }else{continue}
            for path in paths {
                guard !assigned.contains(path),let d=info.byPath[path],info.policy.locked[d.id]==nil,
                      let old=info.labels[path],!Insights.signals(d).contains(where:{info.policy.policy.patterns[$0] != nil}) else{continue}
                let next:String
                if rule.action=="split" {
                    guard Self.broad.contains(old),Self.broad.contains(Insights.base(d)) else{continue}
                    next=title
                }else{
                    guard old==title,Self.broad.contains(Insights.base(d)) else{continue}
                    next=rule.action=="merge" ? NavKey.title(rule.target):Insights.base(d)
                }
                if old != next {
                    assigned.insert(path)
                    info.labels[path]=next
                    info.reasons[path]="自主反思 · "+rule.description
                }
            }
        }
    }
}

struct SearchTrace:Codable {
    var at:Date
    var hit:String?
    var rank:Int?
    var correction=false
}
struct ReflectMetrics:Codable {
    var queries=0, hits=0, early=0, fixes=0
    init(_ traces:[SearchTrace],_ start:Date,_ end:Date){
        for t in traces where t.at>=start && t.at<end {
            if t.correction{fixes+=1;continue}
            queries+=1
            if t.hit != nil {hits+=1}
            if (t.rank ?? 999)<=5{early+=1}
        }
    }
    var rate:Double{Double(hits)/Double(max(1,queries))}
    func worse(than previous:Self)->Bool{
        guard queries>=10,previous.queries>=10 else{return false}
        return rate+0.20<=previous.rate || (fixes>=previous.fixes+3 && rate<previous.rate)
    }
    var summary:String{"搜索 \(queries) 次，随后访问 \(hits) 次，前五项命中 \(early) 次，手动纠正 \(fixes) 次"}
}
struct ReflectAudit:Codable {
    var at:Date
    var monthly:Bool
    var total:Int,eligible:Int,groups:Int,tokens:Int
    var diagnosis:String
    var applied:[String],held:[String]
    var affected:Int
    var localSummary:String?
    var evidence:[String]?
    var metrics:ReflectMetrics
    var summary:String {
        let date=at.formatted(date:.abbreviated,time:.shortened)
        let local=(localSummary ?? "")+"\n"
        let details=(evidence ?? []).joined(separator:"\n")
        return local+details+"\n"+(monthly ? "月度全库复盘":"周度反思")+" · "+date+"\n本机 \(total) 份，允许参与云端统计 \(eligible) 份，\(groups) 个候选主题，\(tokens) tokens\n"+metrics.summary+"\n"+diagnosis+"\n已采用 \(applied.count) 条，智能分类变化 \(affected) 份\n"+applied.joined(separator:"\n")+(held.isEmpty ? "":"\n未采用或观察中\n"+held.joined(separator:"\n"))
    }
}
struct ReflectState:Codable {
    var enabled=false
    var active=ReflectPolicy(),history=[ReflectPolicy]()
    var reports=[ReflectAudit]()
    var traces=[SearchTrace]()
    var weekly:Date?, monthly:Date?, retry:Date?, observation:Date?, baseline:ReflectMetrics?
    var lastDigest="",lastAction=""
    var weekDigest:String?,monthDigest:String?
    var version=0
    var assessment:String?
    static let week:TimeInterval=604800
    func due(_ now:Date)->Bool? {
        if let retry,retry>now{return nil}
        if let month=monthly,let next=Calendar.current.date(byAdding:.month,value:1,to:month),next>now {
            if let last=weekly,now.timeIntervalSince(last)<Self.week{return nil}
            return false
        }
        return true
    }
    mutating func checked(_ full:Bool,_ now:Date){
        weekly=now;if full{monthly=now};retry=nil
    }
    mutating func adopt(_ next:ReflectPolicy,at now:Date){
        guard next != active else{return}
        history=Array((history+[active]).suffix(15))
        active=next;version+=1;observation=now
        baseline=ReflectMetrics(traces,now.addingTimeInterval(-Self.week),now)
        lastAction="已更新策略，观察接下来两周的搜索结果"
    }
    mutating func undo(_ why:String){
        guard let old=history.popLast() else{return}
        active=old;enabled=false;version+=1;observation=nil;baseline=nil
        lastAction=why+"，自主反思已暂停"
    }
    mutating func assess(_ now:Date) {
        guard let start=observation,let previous=baseline,now.timeIntervalSince(start)>=2*Self.week else{return}
        let mid=start.addingTimeInterval(Self.week)
        let a=ReflectMetrics(traces,start,mid),b=ReflectMetrics(traces,mid,mid.addingTimeInterval(Self.week))
        assessment="前一周 · "+previous.summary+"\n第一周 · "+a.summary+"\n第二周 · "+b.summary
        if a.worse(than:previous) && b.worse(than:previous){undo("连续两周搜索效果下降，已自动回退")}
        else{
            observation=nil
            lastAction=min(a.queries,b.queries,previous.queries)<10 ? "样本不足，未判定改进":"观察结束，未连续两周下降"
        }
    }
}
struct ReflectAnswer:Decodable {
    struct Pick:Decodable {let id:Int;let reason:String}
    let diagnosis:String
    let picks:[Pick]
}

struct ReflectInput {
    struct Row:Encodable {
        let id:Int,name:String,count:Int,updated:Int,visits:Int,stars:Int,searchOpens:Int,corrections:Int,broad:Int,visible:Bool
        let distribution:[String:Int]
    }
    struct Action:Encodable {
        let id:Int,action:String,topic:Int,other:Int,overlap:Int
    }
    struct Payload:Encodable {
        var scope:String
        var documents:Int
        var sections=[String:Int]()
        var groups=[Row]()
        var options=[Action]()
    }
    var payload:Payload
    var rules=[Int:ReflectRule]()
    var keys=[String]()
    var paths=[String:Set<String>]()
    var recent=Set<String>()
    var unique=[String:String]()
    var digest:String=""
    var localSummary=""
    var evidence=[String]()
    static let prompt="""
    你是个人资料库分类策略审阅者。只看脱敏分组统计，不能推断未提供的资料、品牌或人员。中文简述结构问题、证据不足处、观察建议。所有数据仅代表通过过滤的独立样本，勿断言全库比例。月度检查分类结构和重复，周度优先评估变化。groups 中 count 是独立样本数，updated、visits、stars、searchOpens、corrections 是近期变化、访问、收藏、搜索后访问、纠正量，broad 是仍在宽泛分类中的数量。匿名主题只按统计判断。options 是仅有的策略选项，merge 为高重叠合并，split 为从宽泛类别提取子类，promote 为提升发现排序和关联权重，fade 为淡出低频主题。保守选择最多三条确有价值、互不冲突的选项，宁缺毋滥。只返回 JSON {"diagnosis":"120字内","picks":[{"id":选项整数编号,"reason":"简短依据"}]}。id 必须取自 options，不能使用分组编号。无合适方案返回空数组。禁止输出文件操作或执行指令。
    """
    func encoded()throws->String{
        let enc=JSONEncoder();enc.outputFormatting=[.sortedKeys]
        return String(decoding:try enc.encode(payload),as:UTF8.self)
    }
    init(_ docs:[Clip],_ topics:TopicIndex,_ labels:[String:String],_ prefs:Preferences,_ work:WorkMemory,_ stars:Set<String>,_ pins:[String],_ hidden:[String],_ state:ReflectState,_ full:Bool,_ now:Date) {
        let since=now.addingTimeInterval(-Double(full ? 30:7)*86400)
        let events=Dictionary(grouping:work.events.filter{$0.time>=since},by:{$0.id}).mapValues{$0.count}
        let traces=state.traces.filter{$0.at>=since}
        let opens=Dictionary(grouping:traces.filter{!$0.correction}.compactMap{$0.hit},by:{$0}).mapValues{$0.count}
        let corrections=Set(traces.filter{$0.correction}.compactMap{$0.hit})
        let common=Set(Insights.sections+["工具与说明","压缩包","内容增长","内容种草","AI 原生","AI 时代"]+dictionaries.filter{["渠道","主题","品类","材料类型"].contains($0.0)}.flatMap{$0.1})
        let safeNames=common.filter{Clip.guardText($0,prefs)==nil}
        var eligible=Set<String>(),seen=Set<String>()
        var updated=Set<String>(),byPath=[String:String](),categories=[String:String]()
        var counts=[String:Int]()
        for d in docs {
            let path=d.e.path,hash=d.raw.hash ?? d.id
            unique[path]=hash
            let id=signature(d.id)
            byPath[path]=id
            if (events[id] ?? 0)>0 || stars.contains(path) || (opens[id] ?? 0)>0 {recent.insert(path)}
            if (d.e.modified ?? .distantPast)>=since || (d.raw.first ?? .distantPast)>=since{updated.insert(path)}
            guard Inquiry.excerpt(d,prefs) != nil,seen.insert(hash).inserted else{continue}
            eligible.insert(path)
            let section=labels[path] ?? "其他资料"
            categories[path]=safeNames.contains(section) ? section:"自定义分类"
            counts[categories[path]!,default:0]+=1
        }
        let localCounts=Dictionary(grouping:labels.values,by:{$0}).mapValues{$0.count}
        let top=localCounts.keys.sorted{a,b in
            let x=localCounts[a]!,y=localCounts[b]!
            return x==y ? a<b:x>y
        }.prefix(4).map{$0+" "+String(localCounts[$0]!)}
        localSummary="本机全库 · "+String(localCounts.count)+" 类，按文件数居前的有 "+top.joined(separator:"、")+"。本地近期活跃或收藏 "+String(recent.count)+" 份。"
        payload=Payload(scope:full ? "月度":"周度",documents:eligible.count)
        payload.sections=counts.filter{$0.value>=3}
        let skip=Set((pins+hidden).map(NavKey.title))
        let ranked=Set(topics.ranked)
        let candidates=topics.paths.keys.sorted().filter{ k in
            ["主题","渠道","品类","项目","搭配"].contains(NavKey.axis(k)) && !skip.contains(NavKey.title(k)) && (2...18).contains(NavKey.title(k).count) && Clip.guardText(NavKey.title(k),prefs)==nil
        }
        var filtered=[String:Set<String>]()
        for k in candidates {
            let files=topics.paths[k] ?? []
            let valid=files.intersection(eligible)
            guard valid.count>=3 else{continue}
            filtered[k]=valid;paths[k]=files
        }
        keys=Array(filtered.keys.sorted{a,b in
            let x=filtered[a]!.count,y=filtered[b]!.count
            return x==y ? a<b:x>y
        }.prefix(60))
        var choices=[ReflectRule]()
        for (i,k) in keys.enumerated(){
            let files=filtered[k]!,title=NavKey.title(k)
            let ids=files.compactMap{byPath[$0]}
            let dist=Dictionary(grouping:files,by:{categories[$0]!}).mapValues{$0.count}
            let row=Row(id:i+1,name:safeNames.contains(title) ? title:"主题"+String(i+1),count:files.count,updated:files.intersection(updated).count,visits:ids.reduce(0){$0+(events[$1] ?? 0)},stars:files.intersection(stars).count,searchOpens:ids.reduce(0){$0+(opens[$1] ?? 0)},corrections:corrections.intersection(ids).count,broad:files.filter{ReflectPolicy.broad.contains(labels[$0] ?? "") && labels[$0] != title}.count,visible:ranked.contains(k),distribution:dist.filter{$0.value>=3})
            payload.groups.append(row)
            evidence.append("主题\(i+1) · \(title) · 可统计 \(row.count) / 全库 \(paths[k]?.count ?? 0) 份 · 近期变化 \(row.updated) · 访问 \(row.visits) · 收藏 \(row.stars)")
            if row.broad>=3 && !Insights.sections.contains(title) && NavKey.axis(k) != "搭配" {
                choices.append(ReflectRule(action:"split",key:k))
            }
            if row.visits+row.stars+row.searchOpens>=1 || row.updated>=3 {
                choices.append(ReflectRule(action:"promote",key:k))
            }
            if full && row.visible && row.count<=5 && row.updated+row.visits+row.stars+row.searchOpens==0 {
                choices.append(ReflectRule(action:"fade",key:k))
            }
            for j in 0..<i where files.intersection(filtered[keys[j]]!).count*5>=4*filtered[keys[j]]!.count {
                choices.append(ReflectRule(action:"merge",key:k,target:keys[j]))
            }
        }
        for rule in choices where !state.active.rules.contains(rule) && payload.options.count<100 {
            let id=101+payload.options.count
            let o=keys.firstIndex(of:rule.target)
            let overlap=o==nil ? 0:100*filtered[rule.key]!.intersection(filtered[rule.target]!).count/filtered[rule.target]!.count
            rules[id]=rule
            payload.options.append(Action(id:id,action:rule.action,topic:keys.firstIndex(of:rule.key)!+1,other:o.map{$0+1} ?? 0,overlap:overlap))
        }
        // Local-only deduplication. A scheduled no-op is free, including monthly checks.
        digest=""
        var snapshot=payload;snapshot.scope=""
        let enc=JSONEncoder();enc.outputFormatting=[.sortedKeys]
        digest=signature(keys.joined(separator:"|")+(String(decoding:(try? enc.encode(snapshot)) ?? Data(),as:UTF8.self)))
    }
    func validate(_ rule:ReflectRule,_ topics:TopicIndex)->String? {
        let files=paths[rule.key] ?? []
        let n=Set(files.compactMap{unique[$0]}).count
        switch rule.action {
        case "split":return n>=8 ? nil:"独立资料不足 8 份"
        case "merge":
            let other=paths[rule.target] ?? []
            guard files.intersection(other).count*5>=4*max(files.count,other.count),n>=3 else{return "全库重叠不足 80%"}
            return nil
        case "fade":return files.count<=5 && files.isDisjoint(with:recent) ? nil:"仍在使用或资料较多"
        case "promote":
            return n>=3 && !files.isDisjoint(with:recent) ? nil:"尚无近期使用证据"
        default:return "不支持的操作"
        }
    }
}
