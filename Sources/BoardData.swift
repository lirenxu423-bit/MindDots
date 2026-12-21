import SwiftUI

struct BoardOptions {
    var order=3
    var display=0
    var reach=3.0
    var axis="智能分组"
    var exceptions=[String:Bool]()
    var zoom:CGFloat=1
    var fit=false
}
@MainActor final class BoardState:ObservableObject {
    // Pace only the initial mount after a typed query. Ordinary scrolling is immediate.
    var searchStarted:ContinuousClock.Instant?
    @Published var inspectID:String?
    @Published var pick:BoardPick?
    func select(_ branch:String,_ id:String){
        if pick?.id==id && pick?.branch==branch {pick=nil}
        else {pick=BoardPick(branch:branch,id:id,only:pick?.only ?? false)}
    }
    @Published var options=BoardOptions()
    var previous=[String:BoardOptions]()
    func transition(_ old:RuleSet,_ next:RuleSet){
        inspectID=nil;pick=nil
        if old.boardID==next.boardID{return}
        if previous.count>100{previous.removeAll()}
        previous[old.boardID]=options
        var restored=previous[next.boardID] ?? BoardOptions()
        restored.reach=Double(next.reachLimit ?? 3)
        options=restored
    }
    func display(_ value:Int){
        var next=options
        next.display=value;next.exceptions=[:]
        options=next
    }
}
extension RuleSet{
    var boardID:String{String(reachLimit ?? 3)+"|"+scope+"|"+query+"|"+filters.keys.sorted().map{$0+"="+filters[$0]!.sorted().joined(separator:"/")}.joined(separator:"|")+"|"+chosen+(asking ? "|intent":"")}
}
struct Branch:Identifiable {
    var name:String
    var rank:Int
    var icon:String
    var edge:Edge?
    var items:[Clip]=[]
    var why=[String:String]()
    var folded=Set<String>()
    var relation:String
    var source:String?
    var id:String{"\(rank)|"+name}
    var lineColor:Color{rank==1 ? Color(red:0.14,green:0.49,blue:0.86):rank==2 ? Color(red:0.54,green:0.38,blue:0.78):.secondary}
    func count(_ option:BoardOptions)->Int{
        if let open=option.exceptions[id]{return open ? items.count:0}
        if option.display==1 {return items.count}
        if option.display==2 {return rank==1 ? min(1,items.count):0}
        if rank==3{return 0}
        return min(rank==1 ? 5:2,items.count-folded.count)
    }
}

