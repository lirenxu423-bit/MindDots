
import SwiftUI

enum ResultMode {case graph, list, columns}

extension RuleSet {
    static func reachName(_ level:Int)->String {
        level==1 ? "仅强关联" : level==2 ? "含参考" : "全部"
    }
    var chips:[FilterChip] {
        var result=[FilterChip]()
        if scope != "全部资料" {result.append(.status(scope))}
        if let level=reachLimit {result.append(.reach(level))}
        for axis in filters.keys.sorted() {
            for value in (filters[axis] ?? []).sorted(){result.append(.facet(axis,value))}
        }
        return result
    }
    mutating func removeChip(_ chip:FilterChip) {
        switch chip {
        case .status:scope="全部资料"
        case .reach:reachLimit=nil
        case let .facet(axis,value):if filters[axis]?.contains(value)==true {toggle(axis,value)}
        }
    }
    mutating func resetFilters(){
        filters=[:];pathOrder=nil;scope="全部资料";reachLimit=nil
    }
}
enum FilterChip:Hashable {
    case facet(String,String),status(String),reach(Int)
    var label:String {
        switch self {
        case let .facet(k,v):return k+" · "+v
        case let .status(value):return value=="智能分析" ? "已完成 AI 分析":value
        case let .reach(level):return RuleSet.reachName(level)
        }
    }
}

extension Relations {
    // Preserve query, current navigation and presentation while editing conditions.
    func applyFilters(_ value:RuleSet){
        guard rule != value else{return}
        var next=value
        if next.filters != rule.filters || next.scope != rule.scope {next.chosen=""}
        var retained=board.options
        retained.exceptions=[:]
        retained.reach=Double(next.reachLimit ?? 3)
        if board.previous.count>=100 {board.previous.removeAll()}
        board.previous[next.boardID]=retained
        show(next)
    }
    var canSaveFilter:Bool {rule.scope != "已选资料" && (!rule.home || navigationPaths != nil || rule.reachLimit != nil)}
}

struct FilterStrip:View {
    @ObservedObject var r:Relations
    var body:some View {
        let chips=r.rule.chips
        if !chips.isEmpty {
            HStack(spacing:10){
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:6){
                        ForEach(chips,id:\.self){chip in
                            Button {
                                var next=r.rule;next.removeChip(chip);r.applyFilters(next)
                            }label:{
                                HStack(spacing:5){
                                    Text(chip.label).lineLimit(1)
                                    Image(systemName:"xmark").font(.system(size:9,weight:.semibold))
                                }.padding(.horizontal,9).frame(height:23)
                                    .background(Color.accentColor.opacity(0.09),in:Capsule())
                            }.buttonStyle(.plain).foregroundStyle(Color.accentColor).help("移除"+chip.label)
                        }
                    }
                }
                Button("清除筛选"){var q=r.rule;q.resetFilters();r.applyFilters(q)}.buttonStyle(.plain).foregroundStyle(.secondary)
                if r.canSaveFilter {
                    Button{r.pane = .save}label:{Label("收藏筛选",systemImage:"star")}.buttonStyle(.link)
                }
            }.font(.callout).padding(.horizontal,18).frame(height:34)
        }
    }
}

