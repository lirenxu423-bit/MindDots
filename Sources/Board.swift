import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AtlasBoard:View {
    @ObservedObject var r:Relations
    @ObservedObject var model:Model
    @ObservedObject var state:BoardState
    @VState private var hover:String?=nil
    @VState private var link:String?=nil
    @VState private var mag:CGFloat=1
    @VState private var viewport=CGRect.zero
    var body:some View {
        let scene=BoardScene(r.boardData,state.options,state.pick)
        let data=scene.data
        return VStack(spacing:0){
            if !model.batch.active {tools(data,scene)}
            GeometryReader{geo in
                let layout=BoardLayout(data,scene.options,geo.size.width)
                let auto=min(1,geo.size.width/layout.w,geo.size.height/layout.h)
                let z=mag*(state.options.fit ? max(0.12,auto):state.options.zoom*max(0.01,min(1,geo.size.width/layout.w)))
                if data.total==0 {
                    VStack{
                        ContentUnavailableView(r.busy ? "正在整理资料":"没有匹配的资料",systemImage:r.busy ? "hourglass":"magnifyingglass",description:Text(r.busy ? r.status:"试试其他关键词，或扩大关联范围。"))
                        Button("返回全部资料"){r.show(RuleSet());state.options=BoardOptions()}.padding(.bottom,48)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    // Legacy scrollbars consume part of the geometry reader's width.
                    // Reserve horizontal panning for explicit magnification.
                    let pan=layout.w*z > geo.size.width+0.5
                    ScrollView(pan ? [.vertical,.horizontal] : [.vertical]){
                        canvas(layout,data,scene,geo.size,z)
                            .frame(width:layout.w,height:layout.h)
                            .scaleEffect(z,anchor:.topLeading)
                            .frame(width:layout.w*z,height:layout.h*z,alignment:.topLeading)
                            .frame(minWidth:geo.size.width,minHeight:geo.size.height,alignment:.top)
                            .background(Color.clear.contentShape(Rectangle()).onTapGesture{model.finishSelection()})
                    }
                    .scrollIndicators(pan ? .automatic : .never,axes:.horizontal)
                    .modifier(TransientScrollIndicator())
                    .overlay{SelectionCanvas(model:model)}
                    .onScrollGeometryChange(for:CGRect.self){geometry in
                        let rect=geometry.visibleRect.integral
                        guard scene.anchor==nil else{return rect}
                        // Quantize scrolling to avoid rebuilding the canvas for every pixel.
                        let step:CGFloat=64
                        let x=floor(rect.minX/step)*step,y=floor(rect.minY/step)*step
                        return CGRect(x:x,y:y,width:rect.width+step,height:rect.height+step)
                    } action:{_,rect in viewport=rect}
                    .id(r.rule.boardID)
                    .simultaneousGesture(MagnifyGesture().onChanged{v in mag=min(2,max(0.5,v.magnification))}.onEnded{v in
                        mag=1;setZoom(z/min(1,geo.size.width/layout.w))
                    })
                }
            }
            Divider()
            foot(data)
        }.background(Color(nsColor:.textBackgroundColor))
        .overlay(alignment:.trailing){
            if let id=state.inspectID,let d=r.searchableFiles.first(where:{$0.id==id}){
                ZStack(alignment:.trailing){
                    Color.black.opacity(0.045).onTapGesture{state.inspectID=nil}
                    VStack(spacing:0){
                        HStack{
                            Button{state.inspectID=nil}label:{Image(systemName:"xmark.circle.fill").font(.title3)}.buttonStyle(.plain)
                            Spacer()
                            if !d.e.isShortcut {Button("以此文件为中心"){state.inspectID=nil;r.focus(d)}.buttonStyle(.link)}
                        }.padding(14)
                        Divider()
                        Inspector(r:r,model:model,d:d).id(id)
                    }.frame(width:352).background(.regularMaterial).shadow(color:.black.opacity(0.1),radius:12)
                }
            }
        }.onChange(of:r.rule.boardID){_,_ in hover=nil;link=nil}
        .onChange(of:scene.anchor?.id){_,id in if id==nil {state.pick=nil}}
        .onChange(of:state.options.axis){_,_ in state.pick=nil}
        .onChange(of:state.options.order){_,_ in state.pick=nil}
        .onDisappear{state.pick=nil}
    }
    func setZoom(_ value:CGFloat){
        state.options.fit=false;state.options.zoom=max(0.45,min(2.2,value))
    }
    func tools(_ data:BoardData,_ scene:BoardScene)->some View{
        VStack(spacing:8){
            HStack(spacing:10){
                if scene.anchor==nil && !r.rule.asking {GraphPresentation(r:r)}
                if let d=scene.anchor {
                    Button{state.pick=nil}label:{Image(systemName:"xmark.circle.fill")}
                        .buttonStyle(.plain).help("清除选择 · Esc").accessibilityLabel("清除选择")
                    Text(d.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth:205,alignment:.leading).help(d.e.name)
                    Text(scene.matches.isEmpty ? "暂无关联":"关联 \(scene.matches.count) 份")
                        .foregroundStyle(.secondary).fixedSize()
                    Toggle("只看关联",isOn:Binding(get:{state.pick?.only==true},set:{value in
                        state.pick?.only=value
                    })).toggleStyle(.button).fixedSize().disabled(scene.matches.isEmpty && state.pick?.only != true)
                    Button("查看详情"){state.inspectID=d.id}.fixedSize()
                    Spacer(minLength:0)
                } else {
                    Text("\(data.total) 项").foregroundStyle(.secondary).monospacedDigit()
                        .help(r.rule.home && r.navigationPaths==nil ? "资料 \(r.docs.count) 份 · 快捷方式 \(r.shortcuts.count) 个":"当前范围内直接匹配 \(data.direct) 项，其余为提及或参考")
                    if r.rule.hasFilters && data.total>data.direct {
                        Text("直接 \(data.direct) · 提及及参考 \(data.total-data.direct)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength:2)
                }
                if let d=scene.anchor {
                    BatchToggle(model:model)
                    Button("以此文件为中心"){state.pick=nil;r.focus(d)}.fixedSize()
                } else {
                    ResultTools(r:r,model:model,mode:.graph)
                }
            }
            FilterStrip(r:r).padding(.horizontal,-18)
            if (!r.rule.home && !r.rule.hasFilters) || data.focus != nil {
                HStack(spacing:6){
                    let steps=r.rule.steps
                    ForEach(Array(steps.enumerated()),id:\.offset){i,step in
                        if i>0{Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.tertiary)}
                        if i+1==steps.count && data.focus==nil {Text(step.0).lineLimit(1)}
                        else{Button(step.0){if i==0 {model.chooseMenu(model.allKey)} else {r.show(step.1)}}.buttonStyle(.link).lineLimit(1)}
                    }
                    if let file=data.focus{
                        Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.tertiary)
                        Text(file.e.name).lineLimit(1).truncationMode(.middle).layoutPriority(-1)
                    }
                    Spacer()
                    if data.total>data.direct && scene.pick?.only != true {Text("直接 \(data.direct) · 提及及参考 \(data.total-data.direct)").foregroundStyle(.secondary)}
                }.font(.callout)
            }
        }.padding(.horizontal,20).padding(.top,13).padding(.bottom,6)
    }
    func foot(_ data:BoardData)->some View {
        HStack(spacing:11){
            ForEach(1...3,id:\.self){i in
                HStack(spacing:5){
                    Path{p in p.move(to:.init(x:0,y:1));p.addLine(to:.init(x:20,y:1))}
                        .stroke([Color.blue,Color(red:0.54,green:0.38,blue:0.78),.secondary][i-1].opacity(0.75),style:wire(i)).frame(width:20,height:2)
                    Text(["强关联","参考","弱关联"][i-1])
                }
            }
            Spacer(minLength:2)
            if r.processing || r.busy || r.vectorCount<0 {ProgressView().controlSize(.small).help(r.processing ? r.report:r.status)}
            Divider().frame(height:16)
            Button{setZoom(state.options.zoom-0.1)}label:{Image(systemName:"minus")}
            Button(state.options.fit ? "适应":String(Int((state.options.zoom*100).rounded()))+"%"){setZoom(1)}.frame(width:40)
            Button{setZoom(state.options.zoom+0.1)}label:{Image(systemName:"plus")}
            Button{state.options.fit.toggle()}label:{Image(systemName:"arrow.up.left.and.arrow.down.right")}.help("适应窗口")
        }.buttonStyle(.plain).font(.callout).foregroundStyle(.secondary).padding(.horizontal,22).frame(height:40)
    }
    func line(_ n:PositionedBranch,_ layout:BoardLayout)->Path{
        let x=n.frame.midX,y=n.frame.minY,mid=layout.w/2,k=layout.top-20
        return Path{p in
            if n.first {
                let side:CGFloat=x<mid ? -1:1
                p.move(to:CGPoint(x:mid,y:k))
                if abs(x-mid)>1{
                    p.addLine(to:CGPoint(x:x-side*16,y:k))
                    p.addQuadCurve(to:CGPoint(x:x,y:k+16),control:CGPoint(x:x,y:k))
                }
            }else if n.connected{p.move(to:n.origin)}
            else {
                let rail=n.frame.minX-10
                let side:CGFloat=rail<mid ? -1:1
                let radius=min(14,abs(rail-mid)*0.5)
                p.move(to:.init(x:mid,y:k))
                p.addLine(to:.init(x:rail-side*radius,y:k))
                p.addQuadCurve(to:.init(x:rail,y:k+radius),control:.init(x:rail,y:k))
                p.addLine(to:.init(x:rail,y:y+14))
                p.addQuadCurve(to:.init(x:rail+8,y:y+22),control:.init(x:rail,y:y+22))
                p.addLine(to:.init(x:n.frame.minX,y:y+22))
                return
            }
            p.addLine(to:CGPoint(x:x,y:y))
        }
    }
    func canvas(_ l:BoardLayout,_ data:BoardData,_ scene:BoardScene,_ size:CGSize,_ zoom:CGFloat)->some View{
        let mid=l.w/2
        let window=BoardWindow(viewport,size:size,width:l.w,zoom:zoom)
        return ZStack(alignment:.topLeading){
            Color.clear.contentShape(Rectangle()).onTapGesture{model.finishSelection()}
            if scene.anchor==nil {
            ForEach([3,2,1],id:\.self){rank in
                if let edge=l.nodes.first(where:{$0.branch.rank==rank}) {
                    Path{p in
                        if rank==l.nodes.first?.branch.rank {
                            p.move(to:CGPoint(x:mid,y:l.top-39))
                            p.addLine(to:CGPoint(x:mid,y:l.top-20))
                        }
                        for n in l.nodes where n.branch.rank==rank {p.addPath(line(n,l))}
                    }.stroke(edge.branch.lineColor,style:wire(rank))
                     .opacity(rank==1 ? 0.33:0.46).allowsHitTesting(false)
                }
            }
            if let active=l.nodes.first(where:{$0.id==hover}) {
                line(active,l).stroke(active.branch.lineColor.opacity(0.44),style:wire(active.branch.rank)).allowsHitTesting(false)
            }
            } else {
                BoardConnections(l:l,scene:scene,size:size,zoom:zoom,viewport:$viewport)
                    .frame(width:l.w,height:l.h).allowsHitTesting(false)
            }
            let nodes=l.nodes.filter{window.area.intersects($0.frame)}
            ForEach(Array(nodes.enumerated()),id:\.element.id){slot,n in
                let b=n.branch
                let tone=b.lineColor.opacity(hover==n.id ? 0.95:0.52)
                let stacked = !n.first && !n.connected
                let port=CGPoint(x:stacked ? n.frame.minX-1:n.frame.midX,y:stacked ? n.frame.minY+22:n.frame.minY-2)
                if n.connected && scene.anchor==nil {
                    Button(b.rank==1 && data.focus==nil ? "同级分组":b.relation){link=b.id}
                        .buttonStyle(.plain).font(.caption).foregroundStyle(b.rank==2 ? b.lineColor:Color.secondary)
                        .padding(.horizontal,7).padding(.vertical,3).background(Color(nsColor:.textBackgroundColor))
                        .position(x:n.frame.midX,y:(n.origin.y+n.frame.minY)/2)
                }
                Button{link=b.id}label:{Circle().fill(tone).frame(width:4.5,height:4.5).padding(7).contentShape(Circle())}
                    .help("查看关联依据").buttonStyle(.plain)
                    .opacity(scene.anchor==nil ? 1:0).allowsHitTesting(scene.anchor==nil)
                    .popover(isPresented:Binding(get:{link==b.id},set:{if !$0 && link==b.id{link=nil}})){
                        evidence(b)
                    }.position(x:port.x,y:port.y)
                BoardCard(model:model,r:r,state:state,branch:b,scene:scene,row:l.row,slot:slot,
                          rows:window.rows(n,height:l.row,count:b.count(scene.options)),explain:{link=b.id})
                    .frame(width:n.frame.width,height:n.frame.height)
                    .contentShape(Rectangle())
                    .onHover{inside in
                        if state.pick==nil && inside {hover=n.id}
                        else if hover==n.id {hover=nil}
                    }
                    .onDisappear{if hover==n.id {hover=nil}}
                    .position(x:n.frame.midX,y:n.frame.midY)
            }
            if !data.labels.isEmpty {
            HStack(spacing:10){
                ForEach(data.labels.prefix(4)){e in
                    Button{r.jump(e)}label:{Text(e.value).lineLimit(1)}.buttonStyle(.plain).help("按"+e.id+"查看全库")
                }
            }.font(.callout).foregroundStyle(.secondary).frame(maxWidth:l.w-50).position(x:mid,y:14)
            }
            if scene.anchor != nil {
                HStack(spacing:8){
                    Image(systemName:"point.3.connected.trianglepath.dotted").foregroundStyle(Color.accentColor)
                    Text(scene.matches.isEmpty ? "当前范围内没有可确认的关联，可扩大关联范围或查看详情" :
                        "实线表示同项目或同品牌，虚线表示共同标签 · 最多连 3 组 · 点标签查看依据")
                }.font(.callout).foregroundStyle(.secondary).position(x:mid,y:l.top-53)
            } else {
            Button{
                if let d=data.focus{state.inspectID=d.id}
                else {model.chooseMenu(model.allKey)}
            }label:{
                HStack(spacing:9){
                    Image(systemName:data.focus==nil ? "square.stack.3d.up":"doc.text").foregroundStyle(Color.accentColor)
                    Text(verbatim:data.header).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                    if r.rule.home && data.focus==nil {Text("· \(data.total) 项").foregroundStyle(.secondary).font(.callout)}
                }.font(.system(size:16)).padding(.horizontal,16).frame(height:32)
                    .background(Color.accentColor.opacity(0.035),in:RoundedRectangle(cornerRadius:10))
                    .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.accentColor.opacity(0.32)))
            }.buttonStyle(.plain).help(data.focus?.e.name ?? "返回全部资料")
            .frame(maxWidth:l.w-80).position(x:mid,y:l.top-55)
            }
        }
    }
    func evidence(_ b:Branch)->some View{
        VStack(alignment:.leading){
            Text(b.name+" · "+b.relation).font(.headline)
            if let e=b.edge {Button("查看全库的「"+e.value+"」"){link=nil;r.jump(e)}.buttonStyle(.link)}
            Divider()
            ScrollView {
                LazyVStack(alignment:.leading,spacing:8){
                    ForEach(b.items){d in
                        Button(d.e.name){link=nil;state.inspectID=d.id}.buttonStyle(.link).multilineTextAlignment(.leading)
                        Text(b.why[d.id] ?? d.e.parent).font(.callout).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:min(280,CGFloat(b.items.count)*90))
        }.padding(16).frame(width:330)
    }
}

private struct BoardCard:View {
    @ObservedObject var model:Model
    let r:Relations
    let state:BoardState
    let branch:Branch
    let scene:BoardScene
    let row:CGFloat
    let slot:Int
    let rows:Range<Int>
    @VState private var loaded=false
    let explain:()->Void
    var style:(String,Color) {
        switch branch.name{
        case "项目方案":return ("briefcase",.blue)
        case "品牌资料":return ("tag",.green)
        case "需求与沟通":return ("bubble.left.and.bubble.right",.indigo)
        case "复盘与案例":return ("doc.text",.orange)
        case "经营与管理":return ("chart.bar",.teal)
        case "市场研究":return ("magnifyingglass",.indigo)
        default:return (branch.icon,branch.lineColor)
        }
    }
    func expand(_ open:Bool) {
        if scene.pick?.only==true {
            if !open && scene.pick?.branch==branch.id {state.pick=nil;return}
            if open {state.pick?.collapsed.remove(branch.id)} else {state.pick?.collapsed.insert(branch.id)}
        } else {
            if !open && scene.pick?.branch==branch.id {state.pick=nil}
            state.options.exceptions[branch.id]=open
        }
    }
    var body:some View {
        let shown=branch.count(scene.options)
        let tint=style.1
        let linked=scene.pick==nil ? 0:branch.items.filter{scene.matches[$0.id] != nil}.count
        return VStack(alignment:.leading,spacing:0){
            HStack(spacing:8){
                if model.batch.active {SelectGroup(model:model,files:branch.items.map(\.e))}
                Button(action:explain){Image(systemName:style.0).font(.system(size:16)).foregroundStyle(tint).frame(width:20)}.buttonStyle(.plain).help("查看分组依据")
                Button{expand(shown==0)}label:{
                    HStack(spacing:7){
                        Text(branch.name).font(.system(size:14.5,weight:.semibold)).lineLimit(1)
                        Text("\(branch.items.count)").foregroundStyle(.secondary).font(.callout)
                        Spacer(minLength:2)
                        if linked>0 {Text("\(linked) 份关联").font(.caption).foregroundStyle(Color.accentColor).fixedSize()}
                        Image(systemName:shown==0 ? "chevron.right":"chevron.down").font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(branch.name+" · 点击展开或收起")
            }.padding(.horizontal,12).frame(height:BoardLayout.headerHeight)
            .background(tint.opacity(0.075)).contextMenu{
                Button("查看分组依据",action:explain)
                if let edge=branch.edge{Button("以「"+edge.value+"」为中心"){r.jump(edge)}}
                Button("全部展开此分支"){expand(true)}
                Button("收起此分支"){expand(false)}
            }
            if shown>0 {
                if !loaded,slot>0,!model.batch.active,let start=state.searchStarted,
                   start.duration(to:.now) < .milliseconds(180) {
                    Color.clear.frame(height:CGFloat(shown)*row).task {
                        do {try await Task.sleep(for:.milliseconds(16 * min(10,slot)))}
                        catch {return}
                        loaded=true
                    }
                } else {
                    Color.clear.frame(height:CGFloat(rows.lowerBound)*row)
                    ForEach(branch.items[rows]){d in
                        BoardFile(model:model,r:r,state:state,d:d,branch:branch.id,
                                  selected:model.batch.active ? model.batch.has(d.e):(scene.pick?.id==d.id && scene.pick?.branch==branch.id),
                                  match:scene.matches[d.id],reason:branch.why[d.id] ?? d.e.parent)
                            .frame(height:row).padding(.horizontal,5)
                            .overlay(alignment:.bottom){Divider().opacity(0.4).padding(.horizontal,12).allowsHitTesting(false)}
                    }
                    Color.clear.frame(height:CGFloat(shown-rows.upperBound)*row)
                }
                if shown<branch.items.count{
                    Button{expand(true)}label:{
                        Label("展开其余 \(branch.items.count-shown) 项"+(branch.folded.isEmpty ? "":" · 含其他版本"),systemImage:"chevron.down")
                    }.buttonStyle(.plain).foregroundStyle(.secondary).font(.callout).frame(height:BoardLayout.footerHeight).padding(.leading,14)
                }
                Color.clear.frame(height:BoardLayout.inset)
            }
        }.background(Color(nsColor:.textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).stroke(Color.secondary.opacity(branch.rank==1 ? 0.25:0.17)))
            .shadow(color:.black.opacity(0.025),radius:4,y:2)
    }
}
private struct BoardReasonButton:View {
    let match:BoardReason
    let title:String
    @VState private var open=false
    var body:some View {
        Button{open.toggle()}label:{
            HStack(spacing:3){
                Text(verbatim:match.label).lineLimit(1).truncationMode(.middle)
                Image(systemName:"info.circle").font(.system(size:10))
            }.font(.system(size:11,weight:.medium)).foregroundStyle(match.color)
                .frame(maxWidth:125,minHeight:18,alignment:.trailing).contentShape(Rectangle())
        }.buttonStyle(.plain).layoutPriority(1)
            .accessibilityLabel("关联依据 "+match.label+" "+title)
            .help("点击查看关联依据 · "+match.label)
            .popover(isPresented:$open){
                VStack(alignment:.leading,spacing:8) {
                    Text("关联依据").font(.headline)
                    Text(verbatim:title).fixedSize(horizontal:false,vertical:true)
                    Divider()
                    ScrollView {
                        Text(verbatim:match.detail).font(.callout).lineSpacing(3).textSelection(.enabled)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxHeight:220)
                }.padding(16).frame(width:332)
            }
    }
}

private struct BoardFile:View {
    @ObservedObject var model:Model
    let r:Relations
    let state:BoardState
    let d:Clip
    let branch:String
    let selected:Bool
    let match:BoardReason?
    private var highlight:Color {
        if selected {return model.batch.active ? Color.accentColor.opacity(0.18):.accentColor}
        if let match {return match.color.opacity(hot ? 0.19:0.10)}
        return hot ? Color.accentColor.opacity(0.075):.clear
    }
    let reason:String
    @VState private var hot=false
    private func selectRow(){
        if model.batch.active {model.selectFile(d.e);return}
        if d.e.isShortcut {state.inspectID=d.id}
        else {state.select(branch,d.id)}
    }
    private var contents:some View{
        HStack(spacing:8){
            if model.batch.active {SelectionMark(selected:model.batch.has(d.e))}
            Image(nsImage:d.e.isShortcut ? workspace.icon(for:.folder):workspace.icon(for:UTType(filenameExtension:d.ext) ?? .data)).resizable().scaledToFit().frame(width:20,height:20)
                .onTapGesture(count:2){model.act(d.e)}
                .onTapGesture{selectRow()}
            VStack(alignment:.leading,spacing:1){
                HStack(spacing:3){
                    Text(verbatim:d.e.isShortcut ? display(d.e.name):d.title).lineLimit(1).truncationMode(.middle).font(.system(size:13))
                        .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                        .onTapGesture(count:2){model.act(d.e)}
                        .onTapGesture{selectRow()}
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction{selectRow()}
                    if let match {
                        BoardReasonButton(match:match,title:d.e.name)
                    }
                    if !r.rule.query.isEmpty,!d.pageText.isEmpty {
                        BoardPageMatch(d:d,r:r,words:r.pageTerms)
                    }
                    if let origin=d.e.origin {Image(systemName:origin.icon).font(.caption).foregroundStyle(.secondary).help(origin.rawValue)}
                }
                HStack(spacing:2){
                    ViewThatFits(in:.horizontal){
                        Meta88(model:model,file:d.e).fixedSize()
                        Text(d.e.meta88).font(.system(size:11)).foregroundStyle(.secondary).fixedSize()
                        Text([d.e.bytes.map{byteText($0)} ?? "大小未知",d.e.time88].joined(separator:" · "))
                            .font(.system(size:11)).lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                     .onTapGesture(count:2){model.act(d.e)}
                     .onTapGesture{selectRow()}
                    if !model.batch.active {AtlasActions(model:model,file:d.e,hot:hot,selected:selected)}
                }
            }
        }
    }
    @ViewBuilder private var commands:some View {
                Button("查看详情"){state.inspectID=d.id}
                Button("在三栏中定位"){state.inspectID=nil;model.toColumns?(d.e)}
                if d.e.isShortcut {
                    Button("打开目标"){model.act(d.e)}
                    Button("在访达中显示目标"){model.act(d.e,reveal:true)}
                    SaveMenu(model:model,entry:d.e)
                    OriginalActions(model:model,file:d.e)
                } else {
                    Button("以文件为中心"){r.focus(d)}
                    Button("快速查看"){model.preview?(d.e)}
                    Button("打开原件"){model.act(d.e)}
                    Button("在访达中显示"){model.act(d.e,reveal:true)}
                    SaveMenu(model:model,entry:d.e)
                    FileExtras(model:model,file:d.e)
                    Button("调整关联…"){r.selectedSheetID=d.id;r.pane = .edit}
                }
    }
    var body:some View {
        let tooltip=d.e.isShortcut ? d.e.path+"\n双击打开目标":[d.e.name,match?.detail ?? reason,d.e.originalURL.path,"空格 预览   ⌘C 拷贝   ⌥⌘C 路径   ⌘R 访达"].joined(separator:"\n")
        return contents.padding(.horizontal,6).frame(maxHeight:.infinity).contentShape(Rectangle())
            .foregroundStyle(selected && !model.batch.active ? Color.white:Color.primary, selected && !model.batch.active ? Color.white.opacity(0.9):Color.secondary)
            .background(highlight,in:RoundedRectangle(cornerRadius:7))
            .onHover{v in hot=v;if v{model.hoveredFile=d.e.path}else if model.hoveredFile==d.e.path{model.hoveredFile=nil}}
            .onDisappear{if model.hoveredFile==d.e.path{model.hoveredFile=nil}}
            .onDrag{NSItemProvider(object:d.e.originalURL as NSURL)}
            .contextMenu{commands}.help(tooltip)
            .overlay{FileGesture(model:model,file:d.e,batchOnly:true)}
    }
}

private struct AtlasActions: View {
    @ObservedObject var model:Model
    let file:Entry,hot:Bool,selected:Bool
    var body:some View {
        let saved=model.shelf.contains(file.path)
        let ink=selected ? Color.white:(hot ? Color.accentColor:Color.primary.opacity(0.55))
        return HStack(spacing:3){
            if file.isShortcut {
                Button{model.act(file)}label:{Image(systemName:"arrow.up.right.square").frame(width:21,height:20)}
                    .help("打开目标").accessibilityLabel("打开目标 "+file.name)
            } else {
                Button{model.preview?(file)}label:{Image(systemName:"eye").frame(width:21,height:20).contentShape(Rectangle())}
                    .help("快速查看 · 空格").accessibilityLabel("预览 "+file.name)
            }
            Button{model.act(file,reveal:true)}label:{Image.revealInFinder.frame(width:21,height:20).contentShape(Rectangle())}
                .help("在访达中显示原件 · ⌘R").accessibilityLabel("定位 "+file.name)
            Button{model.mark(file)}label:{Image(systemName:saved ? "star.fill":"star").foregroundStyle(saved ? Color.orange:ink).frame(width:21,height:20).contentShape(Rectangle())}
                .help(saved ? "取消收藏":"收藏").accessibilityLabel(saved ? "取消收藏":"收藏")
        }.fixedSize().font(.system(size:12)).foregroundStyle(ink).buttonStyle(.plain)
    }
}

private func wire(_ rank:Int)->StrokeStyle {StrokeStyle(lineWidth:rank==1 ? 1.05:1,lineCap:.round,lineJoin:.round,dash:rank==1 ? []:rank==2 ? [5,5]:[1,5])}

// Scrolling only changes the visible endpoints. Keep the matching pass and
// the file rows independent of the scroll position.
private struct BoardConnections: View {
    let l: BoardLayout
    let scene: BoardScene
    let size: CGSize
    let zoom: CGFloat
    @Binding var viewport: CGRect

    var body: some View {
        let bounds = viewport.isEmpty ? CGRect(origin: .zero, size: size) : viewport
        let left = max(0, (size.width - l.w * zoom) / 2)
        let area = CGRect(x: (bounds.minX - left) / zoom, y: bounds.minY / zoom,
                          width: bounds.width / zoom, height: bounds.height / zoom)
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(l.wires(scene,visible:area)){route in
                let color:Color=route.rank==1 ? .blue:.purple
                route.path.stroke(color.opacity(0.78),style:wire(route.rank))
                Circle().fill(color).frame(width:6,height:6).position(route.points[0])
                Circle().fill(color).frame(width:6,height:6).position(route.points.last!)
            }
        }
    }
}

// Page excerpts can be expensive on long slide decks. Only visible rows need them.
private struct BoardPageMatch:View {
    let d:Clip
    let r:Relations
    let words:[String]
    @VState private var hit:PageHit?=nil
    var body:some View {
        SwiftUI.Group {
            if let hit { PageBadge(hit:hit,d:d,r:r) }
            else { Color.clear.frame(width:0,height:0) }
        }.task(id:words+[d.id,d.raw.stamp,r.indexID]) {
            hit=nil
            guard !words.isEmpty else{return}
            if r.pageWords==words,let saved=r.hitCache[d.id] {hit=saved.first;return}
            let hits=await d.backgroundPageMatches(words)
            guard !Task.isCancelled,r.pageTerms==words else{return}
            if r.pageWords != words {r.pageWords=words;r.hitCache.removeAll()}
            r.hitCache[d.id]=hits
            hit=hits.first
        }
    }
}

private extension Clip {
    func backgroundPageMatches(_ words:[String]) async -> [PageHit] {
        if Task.isCancelled {return []}
        return pageMatches(words)
    }
}
