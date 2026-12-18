import AppKit

@MainActor func testBoardLinks(_ base:BoardData){
    func check(_ ok:Bool,_ title:String){
        print(ok ? "PASS":"FAIL","board",title);fflush(stdout);if !ok{exit(37)}
    }
    func file(_ i:Int,_ tags:[Edge])->Clip {
        let e=Entry(identity:"s\(i)",path:"test/\(i)",type:"file",id:i,name:"doc\(i).md",parent:"test",searchKey:"",modified:nil,bytes:1)
        var d=Clip(e:e,raw:Extracted(stamp:"",text:"",first:nil,hash:nil,prior:""))
        d.tags=tags
        return d
    }
    let brand=Edge("品牌","青岚咖啡","文件名"),ch=Edge("渠道","小红书","确认"),theme=Edge("主题","投放","文件名")
    let docs=[file(0,[brand,ch,theme]),file(1,[brand]),file(2,[ch,theme]),file(3,[ch]),
              file(4,[Edge("提及","青岚咖啡","正文")]),file(5,[Edge("收录于","青岚咖啡","目录")])]
    var sample=base
    sample.branches=[Branch(name:"测试",rank:1,icon:"tag",items:docs,relation:"分组")]
    let key=sample.branches[0].id
    let state=BoardState()
    state.select(key,"s0")
    let all=BoardScene(sample,state.options,state.pick)
    check(all.matches.count==2 && all.matches["s1"]?.label=="同品牌 · 青岚咖啡" && all.matches["s2"]?.rank==2,"strong and reference evidence, exclude folder, mention and single general tag")
    check(all.data.branches[0].count(all.options)==5,"five items per group")
    state.pick?.only=true
    let filtered=BoardScene(sample,state.options,state.pick)
    check(filtered.data.list.map(\.id)==["s0","s1","s2"] && sample.list.count==6 && state.options.display==0,"only related keeps original selection and source intact")
    state.options.reach=1
    check(BoardScene(sample,state.options,state.pick).data.list.count==2,"reach filters reference")
    state.select(key,"s0")
    check(state.pick==nil,"repeat click restores board")
    state.select(key,"s0")
    state.transition(RuleSet(),RuleSet(query:"new"))
    check(state.pick==nil,"navigation clears selection")
    var checked=0
    for w:CGFloat in [686,845,846,920,930,1180,1550] {
        for display in [0,1,2] {
            var o=BoardOptions()
            o.display=display
            o.exceptions[key]=true
            sample.branches=(0..<10).map{i in
                var b=Branch(name:"group\(i)",rank:1,icon:"tag",relation:"分类")
                b.items=Array(docs.prefix((i%6)+1))
                if i==1 {b.items=(1...70).map{file(100+$0,[brand])}}
                if i==6 {o.exceptions[b.id]=false}
                return b
            }
            let layout=BoardLayout(sample,o,w)
            let ports=layout.nodes.flatMap{n -> [BoardPort] in
                let count=n.branch.count(o)
                if count==0 {return []}
                return [0,count-1].map{i in
                    let y=n.frame.minY+BoardLayout.headerHeight+(CGFloat(i)+0.5)*layout.row
                    return BoardPort(node:n,y:y,id:n.id)
                }
            }
            for a in ports {for b in ports where a.y != b.y || a.node.id != b.node.id {
                for lane in 0...2 {
                    let path=layout.route(a,b,lane)
                    for (start,end) in zip(path,path.dropFirst()) {
                        let box=CGRect(x:min(start.x,end.x)-0.01,y:min(start.y,end.y)-0.01,width:abs(start.x-end.x)+0.02,height:abs(start.y-end.y)+0.02)
                        if layout.nodes.contains(where:{$0.frame.insetBy(dx:0.1,dy:0.1).intersects(box)}) {check(false,"line crosses file group")}
                    }
                    // Every quadratic corner stays in the convex hull of its
                    // control points. Check the entire 7 pt bend envelope.
                    for corner in path.dropFirst().dropLast() {
                        let box=CGRect(x:corner.x-7,y:corner.y-7,width:14,height:14)
                        if layout.nodes.contains(where:{$0.frame.insetBy(dx:0.1,dy:0.1).intersects(box)}) {check(false,"rounded corner intrudes")}
                    }
                    checked+=1
                }
            }}
        }
    }
    check(checked>10000,"gutter routing including bends, \(checked) paths, 7 widths × 3 modes")
}
