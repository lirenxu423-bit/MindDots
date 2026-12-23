import SwiftUI

enum FavoriteCategory:String,CaseIterable {
    case all="全部",files="文件",folders="文件夹",topics="主题"
}
enum FavoriteOrder:String,CaseIterable {
    case recent="最近收藏",name="名称",custom="自定义"
}
struct FavoriteViewState:Equatable {
    var category=FavoriteCategory.all
    var query=""
    var order=FavoriteOrder.recent
    var grouped=false
}

extension Model {
    var favoriteRoot:Bool {
        branch==NavKey.favorites && sub==branch && !searchActive &&
            (searchEngine?.rule.chosen.isEmpty ?? true)
    }
    var inFavoriteLibrary:Bool {favoriteRoot && !favoriteView.grouped}
    var favoriteResults:[Favorite] {
        let view=favoriteView
        let terms=view.query.split(whereSeparator:{$0.isWhitespace})
        let rows=favorites.filter{row in
            (view.category == .all || view.category==row.category) &&
                terms.allSatisfy{term in
                    row.title.localizedStandardContains(String(term)) || row.subtitle.localizedStandardContains(String(term))
                }
        }
        if view.order == .custom {return rows}
        // Stable sorting keeps the previous manual order for undated legacy links.
        return rows.sorted{a,b in
            if a.pinned != b.pinned {return a.pinned}
            switch view.order {
            case .recent:return favoriteDate(a)>favoriteDate(b)
            case .name:return a.title.localizedStandardCompare(b.title) == .orderedAscending
            case .custom:return false
            }
        }
    }
    func favoriteSelection(_ path:String?)->Entry? {
        guard let path else{return nil}
        return favoriteResults.first{$0.file?.path==path}?.file
    }
    func resetFavorites(){
        if batch.active {finishSelection()}
        hoveredFile=nil
        highlight=nil
        favoriteView=FavoriteViewState()
    }
    func sidebarAction(_ file:Entry)->String {
        shelf.stars.first{$0.path==file.path}?.inSidebar==true ? "从侧栏移除":"固定到侧栏"
    }
}

struct FavoriteLibrary:View {
    @ObservedObject var model:Model
    @ObservedObject var relation:Relations
    let graph:Bool
    @VState private var viewport:CGSize = .zero

    var body:some View {
        let rows=model.favoriteResults
        VStack(spacing:0){
            if model.batch.active {
                BatchToolbar(model:model)
            } else {
                HStack(spacing:8){
                    Label("我的收藏",systemImage:"star").font(.headline).fixedSize()
                    Text("\(rows.count) 项").foregroundStyle(.secondary).fixedSize()
                    Spacer(minLength:0)
                    Button(graph ? "关联浏览":"按目录浏览"){
                        model.resetFavorites()
                        model.favoriteView.grouped=true
                    }.help("用原有视图浏览收藏的文件")
                    BatchToggle(model:model).disabled(!rows.contains{$0.file != nil} && model.fileUndo==nil)
                }.padding(.horizontal,16).frame(height:46)
            }
            HStack(spacing:8){
                Picker("收藏类型",selection:$model.favoriteView.category){
                    ForEach(FavoriteCategory.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer(minLength:0)
                HStack(spacing:4){
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索收藏",text:$model.favoriteView.query).textFieldStyle(.plain)
                    if !model.favoriteView.query.isEmpty {
                        Button{model.favoriteView.query=""}label:{Image(systemName:"xmark.circle.fill")}
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("清除搜索")
                    }
                }.padding(.horizontal,7).frame(minWidth:84,maxWidth:210,minHeight:24)
                    .background(.quaternary,in:RoundedRectangle(cornerRadius:6))
                Menu {
                    Picker("排序",selection:$model.favoriteView.order){
                        ForEach(FavoriteOrder.allCases,id:\.self){Text($0.rawValue).tag($0)}
                    }
                } label:{Image(systemName:"arrow.up.arrow.down")}.fixedSize().help("排序 · "+model.favoriteView.order.rawValue)
            }.padding(.horizontal,16).padding(.bottom,10)
            Divider()
            if rows.isEmpty {
                ContentUnavailableView(model.favoriteView.query.isEmpty ? "暂无收藏":"没有匹配的收藏",systemImage:"star",
                    description:Text(model.favoriteView.query.isEmpty ? "点击文件星标，或用侧栏的＋添加文件夹和主题。":"试试其他关键词或切换到「全部」。"))
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView{
                    LazyVStack(spacing:2){
                        ForEach(rows){row in
                            HStack(spacing:2){
                                if model.favoriteView.order == .custom {
                                    FavoriteDrag(model:model,row:row,limit:rows.count,height:38,library:true)
                                        .frame(width:16,height:24)
                                }
                                if let file=row.file {
                                    DocumentRow(file:file,model:model,compact:viewport.width<670)
                                } else {
                                    link(row)
                                }
                            }.frame(height:36)
                        }
                    }.padding(10).frame(maxWidth:.infinity,minHeight:viewport.height,alignment:.topLeading)
                        .background(Color.clear.contentShape(Rectangle()).onTapGesture{model.finishSelection()})
                }.overlay{SelectionCanvas(model:model)}
                    .onScrollGeometryChange(for:CGSize.self){$0.containerSize} action:{_,value in viewport=value}
                    .id([model.favoriteView.category.rawValue,model.favoriteView.query,model.favoriteView.order.rawValue])
            }
        }
        .onChange(of:rows.map(\.id)){_,_ in
            if model.batch.active && !Set(rows.compactMap{$0.file?.selectionID}).isSuperset(of:model.batch.rows.keys) {
                model.finishSelection()
            }
        }
    }

    private func link(_ row:Favorite)->some View {
        HStack(spacing:8){
            Button{model.openFavorite(row)}label:{
                HStack(spacing:10){
                    FavoriteIcon(row:row).frame(width:24)
                    Text(row.title).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                    Text(row.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:0)
                }.frame(height:34).contentShape(Rectangle())
            }.buttonStyle(.plain).help(row.subtitle).disabled(row.unavailable)
            if row.pinned {Image(systemName:"pin.fill").foregroundStyle(.secondary)}
            Button{model.removeFavorite(row)}label:{Image(systemName:"star.fill").foregroundStyle(.orange)}
                .buttonStyle(.borderless).help("取消收藏")
            Image(systemName:"chevron.right").foregroundStyle(.tertiary).frame(width:24)
        }.padding(.horizontal,7).contextMenu{FavoriteMenu(model:model,row:row)}
    }
}
