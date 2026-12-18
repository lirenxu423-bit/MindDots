import SwiftUI

// A manually selected, exact passage is never added to automatic eligibility.
extension Inquiry {
    static func canSelect(_ d:Clip,_ p:Preferences)->Bool {
        guard p.askCloud==true,p.limit>0,restriction(d,p)==nil,Clip.guardText(d.e.name,p)==nil else{return false}
        let ignored=p.excluded.components(separatedBy:CharacterSet(charactersIn:",，\n、")).map(squash).filter{!$0.isEmpty}
        return !ignored.contains{(d.e.path+" "+d.raw.text).localizedCaseInsensitiveContains($0)}
    }
    static func selected(_ text:String,in d:Clip,prefs p:Preferences)->String?{
        let s=squash(text)
        guard canSelect(d,p),(12...260).contains(s.count),squash(d.raw.text).contains(s),
              !blocked(s,p),!sensitive(s),!s.contains("@"),!s.contains("://"),
              s.range(of:"(?i)内部|internal|人员|人名|作者|讲师|地址|销售|客户名单|密码|金额|手机号|[0-9]+[.,]?[0-9]*[%万亿元]|[0-9]{6,}",options:.regularExpression)==nil
        else{return nil}
        return s
    }
}
@MainActor extension Relations {
    func reviewPassage(_ text:String,file:Clip,stamp:String) {
        guard !testing,!busy,!processing,!searching,!authorizing,digest==stamp,rule.asking,
              !Inquiry.blocked(rule.query,prefs),let snippet=Inquiry.selected(text,in:file,prefs:prefs),
              stillCurrent(file.e),var answer=findings,answer.cloudPlan,
              let note=answer.notes.first(where:{$0.id==file.id}),!note.judged,note.grade<=2,
              Inquiry.excerpt(file,prefs)==nil else {progress="选段或搜索范围已变更，请重新核对";return}
        let run=UUID(),question=rule.query
        searchID=run;searching=true;progress="正在复核选段…"
        inquiry=Task { [weak self] in
            guard let self else{return}
            defer{if searchID==run{searching=false;drain()}}
            do{
                try validate(run)
                try await Task.detached(priority:.userInitiated){try Vault.check()}.value
                try validate(run)
                guard stamp==digest,stillCurrent(file.e),Inquiry.selected(snippet,in:file,prefs:prefs) != nil else{throw AtlasError("原件或范围已变化")}
                struct Payload:Codable {let question:String;let materials:[Brief]}
                let excerpts=[Brief(number:1,text:snippet)]
                let payload=try Inquiry.json(Payload(question:question,materials:excerpts))
                let review:Review=try await exchange(Inquiry.judge,payload,run,700)
                try validate(run)
                guard stamp==digest,stillCurrent(file.e) else{throw AtlasError("原件或范围已变化")}
                Inquiry.apply(review.results,excerpts,[file.id],to:&answer)
                guard let i=answer.notes.firstIndex(where:{$0.id==file.id && $0.judged}) else{throw AtlasError("模型未给出可核对的原文，保留本机结果")}
                answer.notes[i].revision=file.id+"|"+file.raw.stamp
                answer.sent+=1
                if let n=answer.reviewReasons?["隐私或摘录限制"] {answer.reviewReasons?["隐私或摘录限制"]=n>1 ? n-1:nil}
                findings=answer;cached[stamp]=answer;write("intent-cache-v1",cached)
                progress="选段已复核 · 引文已核对"
                onMemberships?(docs)
            }catch{
                guard searchID==run else{return}
                if error is KeyAccessError{needsAccess=true}
                progress=(error as? AtlasError)?.localizedDescription ?? "选段复核未完成"
            }
        }
    }
}
struct PassagePanel:View {
    @ObservedObject var r:Relations
    let d:Clip
    let stamp:String
    @Environment(\.dismiss) var dismiss
    @VState private var draft=""
    var body:some View {
        let approved=Inquiry.selected(draft,in:d,prefs:r.prefs)
        VStack(alignment:.leading,spacing:12){
            Text("复核选段").font(.title2.bold())
            Text(d.e.name).lineLimit(1).truncationMode(.middle)
            Text("此文件未自动发送。请从下方复制一段可对外分享的连续原文，避免人名、客户机密和业务数据。").foregroundStyle(.secondary)
            ScrollView {Text(verbatim:squash(d.raw.text)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(10)}.frame(height:145).background(.quaternary,in:RoundedRectangle(cornerRadius:8))
            Text("将发送给 DeepSeek 的问题和选段").font(.headline)
            Text(verbatim:r.rule.query).lineLimit(3)
            TextEditor(text:$draft).font(.body).frame(height:76).padding(6).overlay(RoundedRectangle(cornerRadius:7).stroke(Color.secondary.opacity(0.4)))
            Text(approved==nil ? "请粘贴 12 至 260 字连续、非敏感原文。系统无法识别所有敏感信息。":"仅发送当前问题及以上选段，合并空格与换行，按 API 用量计费。").foregroundStyle(.secondary).font(.callout)
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("确认发送这一段"){
                    if let approved{r.reviewPassage(approved,file:d,stamp:stamp);dismiss()}
                }.disabled(approved==nil || r.searching || r.digest != stamp).buttonStyle(.borderedProminent)
            }
        }.padding(22).frame(width:570)
    }
}