struct BoardData {
    var branches=[Branch]()
    var labels=[Edge]()
    var focus:Clip?
    var total=0
    var direct=0
    var header=""
    init(_ q:RuleSet,_ source:GraphData,_ options:BoardOptions,_ answer:SearchResult?=nil,_ info:Insights=Insights(), reasons:[String:String]=[:]) {
        let (hits,pick,suggestions,net)=source
        focus=pick;header=pick?.title ?? q.title
        let selectedAxis=options.axis
        let custom=selectedAxis != "智能分组" && selectedAxis != "原始目录"
        let terms=q.terms
        let term=normalized(q.query)
        let brand=q.filters["品牌"]?.first ?? hits.flatMap{$0.values("品牌")}.first{normalized($0)==term}
        let context=pick.map{[$0]} ?? hits
        var docsByGroup=[String:Branch]()
        var directIDs=Set<String>()
        func append(_ name:String,_ rank:Int,_ icon:String,_ doc:Clip,_ reason:String,_ caption:String,edge:Edge?=nil,source:String?=nil){
            guard rank<=Int(options.reach.rounded()) else{return}
            let b=Branch(name:name,rank:rank,icon:icon,edge:edge,relation:caption,source:source)
            if docsByGroup[b.id]?.why[doc.id] != nil {return}
            docsByGroup[b.id,default:b].items.append(doc)
            docsByGroup[b.id]?.why[doc.id]=reason
            if rank==1 {directIDs.insert(doc.id)}
        }
        func appendShortcut(_ d:Clip){
            append("快捷方式",1,"arrowshape.turn.up.right",d,d.e.parent,"访达替身")
        }
        if custom || (selectedAxis=="原始目录" && (!q.home || answer != nil)) {
            var base=options
            base.axis="智能分组"
            let all=BoardData(q,source,base,answer,info,reasons:reasons)
            labels=all.labels
            var seen=Set<String>()
            for branch in all.branches {
                for d in branch.items where seen.insert(d.id).inserted {
                    if d.e.isShortcut {appendShortcut(d);continue}
                    let reason=branch.why[d.id] ?? d.e.parent
                    if d.id==pick?.id {
                        append("当前文件",1,"doc.text",d,reason,"原件")
                        continue
                    }
                    if selectedAxis=="原始目录" {
                        let folder=d.e.path.split(separator:"/").map(String.init)
                        let name=d.e.origin?.rawValue ?? (folder.count>2 ? display(folder[1]):"资料库直属文件")
                        append(name,branch.rank,"folder",d,d.e.parent,"所在分类")
                        continue
                    }
                    let matches=d.tags.filter{$0.axis==selectedAxis}
                    let suffix=branch.rank==1 ? "":branch.rank==2 ? " · 参考":" · 弱关联"
                    if matches.isEmpty{append("未标注"+selectedAxis+suffix,branch.rank,"tray",d,reason,"未标注")}
                    for e in matches{append(e.value+suffix,branch.rank,"tag",d,reason+" · "+e.why,e.axis,edge:e)}
                }
            }
        } else if let answer {
            header=answer.goal
            let byID=Dictionary(uniqueKeysWithValues:hits.map{($0.id,$0)})
            for note in answer.notes {
                guard let d=byID[note.id] else{continue}
                append(note.group,note.grade,note.grade==1 ? "doc.text":"link",d,note.why+"  "+note.quote,note.judged ? "模型复核":"任务相关")
            }
        } else {
            if !q.home || pick != nil {
                for a in ["品类","品牌","主题","渠道","材料类型","年度"] {
                    if a=="品牌" && brand != nil && pick==nil {continue}
                    if let e=net.groups[a]?.first?.edge,normalized(e.value) != term{labels.append(e)}
                }
            }
            var groupsByID=[String:String]()
            for d in context {
                if d.e.isShortcut {appendShortcut(d);continue}
                let parts=d.e.path.split(separator:"/").map(String.init)
                let folder=parts.count>2 ? display(parts[1]):"资料库"
                let proj=d.values("项目").first
                let b=d.values("品牌").first
                let kind=d.values("材料类型").first
                let projectFolder=parts.count>=5 && folder=="项目" ? display(parts[3]):nil
                let belongs=brand != nil && (d.values("收录于").contains(brand!) || d.values("品牌").contains(brand!))
                if let pick {
                    append("当前文件",1,"doc.text",pick,pick.e.parent,"原件");continue
                }
                if q.home && selectedAxis=="智能分组",let name=info.labels[d.e.path] {
                    append(name,1,"square.stack.3d.up",d,info.reasons[d.e.path] ?? name,"按资料内容")
                    continue
                }
                if selectedAxis=="原始目录" && d.e.isExternal,let origin=d.e.origin{
                    append(origin.rawValue,1,origin.icon,d,d.e.parent,"外部来源");continue
                }
                if q.home || selectedAxis=="原始目录" {
                    append(folder=="资料库" ? "根目录文件":folder,1,symbols[parts.count>1 ? parts[1]:""] ?? "folder",d,d.e.parent,"所在分类")
                    continue
                }
                let match=reasons[d.id] ?? d.matchInfo(terms).1
                let reason=match.isEmpty ? d.business.prefix(4).map(\.id).joined(separator:"，"):match
                var name="",symbol="folder"
                var rank=1
                if belongs {
                    let p=proj ?? projectFolder ?? ""
                    if p.contains("品牌资料") || p.isEmpty && kind=="介绍" {name="品牌资料";symbol="square.stack.3d.up"}
                    else if p.contains("投放") || p.contains("招募") {name="产品投放";symbol="target"}
                    else if let year=yearHints(p).sorted().first,p.contains("合作") {name=year+" 年合作";symbol="calendar"}
                    else{name=p.isEmpty ? (kind ?? "其他资料"):p;symbol="folder"}
                } else if brand != nil && !term.isEmpty && !normalized(d.title).contains(term) {
                    name="其他提及";symbol="text.quote";rank=3
                } else if !terms.isEmpty && match=="正文片段" {
                    name="正文提及";symbol="text.quote";rank=2
                } else if let b,normalized(b) != term && q.filters["品牌"]==nil {
                    name=b;symbol="tag"
                } else if let proj {name=proj}
                else if let kind,normalized(kind) != term {name=kind;symbol="doc.on.doc"}
                else if let a=d.business.first(where:{normalized($0.value) != term}) {name=a.value;symbol="tag"}
                else {name=folder}
                append(name,rank,symbol,d,reason.isEmpty ? d.e.parent:reason,rank==1 ? "直接匹配":"提及关键词")
                groupsByID[d.id]=name
            }

            for s in suggestions {
                let d=s.doc
                if let pick {
                    let common=d.business.filter{e in pick.tags.contains(where:{$0.id==e.id})}
                    let meaningful=common.filter{["项目","品牌","品类","主题","渠道","材料类型","部门"].contains($0.axis)}
                    let fields=meaningful
                    for e in fields {
                        let strong=["品牌","项目"].contains(e.axis)
                        let rank=strong ? 1:meaningful.count>1 ? 2:3
                        append(e.value+(rank==3 ? " · 弱关联":""),rank,strong ? "tag":"link",d,s.reason,"同"+e.axis,edge:e)
                    }
                    continue
                }
                let bridge=s.reason.hasPrefix("同为")
                let ref=s.via.flatMap{groupsByID[$0]}
                let shared=s.reason.components(separatedBy:"，").first ?? ""
                let name=bridge ? String(shared.dropFirst(2)):(s.reason.hasPrefix("本地") ? "内容相近":"相关主题")
                append(name,bridge || s.reason.hasPrefix("本地") ? 2:3,"link",d,s.reason,bridge ? "同渠道 · 同类型":"相关词",source:ref)
            }
        }
        let order=answer?.groups ?? ["当前文件","项目方案","品牌资料","需求与沟通","复盘与案例","经营与管理","市场研究","产品资料","知识与学习","AI 与技术"]
        branches=docsByGroup.values.sorted{l,r in
            if l.rank != r.rank{return l.rank<r.rank}
            let i=order.firstIndex(of:l.name) ?? 99,j=order.firstIndex(of:r.name) ?? 99
            if i != j{return i<j}
            if l.items.count != r.items.count{return l.items.count>r.items.count}
            return l.name.localizedStandardCompare(r.name) == .orderedAscending
        }
        for i in branches.indices where branches[i].rank==1 {
            func minor(_ d:Clip)->Bool{d.title.contains("索引") || d.title.contains("preview") || d.title.contains("审阅")}
            branches[i].items.sort{!minor($0) && minor($1)}
        }
        for i in branches.indices {
            let items=branches[i].items
            let paths=Set(items.map(\.e.path))
            if options.order != 3 || (q.home && answer==nil) {
                let ord=info.sorted(items.map(\.e),options.order)
                let map=Dictionary(uniqueKeysWithValues:items.map{($0.e.path,$0)})
                branches[i].items=ord.compactMap{map[$0.path]}
            }
            if options.order==3 {
                let hidden=Set(items.compactMap{d -> String? in
                    guard let family=info.versions[d.e.path],paths.contains(family.pick),d.e.path != family.pick,d.e.path != family.latest else{return nil}
                    return d.id
                })
                branches[i].folded=hidden
                if !hidden.isEmpty {branches[i].items.sort{!hidden.contains($0.id) && hidden.contains($1.id)}}
            }
        }
        total=Set(branches.flatMap{$0.items.map(\.id)}).count
        direct=directIDs.count
    }
    var list:[Clip]{
        var seen=Set<String>()
        return branches.flatMap(\.items).filter{seen.insert($0.id).inserted}
    }
    var marks:[String:String]{
        var m=[String:String]()
        for b in branches where b.rank != 1{
            for d in b.items where m[d.id]==nil {m[d.id]=b.name}
        }
        for b in branches where b.rank==1 {for d in b.items {m.removeValue(forKey:d.id)}}
        return m
    }
}
struct PositionedBranch:Identifiable {
    var branch:Branch
    var column:Int
    var frame:CGRect
    var origin:CGPoint
    var first:Bool
    var connected:Bool
    var id:String{branch.id}
}
struct BoardLayout {
    var nodes=[PositionedBranch]()
    var w:CGFloat
    var h:CGFloat=160
    static let headerHeight:CGFloat=37
    static let footerHeight:CGFloat=25
    static let inset:CGFloat=4
    let gap:CGFloat
    var row:CGFloat
    var top:CGFloat
    var columns:Int
    init(_ data:BoardData,_ o:BoardOptions,_ width:CGFloat){
        w=max(686,width)
        columns=min(data.branches.count,w<846 ? 2:3)
        row=42
        gap=w<930 ? 20:28
        top=data.labels.isEmpty && data.focus==nil ? 78:106
        guard columns>0 else{return}
        let cw=(w-gap*CGFloat(columns-1)-42)/CGFloat(columns)
        var bottoms=[CGFloat](repeating:0,count:columns)
        var parents=[String:Int]()
        var last=[Int:String]()
        let left=(w-(cw+gap)*CGFloat(columns)+gap)*0.5
        for (i,b) in data.branches.enumerated(){
            let col:Int
            if let from=b.source,let existing=parents[from],i>=columns{col=existing}
            else if i<columns {col=i}
            else {col=bottoms.indices.min{bottoms[$0]<bottoms[$1]} ?? 0}
            let prev=bottoms[col]
            let joins=b.source != nil && b.source==last[col]
            let n=b.count(o)
            let body=n==0 ? CGFloat(0):CGFloat(n)*row+Self.inset+(n<b.items.count ? Self.footerHeight:0)
            let rect=CGRect(x:left+CGFloat(col)*(cw+gap),y:prev==0 ? top:prev+(joins ? 60:24),width:cw,height:Self.headerHeight+body)
            nodes.append(PositionedBranch(branch:b,column:col,frame:rect,origin:CGPoint(x:rect.midX,y:prev),first:prev==0,connected:joins))
            last[col]=b.name
            bottoms[col]=rect.maxY;parents[b.name]=col
            h=max(h,rect.maxY+18)
        }
    }
}

