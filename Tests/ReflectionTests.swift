import Foundation

@MainActor extension Controller {
    func checkReflection()throws{
        guard testing,fixture != nil else{exit(17)}
        func expect(_ ok:Bool,_ label:String){
            print(ok ? "PASS":"FAIL","reflection",label)
            fflush(stdout)
            if !ok{exit(18)}
        }
        let now=Date(),week=ReflectState.week
        var state=ReflectState()
        state.enabled=true
        expect(state.due(now)==true,"first run monthly")
        state.checked(true,now)
        expect(state.due(now)==nil && state.due(now.addingTimeInterval(week))==false,"weekly cadence")
        expect(state.due(now.addingTimeInterval(33*86400))==true,"missed month catch up once")
        let key=NavKey.tag("主题","示例客户独立标签"),other=NavKey.tag("渠道","小红书")
        var topics=TopicIndex()
        topics.ranked=[other,key];topics.ready=true
        let docs=(0..<100).map{i -> Clip in
            let name="独立材料样本"+String(i)+".txt"
            let entry=Entry(identity:"id"+String(i),path:"01_资料库/"+name,type:"file",id:i,name:name,parent:"01_资料库",searchKey:"",modified:now,bytes:200)
            let raw=Extracted(stamp:"stamp",text:i==9 ? "个人工资薪资数字绝不能进入本次统计":"样本原文内容完全不应传入模型中作为输入材料",hash:"h"+String(i),prior:"")
            return Clip(e:entry,raw:raw)
        }
        topics.paths[key]=Set(docs.prefix(10).map{$0.e.path})
        topics.paths[other]=Set(docs.prefix(9).map{$0.e.path})
        var p=Preferences88()
        p.locked[docs[0].id]="手动保留"
        let info=Insights(docs,p,topics,Shelf())
        var prefs=Preferences();prefs.askCloud=true
        func build()->ReflectInput{
            ReflectInput(docs,topics,info.labels,prefs,WorkMemory(),[],[],[],state,true,now)
        }
        let input=build(),payload=try input.encoded()
        expect(input.payload.documents==99 && !payload.contains("示例客户") && !payload.contains("样本原文") && !payload.contains(".txt") && !payload.contains("01_资料库"),"private content and identifiers stay local")
        expect(input.evidence.contains(where:{$0.contains("可统计 9 / 全库 10 份")}),"filtered samples distinguished from local totals")
        prefs.askFolder="question-only"
        expect(build().payload.documents==0,"question only blocks summary")
        prefs.askFolder=nil;prefs.excluded="样本原文"
        expect(build().payload.documents==0,"respects exclusion list")
        guard let id=input.rules.first(where:{$0.value.action=="split" && $0.value.key==key})?.key else{throw AtlasError("缺少提取候选")}
        let answer=ReflectAnswer(diagnosis:"测试",picks:[.init(id:9999,reason:"无效"),.init(id:id,reason:"同类"),.init(id:id,reason:"重复")])
        func simulate(_ pins:[String])->(ReflectPolicy,ReflectAudit) {
            Reflection.simulate(input,answer,0,true,now,state,docs,topics,info,pins,[])
        }
        let (policy,audit)=simulate([])
        expect(policy.rules.count==1 && audit.held.count==2 && audit.affected==9,"unknown and duplicate options rejected, manual wins")
        expect(simulate([key]).0.rules.isEmpty,"pins excluded")
        var updated=info
        policy.apply(&updated,topics,[],[])
        expect(updated.labels[docs[0].e.path]=="手动保留" && updated.labels[docs[1].e.path]==NavKey.title(key),"actual classification matches replay")
        let merge=ReflectPolicy(rules:[ReflectRule(action:"merge",key:key,target:other)])
        var merged=topics
        merge.order(&merged,[],[])
        expect(merged.ranked==[other] && merged.paths[other]?.count==10,"merge preserves membership")
        var frozen=topics
        merge.order(&frozen,[other],[])
        expect(frozen.ranked==topics.ranked,"protected destination")
        var metrics=[SearchTrace]()
        for i in 1...12{
            metrics.append(SearchTrace(at:now.addingTimeInterval(-Double(i)),hit:"hash"))
            metrics.append(SearchTrace(at:now.addingTimeInterval(Double(i))))
            metrics.append(SearchTrace(at:now.addingTimeInterval(week+Double(i))))
        }
        state.traces=metrics;state.adopt(policy,at:now)
        expect(simulate([]).0==policy && simulate([]).1.applied.isEmpty,"hold during observation")
        let persisted=try JSONEncoder().encode(state)
        var copy=try JSONDecoder().decode(ReflectState.self,from:persisted)
        copy.undo("测试")
        expect(!copy.enabled && copy.active.rules.isEmpty && copy.history.isEmpty,"persisted one click rollback")
        state.assess(now.addingTimeInterval(week))
        expect(state.active==policy && state.enabled,"one week insufficient")
        state.assess(now.addingTimeInterval(2*week+1))
        expect(state.active.rules.isEmpty && !state.enabled,"two poor weeks revert and pause")
        var small=ReflectState();small.enabled=true;small.adopt(policy,at:now)
        small.assess(now.addingTimeInterval(2*week+1))
        expect(small.active==policy && small.enabled && small.observation==nil,"insufficient data never claims gain")
    }
}
