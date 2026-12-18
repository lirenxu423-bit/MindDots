import SwiftUI

@MainActor final class Reflection:ObservableObject {
    static let key="reflection.policy.v1"
    weak var learning:Learning?
    var model:Model?{learning?.model}
    var r:Relations?{learning?.relation}
    @Published private(set) var state=ReflectState()
    @Published var running=false
    @Published var status=""
    private var generation=UUID()
    private var pending:[String]=[]
    private var pendingAt:Date?
    private var debounce:DispatchWorkItem?
    var allowed:Bool {
        guard let learning,let m=model,let r else{return false}
        return learning.state.enabled && learning.work.auto && !m.insights.policy.paused &&
               r.prefs.askCloud==true && r.prefs.askFolder != "question-only" && r.prefs.limit>0
    }
    func connect(_ owner:Learning){
        learning=owner
        guard !testing,let db=r?.storage else{return}
        do{
            if let saved=try db.get(Self.key,ReflectState.self){state=saved}
            else if args.contains("--enable-reflection") && r?.prefs.askCloud==true {
                var next=ReflectState();next.enabled=true;_=save(next)
            }
        }catch{status="反思记录无法读取，未启动"}
    }
    @discardableResult func save(_ next:ReflectState)->Bool {
        guard r?.write(Self.key,next)==true else{status="保存失败，保留原策略";return false}
        state=next;return true
    }
    func reset(){
        generation=UUID();pending=[];pendingAt=nil;debounce?.cancel()
        var next=ReflectState();next.enabled=state.enabled
        if save(next){status="已重置反思记录"}
    }
    func enable(_ value:Bool){
        generation=UUID()
        if !value{pending=[];pendingAt=nil;debounce?.cancel()}
        var next=state;next.enabled=value;next.retry=nil
        if save(next){status=value ? "等待下一次评估":"已暂停自动反思"; if value{check()}}
    }
    func undo(){
        guard !state.history.isEmpty else{return}
        generation=UUID()
        var next=state;next.undo("已手动回退")
        if save(next){status=next.lastAction;refresh()}
    }
    func refresh(){
        if let m=model,let r{m.updateTopics(r.docs);m.rebuild()}
    }
    // No search text is written. Keep result identities in memory for up to three minutes.
    func typed(_ graph:Bool){
        debounce?.cancel();pendingAt=nil;pending=[]
        let item=DispatchWorkItem{[weak self] in self?.search(graph)}
        debounce=item;DispatchQueue.main.asyncAfter(deadline:.now()+1.2,execute:item)
    }
    func search(_ graph:Bool){
        debounce?.cancel()
        guard !testing,state.enabled,learning?.state.enabled==true,let r,let m=model,
              !(graph ? r.rule.query:m.query).isEmpty else{return}
        let now=Date()
        if let t=pendingAt,now.timeIntervalSince(t)<2{return}
        pending=graph ? r.visible.map{$0.id}:m.groups.flatMap{$0.files.map{$0.identity}}
        pendingAt=now
        var next=state
        next.traces=Array((next.traces+[SearchTrace(at:now)]).filter{now.timeIntervalSince($0.at)<90*86400}.suffix(1200))
        if !save(next){pendingAt=nil}
    }
    func visit(_ e:Entry,correction:Bool=false){
        guard !testing,state.enabled,learning?.state.enabled==true,!e.identity.isEmpty else{return}
        var next=state
        if correction{
            next.traces.append(SearchTrace(at:Date(),hit:signature(e.identity),correction:true))
            next.traces=Array(next.traces.suffix(1200))
        }else{
            guard let t=pendingAt,Date().timeIntervalSince(t)<=180,let i=pending.firstIndex(of:e.identity),
                  let j=next.traces.lastIndex(where:{$0.at==t}) else{return}
            next.traces[j].hit=signature(e.identity);next.traces[j].rank=i+1
            pendingAt=nil;pending=[]
        }
        save(next)
    }
    func check(manual:Bool=false){
        guard !testing,!running,state.enabled,let m=model,let r,let l=learning else{return}
        let now=Date()
        guard allowed else{status="已暂停，请检查自动学习、云端搜索和资料范围";return}
        guard !r.busy,!r.processing,!r.searching,!r.authorizing,!r.docs.isEmpty,m.topics.ready else{
            if manual{status="索引或搜索进行中，稍后可重试"}
            return
        }
        if let date=state.observation,now.timeIntervalSince(date)>=2*ReflectState.week {
            var next=state;next.assess(now)
            guard save(next) else{return}
            if !next.enabled{refresh();status=next.lastAction;return}
        }
        guard let full=manual ? true:state.due(now) else{return}
        let token=UUID();generation=token
        let old=state,scope=r.prefs,stamp=r.indexID,pins=m.focus,hidden=l.state.hidden
        let docs=r.docs,topics=m.topics,labels=m.insights.labels,work=l.work,stars=Set(m.shelf.stars.map{$0.path})
        running=true;status="正在本机汇总分类和使用情况…"
        Task {
            defer{running=false}
            @MainActor func current()->Bool{
                generation==token && allowed && state.enabled && stamp==r.indexID && pins==m.focus && hidden==l.state.hidden && !r.busy && scope.excluded==r.prefs.excluded && scope.askFolder==r.prefs.askFolder && labels==m.insights.labels
            }
            do{
                let input=await Task.detached(priority:.utility){ReflectInput(docs,topics,labels,scope,work,stars,pins,hidden,old,full,now)}.value
                guard current() else{throw CancellationError()}
                let prior=full ? state.monthDigest:state.weekDigest
                if input.payload.documents<3 || (!manual && input.digest==prior){
                    var next=state;next.checked(full,now)
                    status=input.payload.documents<3 ? "可用样本不足 3 份，未发送":"汇总无变化，跳过云端调用"
                    next.lastAction=status;save(next);return
                }
                var reserved=state
                reserved.retry=now.addingTimeInterval(21600)
                guard save(reserved) else{return}
                status="DeepSeek 正在审视分类结构…"
                let (answer,tokens)=try await r.reflectCloud(try input.encoded())
                guard current() else{throw CancellationError()}
                let (policy,report)=Self.simulate(input,answer,tokens,full,now,state,docs,topics,m.insights,pins,hidden)
                var next=state
                next.adopt(policy,at:now);next.checked(full,now);next.lastDigest=input.digest
                if full{next.monthDigest=input.digest}else{next.weekDigest=input.digest}
                next.reports=Array(([report]+next.reports).prefix(24))
                if report.applied.isEmpty{next.lastAction=next.observation == nil ? "反思完成，保留现有策略":"上版仍在观察，本轮只记录建议"}
                if save(next){status=next.lastAction;refresh()}
            }catch is CancellationError{
                status="资料、偏好或授权已变化，本轮未应用"
            }catch{
                var next=state;next.retry=Date().addingTimeInterval(21600)
                next.lastAction="本轮未更新 · "+(error is DecodingError ? "响应格式无效":error.localizedDescription)
                status=next.lastAction;save(next)
            }
        }
    }
    static func simulate(_ input:ReflectInput,_ answer:ReflectAnswer,_ tokens:Int,_ full:Bool,_ now:Date,_ state:ReflectState,_ docs:[Clip],_ topics:TopicIndex,_ info:Insights,_ pins:[String],_ hidden:[String])->(ReflectPolicy,ReflectAudit){
        var next=state.active
        var applied=[String](),held=[String](),used=Set<String>()
        var affected=0
        var simulatedLabels=info.labels,simulatedRank=topics.ranked
        let baseline=info.labels
        for pick in answer.picks.prefix(12){
            guard let rule=input.rules[pick.id] else{held.append("忽略未知选项");continue}
            let description=rule.description+" · "+String(pick.reason.prefix(100))
            if state.observation != nil {held.append(description+"（上一版观察中）");continue}
            guard applied.count<3,!used.contains(rule.key),!used.contains(rule.target),next.available(rule,pins,hidden) else{held.append(description+"（冲突或受保护）");continue}
            if let why=input.validate(rule,topics){held.append(description+"（"+why+"）");continue}
            var trial=next
            trial.rules.removeAll{$0.key==rule.key || $0.target==rule.key}
            trial.rules.append(rule)
            var candidate=topics
            trial.order(&candidate,pins,hidden)
            var replay=Insights(docs,info.policy,topics,Shelf())
            trial.apply(&replay,candidate,pins,hidden)
            let delta=baseline.filter{replay.labels[$0.key] != $0.value}.count
            let preserved=docs.allSatisfy{d in info.policy.locked[d.id]==nil || replay.labels[d.e.path]==baseline[d.e.path]}
            let hasEffect=rule.action=="split" ? replay.labels.contains(where:{$0.value==NavKey.title(rule.key) && simulatedLabels[$0.key] != $0.value}):candidate.ranked != simulatedRank || replay.labels != simulatedLabels || rule.action=="promote"
            guard preserved,hasEffect,delta<=max(3,docs.count/10),replay.labels.count==baseline.count else{
                held.append(description+"（未产生有效变化或影响过大）");continue
            }
            simulatedLabels=replay.labels;simulatedRank=candidate.ranked
            next=trial;affected=delta;applied.append(description);used.insert(rule.key)
            if !rule.target.isEmpty{used.insert(rule.target)}
        }
        let metrics=ReflectMetrics(state.traces,now.addingTimeInterval(-ReflectState.week),now)
        return (next,ReflectAudit(at:now,monthly:full,total:docs.count,eligible:input.payload.documents,groups:input.payload.groups.count,tokens:tokens,diagnosis:String(answer.diagnosis.prefix(300)),applied:applied,held:held,affected:affected,localSummary:input.localSummary,evidence:input.evidence,metrics:metrics))
    }
}

