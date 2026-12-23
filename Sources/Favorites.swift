import SwiftUI

extension RuleSet {
    // Exclude transient selection. Serialize ordered fields explicitly because
    // dictionary and set iteration order can change between launches.
    var favoriteID:String {
        var fields=[squash(query).lowercased(),scope,savedBranch ?? "",savedSub ?? "",savedScope ?? "",String(asking)]
        if let reachLimit {fields.append(String(reachLimit))}
        let facets=filters.keys.sorted().map{[$0]+(filters[$0] ?? []).sorted()}
        let parts=([fields]+facets).map{ group in
            group.map{String($0.utf8.count)+":"+$0}.joined()
        }
        return "rule:"+signature(parts.joined(separator:"|"))
    }
}

struct Favorite:Identifiable {
    enum Target {
        case focus(String)
        case rule(RuleSet)
        case item(SavedItem,Entry?)
    }
    let id:String
    let title:String
    let subtitle:String
    let icon:String
    let target:Target
    var pinned=false
    var color:Color?
    var tagKey:String? {
        if case .focus(let key)=target,key.hasPrefix("@"),!key.hasPrefix("@文件:"){return key}
        return nil
    }
    var folder:Bool {
        if case .item(let saved,let e)=target {return e.map{$0.type=="dir"} ?? (saved.isFolder==true)}
        if case .focus(let key)=target {return !key.hasPrefix("@")}
        return false
    }
    var isDestination:Bool {
        category != .files
    }
    var category:FavoriteCategory {
        if folder {return .folders}
        switch target {
        case .item:return .files
        case .focus(let key) where key.hasPrefix("@文件:"):return .files
        default:return .topics
        }
    }
    var inSidebar:Bool {
        if case .item(let saved,_)=target {return folder || saved.inSidebar==true}
        return isDestination
    }
    var file:Entry? {
        if !folder,case .item(_,let entry)=target {return entry}
        return nil
    }
    var unavailable:Bool {
        if case .item(_,nil)=target {return true}
        if case .focus(let key)=target,key.hasPrefix("@文件:"){return true}
        return false
    }
    static func item(_ saved:SavedItem,_ e:Entry?)->Favorite {
        let path=saved.path
        let folder=e?.type=="dir"
        let name=e?.name ?? (path as NSString).lastPathComponent
        let icon=e==nil ? "exclamationmark.triangle":folder ? "folder.fill":e?.isShortcut==true ? "arrow.up.right.square":"doc.text"
        return Favorite(id:"item:"+(saved.identity.isEmpty ? path:saved.identity),
                        title:folder ? display(name):name,subtitle:e==nil ? "暂时找不到原件 · "+path:path,
                        icon:icon,target:.item(saved,e),pinned:saved.pinned)
    }
}

