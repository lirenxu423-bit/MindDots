import Foundation

struct PageText {
    let keys:[String]
    let bytes:Data
    init(_ pages:[LocalPage]=[]){
        keys=pages.map{normalized($0.text)}
        bytes=Data(keys.joined(separator:"\n").utf8)
    }
    var isEmpty:Bool {keys.isEmpty || bytes.count<keys.count}
    func contains(_ word:String)->Bool {
        !word.isEmpty && !isEmpty && bytes.range(of:Data(word.utf8)) != nil
    }
}
struct PageHit:Identifiable {
    let page:LocalPage
    let excerpt:String
    let score:Int
    var id:Int {page.id}
}
extension Clip {
    func pageMatches(_ words:[String])->[PageHit]{
        let keys=Intent.unique(words.map(normalized)).filter{!$0.isEmpty && pageText.contains($0)}
        guard !keys.isEmpty,let book=raw.book else{return []}
        var hits=[PageHit]()
        for (page,s) in zip(book.pages,pageText.keys) where !page.text.isEmpty {
            let matches=keys.filter{s.range(of:$0,options:.literal) != nil}
            guard let first=matches.first else{continue}
            let excerpt=Self.context(page.text,first)
            let repeats=min(4,s.prefix(4000).components(separatedBy:first).count-1)
            let usage=["ugc","复盘","策略","转化","案例","执行","增长","投放","达人","目标","成效","打法"].filter{s.contains($0)}.count
            let score=(first==keys.first ? 100:0)+matches.count*10+repeats-(page.hidden ? 500:0)+min(usage,6)*3
            hits.append(PageHit(page:page,excerpt:excerpt,score:score))
        }
        return hits.sorted{$0.score==$1.score ? $0.id<$1.id:$0.score>$1.score}
    }
    static func context(_ s:String,_ term:String)->String {
        var start=s.startIndex
        if let hit=s.range(of:term,options:[.caseInsensitive,.widthInsensitive]) {
            start=hit.lowerBound
        }else{
            // Map normalized matches back to original text even when a word spans runs.
            var buffer="",indices=[String.Index]()
            for i in s.indices {
                let token=normalized(String(s[i]))
                if token.isEmpty{continue}
                for c in token {
                    buffer.append(c);indices.append(i)
                    if indices.count>term.count {indices.removeFirst();buffer.removeFirst()}
                    if buffer==term {start=indices[0];break}
                }
                if buffer==term {break}
            }
        }
        let a=s.index(start,offsetBy:-24,limitedBy:s.startIndex) ?? s.startIndex
        let b=s.index(a,offsetBy:100,limitedBy:s.endIndex) ?? s.endIndex
        return (a==s.startIndex ? "":"…")+squash(String(s[a..<b]))+(b==s.endIndex ? "":"…")
    }
}
extension SearchResult {
    // Preserve all candidates. Diversify the shortlist by purpose, content and source family.
    func picks(_ map:[String:Clip])->[MatchNote] {
        var chosen=[MatchNote](),families=Set<String>(),copies=Set<String>(),purposes=Set<String>()
        for repeatPurpose in [false,true] {
            for note in notes where note.grade<=2 && chosen.count<5 {
                guard let d=map[note.id],repeatPurpose || !purposes.contains(note.group) else{continue}
                let key=Insights.stem(d)
                let family=key.isEmpty ? d.id:key
                let copy=d.raw.hash ?? d.id
                if families.contains(family) || copies.contains(copy){continue}
                if note.group=="引用案例" && purposes.contains(note.group) {continue}
                families.insert(family);copies.insert(copy);purposes.insert(note.group)
                chosen.append(note)
            }
        }
        return chosen
    }
}
