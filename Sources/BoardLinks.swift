import SwiftUI

struct BoardPick:Equatable {
    let branch:String
    let id:String
    var only=false
    var collapsed=Set<String>()
}

struct BoardReason {
    let rank:Int
    let label:String
    let detail:String
    let score:Int

    // Use accepted tags only. Folder membership, a mention and a shared extension
    // are not evidence that two files belong to the same project or brand.
    static func matches(_ anchor:Clip,in data:BoardData)->[String:BoardReason] {
        let axes=["项目","品牌","渠道","品类","主题","材料类型","部门"]
        let tags=anchor.tags.filter{axes.contains($0.axis) && !$0.value.isEmpty}
        guard !tags.isEmpty else{return [:]}
        let keys=Set(tags.map(\.id))
        let owners=Set(anchor.values("品牌"))
        var seen:Set<String>=[anchor.id],result=[String:BoardReason]()
        for branch in data.branches {
            for file in branch.items where seen.insert(file.id).inserted {
                if let hash=anchor.raw.hash,!hash.isEmpty,hash==file.raw.hash {continue}
                var common=[String:Edge]()
                for e in file.tags where axes.contains(e.axis) && keys.contains(e.id) {
                    common[e.axis]=e
                }
                if common["项目"] != nil {
                    let other=Set(file.values("品牌"))
                    if !owners.isEmpty && !other.isEmpty && owners.isDisjoint(with:other) {
                        common.removeValue(forKey:"项目")
                    }
                }
                let strong=common["项目"] != nil || common["品牌"] != nil
                guard strong || common.count>=2 else{continue}
                let fields=axes.compactMap{common[$0]}
                let label=strong ? "同"+fields[0].axis+" · "+fields[0].value :
                    "参考 · "+fields[0].value+" / "+fields[1].value
                let detail=fields.map{ e in
                    let origin=tags.first{$0.id==e.id}?.why ?? ""
                    return "同"+e.id+"\n选中文件依据为"+(origin.isEmpty ? "已确认标签":origin)+"\n此文件依据为"+(e.why.isEmpty ? "已确认标签":e.why)
                }.joined(separator:"\n\n")
                let score=(common["项目"] == nil ? 0:20)+(common["品牌"] == nil ? 0:10)+common.count
                result[file.id]=BoardReason(rank:strong ? 1:2,label:label,detail:detail,score:score)
            }
        }
        return result
    }
    var color:Color {rank==1 ? .blue:.purple}
}

// This is a presentation-only filter. Never change the query, result cache,
// saved expansion state or the files in the other browsing modes.
struct BoardScene {
    var data:BoardData
    var options:BoardOptions
    var anchor:Clip?
    var matches=[String:BoardReason]()
    var pick:BoardPick?
    init(_ original:BoardData,_ o:BoardOptions,_ selection:BoardPick?) {
        data=original; options=o
        guard let p=selection,let branch=original.branches.first(where:{$0.id==p.branch}),
              let source=branch.items.first(where:{$0.id==p.id}) else{return}
        pick=p;anchor=source
        matches=BoardReason.matches(source,in:original)
        if o.reach<2 {matches=matches.filter{$0.value.rank==1}}
        guard p.only else{
            // A pivot made in the filtered view can refer to a folded row.
            // Reveal that branch temporarily without modifying saved options.
            if !branch.items.prefix(branch.count(o)).contains(where:{$0.id==p.id}) {
                options.exceptions[branch.id]=true
            }
            return
        }
        data.branches=original.branches.compactMap{group in
            var b=group
            b.items.removeAll{d in d.id==source.id ? group.id != p.branch:matches[d.id]==nil}
            guard !b.items.isEmpty else{return nil}
            b.folded.removeAll()
            return b
        }
        options.display=1
        options.exceptions=Dictionary(uniqueKeysWithValues:p.collapsed.map{($0,false)})
    }
}