extension Model {
    var sidebarFavorites:[Favorite] {collectFavorites(sidebarOnly:true)}
    var recentFavoriteFiles:[Favorite] {
        var rows=[Favorite](),seen=Set<String>()
        for item in shelf.stars.sorted(by:{$0.seen>$1.seen}) {
            guard let entry=catalog.lookup[item.path],entry.type != "dir",
                  seen.insert(entry.selectionID).inserted else{continue}
            rows.append(.item(item,entry))
            if rows.count==10 {break}
        }
        return rows
    }
    func favoriteDate(_ row:Favorite)->Date {
        if case .item(let saved,_)=row.target {return saved.seen}
        return shelf.linkDates?[row.id] ?? .distantPast
    }
    func toggleSidebarFile(_ file:Entry){
        guard let e=catalog.resolve(file.path,file.identity),e.type != "dir",
              file.identity.isEmpty || file.identity==e.identity else{report("找不到这份文件，请刷新后再试。");return}
        var next=shelf
        if !next.contains(e.path) {next.star(e)}
        guard let i=next.stars.firstIndex(where:{$0.path==e.path}) else{return}
        let show=next.stars[i].inSidebar != true
        next.stars[i].inSidebar=show
        shelf=next
        notifyUser(show ? "已收藏并固定到侧栏":"已从侧栏移除，仍在我的收藏中")
    }
    var favorites:[Favorite] {collectFavorites(sidebarOnly:false)}
    private func collectFavorites(sidebarOnly:Bool)->[Favorite] {
        let notes=searchEngine?.notes ?? Notes()
        var rows=[Favorite](),seen=Set<String>()
        func add(_ row:Favorite){
            guard (!sidebarOnly || row.inSidebar),seen.insert(row.id).inserted else{return}
            var value=row
            if value.isDestination && !value.folder {value.pinned=shelf.pinnedLinks?.contains(row.id)==true}
            rows.append(value)
        }
        func addRule(_ rule:RuleSet,_ name:String?=nil){
            let detail=FavoriteTopic(rule:rule).detail
            let search=name==nil && !rule.query.isEmpty
            add(Favorite(id:rule.favoriteID,title:name ?? rule.query,
                         subtitle:search ? "搜索 · "+detail:"筛选 · "+([rule.query,detail].filter{!$0.isEmpty}.joined(separator:" · ")),
                         icon:search ? "magnifyingglass":"line.3.horizontal.decrease.circle",target:.rule(rule)))
        }
        let colors:[Color]=[.orange,.green,.blue,.purple,.indigo,.pink,.teal]
        for (i,key) in focus.enumerated(){
            if !key.hasPrefix("@") || key.hasPrefix("@文件:"){
                let entry=key.hasPrefix("@文件:") ? catalog.identities[NavKey.title(key)]:catalog.folders[key]
                if let entry {
                    add(.item(shelf.stars.first{$0.path==entry.path} ?? SavedItem(entry),entry))
                    continue
                }
            }
            let colored=key.hasPrefix("@") && !key.hasPrefix("@文件:")
            add(Favorite(id:"focus:"+key,title:itemTitle(key),subtitle:colored ? NavKey.axis(key):key,
                         icon:colored ? "circle.fill":key.hasPrefix("@") ? "doc.text":"folder.fill",
                         target:.focus(key),color:colored ? colors[i%colors.count]:nil))
        }
        // Prefer the user's custom name if the same query was also starred.
        for name in notes.saved.keys.sorted(){if let rule=notes.saved[name]{addRule(rule,name)}}
        for t in shelf.topics {addRule(t.rule)}
        for pin in notes.pins {
            if let key=pin.focusKey,focus.contains(key){continue}
            addRule(pin.rule,pin.axis==nil ? nil:pin.name)
        }
        for item in shelf.stars {
            if sidebarOnly && item.inSidebar != true && item.isFolder==false {continue}
            add(.item(item,catalog.lookup[item.path]))
        }
        let order=Dictionary((shelf.favoriteOrder ?? []).enumerated().map{($1,$0)},uniquingKeysWith:min)
        return rows.sorted{a,b in
            if a.pinned != b.pinned {return a.pinned}
            return (order[a.id] ?? Int.max)<(order[b.id] ?? Int.max)
        }
    }

    func openFavorite(_ row:Favorite){
        closeShelf?()
        switch row.target {
        case .focus(let key):chooseMenu(key)
        case .rule(let rule):openTopic?(FavoriteTopic(rule:rule))
        case .item(_,let e):
            guard let e else{report("暂时找不到原件。");return}
            if e.previewable {preview?(e)} else {openSaved?(e)}
        }
    }

