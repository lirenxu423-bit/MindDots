import SwiftUI

// Only hashed document IDs and timestamps are recorded. No queries, titles or excerpts.
struct WorkEvent:Codable,Equatable {
    let id:String, time:Date
}
struct WorkRule:Codable,Equatable,Identifiable {
    let a:String,b:String
    let sessions:Int, days:Int
    let documents:[String]
    var id:String{NavKey.tag("搭配",a+" × "+b)}
    var evidence:String{"\(days) 天内有 \(sessions) 次一起查看「\(a)」和「\(b)」"}
    func members(_ docs:[Clip])->Set<String>{
        let seen=Set(documents)
        let candidates=docs.filter{ $0.values("材料类型").contains(a) || $0.values("材料类型").contains(b) }
        let direct=candidates.filter{seen.contains(signature($0.id))}
        let brands=Set(direct.flatMap{$0.values("品牌")})
        return Set(candidates.filter{seen.contains(signature($0.id)) || !brands.isDisjoint(with:$0.values("品牌"))}.map(\.id))
    }
}
struct PolicyVersion:Codable,Identifiable {
    var id=UUID()
    let created:Date
    let rules:[WorkRule]
    var title:String{rules.isEmpty ? "基础分类":rules.map{NavKey.title($0.id)}.joined(separator:"、")}
}
struct WorkMemory:Codable {
    var events=[WorkEvent]()
    var auto=true
    var current=PolicyVersion(created:Date(),rules:[])
    var history=[PolicyVersion]()
    var pinned=[WorkRule]()
    var suggestions=[WorkRule]()
    var lastRollback:Date?
    mutating func record(_ id:String,_ now:Date){
        let hash=signature(id)
        if let last=events.last,last.id==hash,now.timeIntervalSince(last.time)<120{return}
        events.append(WorkEvent(id:hash,time:now))
        trim(now)
    }
    mutating func trim(_ now:Date){
        events=Array(events.filter{now.timeIntervalSince($0.time)<90*86400 && $0.time<=now}.suffix(1200))
    }
    // Each pair counts once per session. One document bearing both labels is not a pair.
    static func summarize(_ events:[WorkEvent],_ docs:[Clip])->[WorkRule] {
        var byID=[String:Clip]()
        for d in docs {byID[signature(d.id)]=d}
        var sessions=[[WorkEvent]]()
        for e in events.sorted(by:{$0.time<$1.time}) {
            if let last=sessions.last?.last,e.time.timeIntervalSince(last.time)<1800 {
                sessions[sessions.count-1].append(e)
            }else{sessions.append([e])}
        }
        struct Evidence {var times=Set<Int>(),days=Set<Date>(),ids=Set<String>()}
        var counts=[[String]:Evidence]()
        for (i,session) in sessions.enumerated(){
            var kinds=[String:Set<String>]()
            for e in session {
                guard let d=byID[e.id] else{continue}
                for k in d.values("材料类型") where k != "索引" && k.count<=12 && !k.contains(":") {kinds[k,default:[]].insert(e.id)}
            }
            for a in kinds.keys {for b in kinds.keys where a<b {
                let both=kinds[a]!.union(kinds[b]!)
                guard Set(both.compactMap{byID[$0]?.raw.hash ?? $0}).count>=2 else{continue}
                counts[[a,b],default:Evidence()].times.insert(i)
                counts[[a,b],default:Evidence()].days.insert(Calendar.current.startOfDay(for:session[0].time))
                counts[[a,b],default:Evidence()].ids.formUnion(both)
            }}
        }
        return counts.compactMap{pair,e in
            guard e.times.count>=2 else{return nil}
            return WorkRule(a:pair[0],b:pair[1],sessions:e.times.count,days:e.days.count,documents:e.ids.sorted())
        }.sorted{l,r in l.sessions==r.sessions ? l.id<r.id:l.sessions>r.sessions}
    }
    mutating func evaluate(_ docs:[Clip],_ hidden:[String],_ date:Date){
        trim(date)
        let muted=Set(hidden.map(NavKey.title))
        suggestions=Array(Self.summarize(events,docs).filter{!muted.contains(NavKey.title($0.id))}.prefix(6))
        guard auto else{return}
        var used=Set<String>()
        let valid=suggestions.filter{rule in
            guard rule.sessions>=3,rule.days>=2,rule.documents.count>=3 else{return false}
            let evidence=Set(rule.documents)
            let independent=Set(docs.filter{evidence.contains(signature($0.id))}.map{$0.raw.hash ?? $0.id})
            guard independent.count>=3 else{return false}
            let ids=rule.members(docs)
            guard ids.count>=3,used.isEmpty || ids.subtracting(used).count>=2 else{return false}
            used.formUnion(ids)
            return true
        }
        let next=Array(valid.prefix(3))
        // Version the actual rule set and evidence membership, not every page view.
        guard next.map(\.id) != current.rules.map(\.id) || next.map(\.documents) != current.rules.map(\.documents) else{return}
        history=Array((history+[current]).suffix(20))
        current=PolicyVersion(created:date,rules:next)
    }
    mutating func rollback(_ date:Date){
        guard let prior=history.popLast() else{return}
        current=prior;auto=false;lastRollback=date
    }
}
extension Learning {
    func logFile(_ e:Entry){
        guard state.enabled,e.canGraph,!e.identity.isEmpty,
              let r=relation,let doc=r.docs.first(where:{$0.id==e.identity}),
              !doc.values("材料类型").isEmpty else{return}
        work.record(doc.id,Date())
        save()
        if model?.recordingPreview != true {schedule()}
    }
    func setAuto(_ value:Bool){
        work.auto=value;save();schedule(true)
    }
    func rollback(){
        guard !work.history.isEmpty else{return}
        token=UUID();pending?.cancel()
        var restored=work
        restored.rollback(Date())
        var updated=state
        updated.workMemory=restored
        guard relation?.write(Self.key,updated)==true else{status="回退无法保存，仍保留当前分类";return}
        state=updated
        work=restored
        status="已回退，自动调整已暂停"
        if let m=model,m.branch.hasPrefix("@搭配:"),!m.focus.contains(m.branch),!work.current.rules.contains(where:{$0.id==m.branch}){
            m.choose(roots[0])
        }
        refresh()
    }
    func pinRule(_ id:String,_ on:Bool){
        work.pinned.removeAll{$0.id==id}
        if on,let rule=work.current.rules.first(where:{$0.id==id}) {work.pinned.append(rule)}
        save()
    }
    func combine(_ docs:[Clip],_ index:inout TopicIndex,_ pins:[String]){
        let notes=relation?.notes ?? Notes()
        let extra=(state.enabled ? work.current.rules:[])+work.pinned.filter{pins.contains($0.id)}
        var rules=Set<String>()
        for rule in extra.reversed() where rules.insert(rule.id).inserted {
            guard !state.hidden.contains(rule.id) || pins.contains(rule.id) else{continue}
            let members=rule.members(docs)
            let edge=Edge("搭配",NavKey.title(rule.id),"")
            let paths=Set(docs.filter{d in
                let accepted=notes.plus[d.id]?.contains{$0.id==edge.id}==true
                return (accepted || members.contains(d.id)) && notes.minus[d.id]?.contains(edge.id) != true
            }.map{$0.e.path})
            index.paths[rule.id]=paths
            guard paths.count>=2 || pins.contains(rule.id) else{continue}
            index.reasons[rule.id]=rule.evidence+" · 包括同品牌的同类资料"
            index.ranked.insert(rule.id,at:0)
        }
    }
}
struct PolicyPanel:View {
    @ObservedObject var learning:Learning
    var body:some View {
        let w=learning.work
        VStack(alignment:.leading,spacing:10){
            Text("工作规律 · 材料搭配").font(.headline)
            if w.suggestions.isEmpty{
                Text("已记录 \(w.events.count) 次资料访问。两次一起查看的资料类型会出现在这里。").foregroundStyle(.secondary)
            }
            ForEach(w.suggestions){rule in
                Label(rule.evidence,systemImage:"clock.arrow.circlepath").font(.callout)
            }
            Text("相隔 30 分钟算新一轮。至少 2 天、3 轮、3 份资料才会生成组合分类，包含一起查看的文件和对应品牌的同类材料。只在本机保留最近 90 天内最多 1200 条访问记录。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack{
                Toggle("自动调整搭配与智能分类",isOn:Binding(get:{learning.work.auto},set:learning.setAuto)).toggleStyle(.switch).disabled(!learning.state.enabled)
                Spacer()
                Button("回退搭配"){learning.rollback()}.disabled(w.history.isEmpty)
            }
            Text("当前 · "+w.current.title).fontWeight(.medium)
            if let prior=w.history.last{
                Text("回退到「"+prior.title+"」，并暂停自动调整。原件、手动关联和我的收藏保持不变。").font(.caption).foregroundStyle(.secondary)
            }
            if let at=w.lastRollback,!w.auto {Text("已于 "+at.formatted()+" 回退。开启自动调整后再评估。").foregroundStyle(.secondary)}
            if !w.history.isEmpty{
                DisclosureGroup("最近的分类版本（\(w.history.count)）"){
                    ForEach(w.history.reversed()){version in
                        HStack{Text(version.created.formatted()).foregroundStyle(.secondary);Text(version.title);Spacer()}.font(.callout)
                    }
                }
            }
        }
    }
}
