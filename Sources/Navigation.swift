import SwiftUI

// Virtual IDs are never passed to Finder. Sub-selections are real directory keys.
enum NavKey {
    static let everywhere="@全库"
    static let favorites="@收藏", recent="@最近"
    static let defaultsKey="LibraryFocus82"
    static func tag(_ axis:String,_ label:String)->String {"@"+axis+":"+label}
    static func axis(_ id:String)->String {String(id.dropFirst().prefix{$0 != ":"})}
    static func title(_ id:String)->String {
        if id==everywhere{return "全部资料"}
        if id==favorites{return "我的收藏"}
        if id==recent{return "最近使用"}
        if id.hasPrefix("@"),let i=id.firstIndex(of:":"){return String(id[id.index(after:i)...])}
        return display((id as NSString).lastPathComponent)
    }
    static var initial:[String] {
        if !testing,let keys=UserDefaults.standard.stringArray(forKey:defaultsKey){return keys}
        return []
    }
}

struct TopicIndex {
    var paths=[String:Set<String>]()
    var ranked=[String]()
    var reasons=[String:String]()
    var ready=false
    init(){}
    init(_ docs:[Clip],_ shelf:Shelf){
        ready=true
        let recent=Set(shelf.recent.prefix(15).map(\.path))
        var scores=[String:Int]()
        var evidence=[String:Set<String>]()
        for doc in docs {
            for edge in doc.business where ["主题","品类","渠道","项目","品牌","部门"].contains(edge.axis) {
                let key=NavKey.tag(edge.axis,edge.value)
                paths[key,default:[]].insert(doc.e.path)
                guard ["主题","品类","渠道","项目"].contains(edge.axis),
                      !doc.values("材料类型").contains("索引") else{continue}
                let distinct=doc.raw.hash ?? doc.id
                if evidence[key,default:[]].insert(distinct).inserted {
                    scores[key,default:0]+=1
                    if recent.contains(doc.e.path){scores[key,default:0]+=8}
                }
            }
        }
        // Balance broad and narrow facets. Near-identical sets get one shortcut.
        var seen=[Set<String>]()
        let keys=scores.keys.filter{(evidence[$0]?.count ?? 0)>=2}.sorted{lhs,rhs in
            let a=scores[lhs]!, b=scores[rhs]!
            return a==b ? lhs<rhs:a>b
        }
        for key in keys {
            guard let files=evidence[key],!seen.contains(where:{prior in
                prior.intersection(files).count*5 >= max(prior.count,files.count)*4
            }) else{continue}
            ranked.append(key);seen.append(files)
        }
    }
}