    func removeFavorite(_ row:Favorite){
        var next=shelf
        switch row.target {
        case .focus(let key):setPinned(key,false);next=shelf
        case .item(let item,_):next.remove(item.path)
        case .rule:
            if let r=searchEngine {
                var n=r.notes
                let names=n.saved.filter{$0.value.favoriteID==row.id}.map(\.key)
                let pins=n.pins.filter{$0.rule.favoriteID != row.id}
                if !names.isEmpty || pins.count != n.pins.count {
                    for name in names {n.saved[name]=nil}
                    n.pinnedTopics=pins
                    r.commit(n)
                    guard r.notes.saved==n.saved,r.notes.pins==pins else{return}
                }
            }
            next.removeRule(row.id)
        }
        next.pinnedLinks?.remove(row.id)
        next.favoriteOrder?.removeAll{$0==row.id}
        if next != shelf {shelf=next}
        notifyUser("已取消收藏")
    }

    func pinFavorite(_ row:Favorite){
        var next=shelf
        if case .item(let item,_)=row.target {
            guard let i=next.stars.firstIndex(where:{$0.path==item.path}) else{return}
            next.stars[i].pinned.toggle()
        } else {
            var pins=next.pinnedLinks ?? []
            if row.pinned {pins.remove(row.id)} else {pins.insert(row.id)}
            next.pinnedLinks=pins
        }
        next.favoriteOrder=[row.id]+favorites.map(\.id).filter{$0 != row.id}
        shelf=next
    }

    func moveFavorites(_ offsets:IndexSet,to destination:Int,in rows:[Favorite]){
        guard offsets.allSatisfy({rows.indices.contains($0)}),destination>=0,destination<=rows.count else{return}
        var items=rows
        items.move(fromOffsets:offsets,toOffset:destination)
        // Pinned items always precede normal items, even after a cross-section drag.
        let ids=Set(items.map(\.id))
        var moved=items.makeIterator()
        shelf.favoriteOrder=favorites.map{ids.contains($0.id) ? (moved.next()?.id ?? $0.id):$0.id}
    }

    func shiftFavorite(_ row:Favorite,by step:Int,library:Bool=false){
        let rows=library ? favoriteResults:sidebarFavorites
        guard let i=rows.firstIndex(where:{$0.id==row.id}),rows.indices.contains(i+step),
              rows[i+step].pinned==row.pinned else{return}
        moveFavorites(IndexSet(integer:i),to:i+step+(step>0 ? 1:0),in:rows)
    }

    func pickFavoriteFolder(){
        let panel=NSOpenPanel()
        panel.canChooseFiles=false;panel.canChooseDirectories=true
        panel.directoryURL=root.appendingPathComponent(roots[0])
        panel.prompt="加入收藏"
        panel.message="选择已收录的文件夹"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        guard let e=catalog.folders.values.first(where:{$0.originalURL.standardizedFileURL.path==url.standardizedFileURL.path}) else{
            report("此文件夹尚未收录，请先在收录范围中添加。");return
        }
        if shelf.contains(e.path){notifyUser("文件夹已收藏")}else{mark(e)}
    }
}

struct FavoriteMenu:View {
    let model:Model
    let row:Favorite
    var body:some View {
        Button(row.pinned ? "取消置顶":"置顶"){model.pinFavorite(row)}
        if let file=row.file {
            Button(row.inSidebar ? "从侧栏移除":"固定到侧栏"){model.toggleSidebarFile(file)}
        }
        if row.inSidebar {
            let group=model.sidebarFavorites.filter{$0.pinned==row.pinned}
            Button("上移"){model.shiftFavorite(row,by:-1)}.disabled(group.first?.id==row.id)
            Button("下移"){model.shiftFavorite(row,by:1)}.disabled(group.last?.id==row.id)
        }
        Divider()
        Button("取消收藏"){model.removeFavorite(row)}
        if case .item(_,let e?)=row.target {
            if e.previewable {Button("打开原件"){model.closeShelf?();model.act(e)}}
            Button("在访达中显示"){model.act(e,reveal:true)}
        }
    }
}

struct FavoriteIcon:View {
    let row:Favorite
    var body:some View {
        Image(systemName:row.icon).font(.system(size:row.color==nil ? 15:9))
            .foregroundStyle(row.color ?? (row.unavailable ? .orange:Color.accentColor)).frame(width:19)
    }
}