@MainActor extension Relations {
    func reflectCloud(_ json:String) async throws ->(ReflectAnswer,Int){
        guard !testing,prefs.askCloud==true,prefs.askFolder != "question-only",!searching,!processing,!authorizing else{throw AtlasError("云端不可用或正忙")}
        let limit=1200
        let req=try Deep.request(json,system:ReflectInput.prompt,limit:limit)
        let reserve=Double((req.httpBody?.count ?? 0)+800)*0.000002+Double(limit)*0.000008
        prefs.rollover()
        guard prefs.cost+reserve<=prefs.monthly else{throw AtlasError("本月预算不足")}
        let billing=prefs.month
        prefs.cost+=reserve;prefs.calls+=1
        guard write("prefs",prefs) else{throw AtlasError("用量预留失败")}
        let data=try await Deep.post(req)
        guard let root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let usage=root["usage"] as? [String:Any],let n=usage["prompt_tokens"] as? Int,
              let m=usage["completion_tokens"] as? Int,(0...1000000).contains(n),(0...limit).contains(m) else{throw AtlasError("未返回有效用量")}
        if prefs.month==billing{
            prefs.cost=max(0,prefs.cost-reserve+Double(n)*0.000002+Double(m)*0.000008);prefs.tokens+=n+m
            guard write("prefs",prefs) else{throw AtlasError("用量未保存")}
        }
        guard let choice=(root["choices"] as? [[String:Any]])?.first,choice["finish_reason"] as? String=="stop",
              let content=(choice["message"] as? [String:Any])?["content"] as? String else{throw AtlasError("回复不完整")}
        let answer=try JSONDecoder().decode(ReflectAnswer.self,from:Data(content.utf8))
        guard !squash(answer.diagnosis).isEmpty,answer.picks.count<=12 else{throw AtlasError("返回建议不完整")}
        return (answer,n+m)
    }
}

