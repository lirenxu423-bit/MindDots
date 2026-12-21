import Foundation
import NaturalLanguage

// Keep semantic results separate from exact facet memberships. No network calls.
struct VectorSpace {
    private var rows=[String:(String,[Float])]()
    private var mean=[Float]()
    private var matrix=[String:[Float]]()
    private lazy var encoder=NLEmbedding.sentenceEmbedding(for:.simplifiedChinese)
    private func unit(_ source:[Float])->[Float] {
        let centered=zip(source,mean).map(-)
        let norm=max(0.00001,sqrt(centered.reduce(Float.zero){$0+$1*$1}))
        return centered.map{$0/norm}
    }
    mutating func rebuild(_ inputs:[(String,String)]) -> Int {
        guard let nl=encoder else{return 0}
        var next=[String:(String,[Float])]()
        var sum=[Float](repeating:0,count:nl.dimension)
        for (id,text) in inputs {
            let v:[Float]
            if let saved=rows[id],saved.0==text {v=saved.1}
            else if let value=nl.vector(for:text) {v=value.map{Float($0)}}
            else {continue}
            next[id]=(text,v)
            for i in sum.indices {sum[i]+=v[i]}
        }
        rows=next
        mean=sum.map{$0/Float(max(1,rows.count))}
        matrix=rows.mapValues{unit($0.1)}
        return matrix.count
    }
    mutating func scores(_ text:String,source:String)->[String:Float] {
        let q:[Float]
        if let stored=matrix[source] {q=stored}
        else if !matrix.isEmpty,let v=encoder?.vector(for:text){q=unit(v.map{Float($0)})}
        else{return [:]}
        return matrix.mapValues{v in zip(q,v).reduce(Float.zero){$0+$1.0*$1.1}}
    }
}
final class SemanticWorker {
    private let queue=DispatchQueue(label:"app.mindmyfiles.map.concepts",qos:.utility)
    private var space=VectorSpace()
    func rebuild(_ inputs:[(String,String)],done:@escaping(Int)->Void){
        queue.async {
            let n=self.space.rebuild(inputs)
            DispatchQueue.main.async{done(n)}
        }
    }
    func scores(for text:String) async -> [String:Float] {
        await withCheckedContinuation { continuation in
            search(text,source:""){continuation.resume(returning:$0)}
        }
    }
    func search(_ text:String,source:String,done:@escaping([String:Float])->Void){
        queue.async {
            let scores=self.space.scores(text,source:source)
            DispatchQueue.main.async{done(scores)}
        }
    }
}
let businessAxes=["品类","品牌","部门","项目","主题","渠道","材料类型","年度","提及","参考项目"]
extension Clip {
    var business:[Edge] {tags.filter{businessAxes.contains($0.axis)}}
    var vectorInput:String {
        let fields=[title]+business.prefix(8).map(\.value)+[String((summary.isEmpty ? raw.text:summary).prefix(85))]
        return fields.joined(separator:" ")
    }
    func matchInfo(_ terms:[String])->(Int,String){
        let name=normalized(e.name)
        let fields=tags.filter{$0.axis != "收录于"}
        var score=0,reasons=[String]()
        for t in terms {
            if let tag=fields.first(where:{normalized($0.value)==t}){
                score+=100;reasons.append(tag.axis+" · "+tag.value)
            }else if name.contains(t){score+=70;reasons.append("文件名")}
            else if let tag=fields.first(where:{normalized($0.value).contains(t)}){score+=55;reasons.append(tag.axis+" · "+tag.value)}
            else if normalized(summary).contains(t){score+=35;reasons.append("摘要")}
            else if pageText.contains(t){score+=24;reasons.append("正文页")}
            else if normalized(raw.text).contains(t){score+=20;reasons.append("正文片段")}
            else {score+=5;reasons.append("路径")}
        }
        return (score+(terms.isEmpty ? 0:name.contains(terms.joined()) ? 10:0),reasons.joined(separator:"  /  "))
    }
}
struct Suggestion:Identifiable {
    let doc:Clip
    let reason:String
    let score:Float
    var via:String?=nil
    var id:String{doc.id}
}
extension RuleSet {
    var terms:[String]{query.split(whereSeparator:{$0.isWhitespace}).map{normalized(String($0))}.filter{!$0.isEmpty}}
    var title:String {
        let bits=([query]+filters.keys.sorted().compactMap{filters[$0]?.sorted().joined(separator:" 或 ")}).filter{!$0.isEmpty}
        return bits.isEmpty ? scope:bits.joined(separator:" · ")
    }
    var steps:[(String,RuleSet)]{
        var q=RuleSet()
        var result=[("全部资料",q)]
        if scope != q.scope{q.scope=scope;result.append((scope,q))}
        if !query.isEmpty {q.query=query;result.append((query,q))}
        for name in pathOrder ?? filters.keys.sorted(){
            guard let values=filters[name] else{continue}
            for value in values.sorted(){q.toggle(name,value)}
            result.append((values.sorted().joined(separator:" 或 "),q))
        }
        return result
    }
    var home:Bool{query.isEmpty && scope=="全部资料" && filters.isEmpty}
}
extension Relations {
    func refreshVectors(){
        generation+=1
        let epoch=generation
        vectorCount = -1
        semantic.rebuild(docs.map{($0.id,$0.vectorInput)}){[weak self] n in
            guard let self,self.generation==epoch else{return}
            self.vectorCount=n
            self.requestScores()
        }
    }
    func requestScores(){
        debounce?.cancel()
        if !similarity.isEmpty{similarity=[:]}
        let q=rule
        if q.asking && (vectorCount<=0 || findings==nil) {localAnswer()}
        guard vectorCount>0, !q.chosen.isEmpty || !q.terms.isEmpty else{return}
        let epoch=generation
        let work=DispatchWorkItem{[weak self] in
            guard let self,self.rule==q,self.generation==epoch else{return}
            self.semantic.search(q.query,source:q.chosen){[weak self] v in
                guard let self,self.rule==q,self.generation==epoch else{return}
                self.similarity=v
                if q.asking && !self.searching && self.findings?.cloudPlan != true {self.localAnswer()}
            }
        }
        debounce=work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18,execute:work)
    }
    func typing(_ text:String) {
        guard text != rule.query else{return}
        applyTypedRule(snapshot().typedRule(text,known:Array(facets["品牌"]?.keys ?? [:].keys)))
    }
    func applyTypedRule(_ next:RuleSet) {
        if rule.query.isEmpty || !rule.chosen.isEmpty || !rule.filters.isEmpty {stack.append(rule);if stack.count>100{stack.removeFirst()}}
        forward=[];rule=next
        navChanged?()
    }
    func focus(_ d:Clip){
        var next=rule
        if rule.asking || !visible.contains(where:{$0.id==d.id}){next=RuleSet()}
        next.chosen=d.id;show(next)
    }
    func explore(_ edge:Edge){
        var next=rule
        if !next.chosen.isEmpty || next.filters[edge.axis] != nil {jump(edge);return}
        next.toggle(edge.axis,edge.value);show(next)
    }
    func recommendations(_ direct:[Clip],_ file:Clip?)->[Suggestion]{
        snapshot().recommendations(direct,file)
    }
}
