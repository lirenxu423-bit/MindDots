import SwiftUI

struct ClassPlan:Codable,Equatable {
    var names=[String:String]() // validated topic -> compact section
    var patterns=[String:String]()
}
struct Preferences88:Codable {
    var locked=[String:String]()
    var finals=[String:String]()
    var policy=ClassPlan()
    var history=[ClassPlan]()
    var checked:Date?
    var paused=false
    var log=[String]()
    mutating func apply(_ next:ClassPlan,now:Date){
        checked=now
        guard policy != next else{return}
        history=Array((history+[policy]).suffix(15));policy=next
    }
    mutating func undo(){
        guard let prior=history.popLast() else{return}
        policy=prior;paused=true
    }
}
struct Edition {
    var paths:[String]
    var pick:String
    var latest:String
}
struct Insights {
    var promoted=[String:Set<String>]()
    var labels=[String:String]()
    var reasons=[String:String]()
    var byPath=[String:Clip]()
    var versions=[String:Edition]()
    var scores=[String:Int]()
    var badges=[String:String]()
    var policy=Preferences88()
    static let sections=["品牌资料","需求与沟通","项目方案","复盘与案例","经营与管理","市场研究","知识与学习","AI 与技术","产品资料","图片与音视频","其他资料"]
    static let suffix=try! NSRegularExpression(pattern:#"(?i)(?:[\s_·.\-—（）()【】]*(?:v\d+(?:\.\d+)*|第[一二三四五六七八九十\d]+版|修订\d*版?|初稿|初版|终稿|定稿|最终版|正式版|客户确认版|客户版|修改版|修改稿|内部讨论修改|内部版|草稿|副本|拷贝|[\(（]\d+[\)）]|[_\-]新)[）)】]*)+$"#)
    static func stem(_ d:Clip)->String {
        let s=d.title
        return normalized(suffix.stringByReplacingMatches(in:s,range:NSRange(s.startIndex...,in:s),withTemplate:""))
    }
    static func signals(_ d:Clip)->[String] {
        let a=d.tags.filter{["项目","主题","品类","材料类型","渠道"].contains($0.axis)}.map(\.id)
        return a+["格式 · "+d.ext]
    }
    static func plan(_ docs:[Clip],_ prefs:Preferences88,_ topics:TopicIndex)->ClassPlan {
        var plan=ClassPlan()
        var evidence=[String:[String:Set<String>]]()
        for d in docs {
            guard let fixed=prefs.locked[d.id] else{continue}
            for k in signals(d) where !k.hasPrefix("格式 · ") {
                evidence[k,default:[:]][fixed,default:[]].insert(d.raw.hash ?? d.id)
            }
        }
        for (key,groups) in evidence {
            let n=groups.values.reduce(0){$0+$1.count}
            if let top=groups.max(by:{$0.value.count<$1.value.count}),top.value.count>=3,top.value.count*5>=n*4 {plan.patterns[key]=top.key}
        }
        // Repeated topics split out of broad groups. Merge overlapping evidence and retire sparse topics.
        let hashes=Dictionary(uniqueKeysWithValues:docs.map{($0.e.path,$0.raw.hash ?? $0.id)})
        var seen=[(String,Set<String>)]()
        for k in topics.ranked where ["主题","渠道","项目","品类"].contains(NavKey.axis(k)) {
            let files=Set((topics.paths[k] ?? []).compactMap{hashes[$0]})
            let raw=NavKey.title(k)
            let aliases=["AI":"AI 与技术","AI 时代":"AI 与技术","AI 原生":"AI 与技术","人工智能":"AI 与技术","经营":"经营与管理","管理":"经营与管理","视频":"图片与音视频","学习":"知识与学习","内容种草":"种草"]
            let label=aliases[raw] ?? raw
            guard files.count >= (prefs.policy.names[k] == nil ? 8:4),label.count>=2,label.count<=18 else{continue}
            if let same=seen.first(where:{$0.1.intersection(files).count*5>=4*max(files.count,$0.1.count)}){
                plan.names[k]=same.0
            }else if seen.count<6 {
                seen.append((label,files));plan.names[k]=label
            }
        }
        return plan
    }
    static func base(_ d:Clip)->String {
        let kinds=Set(d.values("材料类型"))
        let s=d.title.lowercased()
        func has(_ words:[String])->Bool{words.contains{s.contains($0)}}
        if ["zip","rar","7z"].contains(d.ext) {return "压缩包"}
        if has(["MindDots","MindMyFiles","脚本","安装说明","使用说明","操作速查","readme","说明文档"]){return "工具与说明"}
        if has(["渠道复盘","投放复盘","项目复盘","数据复盘"]){return "复盘与案例"}
        if !kinds.isDisjoint(with:["预算","测算","合同","协议","报价"]) || has(["费用","营收","成本","分账","财务","人力","绩效","okr"]){return "经营与管理"}
        if kinds.contains("复盘") || has(["复盘","案例","结案","report"]){return "复盘与案例"}
        if !kinds.isDisjoint(with:["需求","纪要"]) || has(["brief","沟通记录","需求"]){return "需求与沟通"}
        if kinds.contains("方案") || has(["方案","提案","投放","策略","合作计划"]){return "项目方案"}
        if has(["企业全景","品牌介绍","品牌资料","品牌手册"]){return "品牌资料"}
        if has(["市场","行业","竞品","洞察","调研","趋势"]){return "市场研究"}
        if has(["产品","卖点","成分"]){return "产品资料"}
        if has(["课程","学习","笔记","论文","作业","培训","认知","演讲","手册"]){return "知识与学习"}
        if d.values("主题").contains("AI") || has(["agent","开发","自动化","工作流","部署","技术","futurelens"]){return "AI 与技术"}
        if ["mp4","mov","jpg","png","jpeg","mp3","m4a","wav","webp","gif"].contains(d.ext){return "图片与音视频"}
        if has(["分享","课堂","课件","课程","论坛","认知","心得","论文","研讨","方法论","训练营","公开课","观点","个人笔记"]) {return "知识与学习"}
        if has(["确认版","修订","定稿","沟通版","沟通稿","种草","规划","战略","计划","全案","招募"]){return "项目方案"}
        if !d.values("品牌").isEmpty{return "品牌资料"}
        if !d.values("项目").isEmpty{return "项目方案"}
        return "其他资料"
    }
    static func revision(_ d:Clip)->Int {
        let t=d.title.lowercased()
        guard let range=t.range(of:#"(?:v|修订|第)\d{1,3}(?:版)?$"#,options:.regularExpression) else{return 0}
        return min(99,Int(t[range].filter(\.isNumber)) ?? 0)
    }
    init(){}
    init(_ docs:[Clip],_ p:Preferences88,_ topics:TopicIndex,_ shelf:Shelf) {
        policy=p
        var dyn=[String:String]()
        for k in p.policy.names.keys.sorted().reversed(){
            for path in topics.paths[k] ?? [] {dyn[path]=p.policy.names[k]}
        }
        var families=[String:[Clip]]()
        let recent=Set(shelf.recent.prefix(30).map(\.path))
        for d in docs {
            let path=d.e.path
            byPath[path]=d
            let inferred=Self.signals(d).compactMap{p.policy.patterns[$0]}.first
            var label=Self.base(d)
            var source="名称与资料属性"
            if ["其他资料","AI 与技术","图片与音视频","知识与学习"].contains(label),let group=dyn[path],group != label {label=group;source="多份独立资料共同出现的主题"}
            if let inferred{label=inferred;source="根据多次手动纠正归类"}
            if let fixed=p.locked[d.id]{label=fixed;source="手动指定"}
            labels[path]=label;reasons[path]=source+" · "+label
            let stem=Self.stem(d)
            let confirmed=p.finals[d.id]==d.raw.stamp
            if confirmed{badges[path]="确认定稿"}
            let key=d.title
            var score=confirmed ? 10000:0
            if key.contains("客户确认") || key.contains("正式版") || key.contains("定稿") || key.contains("最终版"){score+=150}
            if key.contains("初稿") || key.contains("草稿") || key.contains("内部讨论"){score-=50}
            if shelf.contains(path){score+=35}
            if recent.contains(path){score+=8}
            if !d.raw.text.isEmpty{score+=3}
            scores[path]=score+Self.revision(d)
            if stem.count>=5,["pptx","ppt","pdf","key","docx","doc","xlsx","xls","html","md","pages","numbers"].contains(d.ext) {
                families[d.ext+"|"+stem,default:[]].append(d)
            }
        }
        for list in families.values where list.count>1 {
            guard Set(list.map{$0.raw.hash ?? $0.id}).count>1,Set(list.map(\.title)).count>1 else{continue}
            let ordered=list.sorted{a,b in
                let x=a.e.modified ?? .distantPast,y=b.e.modified ?? .distantPast
                return x==y ? a.e.path<b.e.path:x>y
            }
            let latest=ordered[0].e.path
            let best=ordered.max{a,b in
                let x=scores[a.e.path,default:0],y=scores[b.e.path,default:0]
                return x==y ? (a.e.modified ?? .distantPast)<(b.e.modified ?? .distantPast):x<y
            }!.e.path
            let v=Edition(paths:ordered.map(\.e.path),pick:best,latest:latest)
            for path in v.paths {
                versions[path]=v
                if badges[path]==nil{badges[path]=path==best ? (path==latest ? "推荐 · 最新":"推荐版本") : path==latest ? "最近修改":"其他版本"}
            }
        }
    }
    func sorted(_ files:[Entry],_ mode:Int)->[Entry] {
        files.sorted{a,b in
            if mode==2 && a.bytes != b.bytes{return (a.bytes ?? -1)>(b.bytes ?? -1)}
            if mode==3 {
                let x=scores[a.path,default:0],y=scores[b.path,default:0]
                if x != y{return x>y}
            }
            if (mode==1 || mode==3) && a.modified != b.modified{return (a.modified ?? .distantPast)>(b.modified ?? .distantPast)}
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

extension Model {
    static let policyKey="smart.sections.88"
    func updateInsights(_ docs:[Clip],_ next:TopicIndex,force:Bool=false){
        var p=insights.policy
        if let r=learning.relation,!loaded88 {
            if let stored=try? r.storage?.get(Self.policyKey,Preferences88.self){p=stored}
            loaded88=true
        }
        if !docs.isEmpty,learning.state.enabled,learning.work.auto,!p.paused,
           (force || p.checked.map{!Calendar.current.isDateInToday($0)} ?? true),next.ready,
           let r=learning.relation,!r.busy {
            var candidate=p
            candidate.apply(Insights.plan(docs,p,next),now:Date())
            if r.write(Self.policyKey,candidate){p=candidate}
        }
        insights=Insights(docs,p,next,shelf)
        var organized=next
        let active=learning.reflection.state.active
        active.order(&organized,focus,learning.state.hidden)
        active.apply(&insights,organized,focus,learning.state.hidden)
        learning.relation?.insights=insights
    }
    func change88(_ edit:(inout Preferences88)->Void){
        guard let r=learning.relation else{return}
        var p=insights.policy;edit(&p)
        guard r.write(Self.policyKey,p) else{return}
        insights=Insights(r.docs,p,topics,shelf)
        learning.reflection.state.active.apply(&insights,topics,focus,learning.state.hidden)
        r.insights=insights
        rebuild()
    }
    func assign(_ file:Entry,_ name:String?){
        guard let d=insights.byPath[file.path],file.identity==d.e.identity else{return}
        change88{$0.locked[d.id]=name}
        learning.reflection.visit(file,correction:true)
    }
    func finalize(_ file:Entry){
        guard let d=insights.byPath[file.path],file.identity==d.e.identity else{return}
        let was=insights.policy.finals[d.id]==d.raw.stamp
        change88{p in
            for path in insights.versions[file.path]?.paths ?? [] {
                if let id=insights.byPath[path]?.id {p.finals[id]=nil}
            }
            p.finals[d.id]=was ? nil:d.raw.stamp
        }
    }
    var supportsSmart:Bool {virtual && !searchActive && !branch.hasPrefix("@来源:") && !branch.hasPrefix("@文件:")}
    var useSmart:Bool {supportsSmart && smart}
    var shortcutLabel:String {useSmart && sub.hasPrefix("@分类:") ? NavKey.title(sub):itemTitle(branch)}
    func flipSmart(_ on:Bool){
        smart=on
        if !testing {UserDefaults.standard.set(!on,forKey:"sourceSections88")}
        location.sub=branch;rebuild()
    }
    var outside:[Entry] {catalog.items.filter{($0.path.hasPrefix(roots[0]+"/") || $0.isExternal) && insights.byPath[$0.path]==nil}}
}
