import SwiftUI

// Virtual IDs are never passed to Finder. Sub-selections are real directory keys.
enum NavKey {
    static let updates="@更新"
    static let everywhere="@全库"
    static let favorites="@收藏", recent="@最近"
    static let defaultsKey="LibraryFocus82"
    static func tag(_ axis:String,_ label:String)->String {"@"+axis+":"+label}
    static func axis(_ id:String)->String {String(id.dropFirst().prefix{$0 != ":"})}
    static func title(_ id:String)->String {
        if id==everywhere{return "全部资料"}
        if id==favorites{return "我的收藏"}
        if id==updates{return "最近更新"}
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
        if value {focus.append(key);shelf.dateLink("focus:"+key);learning.refresh()}
        else {
            focus.removeAll{$0==key}
            shelf.linkDates?["focus:"+key]=nil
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
        if key.hasPrefix("@") && !key.hasPrefix("@来源:") && ![NavKey.favorites,NavKey.recent,NavKey.updates,NavKey.everywhere].contains(key) && !focus.contains(key) {
            if !discovery.prefix(4).contains(key) {moreTopics=true}
        }
    }
    func virtualItems()->[Entry] {
        let all:[Entry]
        if branch==NavKey.updates {
            categoryCounts=[:]
            return catalog.updates.map(\.file)
        }
        if branch==NavKey.everywhere {
            all=catalog.items.filter{$0.path.hasPrefix(roots[0]+"/") || $0.isExternal}
        } else if branch.hasPrefix("@来源:"){
            all=catalog.items.filter{$0.origin?.key==branch}
        } else if branch==NavKey.favorites || branch==NavKey.recent {
            let saved=branch==NavKey.favorites ? shelf.stars:shelf.recent
            // Folder shortcuts live above the file results, never in a file batch.
            all=saved.compactMap{catalog.lookup[$0.path]}.filter{branch != NavKey.favorites || $0.type != "dir"}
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

// Only actual scrolling reveals the indicator. Hover and layout changes must not keep it alive.
struct TransientScrollIndicator: ViewModifier {
    @Environment(\.displayScale) private var scale
    @VState private var position: ScrollGeometry? = nil
    @VState private var visible = false

    func body(content: Content) -> some View {
        content
            .scrollIndicators(.never, axes: .vertical)
            .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { old, new in
                position = new
                if old.containerSize != new.containerSize || old.containerSize.height <= 0 {
                    visible = false
                } else if old.contentOffset.y != new.contentOffset.y {
                    visible = true
                }
            }
            .overlay(alignment: .topTrailing) {
                if let g = position {
                    let height = g.containerSize.height
                    let total = g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom
                    if total > height && height > 8 {
                        let track = height - 8
                        let length = min(track, max(24, track * height / total))
                        let progress = min(1, max(0, (g.contentOffset.y + g.contentInsets.top) / (total - height)))
                        Capsule()
                            .fill(Color.gray.opacity(0.48))
                            .frame(width: 3 / scale, height: length)
                            .padding(.trailing, 4)
                            .offset(y: 4 + (track - length) * progress)
                            .opacity(visible ? 1 : 0)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .task(id: g.contentOffset.y) {
                                do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
                                withAnimation(.easeOut(duration: 0.22)) { visible = false }
                            }
                    }
                }
            }
    }
}

private struct SidebarFavorite:View {
    let model:Model
    let row:Favorite
    let limit:Int
    let indent:CGFloat
    @VState private var hover=false
    var body:some View {
        HStack(spacing:8){
            FavoriteIcon(row:row).frame(width:18)
            Text(row.title).lineLimit(1).truncationMode(.middle)
            Spacer(minLength:0)
            if row.pinned {Image(systemName:"pin.fill").font(.caption2).foregroundStyle(.secondary)}
            FavoriteDrag(model:model,row:row,limit:limit,height:28).frame(width:16,height:20)
                .opacity(hover ? 1:0)
        }.padding(.leading,indent).frame(height:20).contentShape(Rectangle()).onHover{hover=$0}
    }
}

struct FavoriteTagAction:View {
    let model:Model
    let key:String
    let menu:Bool
    var body:some View {
        let existing=model.favorites.first{row in
            if row.tagKey==key {return true}
            if case .rule(let rule)=row.target {
                return rule==RuleSet(filters:[NavKey.axis(key):[NavKey.title(key)]])
            }
            return false
        }
        return Button{
            if let existing {model.removeFavorite(existing)}
            else {model.setPinned(key,true)}
        }label:{
            if menu {Text(existing==nil ? "加入收藏":"取消收藏")}
            else if existing != nil {Label(NavKey.title(key),systemImage:"checkmark")}
            else {Text(NavKey.title(key))}
        }
    }
}

struct Sidebar:View {
    @ObservedObject var model:Model
    @ObservedObject var relation:Relations
    @VState private var sourceOpen=false
    @VState private var libraryOpen=false
    @VState private var engineeringOpen=false
    private var r:Relations {relation}
    @VState private var narrow=false
    @VState private var addingTopic=false
    @VState private var topicDraft=""
    @VState private var showAll=false
    private var draft:RuleSet {RuleSet(query:squash(topicDraft))}
    private var canPin:Bool {
        !draft.query.isEmpty && !model.favorites.contains{$0.id==draft.favoriteID}
    }
    private func addKeyword(){
        guard canPin else{return}
        model.toggleTopic(draft)
        addingTopic=false
    }
    private var focusMenu:some View {
        Menu {
            if !r.rule.query.isEmpty && r.rule.scope != "已选资料" {
                let saved=model.favorites.contains{$0.id==r.savedRule.favoriteID}
                Button(saved ? "取消收藏当前搜索":"收藏当前搜索"){model.toggleTopic(r.savedRule)}
            }
            Button("添加搜索主题…"){topicDraft=r.rule.query;addingTopic=true}
            Button("添加文件夹…"){model.pickFavoriteFolder()}
            Button("收藏当前筛选…"){r.pane = .save}
                .disabled(!r.canSaveFilter)
            if let file=model.singleEntry?() {
                Button(model.shelf.contains(file.path) ? "取消收藏选中项":"收藏选中项"){model.mark(file)}
            }
            Divider()
            ForEach(["品牌","项目","主题","品类","渠道","部门"],id:\.self){axis in
                let keys=model.topics.paths.keys.filter{NavKey.axis($0)==axis}.sorted()
                if !keys.isEmpty {
                    Menu(axis){
                        ForEach(keys,id:\.self){key in pinChoice(key)}
                    }
                }
            }
            Menu("工程"){ForEach(model.catalog.children[roots[1]] ?? []){entry in
                Button{model.mark(entry)}label:{
                    if model.shelf.contains(entry.path){Label(display(entry.name),systemImage:"checkmark")}
                    else{Text(display(entry.name))}
                }
            }}
        } label:{Image(systemName:"plus").frame(width:18,height:18)}
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("添加到我的收藏").accessibilityLabel("添加到我的收藏")
                .popover(isPresented:$addingTopic,arrowEdge:.trailing) {
                    VStack(alignment:.leading,spacing:10) {
                        Text("收藏搜索主题").font(.headline)
                        TextField("输入常用关键词",text:$topicDraft).textFieldStyle(.roundedBorder)
                            .onSubmit {addKeyword()}
                        Text("点击收藏的主题即可查看最新搜索结果。")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        HStack {
                            Spacer()
                            Button("取消"){addingTopic=false}.keyboardShortcut(.cancelAction)
                            Button("收藏"){addKeyword()}.disabled(!canPin).keyboardShortcut(.defaultAction)
                        }
                    }.frame(width:242).padding(14)
                }

    }
    func pinChoice(_ key:String,menu:Bool=false)->some View {
        FavoriteTagAction(model:model,key:key,menu:menu)
    }

    func shortcut(_ key:String,_ icon:String)->some View {
        line(model.itemTitle(key),icon).tag(key.hasPrefix("@") ? key:"pin:"+key)
        .contextMenu {
            let pinned=model.focus.contains(key)
            pinChoice(key,menu:true)
            if !pinned {Button("不再推荐"){model.learning.mute(key,true)}}
            if let dir=model.catalog.folders[key] {Button("在访达中打开"){model.act(dir)}}
        }
        .libraryDrop(model,key.hasPrefix("@") && !key.hasPrefix("@文件:") ? .tag(key):nil)
        .help(model.topics.reasons[key] ?? model.itemTitle(key)+(key.hasPrefix("@") ? " · "+NavKey.axis(key):" · "+key))
    }
    private var indent:CGFloat {narrow ? 13:20}
    private func line(_ title:String,_ icon:String,top:Bool=false)->some View {
        HStack(spacing:8) {
            Image(systemName:icon).font(.system(size:top ? 15:13,weight:.medium))
                .foregroundStyle(top ? Color.accentColor:Color.secondary).frame(width:18)
            Text(title).font(.system(size:13,weight:top ? .semibold:.regular)).lineLimit(1)
            Spacer(minLength:0)
        }.padding(.leading,top ? 0:indent).frame(height:top ? 24:20).contentShape(Rectangle())
    }
    private func expand(_ open:Binding<Bool>,_ name:String)->some View {
        Button{open.wrappedValue.toggle()}label:{
            Image(systemName:open.wrappedValue ? "chevron.down":"chevron.right")
                .font(.system(size:10,weight:.semibold)).foregroundStyle(.secondary)
                .frame(width:18,height:24).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel((open.wrappedValue ? "收起":"展开")+name)
    }
    @ViewBuilder func directory(_ i:Int,_ open:Binding<Bool>)->some View {
        let key=roots[i]
        let title=i==0 ? "原始资料目录":"工程库"
        HStack(spacing:0){
            Button{open.wrappedValue=true;model.choose(key)}label:{line(title,i==0 ? "folder":"shippingbox")}
                .buttonStyle(.plain).help("查看全部，点右侧箭头展开分类")
            expand(open,title)
        }.libraryDrop(model,i==0 ? model.catalog.folders[key].map(LibraryDrop.folder):nil)
        if open.wrappedValue {
            if i==1 {line("全部工程","square.grid.2x2").padding(.leading,12).badge(model.catalog.counts[key] ?? 0).tag(key)}
            ForEach(model.catalog.children[key] ?? []){entry in
                line(display(entry.name),symbols[entry.name] ?? "folder").padding(.leading,12)
                    .badge(model.catalog.counts[entry.path] ?? 0).tag(entry.path)
                    .libraryDrop(model,LibraryDisk.allowed(entry.path) ? .folder(entry):nil)
                    .contextMenu{FolderActions(model:model,dir:entry);SaveMenu(model:model,entry:entry);Button("在访达中打开"){model.act(entry)}}
            }
        }
    }
    func revealBranch(){
        if model.branch.hasPrefix("@来源:"){sourceOpen=true}
        if model.virtual && !model.focus.contains(model.branch) && !model.discovery.prefix(4).contains(model.branch) && model.discovery.contains(model.branch) {model.moreTopics=true}
        if !model.focus.contains(model.branch) && model.branch.hasPrefix(roots[0]+"/"){libraryOpen=true}
        if !model.focus.contains(model.branch) && model.branch.hasPrefix(roots[1]){engineeringOpen=true}
    }
    private func selection(_ rows:[Favorite])->String {
        if !r.rule.home || r.navigationPaths != nil || r.rule.reachLimit != nil {
            let id=r.savedRule.favoriteID
            if rows.contains(where:{$0.id==id}) {return id}
        }
        if model.branch==NavKey.favorites && !model.inFavoriteLibrary {return ""}
        if !model.virtual && !r.rule.query.isEmpty {return ""}
        if model.branch==model.allKey {
            if r.rule.scope=="已选资料" {return "scope:"+r.rule.scope}
            if !r.rule.home || !r.rule.chosen.isEmpty || r.rule.reachLimit != nil || model.sub != model.branch {return ""}
        }
        if let match=rows.first(where:{row in
            switch row.target {
            case .focus(let key):return model.branch==key
            case .item(let item,_):return row.folder && model.activeFolder==item.path
            case .rule:return false
            }
        }) {return match.id}
        return model.selectedSidebar
    }
    private func activate(_ key:String){
        if let row=model.sidebarFavorites.first(where:{$0.id==key}) {model.openFavorite(row)}
        else if ["rule:","focus:","item:"].contains(where:key.hasPrefix){return}
        else if key.hasPrefix("scope:"){r.restoreFilter(RuleSet(scope:String(key.dropFirst(6))))}
        else {model.chooseMenu(key)}
    }
    @ViewBuilder private func favoriteSection(_ rows:[Favorite])->some View {
        let visible=Array(rows.prefix(showAll ? rows.count:8))
        HStack(spacing:0){
            line("我的收藏","star",top:true)
                .simultaneousGesture(TapGesture().onEnded {
                    if model.inFavoriteLibrary {model.resetFavorites()}
                })
            focusMenu
        }.padding(.top,7).tag(NavKey.favorites)
         .libraryDrop(model,.star).help("点击查看全部收藏，拖入文件即可收藏")
        ForEach(visible){row in
            SidebarFavorite(model:model,row:row,limit:visible.count,indent:indent)
                .tag(row.id).help(row.subtitle).contextMenu{FavoriteMenu(model:model,row:row)}
                .libraryDrop(model,row.tagKey.map(LibraryDrop.tag))
        }.onMove{model.moveFavorites($0,to:$1,in:visible)}
        if rows.count>8 {
            Button(showAll ? "收起":"查看全部 \(rows.count) 项 ›"){showAll.toggle()}.buttonStyle(.link).padding(.leading,indent+26)
        } else if rows.isEmpty && model.shelf.stars.isEmpty {
            Button("添加文件夹…"){model.pickFavoriteFolder()}.buttonStyle(.link).padding(.leading,indent+26)
        }
    }
    var body:some View {
        let list=model.discovery
        let rows=model.sidebarFavorites
        let displayed=selection(rows)
        VStack(spacing:0){
            List(selection:Binding<String?>(get:{displayed},set:{key in
                guard let key,key != displayed else{return}
                DispatchQueue.main.async{
                    guard selection(model.sidebarFavorites)==displayed else{return}
                    activate(key)
                }
            })) {
                HStack(spacing:3){
                    line("全部资料","square.grid.2x2",top:true)
                    Text("\(r.libraryCount)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }.tag(model.allKey).libraryDrop(model,model.catalog.folders[inbox].map(LibraryDrop.folder))
                    .help("拖入此处存入 00_存入，库外文件会复制导入")
                line("最近更新","clock.arrow.circlepath",top:true)
                    .badge(model.catalog.todayUpdates).tag(NavKey.updates)
                    .help("近 7 天新增或修改的文件，数字为今天更新的文件数")
                line("最近使用","clock",top:true).tag(NavKey.recent)
                favoriteSection(rows)
                line("智能发现","sparkles",top:true).padding(.top,7).selectionDisabled()
                    .help("结合资料内容、模型主题和使用偏好推荐。右键收藏或隐藏。")
                ForEach(Array(list.prefix(model.moreTopics ? list.count:4)),id:\.self){key in
                    shortcut(key,["品类":"shippingbox","渠道":"antenna.radiowaves.left.and.right","项目":"square.stack.3d.up"][NavKey.axis(key)] ?? (["AI":"sparkles","种草":"leaf","增长":"chart.line.uptrend.xyaxis","经营":"chart.bar","管理":"slider.horizontal.3","营销":"megaphone","投放":"paperplane","认知":"lightbulb","学习":"book"][NavKey.title(key)] ?? "point.3.connected.trianglepath.dotted"))
                }
                if list.count>4 {
                    Button(model.moreTopics ? "收起":"查看更多 ›"){model.moreTopics.toggle()}.buttonStyle(.link).padding(.leading,indent+26)
                } else if list.isEmpty {
                    Text(model.topics.ready ? "暂无相近主题":"正在读取索引…").font(.caption).foregroundStyle(.secondary).padding(.leading,indent)
                }
                if !r.marked.isEmpty {line("已选资料","checkmark.circle").tag("scope:已选资料")}
                line("其他","ellipsis.circle",top:true).padding(.top,7).selectionDisabled()
                Button{r.pane = .cleanup}label:{line("清理建议","doc.on.doc")}.buttonStyle(.plain)
                Button{r.pane = .coverage}label:{line("收录范围","list.bullet.rectangle")}.buttonStyle(.plain)
                if model.unified {
                    Button{sourceOpen.toggle()}label:{
                        HStack(spacing:0) {
                            line("外部来源","externaldrive")
                            Image(systemName:sourceOpen ? "chevron.down":"chevron.right").font(.caption.bold()).foregroundStyle(.secondary).frame(width:18)
                        }
                    }.buttonStyle(.plain)
                    if sourceOpen {
                        ForEach(Origin.allCases.filter{model.sources.enabled($0)}){source in
                            line(source.rawValue,source.icon).padding(.leading,12).badge(model.catalog.source.details[source]?.count ?? 0).tag(source.key)
                        }
                        Button("管理来源…"){r.openSources()}.buttonStyle(.link).padding(.leading,indent+26)
                    }
                }
                directory(0,$libraryOpen)
                directory(1,$engineeringOpen)
                Button{r.pane = .policy}label:{line("分类与回退","arrow.uturn.backward.circle")}.buttonStyle(.plain)
                Button{workspace.open(root.appendingPathComponent(inbox))}label:{line("打开存入目录","tray.and.arrow.down")}.buttonStyle(.plain)
            }.listStyle(.sidebar)
            .modifier(TransientScrollIndicator())
            .environment(\.defaultMinListRowHeight,20)
            .onGeometryChange(for:Bool.self){$0.size.width<204}action:{narrow=$0}
            .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)){_ in model.refresh()}
            .onReceive(NotificationCenter.default.publisher(for:.NSSystemTimeZoneDidChange)){_ in model.refresh()}
            .onAppear{revealBranch()}.onChange(of:model.branch){_,_ in revealBranch()}
            Divider()
            Button{relation.pane = .settings}label:{line("设置","gearshape",top:true)}
                .buttonStyle(.plain).padding(.horizontal,16).frame(height:40)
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
        if branch==NavKey.favorites{return "点击星标收藏文件、文件夹或搜索主题。"}
        if branch==NavKey.recent{return "这里会显示最近在MindDots中打开的项目。"}
        if virtual{return topics.ready ? "当前标签没有关联文件，仍可从全部资料浏览。":"正在读取本地索引…"}
        return "可在访达中查看完整目录"
    }
}
