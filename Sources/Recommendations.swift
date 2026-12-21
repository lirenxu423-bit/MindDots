import SwiftUI
import UniformTypeIdentifiers

struct QuestionBar:View {
    @ObservedObject var r:Relations
    var body:some View{
        VStack(alignment:.leading,spacing:10){
            HStack(spacing:10){
                Image(systemName:"sparkles").font(.title2).foregroundStyle(.indigo)
                if !r.columnScope.isEmpty {ScopeButton(r:r)}
                Text(verbatim:r.rule.query).font(.system(size:15,weight:.medium)).lineLimit(2).textSelection(.enabled)
                Spacer()
                if r.recommend,let m=r.columnModel {FilterButton(r:r,model:m)}
                Button("按原词搜索"){r.show(RuleSet(query:r.rule.query,intent:false))}.buttonStyle(.link).fixedSize()
            }
            HStack(spacing:10){
                Picker("结果",selection:Binding(get:{r.recommend ? 0:r.graphMode ? 1:2},set:{i in
                    r.recommend=i==0;r.graphMode=i != 2
                })){
                    Text("AI 推荐").tag(0);Text("关联全景").tag(1);Text("文件列表").tag(2)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer(minLength:0)
                if r.searching{ProgressView().controlSize(.small)}
                Text(r.searchSummary)
                    .lineLimit(2).font(.callout).foregroundStyle(.secondary).help(r.progress)
                if r.searching {Button("停止"){r.stopQuestion();r.progress="已停止"}}
                else if r.canAnalyze && r.columnScope.isEmpty {
                    Button(r.findings?.cloudPlan==true ? "重新分析":"询问 DeepSeek"){r.ask(force:r.findings?.cloudPlan==true)}
                        .help("按本月预算计费。只发送问题和符合条件的候选短摘。").fixedSize()
                }else if r.prefs.askCloud != true{Button("设置"){r.pane = .settings}}
            }
        }.padding(.horizontal,22).padding(.vertical,14).background(.bar)
        Divider()
    }
}
struct Recommendations:View {
    @ObservedObject var r:Relations
    let model:Model
    @VState var compact=Set<String>()
    @VState var expandedQuery:String?
    var body:some View {
        if let a=r.displayFindings {
            let map=Dictionary(uniqueKeysWithValues:r.docs.map{($0.id,$0)})
            ScrollView{
                LazyVStack(alignment:.leading,spacing:0){
                    HStack(alignment:.firstTextBaseline){
                        Text(verbatim:a.goal).font(.system(size:22,weight:.semibold)).lineLimit(2)
                        Spacer()
                        Text("\(a.notes.count) 份").monospacedDigit().foregroundStyle(.secondary)
                    }.padding(.top,20)
                    HStack(spacing:8){
                        Image(systemName:a.cloudPlan ? "sparkles":"desktopcomputer").foregroundStyle(a.cloudPlan ? Color.indigo:Color.secondary)
                        Text(a.reviewLine).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        if !a.terms.isEmpty {Text(a.terms.prefix(5).joined(separator:"   ·   ")).lineLimit(1).layoutPriority(-1)}
                    }.font(.callout).foregroundStyle(.secondary).padding(.vertical,10)
                    if let hint=a.planHint {
                        Label(hint,systemImage:"info.circle").foregroundStyle(.secondary).font(.callout).padding(.bottom,6)
                    }
                    if a.cloudPlan && !a.reviewDetail.isEmpty {
                        DisclosureGroup {
                            Text(a.reviewDetail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                                .frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,3)
                            if let order=a.priority,!order.isEmpty {
                                Text("模型建议查找顺序  "+order.joined(separator:" → ")).font(.caption).foregroundStyle(.secondary)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                            }
                        } label:{
                            Text(a.sent==0 && a.pendingReview==nil ? "为什么没有发送正文？":"查看复核范围").font(.callout)
                        }.padding(.bottom,6)
                    }
                    if !a.checks.isEmpty {
                        HStack(alignment:.top,spacing:9){
                            Label("建议核对",systemImage:"checklist").foregroundStyle(.teal).fixedSize()
                            Text(verbatim:a.checks.prefix(3).joined(separator:"　/　")).foregroundStyle(.secondary)
                        }.font(.callout).padding(.bottom,6)
                    }
                    if a.notes.isEmpty{
                        ContentUnavailableView("没有找到可靠匹配",systemImage:"doc.text.magnifyingglass",description:Text("试着输入品牌、产品名或渠道，也可以按原词搜索。"))
                    }
                    let picks=a.picks(map)
                    if !picks.isEmpty {
                        TaskSelection(r:r,model:model,picks:picks,total:a.notes.count,expanded:expandedQuery==r.rule.query,columns:false){
                            expandedQuery=expandedQuery==r.rule.query ? nil:r.rule.query
                        }
                    }
                    if picks.isEmpty || expandedQuery==r.rule.query {
                    ForEach(a.groups,id:\.self){name in
                        let group=a.notes.filter{$0.group==name}
                        let level=group.first?.grade ?? 1
                        let folded=(level==3) != compact.contains(name)
                        Button{if !compact.insert(name).inserted{compact.remove(name)}}label:{
                            HStack(spacing:9){
                                Image(systemName:level==1 ? "folder":level==2 ? "link":"text.quote")
                                    .foregroundStyle(level==1 ? Color.blue:level==2 ? Color.indigo:Color.secondary).frame(width:18)
                                Text(name).font(.headline)
                                Text(String(group.count)).font(.callout).foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName:folded ? "chevron.right":"chevron.down").font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical,9).padding(.horizontal,11).background(Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:9)).contentShape(Rectangle())
                        }.buttonStyle(.plain).padding(.top,12)
                        if !folded {
                            ForEach(group,id:\.id){note in
                                if let d=map[note.id] {RankRow(r:r,model:model,d:d,n:note)}
                            }
                        }
                    }
                    }
                    Text("结果来自已索引资料。推荐只反映当前任务的相关性，核对事项不代表资料库缺失。")
                        .font(.callout).foregroundStyle(.secondary).padding(.vertical,20)
                }.padding(.horizontal,24).frame(maxWidth:1140)
            }.id(r.rule.boardID).onChange(of:r.rule.query){_,_ in compact=[];expandedQuery=nil}
        }else{ProgressView("正在检索本机资料…").frame(maxWidth:.infinity,maxHeight:.infinity)}
    }
}
struct RankRow:View {
    var columns=false
    let r:Relations
    let model:Model
    let d:Clip
    let n:MatchNote
    @VState private var expanded=false
    @VState private var selecting=false
    var body:some View {
        VStack(spacing:0){
            HStack(alignment:.top,spacing:12){
                Image(nsImage:workspace.icon(for:UTType(filenameExtension:d.ext) ?? .data)).resizable().scaledToFit().frame(width:30,height:32)
                VStack(alignment:.leading,spacing:5){
                    HStack(spacing:10){
                        Button{model.act(d.e)}label:{Text(verbatim:d.e.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)}
                            .buttonStyle(.plain).help("打开原件 · "+d.e.path)
                        SourceBadge(entry:d.e)
                        Text(n.judged ? "DeepSeek 复核":"本机匹配").font(.caption).foregroundStyle(n.judged ? Color.indigo:Color.secondary).fixedSize()
                    }
                    Meta88(model:model,file:d.e)
                    PageLine(d:d,r:r)
                    Text(verbatim:n.why).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    if n.grade<=2 && !n.judged && r.findings?.cloudPlan==true && !r.searching && Inquiry.canSelect(d,r.prefs) && Inquiry.excerpt(d,r.prefs)==nil && !Inquiry.blocked(r.rule.query,r.prefs) {
                        Button("复核选段…"){selecting=true}.buttonStyle(.link).font(.callout)
                            .help("仅在手动选择并确认后发送该段")
                            .sheet(isPresented:$selecting){PassagePanel(r:r,d:d,stamp:r.digest)}
                    }
                    if expanded{
                        if !n.quote.isEmpty {Text(verbatim:"“"+n.quote+"”").font(.callout).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)}
                        Text(verbatim:d.e.parent).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                Spacer(minLength:2)
                HStack(spacing:14){
                    Button{expanded.toggle()}label:{Image(systemName:expanded ? "text.quote":"text.bubble")}.help("查看摘录与目录")
                    FileButtons(model:model,file:d.e)
                    Button{if columns{model.toGraph?(d.e)}else{r.graphMode=true;r.focus(d)}}label:{Image(systemName:"point.3.connected.trianglepath.dotted")}.help("以文件为中心")
                    Button{model.toColumns?(d.e)}label:{Image(systemName:"rectangle.split.3x1")}.help("在三栏中定位")
                }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.top,6)
            }.padding(.horizontal,9).padding(.vertical,12).contentShape(Rectangle())
                .onHover{v in if v {model.hoveredFile=d.e.path}else if model.hoveredFile==d.e.path{model.hoveredFile=nil}}
                .onDisappear{if model.hoveredFile==d.e.path{model.hoveredFile=nil}}
                .contextMenu{
                    Button("打开原件"){model.act(d.e)}
                    Button("快速查看"){model.preview?(d.e)}
                    Button("在三栏中定位"){model.toColumns?(d.e)}
                    Button("在访达中显示"){model.act(d.e,reveal:true)}
                    SaveMenu(model:model,entry:d.e)
                    FileExtras(model:model,file:d.e)
                    Button("调整关联…"){r.selectedSheetID=d.id;r.pane = .edit}
                }.onDrag{NSItemProvider(object:d.e.originalURL as NSURL)}
            Divider().padding(.leading,50)
        }
    }
}