private struct FilterPanel:View {
    @ObservedObject var r:Relations
    @ObservedObject var model:Model
    let columns:Bool
    @Binding var presented:Bool
    @VState private var axis=""
    @VState private var find=""
    @VState private var more=false
    let common=["格式","渠道","年度","品牌","材料类型"]
    private func apply(_ edit:(inout RuleSet)->Void){
        var next=r.rule;edit(&next);r.applyFilters(next)
    }
    func facet(_ key:String)->some View {
        let values=(r.rule.filters[key] ?? []).sorted()
        return Button{axis=key;find=""}label:{
            HStack {
                Text(key)
                Spacer()
                Text(values.isEmpty ? "全部":values.joined(separator:"、")).lineLimit(1)
                    .foregroundStyle(values.isEmpty ? Color.secondary:Color.accentColor)
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
            }.frame(height:31).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    var overview:some View {
        VStack(spacing:0){
            HStack {
                Label("筛选",systemImage:"line.3.horizontal.decrease.circle").font(.headline)
                Spacer()
                if r.rule.hasFilters {
                    Menu("筛选路径"){
                        let steps=r.rule.steps
                        ForEach(Array(steps.indices),id:\.self){i in
                            Button(steps[i].0){
                                presented=false
                                if i==0 {model.chooseMenu(model.allKey)}else{r.show(steps[i].1)}
                            }
                        }
                    }.menuStyle(.borderlessButton).fixedSize()
                }
                Button("重置"){apply{$0.resetFilters()}}.buttonStyle(.link).disabled(r.rule.chips.isEmpty)
            }.padding(.bottom,10)
            Divider()
            ScrollView{
                VStack(spacing:0){
                    ForEach(common,id:\.self){facet($0)}
                    Button{more.toggle()}label:{
                        HStack{
                            Text(more ? "收起更多标签":"更多标签")
                            Spacer()
                            if !more {Text("项目、主题等").foregroundStyle(.secondary)}
                            Image(systemName:more ? "chevron.up":"chevron.right").font(.caption).foregroundStyle(.secondary)
                        }.frame(height:31).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if more {ForEach(axes.filter{!common.contains($0)},id:\.self){facet($0)}}
                }
            }.frame(height:more ? 255:186)
            Divider().padding(.vertical,6)
            HStack{
                Text("资料状态");Spacer()
                Picker("资料状态",selection:Binding(get:{r.rule.scope},set:{scope in apply{$0.scope=scope}})){
                    Text("全部").tag("全部资料")
                    Text("最近加入").tag("最近加入")
                    Text("待核对").tag("待核对")
                    Text("已完成 AI 分析").tag("智能分析")
                    Text("相同内容").tag("相同内容")
                    if !r.marked.isEmpty {Text("已选资料").tag("已选资料")}
                }.labelsHidden().frame(width:145)
            }.frame(height:32)
            HStack{
                Text("关联范围");Spacer()
                Picker("关联范围",selection:Binding(get:{r.rule.reachLimit ?? 3},set:{level in
                    apply{$0.reachLimit=level==3 ? nil:level}
                })){
                    ForEach(1...3,id:\.self){level in Text(RuleSet.reachName(level)).tag(level)}
                }.labelsHidden().frame(width:145)
            }.frame(height:32)
            Divider().padding(.vertical,10)
            HStack{
                Button{
                    presented=false
                    DispatchQueue.main.async{r.pane = .save}
                }label:{Label("收藏筛选",systemImage:"star")}.buttonStyle(.link).disabled(!r.canSaveFilter)
                Spacer()
                Button("查看 \(columns ? model.count:r.boardData.total) 项"){presented=false}.buttonStyle(.borderedProminent)
            }
        }
    }
    var values:some View {
        let counts=r.facets[axis] ?? [:]
        let selected=r.rule.filters[axis] ?? []
        let keys=Set(counts.keys).union(selected).filter{find.isEmpty || $0.localizedCaseInsensitiveContains(find)}
            .sorted{a,b in
                let x=counts[a] ?? 0,y=counts[b] ?? 0
                return x==y ? a.localizedStandardCompare(b) == .orderedAscending:x>y
            }
        return VStack(alignment:.leading,spacing:10){
            HStack {
                Button{axis=""}label:{Label("筛选",systemImage:"chevron.left")}.buttonStyle(.link)
                Text(axis).font(.headline)
                Spacer()
                Button("清除"){apply{q in for v in selected {q.toggle(axis,v)}}}.buttonStyle(.link).disabled(selected.isEmpty)
            }
            TextField("搜索"+axis,text:$find).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(spacing:0){
                    if keys.isEmpty {Text("暂无匹配标签").foregroundStyle(.secondary).padding()}
                    ForEach(keys,id:\.self){v in
                        Button{apply{$0.toggle(axis,v)}}label:{
                            HStack {
                                Image(systemName:selected.contains(v) ? "checkmark.square.fill":"square")
                                    .foregroundStyle(selected.contains(v) ? Color.accentColor:Color.secondary)
                                Text(v).lineLimit(1);Spacer()
                                Text(String(counts[v] ?? 0)).foregroundStyle(.secondary)
                            }.frame(height:28).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(v+" · 全库数量").contextMenu{
                            FavoriteTagAction(model:model,key:NavKey.tag(axis,v),menu:true)
                        }
                    }
                }
            }.frame(height:218)
            HStack{
                Text("右侧为全库数量").foregroundStyle(.secondary).font(.caption)
                Spacer()
                Button("完成"){axis=""}.buttonStyle(.borderedProminent)
            }
        }
    }
    var body:some View{
        VStack{if axis.isEmpty {overview}else{values}}.padding(16).frame(width:318)
    }
}

private struct DisplayPanel:View {
    @ObservedObject var model:Model
    @ObservedObject var state:BoardState
    let r:Relations
    let mode:ResultMode
    private var order:Binding<Int>{
        Binding(get:{mode == .columns ? model.order:state.options.order},set:{value in
            if mode == .columns {model.order=value;model.rebuild()} else {
                state.options.order=value
                if mode == .list {r.objectWillChange.send()}
            }
        })
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            HStack{
                Label("显示",systemImage:"slider.horizontal.3").font(.headline)
                Spacer()
                Button("重置"){
                    if mode == .columns {order.wrappedValue=0;model.foldAll(false)}
                    else {
                        order.wrappedValue=3
                        if mode == .graph {state.options.axis="智能分组";state.display(0)}
                    }
                }.buttonStyle(.link)
            }
            Divider()
            if mode == .graph {
                HStack {
                    Text("分组方式");Spacer()
                    Picker("分组方式",selection:Binding(get:{state.options.axis},set:{state.options.axis=$0;state.options.exceptions=[:]})){
                        ForEach(["智能分组","原始目录","品牌","项目","品类","渠道","材料类型","主题","年度","部门","格式"],id:\.self){axis in
                            Text(axis).tag(axis)
                        }
                    }.labelsHidden().fixedSize()
                }
            }
            HStack{
                Text(mode == .list ? "排序":"组内排序");Spacer()
                Picker("排序",selection:order){
                    Text("智能推荐").tag(3);Text("最近修改").tag(1);Text("文件大小").tag(2);Text("文件名称").tag(0)
                }.labelsHidden().fixedSize()
            }
            if mode == .graph {
                Divider()
                Text("展开方式")
                Picker("展开方式",selection:Binding(get:{state.options.display},set:{state.display($0)})){
                    Text("智能展开").tag(0);Text("全部展开").tag(1);Text("精简").tag(2)
                }.labelsHidden().pickerStyle(.segmented)
            }else if mode == .columns && !model.groups.isEmpty {
                let folded=model.groups.contains{model.collapsedGroups.contains($0.id)}
                Button(folded ? "全部展开":"全部收起"){model.foldAll(!folded)}
            }
        }.padding(16).frame(width:284)
    }
}

struct FilterButton:View {
    @ObservedObject var r:Relations
    let model:Model
    var columns=false
    @VState private var filtering=false
    var body:some View {
        let count=r.rule.chips.count
        Button{filtering.toggle()}label:{
            Label(count==0 ? "筛选":"筛选 \(count)",systemImage:"line.3.horizontal.decrease.circle")
                .foregroundStyle(count==0 ? Color.primary:Color.accentColor)
        }.popover(isPresented:$filtering){FilterPanel(r:r,model:model,columns:columns,presented:$filtering)}
    }
}

struct ResultTools:View {
    @ObservedObject var r:Relations
    @ObservedObject var model:Model
    let mode:ResultMode
    @VState private var showing=false
    var body:some View {
        HStack(spacing:8){
            if r.undoNotes != nil {
                Button{if let n=r.undoNotes{r.commit(n)}}label:{Image(systemName:"arrow.uturn.backward.circle")}.help("撤销调整")
            }
            FilterButton(r:r,model:model,columns:mode == .columns)
            Button{showing.toggle()}label:{Label("显示",systemImage:"slider.horizontal.3")}
                .popover(isPresented:$showing){DisplayPanel(model:model,state:r.board,r:r,mode:mode)}
            Divider().frame(height:16)
            BatchToggle(model:model)
        }.fixedSize()
    }
}