extension Model {
    var virtual:Bool {branch.hasPrefix("@")}
    var discovery:[String] {topics.ranked.filter{!focus.contains($0)}}
    var selectedSidebar:String {
        return focus.contains(branch) && !virtual ? "pin:"+branch:branch
    }
    var activeFolder:String? {
        if searchActive{return nil}
        if !virtual{return sub}
        return useSmart || sub==branch ? nil:sub
    }
    var anchorFolder:String? {
        if !virtual{return branch}
        let label=NavKey.title(branch)
        if NavKey.axis(branch)=="品牌" {
            let path=roots[0]+"/10_项目/"+label
            return catalog.folders[path]?.path
        }
        return nil
    }
    var categoryEntries:[Entry] {
        if searchActive {return scopes.keys.sorted().compactMap{catalog.folders[$0]}}
        if useSmart {return []}
        if virtual {return categoryCounts.keys.compactMap{catalog.folders[$0]}.sorted{$0.path.localizedStandardCompare($1.path) == .orderedAscending}}
        return catalog.children[branch] ?? []
    }
    func categoryName(_ dir:Entry)->String {
        if !virtual || searchActive{return display(dir.name)}
        if dir.path==roots[0]{return "资料库直属文件"}
        if dir.path==anchorFolder{return "目录直属文件"}
        if dir.parent==anchorFolder{return display(dir.name)}
        if dir.isExternal{return dir.path.replacingOccurrences(of:"/",with:" › ")}
        let parts=dir.path.split(separator:"/").dropFirst().map{display(String($0))}
        return parts.isEmpty ? display(dir.name):parts.joined(separator:" › ")
    }
    func setPinned(_ key:String,_ value:Bool) {
        guard value != focus.contains(key) else{return}
        if !value,let r=searchEngine,r.notes.pins.contains(where:{$0.focusKey==key}) {
            var n=r.notes
            n.pinnedTopics=n.pins.filter{$0.focusKey != key}
            r.commit(n)
        }
        if key.hasPrefix("@搭配:"){learning.pinRule(key,value)}
        if value {focus.append(key);learning.refresh()}
        else {
            focus.removeAll{$0==key}
            learning.refresh()
            if branch==key && virtual && !discovery.contains(key){choose(roots[0])}
        }
    }
    func updateTopics(_ docs:[Clip]){
        var next=TopicIndex(docs,shelf)
        let memory=learning.state
        let hidden=Set(memory.hidden.map(NavKey.title))
        var ordered=[String]()
        for group in memory.results where focus.contains(group.key) || (memory.enabled && !hidden.contains(NavKey.title(group.key))) {
            let matches=docs.filter{d in
                group.members[d.id]==d.raw.stamp && !(learning.relation?.notes.minus[d.id] ?? []).contains(NavKey.axis(group.key)+" · "+NavKey.title(group.key))
            }
            guard matches.count>=2 || focus.contains(group.key) else{continue}
            next.paths[group.key,default:[]].formUnion(matches.map(\.e.path))
            next.reasons[group.key]=group.reason
            ordered.append(group.key)
        }
        let labels=Set(ordered.map(NavKey.title)).union(hidden)
        let fallback=next.ranked.filter{!labels.contains(NavKey.title($0))}
        next.ranked=memory.enabled && memory.completed != nil ? ordered:ordered+fallback
        for key in focus where key.hasPrefix("@文件:"){
            if let file=catalog.identities[NavKey.title(key)] {next.paths[key]=[file.path]}
        }
        learning.combine(docs,&next,focus)
        updateInsights(docs,next)
        learning.reflection.state.active.order(&next,focus,learning.state.hidden)
        topics=next
        if virtual && !searchActive {rebuild()}
    }
    func chooseMenu(_ key:String){
        learning.visit(key)
        choose(key)
        if key.hasPrefix("@") && !key.hasPrefix("@来源:") && ![NavKey.favorites,NavKey.recent,NavKey.everywhere].contains(key) && !focus.contains(key) {
            if !discovery.prefix(4).contains(key) {moreTopics=true}
        }
    }
    func virtualItems()->[Entry] {
        let all:[Entry]
        if branch==NavKey.everywhere {
            all=catalog.items.filter{$0.path.hasPrefix(roots[0]+"/") || $0.isExternal}
        } else if branch.hasPrefix("@来源:"){
            all=catalog.items.filter{$0.origin?.key==branch}
        } else if branch==NavKey.favorites || branch==NavKey.recent {
            let saved=branch==NavKey.favorites ? shelf.stars:shelf.recent
            all=saved.compactMap{catalog.lookup[$0.path]}
        } else if branch.hasPrefix("@文件:"){
            all=catalog.identities[NavKey.title(branch)].map{[$0]} ?? []
        } else {
            let paths=topics.paths[branch] ?? []
            let base=anchorFolder.map{$0+"/"}
            // Preserve files inside the brand folder, including unindexed formats.
            // Elsewhere, only accept confirmed memberships, never loose mentions.
            all=catalog.items.filter{e in
                if let base,e.path.hasPrefix(base){
                    let edge=Edge(NavKey.axis(branch),NavKey.title(branch),"")
                    return learning.relation?.notes.minus[e.identity]?.contains(edge.id) != true
                }
                return paths.contains(e.path)
            }
        }
        let anchor=anchorFolder
        let smartCategory=smart && !branch.hasPrefix("@来源:") && !branch.hasPrefix("@文件:")
        func category(_ file:Entry)->String {
            if smartCategory {
                let name=insights.labels[file.path] ?? (file.type=="alias" ? "替身与入口":"未索引")
                return NavKey.tag("分类",name)
            }
            if file.isExternal {
                let pieces=file.parent.split(separator:"/")
                return pieces.prefix(branch.hasPrefix("@来源:") ? 2:1).joined(separator:"/")
            }
            if branch==NavKey.everywhere{return file.parent.split(separator:"/").prefix(2).joined(separator:"/")}
            if let anchor {
                if file.parent==anchor{return anchor}
                if file.parent.hasPrefix(anchor+"/"){
                    let name=file.parent.dropFirst(anchor.count+1).prefix{$0 != "/"}
                    return anchor+"/"+name
                }
            }
            let parts=file.parent.split(separator:"/")
            let depth=parts.count>1 && ["10_项目","20_经营与职责","30_知识与学习"].contains(parts[1]) ? 3:2
            return parts.prefix(depth).joined(separator:"/")
        }
        categoryCounts=[:]
        for e in all {categoryCounts[category(e),default:0]+=1}
        if (topics.ready || (!smartCategory && sub.hasPrefix("@分类:"))) && sub != branch && categoryCounts[sub]==nil {location.sub=branch}
        return sub==branch ? all:all.filter{category($0)==sub}
    }
    func toggleGroup(_ id:String){
        if !collapsedGroups.insert(id).inserted{collapsedGroups.remove(id)}
    }
    func foldAll(_ fold:Bool){
        collapsedGroups=fold ? Set(groups.map(\.id)):[]
    }
}

