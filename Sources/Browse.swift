import SwiftUI
import AppKit

struct GraphPresentation:View {
    @ObservedObject var r:Relations
    var body:some View {
        Picker("视图",selection:$r.graphMode){
            Text("关联全景").tag(true);Text("文件列表").tag(false)
        }.pickerStyle(.segmented).labelsHidden().frame(width:150)
    }
}

struct Browse:View {
    @VState private var selectionHeight:CGFloat=0
    @ObservedObject var r:Relations
    @ObservedObject var model:Model
    var body:some View{
        GeometryReader{geo in
                VStack(spacing:0){
                    if (r.needsAccess || r.authorizing) && (r.prefs.askCloud==true || r.prefs.enabled) {
                        HStack(spacing:10){
                            Image(systemName:"key").foregroundStyle(.secondary)
                            Text(r.authorizing ? "正在连接 DeepSeek…" : "DeepSeek 需要钥匙串授权，本地搜索仍可用。").font(.callout)
                            Spacer()
                            if !r.authorizing {
                                Button("授权连接"){r.connectKey(interactive:true,retry:true)}
                                Button("设置"){r.pane = .settings}
                            }
                        }.padding(.horizontal,16).padding(.vertical,9).background(.bar)
                    }
                    if !r.notice.isEmpty {
                        HStack{Text(r.notice).font(.callout).lineLimit(3);Spacer();Button{r.notice=""}label:{Image(systemName:"xmark")}.buttonStyle(.plain)}
                            .padding(11).background(Color.accentColor.opacity(0.08))
                    }
                    if model.inUpdates {
                        RecentUpdates(model:model)
                    } else if model.inFavoriteLibrary {
                        FavoriteLibrary(model:model,relation:r,graph:true)
                    } else {
                        FavoriteReturn(model:model)
                        OCRStatus(r:r)
                        if ((!r.rule.query.isEmpty && !r.rule.hasFilters) || !r.columnScope.isEmpty) && !r.rule.asking {SearchStatus(r:r,columns:false)}
                        if r.rule.asking {QuestionBar(r:r)}
                        if !r.rule.asking || !r.recommend {BatchToolbar(model:model)}
                        if !model.batch.active && !r.graphMode && !(r.rule.asking && r.recommend) {
                            listHeader
                        }
                        if r.rule.asking && r.recommend {Recommendations(r:r,model:model)}
                        else if r.graphMode {AtlasBoard(r:r,model:model,state:r.board)} else { HStack(spacing:0){
                            results
                            Divider()
                            if let d=r.current{
                                Inspector(r:r,model:model,d:d).id(d.id).frame(width:max(293,min(401,geo.size.width*0.295)))
                            }
                        }}
                    }
                }
        }.overlay(alignment:.bottom){
            if !model.actionHint.isEmpty {
                Text(model.actionHint).font(.callout).lineLimit(2)
                    .padding(.horizontal,14).padding(.vertical,8).background(.regularMaterial,in:Capsule())
                    .padding(.bottom,38).allowsHitTesting(false)
            }
        }.onChange(of:r.rule.boardID){_,_ in
            if model.batch.active && r.rule.scope != "已选资料" {model.finishSelection()}
        }.onChange(of:r.recommend){_,showing in
            if showing && model.batch.active {model.finishSelection()}
        }
    }
    var listHeader:some View{
        VStack(spacing:0){
            HStack(spacing:10){
                if !r.rule.asking {GraphPresentation(r:r)}
                Text("\(r.listFiles.count) 项").monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength:0)
                ResultTools(r:r,model:model,mode:.list)
            }.padding(.horizontal,18).frame(height:49)
            FilterStrip(r:r)
            if r.rule.scope=="最近加入" || r.rule.scope=="相同内容" {
                Text(r.rule.scope=="最近加入" ? "只显示首次建库后新增的资料":"共 \(r.copies.values.filter{$0>1}.count) 组内容一致的文件，保留所有原件")
                    .font(.callout).foregroundStyle(.secondary).padding(.bottom,6)
            }
        }
    }
    var results:some View{
        let list=r.listFiles
        let marks=r.boardData.marks
        let active=r.current?.id
        return VStack(alignment:.leading,spacing:0){
            Divider()
            if list.isEmpty {
                ContentUnavailableView(r.busy ? "正在建立索引":"这里暂无资料",systemImage:r.busy ? "hourglass":"doc.text.magnifyingglass",description:Text(r.busy ? r.status:"可切回全部资料或调整条件。")).frame(maxWidth:.infinity,maxHeight:.infinity)
            }else{
                ScrollViewReader{reader in
                    ScrollView{
                        LazyVStack(spacing:2){
                            ForEach(list){d in
                                ResultRow(r:r,model:model,d:d,active:d.id==active,reference:marks[d.id]).id(d.id)
                            }
                        }.padding(8)
                    .frame(maxWidth:.infinity,minHeight:selectionHeight,alignment:.topLeading)
                    .background(Color.clear.contentShape(Rectangle()).onTapGesture{model.finishSelection()})
                    }.overlay{SelectionCanvas(model:model)}
                .onScrollGeometryChange(for:CGFloat.self){$0.containerSize.height} action:{_,h in selectionHeight=h}
                    .onChange(of:r.rule){old,q in
                        if old.filters != q.filters || old.scope != q.scope || old.query != q.query || old.chosen != q.chosen && list.count>0 {
                            if let active, old.filters != q.filters || old.scope != q.scope || old.query != q.query || old.chosen=="" {reader.scrollTo(active,anchor:.top)}
                        }
                    }
                }
            }
            Divider()
            HStack{
                if r.busy || r.processing {ProgressView().controlSize(.small)}
                Text(r.processing ? r.report:r.status).lineLimit(1)
                Spacer()
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,15).frame(height:33)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color(nsColor:.textBackgroundColor))
    }
}
struct ResultRow:View {
    let r:Relations
    @ObservedObject var model:Model
    let d:Clip
    let active:Bool
    let reference:String?
    var color:Color {
        switch d.ext {case "pptx":return .orange;case "pdf":return .red;case "xlsx":return .green;case "md","docx":return .blue;default:return .teal}
    }
    var body:some View {
        HStack(spacing:10){
            if d.e.isShortcut {
                if model.batch.active {SelectionMark(selected:model.batch.has(d.e))}
                else {Image(systemName:"arrowshape.turn.up.right").foregroundStyle(.secondary)}
                Text("快捷方式").font(.system(size:10,weight:.bold)).foregroundStyle(color).frame(width:45,height:36).background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:9))
            } else {
                if model.batch.active {SelectionMark(selected:model.batch.has(d.e))}
                else {Button{model.selectFile(d.e)}label:{
                    Image(systemName:r.marked.contains(d.id) ? "checkmark.circle.fill":"circle").foregroundStyle(r.marked.contains(d.id) ? Color.accentColor:Color.secondary.opacity(0.35))
                }.buttonStyle(.plain).help("选择多份资料")}
                Text(d.ext.uppercased()).font(.system(size:10,weight:.bold)).foregroundStyle(color).frame(width:41,height:36).background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:9))
            }
            VStack(alignment:.leading,spacing:4){
                Text(verbatim:d.e.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Meta88(model:model,file:d.e)
                let labels=d.tags.filter{!["格式","收录于","项目"].contains($0.axis)}.map{$0.axis=="提及" ? "提及 "+$0.value:$0.value}
                if !r.rule.query.isEmpty && r.pageHits(d).first != nil {PageLine(d:d,r:r)}
                else if let reference {Text("参考 · "+reference).lineLimit(1).font(.callout).foregroundStyle(.indigo)}
                else{Text(labels.isEmpty ? display((d.e.parent as NSString).lastPathComponent):labels.prefix(4).joined(separator:"  ·  ")).lineLimit(1).font(.callout).foregroundStyle(.secondary)}
            }
            Spacer(minLength:0)
            SourceBadge(entry:d.e)
            if d.hasAI {Image(systemName:"sparkles").foregroundStyle(.indigo)}
            if d.needsReview {Image(systemName:"questionmark.circle").foregroundStyle(.orange)}
            if !model.batch.active {FileButtons(model:model,file:d.e)}
        }.padding(.horizontal,10).frame(height:78).contentShape(Rectangle())
        .background((model.batch.active ? model.batch.has(d.e):active) ? Color.accentColor.opacity(0.12):.clear,in:RoundedRectangle(cornerRadius:10))
        .onTapGesture(count:2){model.act(d.e)}
        .onTapGesture{
            if model.batch.active {model.selectFile(d.e)}
            else {r.choose(d.id)}
        }
        .onHover{v in if v{model.hoveredFile=d.e.path}else if model.hoveredFile==d.e.path{model.hoveredFile=nil}}
        .onDisappear{if model.hoveredFile==d.e.path{model.hoveredFile=nil}}
        .onDrag{NSItemProvider(object:d.e.originalURL as NSURL)}
        .contextMenu{
            Button("在三栏中定位"){model.toColumns?(d.e)}
            if d.e.isShortcut {
                Button("打开目标"){model.act(d.e)}
                Button("在访达中显示目标"){model.act(d.e,reveal:true)}
                SaveMenu(model:model,entry:d.e)
                OriginalActions(model:model,file:d.e)
            } else {
                Button("查看关联图谱"){r.graphMode=true;r.focus(d)}
                FileExtras(model:model,file:d.e)
                Button("打开原件"){model.act(d.e)}
                Button("快速查看"){model.preview?(d.e)}
                Button("在访达中显示"){model.act(d.e,reveal:true)}
                SaveMenu(model:model,entry:d.e)

                Button("调整关联…"){r.selectedSheetID=d.id;r.pane = .edit}
            }
        }.help(d.e.path)
        .overlay{FileGesture(model:model,file:d.e,batchOnly:true)}
    }
}
struct Inspector:View {
    @ObservedObject var r:Relations
    let model:Model
    let d:Clip
    @VState var evidence=false
    var body:some View{
        if d.e.isShortcut {
            VStack(alignment:.leading,spacing:13){
                Label("快捷方式",systemImage:"arrowshape.turn.up.right").font(.headline)
                Text(d.e.name).font(.title3.bold()).textSelection(.enabled)
                Text(d.e.parent).foregroundStyle(.secondary).textSelection(.enabled)
                HStack{
                    Button("打开目标"){model.act(d.e)}.buttonStyle(.borderedProminent)
                    Button("在三栏中定位"){model.toColumns?(d.e)}
                }
                Spacer()
            }.padding(17).frame(maxWidth:.infinity,alignment:.leading).background(Color(nsColor:.windowBackgroundColor))
        } else {documentDetails}
    }
    private var documentDetails:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:13){
                HStack{
                    Text("文件关联").font(.headline)
                    if !r.graphMode {Button("查看图谱"){r.graphMode=true;r.focus(d)}.buttonStyle(.link)}
                    Spacer()
                    Button{r.selectedSheetID=d.id;r.pane = .edit}label:{Label("调整",systemImage:"slider.horizontal.3")}
                }
                Text(verbatim:d.e.name).font(.system(size:16,weight:.semibold)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                Meta88(model:model,file:d.e)
                HStack{
                    if let count=model.insights.versions[d.e.path]?.paths.count {
                        Button("对照 \(count) 个版本"){model.versionsOf(d.e)}.buttonStyle(.link)
                    }
                    Menu("文件操作"){FileExtras(model:model,file:d.e)}.fixedSize()
                }
                Text(d.e.parent.replacingOccurrences(of:"/",with:" › ")).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                HStack{
                    Button("打开"){model.act(d.e)}.buttonStyle(.borderedProminent)
                    Button("预览"){model.preview?(d.e)}
                    Button("在三栏中定位"){model.toColumns?(d.e)}
                    Button{model.act(d.e,reveal:true)}label:{Image.revealInFinder}.help("在访达中显示")
                    Button{model.mark(d.e)}label:{Image(systemName:model.shelf.contains(d.e.path) ? "star.fill":"star")}
                }
                if let h=d.raw.hash,(r.copies[h] ?? 0)>1 {
                    Text("完全相同的内容 · \(r.copies[h]!) 个位置").foregroundStyle(.orange)
                    ForEach(r.docs.filter{$0.id != d.id && $0.raw.hash==h}){c in
                        Button(c.e.parent){model.act(c.e,reveal:true)}.buttonStyle(.link)
                    }
                }
                if !d.summary.isEmpty {Text(d.summary).textSelection(.enabled)}
                graph
                DisclosureGroup("查看判断依据",isExpanded:$evidence){
                    ForEach(d.tags){e in
                        VStack(alignment:.leading){Text(e.id).fontWeight(.medium);Text(verbatim:e.why).foregroundStyle(.secondary).textSelection(.enabled)}.font(.callout).frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,4)
                    }
                }
                if d.conflict {Text("出现多个主体，建议确认品牌归属。").foregroundStyle(.orange)}
                ForEach(d.suggestions){edge in
                    VStack(alignment:.leading){Text("建议 · "+edge.id).bold();Text(verbatim:edge.why).foregroundStyle(.secondary)
                        HStack{Button("确认"){r.edit(d.id,edge,accept:true)};Button("忽略"){r.edit(d.id,edge,accept:false)}}}.font(.callout)
                }
                Divider()
                cloud
                if r.graphMode {
                    let suggestions=r.recommendations([],d)
                    if !suggestions.isEmpty{
                        Divider()
                        Text("相关文件 · 推荐依据").font(.headline)
                        ForEach(suggestions){s in
                            Button{r.focus(s.doc)}label:{
                                VStack(alignment:.leading,spacing:4){
                                    Text(s.doc.e.name).lineLimit(2)
                                    Text(s.reason).font(.caption).foregroundStyle(.secondary)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }else{related(false);related(true)}
            }.padding(17).frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxHeight:.infinity).background(Color(nsColor:.windowBackgroundColor))
    }
    @ViewBuilder var cloud:some View{
        if d.hasAI {Label("由 DeepSeek 分析 · 已缓存",systemImage:"sparkles").foregroundStyle(.secondary)}
        else if let reason=d.blocked(r.prefs){Label(reason,systemImage:"lock").foregroundStyle(.secondary).font(.callout)}
        else{
            Button{if r.prefs.enabled {r.review([d])}else{r.pane = .settings}}label:{
                Label(r.prefs.enabled ? "预览发送内容":"设置 DeepSeek 分析",systemImage:"sparkles").frame(maxWidth:.infinity)
            }.disabled(r.processing)
        }
    }
    var graph:some View{
        VStack(alignment:.leading,spacing:0){
            Label("当前原件",systemImage:"doc.text.fill").font(.callout.bold()).padding(.horizontal,12).frame(height:30).background(Color.accentColor,in:Capsule()).foregroundStyle(.white)
            ForEach(Array(d.tags.sorted{(axes.firstIndex(of:$0.axis) ?? 20)<(axes.firstIndex(of:$1.axis) ?? 20)}.enumerated()),id:\.element.id){idx,edge in
                HStack(spacing:0){
                    Path{p in
                        p.move(to:CGPoint(x:15,y:0));p.addLine(to:CGPoint(x:15,y:idx==d.tags.count-1 ? 19:38))
                        p.move(to:CGPoint(x:15,y:19));p.addLine(to:CGPoint(x:31,y:19))
                    }.stroke(Color.accentColor.opacity(0.5),style:StrokeStyle(lineWidth:1.3,dash:edge.axis=="参考项目" ? [3,2]:[])).frame(width:31,height:38)
                    Button{r.jump(edge)}label:{
                        HStack{Text(edge.axis).foregroundStyle(.secondary).font(.caption).frame(width:52,alignment:.leading)
                            Text(edge.value).font(.callout.weight(.medium)).lineLimit(1);Spacer(minLength:2)
                            Image(systemName:"arrow.up.right").font(.caption2).foregroundStyle(.tertiary)
                        }.padding(.horizontal,8).frame(height:30).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(edge.why)
                }
            }
        }
    }
    @ViewBuilder func related(_ other:Bool)->some View{
        let rows=r.related(d,other:other)
        if !rows.isEmpty{
            Divider()
            Text(other ? "跨项目参考 · 同渠道、同类型":"同品牌或同项目").font(.headline)
            ForEach(rows){c in
                Button{r.show(RuleSet(chosen:c.id))}label:{
                    HStack{Image(systemName:other ? "link":"doc").foregroundStyle(Color.accentColor);Text(verbatim:c.e.name).lineLimit(2);Spacer()}
                }.buttonStyle(.plain)
            }
        }
    }
}
