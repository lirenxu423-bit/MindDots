import SwiftUI

struct FavoriteTopic:Identifiable,Codable,Equatable {
    var id=UUID()
    let rule:RuleSet
    var detail:String {
        let scope=[rule.savedSub ?? rule.savedBranch,rule.savedScope].compactMap{$0}.map{
            $0.hasPrefix("@") ? NavKey.title($0):display(($0 as NSString).lastPathComponent)
        }
        let filters=rule.filters.keys.sorted().flatMap{rule.filters[$0]!.sorted()}
        let limit=rule.reachLimit.map{[RuleSet.reachName($0)]} ?? []
        return ([rule.scope]+scope+filters+limit).joined(separator:" › ")
    }
}

extension Model {
    var showingFavoriteLinks:Bool {
        branch==NavKey.favorites && sub==branch && !searchActive &&
            favorites.contains(where: \.isDestination)
    }
    var onlyFavoriteLinks:Bool {
        showingFavoriteLinks && groups.isEmpty
    }
    var favoriteFolder:Entry? {
        guard let path=activeFolder else{return nil}
        return catalog.folders[path]
    }
    func toggleTopic(_ rule:RuleSet){
        if let row=favorites.first(where:{$0.id==rule.favoriteID}){
            removeFavorite(row)
        } else {
            shelf.saveTopic(rule)
            notifyUser("已收藏主题「\(rule.query)」")
        }
    }
}

struct FavoriteActions:View {
    @ObservedObject var model:Model
    @ObservedObject var relation:Relations
    let selected:[Entry]
    let input:String
    var body:some View {
        let rule=relation.savedRule
        VStack(alignment:.leading,spacing:6){
            if !input.isEmpty && input != rule.query {
                ProgressView("正在匹配搜索主题…").controlSize(.small)
            } else if !rule.query.isEmpty && rule.scope != "已选资料" {
                let saved=model.favorites.contains{$0.id==rule.favoriteID}
                action("主题「\(rule.query)」","magnifyingglass",saved){model.toggleTopic(rule)}
                    .help("保留关键词和筛选范围，每次打开都显示最新匹配结果")
            }
            if rule.query.isEmpty && rule.scope != "已选资料" && (rule.hasFilters || rule.reachLimit != nil) {
                let existing=model.favorites.first{$0.id==rule.favoriteID}
                action("当前筛选","line.3.horizontal.decrease.circle",existing != nil){
                    if let existing {model.removeFavorite(existing)}
                    else {model.closeShelf?();relation.pane = .save}
                }
            }
            if relation.rule.home && model.virtual && model.sub==model.branch && ![model.allKey,NavKey.recent,NavKey.favorites].contains(model.branch) && !model.branch.hasPrefix("@来源:") {
                let key=model.branch
                action("「"+model.itemTitle(key)+"」","tag",model.focus.contains(key)){
                    model.setPinned(key,!model.focus.contains(key))
                }
            }
            if let dir=model.favoriteFolder,!selected.contains(where:{$0.path==dir.path}){
                action("文件夹「\(display(dir.name))」","folder",model.shelf.contains(dir.path)){model.mark(dir)}
            }
            if let file=selected.first {
                let saved=selected.allSatisfy{model.shelf.contains($0.path)}
                let label=selected.count>1 ? "选中的 \(selected.count) 项":
                    (file.type=="dir" ? "文件夹":"文件")+"「"+file.name+"」"
                action(label,selected.count>1 ? "checklist":file.type=="dir" ? "folder":"doc",saved){
                    if selected.count>1 {model.starFiles(selected)} else {model.mark(file)}
                }
            }
        }.padding(.horizontal,16)
    }
    func action(_ title:String,_ icon:String,_ saved:Bool,_ perform:@escaping ()->Void)->some View {
        Button(action:perform){
            HStack {
                Image(systemName:icon).frame(width:18)
                Text((saved ? "已收藏":"收藏")+title).lineLimit(1).truncationMode(.middle)
                Spacer()
                Image(systemName:saved ? "star.fill":"star").foregroundStyle(saved ? Color.orange:Color.accentColor)
            }.padding(.vertical,7).contentShape(Rectangle())
        }.buttonStyle(.plain).help(saved ? "取消收藏":"加入收藏")
    }
}

struct FavoriteDestinations:View {
    @VState private var contentHeight:CGFloat=56
    @ObservedObject var model:Model
    var body:some View {
        if model.showingFavoriteLinks {
            let links=model.favorites.filter(\.isDestination)
            if !links.isEmpty {
                ScrollView {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:200),spacing:10)],spacing:8){
                        ForEach(links){row in
                            Button{model.openFavorite(row)}label:{
                                HStack{
                                    FavoriteIcon(row:row)
                                    Text(row.title).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    if row.pinned {Image(systemName:"pin.fill").foregroundStyle(.secondary)}
                                }.padding(9).background(Color.accentColor.opacity(0.08),in:RoundedRectangle(cornerRadius:8))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).help(row.subtitle).contextMenu{FavoriteMenu(model:model,row:row)}
                        }
                    }.padding(.horizontal,16).padding(.vertical,8)
                    .onGeometryChange(for:CGFloat.self){$0.size.height} action:{contentHeight=$0}
                }.frame(height:min(model.onlyFavoriteLinks ? 360:140,contentHeight))
                Divider()
            }
        }
    }
}
