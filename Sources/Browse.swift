import SwiftUI
import AppKit

struct Browse:View {
    @ObservedObject var r:Relations
    @ObservedObject var model:Model
    @ObservedObject var board:BoardState
    init(r:Relations,model:Model){self.r=r;self.model=model;self.board=r.board}
    @VState var expanded=Set<String>()
    var body:some View{
        GeometryReader{geo in
            HStack(spacing:0){
                if !board.collapsedSide || !r.graphMode || r.rule.asking {
                    sidebar.frame(width:max(181,min(211,geo.size.width*0.16))).background(.thinMaterial)
                    Divider()
                }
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
                    OCRStatus(r:r)
                    if (!r.rule.query.isEmpty || !r.columnScope.isEmpty) && !r.rule.asking {SearchStatus(r:r,columns:false)}
                    if r.rule.asking {QuestionBar(r:r)}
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
        }.sheet(item:$r.pane){kind in Sheet(r:r,model:model,kind:kind)}
    }
    func nav(_ title:String,_ icon:String,_ n:Int?=nil)->some View {
        Button{r.show(RuleSet(scope:title))}label:{
            HStack{
                Image(systemName:icon).foregroundStyle(Color.accentColor).frame(width:20)
                Text(title).lineLimit(1);Spacer()
                if let n {Text(String(n)).monospacedDigit().font(.caption).foregroundStyle(.secondary)}
            }.padding(.horizontal,8).frame(height:30).background(r.rule.scope==title && r.rule.filters.isEmpty && r.rule.query.isEmpty ? Color.accentColor.opacity(0.14):.clear,in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    @VState private var addingTopic = false
    @VState private var topicDraft = ""
    var quick:[String] {
        let fixed = Set(r.notes.pins.map { $0.name.lowercased() })
        let counts = r.facets.values.reduce(into:[String:Int]()) { result, group in
            for (name, count) in group where !fixed.contains(name.lowercased()) {
                result[name] = max(count, result[name] ?? 0)
            }
        }
        return Array(counts.keys.sorted {
            counts[$0] == counts[$1] ? $0.localizedStandardCompare($1) == .orderedAscending : counts[$0]! > counts[$1]!
        }.prefix(5))
    }
    func pin(_ name:String, axis:String? = nil) {
        var next = r.notes
        next.pinTopic(name, axis:axis)
        if next.pins != r.notes.pins { r.commit(next) }
        addingTopic = false
    }
    func unpin(_ topic:PinnedTopic) {
        var next = r.notes
        next.pinnedTopics = next.pins.filter { $0 != topic }
        r.commit(next)
    }
    var canPin:Bool {
        let name = squash(topicDraft)
        return !name.isEmpty && !r.notes.pins.contains { $0.axis == nil && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }
    var topicSection:some View {
        VStack(alignment:.leading,spacing:3) {
            HStack {
                Text("常用主题").font(.caption.bold()).foregroundStyle(.secondary)
                Spacer()
                Button {
                    topicDraft = r.rule.query
                    addingTopic = true
                } label: { Image(systemName:"plus").frame(width:24,height:24) }
                .buttonStyle(.plain).help("固定主题").accessibilityLabel("固定主题")
                .popover(isPresented:$addingTopic,arrowEdge:.trailing) {
                    VStack(alignment:.leading,spacing:10) {
                        Text("固定主题").font(.headline)
                        TextField("输入常用关键词",text:$topicDraft).textFieldStyle(.roundedBorder)
                            .onSubmit { if canPin { pin(topicDraft) } }
                        Text("点击主题即可在本机搜索。也可右键下方标签，固定精确筛选。")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        HStack {
                            Spacer()
                            Button("取消"){addingTopic=false}.keyboardShortcut(.cancelAction)
                            Button("固定"){pin(topicDraft)}.disabled(!canPin).keyboardShortcut(.defaultAction)
                        }
                    }.frame(width:242).padding(14)
                }
            }.padding(.horizontal,7).padding(.top,10)
            ForEach(r.notes.pins,id: \.self) { topic in
                HStack(spacing:4) {
                    Button { r.show(topic.rule) } label: {
                        HStack(spacing:8) {
                            Image(systemName:"pin.fill").font(.caption).foregroundStyle(Color.accentColor)
                            Text(topic.name).lineLimit(1)
                            Spacer(minLength:0)
                            if let axis = topic.axis { Text(axis).font(.caption2).foregroundStyle(.secondary) }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button { unpin(topic) } label: { Image(systemName:"pin.slash").font(.caption).frame(width:22,height:25) }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("取消固定").accessibilityLabel("取消固定"+topic.name)
                }.padding(.leading,10).padding(.trailing,5).frame(height:29)
                .background(r.rule == topic.rule ? Color.accentColor.opacity(0.14):.clear,in:RoundedRectangle(cornerRadius:7))
                .contextMenu { Button("取消固定"){unpin(topic)} }
            }
            if !quick.isEmpty {
                Text("自动推荐").font(.caption).foregroundStyle(.secondary).padding(.leading,7).padding(.top,3)
            }
            ForEach(Array(quick.enumerated()),id: \.element) { i,name in
                Button{r.show(RuleSet(query:name))}label:{
                    HStack(spacing:12){
                        Circle().fill([Color.blue,.orange,.indigo,.teal,.pink][i%5]).frame(width:8,height:8)
                        Text(name).lineLimit(1);Spacer()
                    }.padding(.horizontal,12).frame(height:29).contentShape(Rectangle()).background(r.rule.query==name ? Color.secondary.opacity(0.12):.clear,in:RoundedRectangle(cornerRadius:7))
                }.buttonStyle(.plain).contextMenu { Button("固定到常用主题"){pin(name)} }
            }
        }
    }
    var sidebar:some View{
        VStack(spacing:0){
            if !r.rule.asking {
                Picker("视图",selection:$r.graphMode){
                    Text("关联全景").tag(true);Text("文件列表").tag(false)
                }.pickerStyle(.segmented).labelsHidden().padding(.horizontal,12).padding(.top,14)
            }
            ScrollView{
                VStack(alignment:.leading,spacing:3){
                    nav("全部资料","square.grid.2x2",r.docs.count)
                    nav("最近加入","tray.and.arrow.down",r.docs.filter{$0.raw.first != nil}.count)
                    nav("待核对","questionmark.circle",r.docs.filter{$0.needsReview}.count)
                    Button{r.pane = .cleanup}label:{
                        HStack(spacing:12){Image(systemName:"doc.on.doc").foregroundStyle(Color.accentColor);Text("清理建议");Spacer();Text("\(r.copies.values.filter{$0>1}.count) 组").font(.caption).foregroundStyle(.secondary)}
                        .padding(.horizontal,12).frame(height:30).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button{r.pane = .coverage}label:{Label("收录范围",systemImage:"list.bullet.rectangle").padding(.horizontal,12).frame(height:29)}.buttonStyle(.plain)
                    nav("智能分析","sparkles",r.docs.filter{$0.hasAI}.count)
                    if !r.marked.isEmpty{nav("已选资料","checkmark.circle",r.marked.count)}
                    topicSection
                    HStack {
                        Text("已保存的筛选").font(.caption.bold()).foregroundStyle(.secondary)
                        Spacer()
                        Button { r.pane = .save } label: { Image(systemName:"plus").frame(width:24,height:24) }
                            .buttonStyle(.plain).disabled(r.rule.scope=="已选资料" || (!r.rule.hasFilters && r.rule.query.isEmpty))
                            .help("保存当前搜索和筛选条件，匹配结果会自动更新").accessibilityLabel("保存当前筛选")
                    }.padding(.horizontal,7).padding(.top,9)
                    ForEach(r.notes.saved.keys.sorted(),id:\.self){k in
                        Button{if let a=r.notes.saved[k]{r.show(a)}}label:{
                            Label(k,systemImage:"folder.badge.gearshape").lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).padding(.leading,9).frame(height:27).contextMenu{
                            Button("移除已保存的筛选"){var n=r.notes;n.saved[k]=nil;r.commit(n)}
                        }
                    }
                    Divider().padding(.vertical,8)
                    ForEach(Array(axes.enumerated()),id:\.offset){i,a in
                        if let counts=r.facets[a],!counts.isEmpty {facet(a,icons[i],counts)}
                    }
                }.padding(12)
            }
            Divider()
            Button{r.pane = .settings}label:{
                HStack{
                    Image(systemName:"gearshape").font(.title3)
                    VStack(alignment:.leading){
                        Text("智能分析设置").fontWeight(.medium)
                        Text(r.prefs.automatic ? "自动分析已开启":r.prefs.askCloud==true ? (model.learning.reflection.state.enabled ? "DeepSeek · 定期反思":"DeepSeek · 提交时分析"):r.prefs.enabled ? "仅手动发送":"仅本机 · 云端关闭").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer();Image(systemName:"chevron.right").foregroundStyle(.tertiary)
                }.padding(16).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
    func facet(_ a:String,_ icon:String,_ counts:[String:Int])->some View{
        DisclosureGroup(isExpanded:Binding(get:{expanded.contains(a)},set:{v in if v{expanded.insert(a)}else{expanded.remove(a)}})){
            ForEach(counts.keys.sorted{counts[$0]==counts[$1] ? $0.localizedStandardCompare($1) == .orderedAscending:counts[$0]!>counts[$1]!},id:\.self){v in
                let has=r.rule.filters[a]?.contains(v)==true
                Button{var q=r.rule;q.toggle(a,v);r.show(q)}label:{
                    HStack{
                        Image(systemName:has ? "checkmark.square.fill":"square").foregroundStyle(has ? Color.accentColor:Color.secondary.opacity(0.5))
                        Text(v).lineLimit(1);Spacer()
                        Text(String(counts[v] ?? 0)).font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle()).frame(height:24)
                }.buttonStyle(.plain).help(v+" · 全库数量").contextMenu {
                    if let topic=r.notes.pins.first(where:{$0.name==v && $0.axis==a}) {
                        Button("取消固定"){unpin(topic)}
                    } else { Button("固定到常用主题"){pin(v,axis:a)} }
                }
            }
        }label:{Label(a,systemImage:icon).font(.headline).frame(height:28)}.padding(.horizontal,6)
    }
    var results:some View{
        let list=r.listFiles
        let marks=r.boardData.marks
        let active=r.current?.id
        return VStack(alignment:.leading,spacing:0){
            HStack{
                Text(!r.rule.chosen.isEmpty ? "关联文件":r.rule.filters.isEmpty && r.rule.query.isEmpty ? r.rule.scope:"筛选结果").font(.title2.bold()).lineLimit(1)
                Text("\(list.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                OrderMenu(state:board)
                Button{r.pane = .save}label:{Label("保存",systemImage:"folder.badge.plus")}.disabled(r.rule.scope=="已选资料").help("保存当前筛选为动态文件夹")
                Button{workspace.open(root.appendingPathComponent(inbox))}label:{Label("存入",systemImage:"tray.and.arrow.down")}.help("在访达打开统一存入目录").buttonStyle(.borderedProminent)
            }.padding(.horizontal,17).padding(.top,15)
            if r.rule.filters.isEmpty && r.rule.query.isEmpty {
                Text(r.rule.scope=="最近加入" ? "只显示首次建库后新增的资料":r.rule.scope=="相同内容" ? "共 \(r.copies.values.filter{$0>1}.count) 组内容一致的文件，保留所有原件":"按属性组合筛选，选择文件查看关系").font(.callout).foregroundStyle(.secondary).padding(.horizontal,17).padding(.vertical,10)
            } else {
                HStack{
                    ScrollView(.horizontal,showsIndicators:false){
                        HStack{
                            ForEach(r.rule.filters.keys.sorted(),id:\.self){k in
                                ForEach((r.rule.filters[k] ?? []).sorted(),id:\.self){v in
                                    Button{var q=r.rule;q.toggle(k,v);r.show(q)}label:{Label(v,systemImage:"xmark.circle.fill")}.tint(.accentColor)
                                }
                            }
                            if !r.rule.query.isEmpty{Text("“"+r.rule.query+"”").foregroundStyle(.secondary)}
                        }
                    }
                    Button("清除"){r.show(RuleSet())}.buttonStyle(.link)
                }.padding(.horizontal,15).frame(height:40)
            }
            if !r.marked.isEmpty{
                HStack{
                    Button("预览并分析 \(r.marked.count) 份"){if r.prefs.enabled{r.review(r.docs.filter{r.marked.contains($0.id)})}else{r.pane = .settings}}.disabled(r.processing)
                    Spacer();Button("取消选择"){r.marked=[];if r.rule.scope=="已选资料"{r.show(RuleSet())}}
                }.padding(.horizontal).padding(.bottom,8)
            }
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
                    }.onChange(of:r.rule){old,q in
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
                if r.undoNotes != nil {Button("撤销调整"){if let n=r.undoNotes{r.commit(n)}}.buttonStyle(.link)}
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,15).frame(height:33)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color(nsColor:.textBackgroundColor))
    }
}
struct ResultRow:View {
    let r:Relations
    let model:Model
    let d:Clip
    let active:Bool
    let reference:String?
    var color:Color {
        switch d.ext {case "pptx":return .orange;case "pdf":return .red;case "xlsx":return .green;case "md","docx":return .blue;default:return .teal}
    }
    var body:some View {
        HStack(spacing:10){
            Button{if !r.marked.insert(d.id).inserted{r.marked.remove(d.id)}}label:{
                Image(systemName:r.marked.contains(d.id) ? "checkmark.circle.fill":"circle").foregroundStyle(r.marked.contains(d.id) ? Color.accentColor:Color.secondary.opacity(0.35))
            }.buttonStyle(.plain).help("选择多份资料")
            Text(d.ext.uppercased()).font(.system(size:10,weight:.bold)).foregroundStyle(color).frame(width:41,height:36).background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:9))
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
            FileButtons(model:model,file:d.e)
        }.padding(.horizontal,10).frame(height:78).contentShape(Rectangle())
        .background(active ? Color.accentColor.opacity(0.12):.clear,in:RoundedRectangle(cornerRadius:10))
        .onTapGesture(count:2){model.act(d.e)}
        .onTapGesture{r.choose(d.id)}
        .onHover{v in if v{model.hoveredFile=d.e.path}else if model.hoveredFile==d.e.path{model.hoveredFile=nil}}
        .onDisappear{if model.hoveredFile==d.e.path{model.hoveredFile=nil}}
        .onDrag{NSItemProvider(object:d.e.originalURL as NSURL)}
        .contextMenu{
            Button("在三栏中定位"){model.toColumns?(d.e)}
            Button("查看关联图谱"){r.graphMode=true;r.focus(d)}
            FileExtras(model:model,file:d.e)
            Button("打开原件"){model.act(d.e)}
            Button("快速查看"){model.preview?(d.e)}
            Button("在访达中显示"){model.act(d.e,reveal:true)}
            SaveMenu(model:model,entry:d.e)

            Button("调整关联…"){r.selectedSheetID=d.id;r.pane = .edit}
        }.help(d.e.path)
    }
}
struct Inspector:View {
    @ObservedObject var r:Relations
    let model:Model
    let d:Clip
    @VState var evidence=false
    var body:some View{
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
