import SwiftUI

@MainActor final class Learning:ObservableObject {
    let reflection=Reflection()
    static let key="harness-memory-v1"
    @Published var state=LearningState()
    @Published var work=WorkMemory()
    @Published var status="等待本地索引"
    weak var relation:Relations?
    weak var model:Model?
    private let queue=DispatchQueue(label:"app.mindmyfiles.harness",qos:.utility)
    var pending:DispatchWorkItem?
    var token=UUID()
    private var timer:Timer?
    func connect(_ r:Relations,_ m:Model){
        relation=r;model=m
        if let prior=try? r.storage?.get(Self.key,LearningState.self){state=prior;work=prior.workMemory ?? WorkMemory()}
        reflection.connect(self)
        r.reflection=reflection
        if !state.enabled {status="已暂停"}
        timer=Timer.scheduledTimer(withTimeInterval:3600,repeats:true){[weak self] _ in
            Task{@MainActor in self?.schedule()}
        }
    }
    func save(){state.workMemory=work;if relation?.write(Self.key,state) != true {status="本机学习记录保存失败"}}
    func enable(_ on:Bool){
        state.enabled=on;token=UUID();pending?.cancel()
        status=on ? "准备更新":"已暂停"
        save();refresh()
    }
    func clear(resetWork:Bool=true){
        if resetWork {reflection.reset()}
        if resetWork {let kept=work.pinned;work=WorkMemory();work.pinned=kept}
        state.results=[];state.fingerprint="";state.usage=[:];state.completed=nil;state.count=0;state.evidence=0
        save();refresh()
    }
    func feedbackTopic(_ file:Entry)->String? {
        guard let m=model,m.virtual,!m.searchActive,["项目","品牌","主题","渠道","品类","部门","搭配"].contains(NavKey.axis(m.branch)),
              file.canGraph,(file.isExternal || LibraryDisk.allowed(file.path)) else{return nil}
        return m.branch
    }
    func feedback(_ file:Entry,_ key:String,_ yes:Bool){
        guard feedbackTopic(file)==key,let m=model else{return}
        do{try m.link(file,key,yes);m.notifyUser(yes ? "已确认关联":"已移除关联，原件保留")}catch{m.report(error.localizedDescription)}
    }
    func mute(_ key:String,_ yes:Bool){
        guard let model,!model.focus.contains(key) else{return}
        state.hidden.removeAll{$0==key}
        if yes {state.hidden.append(key);state.usage[key]=nil;if model.branch==key{model.choose(roots[0])}}
        save();refresh()
    }
    func visit(_ key:String){
        guard state.enabled,model?.discovery.contains(key)==true else{return}
        let now=Date()
        if let v=state.usage[key],now.timeIntervalSince(v.at)<60{return}
        state.usage=state.usage.filter{$0.value.decayed(now)>0.05}
        state.usage[key]=VisitSignal(weight:min(8,(state.usage[key]?.decayed(now) ?? 0)+2),at:now)
        save();schedule()
    }
    func refresh(){
        guard let r=relation else{return}
        model?.updateTopics(r.docs)
        schedule()
    }
    func schedule(_ force:Bool=false){
        pending?.cancel()
        let id=UUID();token=id
        guard let r=relation,let m=model,state.enabled,!r.busy else{return}
        let job=DispatchWorkItem{[weak self,weak r,weak m] in
            guard let self,let r,let m,self.token==id else{return}
            let docs=r.docs,shelf=m.shelf,focus=m.focus,notes=r.notes,prefs=r.prefs,memory=self.state
            let workSnapshot=self.work
            var evidence=[String:Set<String>]()
            for result in r.cached.values {
                for item in result.notes where item.judged {
                    if let t=item.theme,let stamp=item.revision{evidence[stamp,default:[]].insert(t)}
                }
            }
            let cloud=docs.reduce(into:[String:Set<String>]()){dict,d in
                if let values=evidence[d.id+"|"+d.raw.stamp]{dict[d.id]=values}
            }
            let base=Bundle.main.bundleURL
            let day=Calendar.current.startOfDay(for:Date())
            self.status="正在本机分析…"
            self.queue.async{
                var candidate=workSnapshot
                candidate.evaluate(docs,memory.hidden,Date())
                let evaluated=candidate
                let batch=AtlasHarness.make(docs,shelf,notes,prefs,cloud,memory,focus,day)
                let enc=JSONEncoder();enc.outputFormatting=[.sortedKeys]
                let fingerprint=signature(digest((try? enc.encode(batch)) ?? Data())+docs.map{$0.id+"|"+$0.raw.stamp}.joined(separator:"\n"))
                let unchanged = !force && fingerprint==memory.fingerprint
                let output=Result{try unchanged ? memory.results:AtlasHarness.run(batch,docs,base)}
                DispatchQueue.main.async{
                    guard self.token==id,self.state.enabled else{return}
                    switch output{
                    case .success(let results):
                        self.status=unchanged ? "已同步 · 沿用本机结果":"已同步 · 本机分析完成"
                        self.work=evaluated
                        if !unchanged{
                            self.state.results=results;self.state.fingerprint=fingerprint
                            self.state.completed=Date()
                            self.state.count=batch.rows.filter{!$0.terms.isEmpty}.count
                            self.state.evidence=batch.rows.filter{$0.terms.values.contains(5)}.count
                        }
                        self.save()
                        m.updateTopics(r.docs)
                        self.reflection.check()
                    case .failure:
                        self.status="本机分析暂不可用，沿用本地标签与上次有效结果"
                        self.reflection.check()
                    }
                }
            }
        }
        pending=job
        DispatchQueue.main.asyncAfter(deadline:.now()+(force ? 0.05:1.2),execute:job)
    }
}

struct LearningPanel:View {
    @ObservedObject var learning:Learning
    @VState private var confirm=false
    var body:some View {
        let s=learning.state
        VStack(alignment:.leading,spacing:12){
            HStack{
                Toggle("自动更新智能发现",isOn:Binding(get:{learning.state.enabled},set:learning.enable)).toggleStyle(.switch)
                Spacer()
                Button("立即更新"){learning.schedule(true)}.disabled(!s.enabled)
            }
            Label("本机主题分析 · "+learning.status,systemImage:"sparkles").font(.headline)
            if let date=s.completed {
                Text("上次分析 \(date.formatted(date:.abbreviated,time:.shortened)) · \(s.count) 份有可用线索 · \(s.evidence) 份含模型主题")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Text("从标题、正文片段和已核实的模型主题中发现共同点。近期访问、收藏和手动确认会提高推荐顺序，访问影响每两周减半。")
            Text("智能发现在本机运行，云端反思单独控制。「我的收藏」由你管理。右键主题可隐藏，右键主题下的文件可确认或纠正关联。").foregroundStyle(.secondary)
            Divider()
            ReflectionPanel(engine:learning.reflection)
            Divider()
            PolicyPanel(learning:learning)
            if !s.hidden.isEmpty {
                Divider()
                Text("不再推荐").font(.headline)
                ForEach(s.hidden,id:\.self){key in
                    HStack{Text(NavKey.title(key));Spacer();Button("恢复"){learning.mute(key,false)}}
                }
            }
            Divider()
            Button("重置学习记录…"){confirm=true}.confirmationDialog("清除工作记录、策略历史、访问偏好和上次推荐？保留我的收藏、隐藏项和手动纠错。开启时会重新分析。",isPresented:$confirm){
                Button("重置",role:.destructive){learning.clear()}
            }
        }
    }
}
