import JavaScriptCore
import Foundation
import NaturalLanguage
import SwiftUI

struct LearnedTopic:Codable {
    let key:String
    let members:[String:String] // document identity -> revision
    let reason:String
}
struct VisitSignal:Codable {
    var weight:Double
    var at:Date
    func decayed(_ date:Date)->Double { weight * pow(0.5,max(0,date.timeIntervalSince(at))/1209600) }
}
struct LearningState:Codable {
    var workMemory:WorkMemory?
    var enabled=true
    var hidden=[String]()
    var usage=[String:VisitSignal]()
    var results=[LearnedTopic]()
    var fingerprint=""
    var completed:Date?
    var count=0
    var evidence=0
}
enum AtlasHarness {
    struct Features:Codable {
        let hash:String,title:String
        let activity:Double
        var terms:[String:Int]
    }
    struct Batch:Codable {
        var rows:[Features],hidden:[String],pins:[String],interest:[String:Double]
    }
    struct Reply:Decodable {
        struct Group:Decodable {
            let key:String,refs:[Int],n:Int,activity:Double,human:Int,ai:Int,title:Int
        }
        let engine:String,topics:[Group]
    }
    static let generic=Set("资料 项目 方案 终版 定稿 报告 复盘 课程 作业 什么 如何 通过 基于 我们 分享 介绍 目录 版本 文件 案例 实战 业务 公司 进行 以及 一个 学习 论文 讲师 演讲 演示 部分 附件 相关 其他 观点 视频 直播 第一 第二 第三 解析 课件 课后 混沌 领教 二期 测试 副本 沟通 审阅 最终 中国 参考 出处 来源 原文 课前 小组 模块 模板 起来 材料 结论 摘要 内容提要 附录 引用 标题 目录索引 怎么 为什么 怎样 哪些 这个 那个 使用 可以 需要 讲稿 作者 下载 演讲稿".split(separator:" ").map(String.init))
    static func phrases(_ text:String,_ tokenizer:NLTokenizer)->Set<String>{
        tokenizer.string=text
        var result=Set<String>(),prior="",end=text.startIndex
        tokenizer.enumerateTokens(in:text.startIndex..<text.endIndex){range,_ in
            let word=String(text[range])
            defer{end=range.upperBound}
            guard (2...9).contains(word.count),word.unicodeScalars.allSatisfy({(0x4e00...0x9fff).contains($0.value)}),!generic.contains(word) else{prior="";return true}
            if word.count>=3 {result.insert(word)}
            if range.lowerBound==end && !prior.isEmpty && prior.count+word.count<=10 {result.insert(prior+word)}
            prior=word
            return true
        }
        return result
    }
    static func make(_ docs:[Clip],_ shelf:Shelf,_ notes:Notes,_ prefs:Preferences,_ cloud:[String:Set<String>],_ state:LearningState,_ focus:[String],_ date:Date)->Batch {
        let tokenizer=NLTokenizer(unit:.word)
        tokenizer.setLanguage(.simplifiedChinese)
        let stars=Set(shelf.stars.map(\.path))
        var recent=[String:Double]()
        for file in shelf.recent{recent[file.path]=3*pow(0.5,max(0,date.timeIntervalSince(file.seen))/1209600)}
        var seeds=Set(focus.filter{$0.hasPrefix("@主题:")}.map(NavKey.title))
        // Pending model topics can suggest a search, never a confirmed relationship.
        func supported(_ d:Clip)->Set<String> {
            Set(d.suggestions.filter{$0.axis=="主题" && $0.why.hasPrefix("DeepSeek") && d.raw.text.contains($0.value)}.map(\.value))
        }
        for d in docs {
            seeds.formUnion(supported(d))
            for e in d.tags where e.axis=="主题" && (e.why=="手动确认" || e.why.hasPrefix("DeepSeek")){seeds.insert(e.value)}
            seeds.formUnion(cloud[d.id] ?? [])
        }
        let rows=docs.map{d -> Features in
            let title=d.title.replacingOccurrences(of:#"(?i)[ _\-]*(?:\(\d+\)|副本|v[\d.]+)$"#,with:"",options:.regularExpression)
            var row=Features(hash:d.raw.hash ?? signature(d.id),title:signature(normalized(title)),activity:(recent[d.e.path] ?? 0)+(stars.contains(d.e.path) ? 2:0),terms:[:])
            let excerpt=String(d.raw.text.prefix(200))
            guard !d.values("材料类型").contains("索引"),Clip.guardText(d.e.path+" "+excerpt,prefs)==nil else{return row}
            let denied=Set((notes.minus[d.id] ?? []).compactMap{$0.components(separatedBy:" · ").last})
            func add(_ axis:String,_ term:String,_ strength:Int){
                guard !generic.contains(term),!denied.contains(term),(2...32).contains(term.count),!term.contains(":"),!term.contains("\n") else{return}
                let key=NavKey.tag(axis,term)
                row.terms[key]=max(row.terms[key] ?? 0,strength)
            }
            for edge in d.business where ["主题","项目","渠道","品类"].contains(edge.axis) {
                add(edge.axis,edge.value,edge.why=="手动确认" ? 6:(edge.why.hasPrefix("DeepSeek") ? 5:4))
            }
            for value in supported(d).union(cloud[d.id] ?? []) {add("主题",value,5)}
            let occupied=Set(d.tags.map(\.value)).union(brands)
            for t in phrases(title,tokenizer).subtracting(occupied){add("主题",t,3)}
            for t in phrases(excerpt,tokenizer).subtracting(occupied) where t.count>=4 {add("主题",t,1)}
            let text=String(d.raw.text.prefix(1500))
            for t in seeds where t.count>=3 && !occupied.contains(t) && (title.contains(t) || text.contains(t)){add("主题",t,title.contains(t) ? 3:1)}
            return row
        }
        return Batch(rows:rows,hidden:state.hidden,pins:focus.filter{$0.hasPrefix("@")},interest:state.usage.mapValues{$0.decayed(date)})
    }
    static func run(_ batch:Batch,_ docs:[Clip],_ bundle:URL)throws->[LearnedTopic]{
        let encoder=JSONEncoder()
        let payload=try encoder.encode(batch)
        guard payload.count < 16*1024*1024 else{throw AtlasError("资料过多")}
        // Only the bundled script runs in the context. Pass documents as JSON data.
        let file = bundle.appendingPathComponent("Contents/Resources/discover.js")
        guard let script = try? String(contentsOf:file,encoding:.utf8),
              let context = JSContext() else { throw AtlasError("本地分类组件不可用") }
        context.evaluateScript(script)
        guard context.exception == nil,
              let result = context.objectForKeyedSubscript("rankTopics")?.call(withArguments:[String(decoding:payload,as:UTF8.self)]),
              context.exception == nil, result.isString, let output = result.toString(),
              let data = output.data(using:.utf8), data.count < 4*1024*1024 else {
            throw AtlasError("本地分类计算失败")
        }
        let reply=try JSONDecoder().decode(Reply.self,from:data)
        guard reply.engine=="mindmyfiles-local",reply.topics.count<=20+batch.pins.count else{throw AtlasError("响应异常")}
        var keys=Set<String>()
        return try reply.topics.map{g in
            var members=[String:String](),hashes=Set<String>(),titles=Set<String>()
            for i in g.refs {
                guard docs.indices.contains(i),batch.rows[i].terms[g.key] != nil else{throw AtlasError("缺少证据")}
                members[docs[i].id]=docs[i].raw.stamp
                hashes.insert(batch.rows[i].hash);titles.insert(batch.rows[i].title)
            }
            guard keys.insert(g.key).inserted,g.n<=min(hashes.count,titles.count),g.n>=2 || batch.pins.contains(g.key) else{throw AtlasError("重复证据")}
            var reason=["\(g.n) 份独立资料"]
            if g.human>0{reason.append("手动确认")}
            if g.ai>0{reason.append("DeepSeek 原文证据")}
            if g.title>0{reason.append("标题共现")}
            if reason.count==1{reason.append("共同标签")}
            if g.activity>0.1{reason.append("近期访问或收藏")}
            if (batch.interest[g.key] ?? 0)>0.1{reason.append("常用主题")}
            return LearnedTopic(key:g.key,members:members,reason:reason.joined(separator:" · "))
        }
    }
}
