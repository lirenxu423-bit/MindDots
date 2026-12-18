import SwiftUI

extension Relations {
    func scanImages(_ d:Clip) {
        guard !busy,!searching,!readingImages,let book=d.raw.book,!book.emptyPages.isEmpty else{return}
        let base=folder
        readingImages=true
        progressOCR="正在本机识别图片页…"
        worker.async {
            do{
                guard stillCurrent(d.e),!d.e.isExternal || d.e.validExternal() else{throw AtlasError("文件位置或内容已变化，请刷新")}
                var next=book
                try next.readImages(d.e.originalURL)
                let count=next.pages.filter{$0.ocr}.count-book.pages.filter{$0.ocr}.count
                let db=try Ledger(base)
                guard count>0 else{throw AtlasError("未识别出新的文字，请预览原件")}
                guard stillCurrent(d.e),var raw=try db.get("doc:"+d.id,Extracted.self),raw.stamp==d.raw.stamp,raw.prior==d.e.path else{throw AtlasError("原件已经变化，请刷新后重试")}
                raw.book=next
                try db.put("doc:"+d.id,raw)
                let key=next.searchText
                DispatchQueue.main.async{
                    self.readingImages=false
                    self.progressOCR="已识别 \(count) 页，文字仅保存在本机"
                    guard let i=self.docs.firstIndex(where:{$0.id==d.id && $0.raw.stamp==d.raw.stamp}) else{return}
                    self.docs[i].raw.book=next
                    self.docs[i].pageText=key
                    self.recompute()
                    self.requestScores()
                    self.columnModel?.rebuild()
                }
            }catch{
                DispatchQueue.main.async{self.readingImages=false;self.progressOCR=error.localizedDescription}
            }
        }
    }
    func pageHits(_ d:Clip)->[PageHit] {
        let words=pageTerms
        if words != pageWords {pageWords=words;hitCache.removeAll()}
        if let hits=hitCache[d.id]{return hits}
        let hits=d.pageMatches(words)
        hitCache[d.id]=hits
        return hits
    }
    var shortlist:[MatchNote] {
        guard rule.asking,let result=displayFindings else{return []}
        return result.picks(Dictionary(uniqueKeysWithValues:docs.map{($0.id,$0)}))
    }
    var pageTerms:[String] {
        if rule.asking,let a=findings,!a.terms.isEmpty {
            let owners=a.terms.filter{brands.contains($0) || facets["品牌"]?[$0] != nil}
            if !owners.isEmpty {return owners}
            return a.terms
        }
        return rule.terms
    }
}
struct PageLine:View {
    let d:Clip,r:Relations
    @VState var showing=false
    var body:some View {
        let hits=r.pageHits(d)
        if let first=hits.first {
            HStack(spacing:7){
                Button{showing=true}label:{
                    Label(first.page.label+(hits.count>1 ? " 等 \(hits.count) 处":""),systemImage:"doc.text.magnifyingglass")
                }.buttonStyle(.link).fixedSize().help("查看命中页原文").accessibilityLabel("查看命中页 "+d.e.name)
                Text(verbatim:first.excerpt).foregroundStyle(.secondary).lineLimit(1).help(first.excerpt)
            }.font(.callout).sheet(isPresented:$showing){HitReader(d:d,r:r,hits:hits)}
        }
    }
}
struct PageBadge:View {
    let hit:PageHit,d:Clip,r:Relations
    @VState var showing=false
    var body:some View{
        Button{showing=true}label:{
            Text(hit.page.label).font(.caption).lineLimit(1).frame(maxWidth:82,alignment:.trailing)
        }.buttonStyle(.link).help(hit.excerpt)
            .sheet(isPresented:$showing){HitReader(d:d,r:r,hits:r.pageHits(d))}
    }
}
private struct HitReader:View {
    let d:Clip,r:Relations,hits:[PageHit]
    @Environment(\.dismiss) var dismiss
    @VState var selected=0
    var body:some View{
        VStack(alignment:.leading,spacing:14){
            Text(verbatim:d.e.name).font(.headline).lineLimit(1).truncationMode(.middle)
            HStack{
                Picker("命中位置",selection:$selected){
                    ForEach(hits.indices,id:\.self){i in Text(hits[i].page.label).tag(i)}
                }.frame(maxWidth:310)
                Spacer()
                Button("上一处"){selected-=1}.disabled(selected==0)
                Button("下一处"){selected+=1}.disabled(selected+1>=hits.count)
            }
            Divider()
            if hits.indices.contains(selected) {
            let hit=hits[selected]
            Text(verbatim:hit.excerpt).foregroundStyle(Color.accentColor).textSelection(.enabled)
            ScrollView{Text(verbatim:hit.page.text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).lineSpacing(4)}.id(hit.id)
            Divider()
            HStack {
                Text(hit.page.ocr ? "本机图片识别，引用前请核对原图":d.raw.book?.partial==true ? "部分内容未能提取，请核对原件":"本机提取的文字，版式以原件为准").foregroundStyle(.secondary)
                Spacer()
                Button("打开原件"){r.columnModel?.act(d.e)}
                Button("完成"){dismiss()}.keyboardShortcut(.defaultAction)
            }
            }else{Button("关闭"){dismiss()}}
        }.padding(22).frame(width:700,height:490)
    }
}
struct ImageScanButton:View {
    let d:Clip
    @ObservedObject var r:Relations
    var body:some View {
        if let book=d.raw.book,!book.emptyPages.isEmpty {
            Button("本机识别图片页（\(book.emptyPages.count) 页）"){r.scanImages(d)}
                .disabled(r.readingImages || r.searching || r.busy)
        }
    }
}

struct OCRStatus:View {
    @ObservedObject var r:Relations
    var body:some View{
        if !r.progressOCR.isEmpty{
            HStack {
                if r.readingImages{ProgressView().controlSize(.small)}
                Text(r.progressOCR).font(.callout)
                Spacer()
                if !r.readingImages{Button("关闭"){r.progressOCR=""}}
            }.padding(8)
        }
    }
}
struct TaskSelection:View {
    let r:Relations,model:Model,picks:[MatchNote],total:Int,expanded:Bool,columns:Bool
    let toggle:()->Void
    var body:some View{
        let map=Dictionary(uniqueKeysWithValues:r.docs.map{($0.id,$0)})
        HStack{
            Label("优先查看 · \(picks.count) 份",systemImage:"sparkles").font(.headline)
            Spacer()
            Button(expanded ? "只看优先推荐":"查看全部 \(total) 份"){toggle()}.buttonStyle(.link)
        }.padding(.top,12)
        if !expanded{
            ForEach(picks,id:\.id){n in
                if let d=map[n.id] {
                    Text(n.group).font(.callout.weight(.semibold)).foregroundStyle(Color.accentColor).padding(.top,9)
                    RankRow(columns:columns,r:r,model:model,d:d,n:n)
                }
            }
        }
    }
}