struct ReflectionPanel:View {
    @ObservedObject var engine:Reflection
    @VState private var report=false
    var body:some View {
        let s=engine.state
        VStack(alignment:.leading,spacing:8){
            Toggle("DeepSeek 自主反思",isOn:Binding(get:{engine.state.enabled},set:{engine.enable($0)})).toggleStyle(.switch)
            Text("每周检查变化，每月复盘全库。仅发送范围内的匿名分组统计，计入月度预算。无变化自动跳过。").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if let latest=s.reports.first{
                Text("上次反思 "+latest.at.formatted(date:.abbreviated,time:.shortened)+" · 采用 \(latest.applied.count) 条 · 分类变更 \(latest.affected) 份")
            }
            Text(engine.status.isEmpty ? s.lastAction:engine.status).foregroundStyle(.secondary).font(.callout)
            HStack{
                if engine.running{ProgressView().controlSize(.small)}
                Button("立即反思"){engine.check(manual:true)}.disabled(!s.enabled || engine.running)
                Button("反思报告"){report.toggle()}.disabled(s.reports.isEmpty)
                Button("回退反思策略"){engine.undo()}.disabled(s.history.isEmpty || engine.running)
            }
            if report{
                if let assessment=s.assessment{Text(assessment).font(.callout)}
                Text("当前策略").font(.headline)
                Text(s.active.rules.isEmpty ? "沿用本机分类":s.active.rules.map(\.description).joined(separator:"\n"))
                ForEach(s.reports.indices,id:\.self){i in
                    Divider()
                    Text(verbatim:s.reports[i].summary).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                }
            }
        }
    }
}