// Work in unscaled canvas coordinates. Keep every group's layout and links,
// but create only rows near the viewport, including inside very tall cards.
struct BoardWindow: Equatable {
    var area: CGRect

    init(_ viewport: CGRect, size: CGSize, width: CGFloat, zoom: CGFloat) {
        guard zoom > 0, zoom.isFinite, size.width > 0, size.height > 0 else {
            area = .zero
            return
        }
        let bounds = viewport.isEmpty ? CGRect(origin: .zero, size: size) : viewport
        let left = max(0, (size.width - width * zoom) / 2)
        let frame = CGRect(x: (bounds.minX - left) / zoom, y: bounds.minY / zoom,
                           width: bounds.width / zoom, height: bounds.height / zoom)
        let step: CGFloat = 126
        let top = floor(frame.minY / step) * step - step
        let bottom = ceil(frame.maxY / step) * step + step
        area = CGRect(x: frame.minX - 60, y: top, width: frame.width + 120, height: bottom - top)
    }

    func rows(_ node: PositionedBranch, height: CGFloat, count: Int) -> Range<Int> {
        guard height > 0, count > 0, area.minY.isFinite, area.maxY.isFinite else { return 0..<0 }
        let origin = node.frame.minY + BoardLayout.headerHeight
        let first = min(count, max(0, Int(floor((area.minY - origin) / height))))
        let end = min(count, max(first, Int(ceil((area.maxY - origin) / height))))
        return first..<end
    }
}