struct BoardPort {
    let node:PositionedBranch
    let y:CGFloat
    let id:String
}
struct BoardWire:Identifiable {
    let id:String
    let rank:Int
    let points:[CGPoint]
    var path:Path {
        Path { path in
            path.move(to:points[0])
            for i in 1..<(points.count-1) {
                let a=points[i-1],b=points[i],c=points[i+1]
                let before=hypot(a.x-b.x,a.y-b.y),after=hypot(c.x-b.x,c.y-b.y)
                guard before>0 && after>0 else{continue}
                let radius=min(7,before/2,after/2)
                func towards(_ v:CGPoint,_ distance:CGFloat)->CGPoint{
                    CGPoint(x:b.x+(v.x-b.x)*radius/distance,y:b.y+(v.y-b.y)*radius/distance)
                }
                path.addLine(to:towards(a,before))
                path.addQuadCurve(to:towards(c,after),control:b)
            }
            path.addLine(to:points[points.count-1])
        }
    }
}

extension BoardLayout {
    func wires(_ scene:BoardScene,visible:CGRect?=nil)->[BoardWire] {
        guard let pick=scene.pick else{return []}
        var source:BoardPort?,targets=[BoardPort]()
        for n in nodes {
            for (i,d) in n.branch.items.prefix(n.branch.count(scene.options)).enumerated() {
                let point=BoardPort(node:n,y:n.frame.minY+Self.headerHeight+(CGFloat(i)+0.5)*row,id:d.id)
                if n.id==pick.branch && d.id==pick.id {source=point}
                else if scene.matches[d.id] != nil {targets.append(point)}
            }
        }
        guard let a=source else{return []}
        // Prefer a short, readable path to one representative per group.
        // All other matching files still carry their own evidence labels.
        var linked=Set<String>(),groups=Set<String>(),paths=[BoardWire]()
        func inView(_ port:BoardPort)->Bool {
            guard let visible else{return true}
            return visible.contains(CGPoint(x:port.node.frame.midX,y:port.y))
        }
        let ordered=targets.sorted{u,v in
            if inView(u) != inView(v) {return inView(u)}
            let l=scene.matches[u.id]?.score ?? 0,r=scene.matches[v.id]?.score ?? 0
            if (u.node.id==pick.branch) != (v.node.id==pick.branch) {return v.node.id==pick.branch}
            return l==r ? abs(u.y-a.y)<abs(v.y-a.y):l>r
        }
        for b in ordered where paths.count<3 && !linked.contains(b.id) && !groups.contains(b.node.id) {
            guard let match=scene.matches[b.id] else{continue}
            paths.append(BoardWire(id:b.id,rank:match.rank,points:route(a,b,paths.count)))
            linked.insert(b.id);groups.insert(b.node.id)
        }
        return paths
    }

    // All vertical segments stay within column gutters. For a nonadjacent
    // column we cross the intervening column only in an actual horizontal gap.
    func route(_ a:BoardPort,_ b:BoardPort,_ lane:Int)->[CGPoint] {
        let from=a.node.column,to=b.node.column
        let delta=CGFloat(lane-1)*3
        let right=from<to || (from==to && from<columns-1)
        let start=CGPoint(x:right ? a.node.frame.maxX:a.node.frame.minX,y:a.y)
        let end=CGPoint(x:(from==to ? right:!right) ? b.node.frame.maxX:b.node.frame.minX,y:b.y)
        let offset=gap/2+delta
        let x=start.x+(right ? offset:-offset)
        if abs(from-to)<=1 {
            if abs(start.y-end.y)<0.1 {return [start,end]}
            return [start,CGPoint(x:x,y:start.y),CGPoint(x:x,y:end.y),end]
        }
        let x2=end.x+(right ? -offset:offset)
        let middle=(from+to)/2
        var channels:[CGFloat]=[top-12]
        for n in nodes where n.column==middle {channels.append(n.frame.maxY+10)}
        let ideal=(a.y+b.y)/2
        let y=(channels.min{abs($0-ideal)<abs($1-ideal)} ?? top-12)+delta
        return [start,CGPoint(x:x,y:a.y),CGPoint(x:x,y:y),CGPoint(x:x2,y:y),CGPoint(x:x2,y:b.y),end]
    }
}