extension PinnedTopic {
    var focusKey:String? {axis.map{NavKey.tag($0,name)}}
}

struct Sidebar:View {
    @ObservedObject var model:Model
    @ObservedObject var relation:Relations
    @VState private var sourceOpen=false
    @VState private var libraryOpen=false
    @VState private var engineeringOpen=false
    private let colors:[Color]=[.orange,.green,.blue,.purple,.indigo,.pink,.teal]
    private var r:Relations {relation}
    @VState private var expanded=Set<String>()
    private var extraPins:[PinnedTopic] {
        r.notes.pins.filter{topic in
            guard let key=topic.focusKey else{return true}
            return !model.focus.contains(key)
        }
    }
    @VState private var addingTopic = false
    @VState private var topicDraft = ""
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
                    let key=NavKey.tag(a,v)
                    if model.focus.contains(key) {
                        Button("取消核心关注"){model.setPinned(key,false)}
                    } else if let topic=r.notes.pins.first(where:{$0.name==v && $0.axis==a}) {
                        Button("取消固定"){unpin(topic)}
                    } else { Button("固定到核心关注"){pin(v,axis:a)} }
                }
            }
        }label:{Label(a,systemImage:icon).font(.headline).frame(height:28)}.padding(.horizontal,6)
    }
    private var focusMenu:some View {
        Menu {
            Button("固定关键词…"){topicDraft=r.rule.query;addingTopic=true}
            Divider()
            ForEach(["品牌","项目","主题","品类","渠道","部门"],id:\.self){axis in
                let keys=model.topics.paths.keys.filter{NavKey.axis($0)==axis}.sorted()
                if !keys.isEmpty {
                    Menu(axis){
                        ForEach(keys,id:\.self){key in pinChoice(key)}
                    }
                }
            }
            Menu("工程"){ForEach(model.catalog.children[roots[1]] ?? []){entry in pinChoice(entry.path)}}
        } label:{Image(systemName:"plus").frame(width:18,height:18)}
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("添加或取消核心关注")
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

    }
    func pinChoice(_ key:String)->some View {
        let on=model.focus.contains(key)
        return Button{model.setPinned(key,!on)}label:{
            if on {Label(NavKey.title(key),systemImage:"checkmark")} else {Text(NavKey.title(key))}
        }
    }
    func shortcut(_ key:String,_ icon:String,_ color:Color?=nil)->some View {
        Label {
            Text(model.itemTitle(key)).lineLimit(1)
        } icon:{
            if let color {Circle().fill(color).frame(width:9,height:9)}
            else {Image(systemName:icon)}
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,3).tag(key.hasPrefix("@") ? key:"pin:"+key)
        .contextMenu {
            let pinned=model.focus.contains(key)
            Button(pinned ? "取消核心关注":"固定到核心关注"){model.setPinned(key,!pinned)}
            if !pinned {Button("不再推荐"){model.learning.mute(key,true)}}
            if let dir=model.catalog.folders[key] {Button("在访达中打开"){model.act(dir)}}
        }
        .libraryDrop(model,key.hasPrefix("@") && !key.hasPrefix("@文件:") ? .tag(key):nil)
        .help(model.topics.reasons[key] ?? model.itemTitle(key)+(key.hasPrefix("@") ? " · "+NavKey.axis(key):" · "+key))
    }
    @ViewBuilder func directory(_ i:Int,_ open:Binding<Bool>)->some View {
        let key=roots[i]
        DisclosureGroup(isExpanded:open) {
            if i==1 {Label("全部工程",systemImage:"square.grid.2x2").badge(model.catalog.counts[key] ?? 0).tag(key)}
            ForEach(model.catalog.children[key] ?? []){entry in
                Label(display(entry.name),systemImage:symbols[entry.name] ?? "folder")
                    .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,2).badge(model.catalog.counts[entry.path] ?? 0).tag(entry.path)
                    .libraryDrop(model,LibraryDisk.allowed(entry.path) ? .folder(entry):nil)
                    .contextMenu{FolderActions(model:model,dir:entry);SaveMenu(model:model,entry:entry);Button("在访达中打开"){model.act(entry)}}
            }
        } label:{
            Button{
                open.wrappedValue=true;model.choose(key)
            } label:{
                Label(i==0 ? "原始资料目录":"工程库",systemImage:i==0 ? "folder":"shippingbox")
                    .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle()).padding(.vertical,3)
            }.buttonStyle(.plain)
            .libraryDrop(model,i==0 ? model.catalog.folders[key].map(LibraryDrop.folder):nil)
            .help("查看全部，点左侧箭头展开分类")
        }
    }
    func revealBranch(){
        if model.branch.hasPrefix("@来源:"){sourceOpen=true}
        if model.virtual && !model.focus.contains(model.branch) && !model.discovery.prefix(4).contains(model.branch) && model.discovery.contains(model.branch) {model.moreTopics=true}
        if !model.focus.contains(model.branch) && model.branch.hasPrefix(roots[0]+"/"){libraryOpen=true}
        if !model.focus.contains(model.branch) && model.branch.hasPrefix(roots[1]){engineeringOpen=true}
    }
    private func pinID(_ topic:PinnedTopic)->String {"topic:"+(topic.axis ?? "")+":"+topic.name}
    private var selection:String {
        if (!r.rule.home || r.navigationPaths != nil),let key=r.notes.saved.keys.sorted().first(where:{r.notes.saved[$0]==r.savedRule}){return "saved:"+key}
        if !model.virtual && !r.rule.query.isEmpty {return ""}
        if model.branch==model.allKey {
            if let topic=extraPins.first(where:{$0.rule==r.rule}){return pinID(topic)}
            if r.rule.scope != "全部资料" {return "scope:"+r.rule.scope}
            if !r.rule.home || !r.rule.chosen.isEmpty || model.sub != model.branch {return ""}
        }
        return model.selectedSidebar
    }
    private func activate(_ key:String){
        if let topic=extraPins.first(where:{pinID($0)==key}){r.restoreFilter(topic.rule)}
        else if key.hasPrefix("scope:"){r.restoreFilter(RuleSet(scope:String(key.dropFirst(6))))}
        else if key.hasPrefix("saved:"),let rule=r.notes.saved[String(key.dropFirst(6))]{r.restoreFilter(rule)}
        else {model.chooseMenu(key.hasPrefix("pin:") ? String(key.dropFirst(4)):key)}
    }
    var body:some View {
        let list=model.discovery
        let displayed=selection
        VStack(spacing:0){
            List(selection:Binding<String?>(get:{displayed},set:{key in
                guard let key,key != displayed else{return}
                DispatchQueue.main.async{
                    guard selection==displayed else{return}
                    activate(key)
                }
            })) {
                Section {
                    Label("全部资料",systemImage:"square.grid.2x2").badge(model.catalog.allCount).padding(.vertical,3).tag(model.allKey)
                        .libraryDrop(model,model.catalog.folders[inbox].map(LibraryDrop.folder))
                        .help("拖入此处存入 00_存入，库外文件会复制导入")
                    Label("我的收藏",systemImage:"star").padding(.vertical,3).tag(NavKey.favorites).libraryDrop(model,.star)
                    Label("最近使用",systemImage:"clock").padding(.vertical,3).tag(NavKey.recent)
                }
                Section {
                    ForEach(model.focus,id:\.self){key in
                        shortcut(key,"pin",colors[(model.focus.firstIndex(of:key) ?? 0)%colors.count])
                    }
                    ForEach(extraPins,id:\.self){topic in
                        Label(topic.name,systemImage:"pin.fill").lineLimit(1)
                            .tag(pinID(topic)).help(topic.axis ?? "本机关键词搜索")
                            .contextMenu{Button("取消固定"){unpin(topic)}}
                    }
                } header:{HStack{Text("核心关注");Spacer();focusMenu}.libraryDrop(model,.pin).help("拖到标题可固定单份文件，拖到标签只增加关联")}
                Section {
                    ForEach(Array(list.prefix(model.moreTopics ? list.count:4)),id:\.self){key in
                        shortcut(key,["品类":"shippingbox","渠道":"antenna.radiowaves.left.and.right","项目":"square.stack.3d.up"][NavKey.axis(key)] ?? (["AI":"sparkles","种草":"leaf","增长":"chart.line.uptrend.xyaxis","经营":"chart.bar","管理":"person.2","营销":"megaphone","投放":"paperplane","认知":"lightbulb","学习":"book"][NavKey.title(key)] ?? "point.3.connected.trianglepath.dotted"))
                    }
                    if list.count>4 {
                        Button(model.moreTopics ? "收起":"查看更多 ›"){model.moreTopics.toggle()}.buttonStyle(.link)
                    } else if list.isEmpty {
                        Text(model.topics.ready ? "暂无相近主题":"正在读取索引…").font(.caption).foregroundStyle(.secondary)
                    }
                } header:{Label("智能发现",systemImage:"sparkles").help("结合资料内容、模型主题和使用偏好推荐。悬停查看依据，右键固定或隐藏。")}
                Section {
                    ForEach(r.notes.saved.keys.sorted(),id:\.self){key in
                        Label(key,systemImage:"folder.badge.gearshape").lineLimit(1).tag("saved:"+key)
                            .contextMenu{Button("移除已保存的筛选"){var n=r.notes;n.saved[key]=nil;r.commit(n)}}
                    }
                } header:{
                    HStack{
                        Text("已保存的筛选");Spacer()
                        Button{r.pane = .save}label:{Image(systemName:"plus").frame(width:18,height:18)}
                            .buttonStyle(.plain).disabled(r.rule.scope=="已选资料" || (r.rule.home && r.navigationPaths==nil))
                            .help("保存当前范围和搜索条件").accessibilityLabel("保存当前筛选")
                    }
                }
                Section("筛选"){
                    DisclosureGroup("标签筛选"){
                        ForEach(Array(axes.enumerated()),id:\.offset){i,a in
                            if let counts=r.facets[a],!counts.isEmpty {facet(a,icons[i],counts)}
                        }
                    }
                    Label("最近加入",systemImage:"tray.and.arrow.down").tag("scope:最近加入")
                    Label("待核对",systemImage:"questionmark.circle").tag("scope:待核对")
                    Label("智能分析",systemImage:"sparkles").tag("scope:智能分析")
                    if !r.marked.isEmpty {Label("已选资料",systemImage:"checkmark.circle").badge(r.marked.count).tag("scope:已选资料")}
                }
                Section("其他"){
                    Button{relation.pane = .cleanup}label:{Label("清理建议",systemImage:"doc.on.doc")}.buttonStyle(.plain)
                    Button{relation.pane = .coverage}label:{Label("收录范围",systemImage:"list.bullet.rectangle")}.buttonStyle(.plain)
                    if model.unified {
                        DisclosureGroup(isExpanded:$sourceOpen) {
                            ForEach(Origin.allCases.filter{model.sources.enabled($0)}){source in
                                Label(source.rawValue,systemImage:source.icon).badge(model.catalog.source.details[source]?.count ?? 0).tag(source.key)
                            }
                            Button("管理来源…"){relation.openSources()}.buttonStyle(.link)
                        } label:{Label("外部来源",systemImage:"externaldrive")}
                    }
                    directory(0,$libraryOpen)
                    directory(1,$engineeringOpen)
                }
            }.listStyle(.sidebar)
            .environment(\.defaultMinListRowHeight,29)
            .onAppear{revealBranch()}.onChange(of:model.branch){_,_ in revealBranch()}
            Divider()
            Button{relation.pane = .settings}label:{
                Label("设置",systemImage:"gearshape").frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal,20).frame(height:40)
        }.sheet(item:$relation.pane){kind in Sheet(r:relation,model:model,kind:kind)}
    }
}

extension Model {
    var emptyHint:String {
        if let source=Origin.allCases.first(where:{$0.key==branch}){
            if let issue=catalog.source.details[source]?.issue,!issue.isEmpty{return issue+"。请在设置 → 资料来源中选择目录。"}
            if source.attachment{return "可在设置 → 资料来源中选择本地接收文件夹。"}
            return "没有符合条件的本地文件。带下载来源标记的附件可在微信或飞书来源下查看。"
        }
        if branch==NavKey.favorites{return "点击文件旁的星标，或右键收藏文件夹。"}
        if branch==NavKey.recent{return "这里会显示最近在MindMyFiles中打开的项目。"}
        if virtual{return topics.ready ? "当前标签没有关联文件，仍可从全部资料浏览。":"正在读取本地索引…"}
        return "可在访达中查看完整目录"
    }
}
