import UniformTypeIdentifiers
import SwiftUI
import AppKit

let symbols=[
    "10_项目":"square.stack.3d.up", "20_经营与职责":"chart.bar.xaxis",
    "30_知识与学习":"books.vertical","40_工程入口":"arrow.up.forward.square",
    "00_待归位":"tray","90_归档":"archivebox","官网设计":"globe",
    "AI自动化工作区":"gearshape.2","AI视频工作流":"film",
    "示例工程":"dot.radiowaves.left.and.right","ExampleProject":"scope"
]

struct Topics:View {
    @ObservedObject var model:Model
    var body:some View {
        if model.inUpdates {UpdateDays(model:model)}
        else if model.catalog.folders.isEmpty {Color.clear} else { contents }
    }
    @ViewBuilder private var contents:some View {
        let search=model.searchActive
        let entries=model.categoryEntries
        let title=search ? "搜索范围" : model.branch==NavKey.favorites ? "收藏文件分类":model.itemTitle(model.branch)
        let total=search ? model.scopes.values.reduce(0,+) : model.virtual ? model.categoryCounts.values.reduce(0,+):model.catalog.counts[model.branch] ?? 0
        let current=model.branch
        let displayed=search ? model.scope : model.sub
        VStack(alignment:.leading,spacing:0) {
            HStack{
                Text(title).font(.system(size:18,weight:.semibold)).lineLimit(1)
                Spacer()
                if model.branch.hasPrefix("@来源:"){
                    Button("管理来源"){model.learning.relation?.openSources()}.controlSize(.small)
                }
                if !search,let anchor=model.anchorFolder {
                    Button {model.folder(anchor)} label:{Image(systemName:"folder")}
                        .buttonStyle(.borderless).help("在访达中打开"+title)
                }
            }.padding(.horizontal,17).frame(height:51)
            if model.supportsSmart {
                HStack(spacing:6) {
                    Picker("分类方式",selection:Binding(get:{model.smart},set:{model.flipSmart($0)})){
                        Text("智能分类").tag(true);Text("原始目录").tag(false)
                    }.labelsHidden().pickerStyle(.segmented)
                    Button{model.learning.relation?.pane = .policy}label:{Image(systemName:"slider.horizontal.3")}.buttonStyle(.borderless).help("调整与回退智能分类")
                }.padding(.horizontal,12).padding(.bottom,8)
            }
            List(selection:Binding<String?>(get:{displayed},set:{selected in
                guard let selected,selected != displayed else{return}
                DispatchQueue.main.async {
                    guard current==model.branch,search==model.searchActive,displayed==(search ? model.scope:model.sub) else {return}
                    if search {model.setSearchScope(selected)}
                    else if selected==model.branch || (model.useSmart && model.categoryCounts[selected] != nil) || entries.contains(where:{$0.path==selected}) {model.choose(selected,subfolder:true)}
                }
            })) {
                Label(search ? "全部结果" : "全部分类",systemImage:"square.grid.2x2")
                    .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,3)
                    .badge(total)
                    .tag(search ? "" : model.branch)
                if model.useSmart {
                    ForEach(model.smartKeys,id:\.self){k in
                        Label(NavKey.title(k),systemImage:"square.stack.3d.up").lineLimit(1).badge(model.categoryCounts[k] ?? 0).tag(k).padding(.vertical,3)
                    }
                }
                ForEach(entries){entry in
                    Label(model.categoryName(entry),systemImage:"folder")
                        .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,3)
                        .badge(search ? model.scopes[entry.path] ?? 0 : (model.virtual ? model.categoryCounts:model.catalog.counts)[entry.path] ?? 0)
                        .tag(entry.path)
                        .libraryDrop(model,!search && !model.virtual && LibraryDisk.allowed(entry.path) ? .folder(entry):nil)
                        .help(entry.path)
                        .contextMenu{FolderActions(model:model,dir:entry);SaveMenu(model:model,entry:entry);Button("在访达中打开"){model.act(entry)}}
                }
            }.listStyle(.inset).environment(\.defaultMinListRowHeight,28)
            .id(search ? "search":model.branch+(model.useSmart ? "smart":"folders"))
            Divider()
            HStack {
                if model.busy {ProgressView().controlSize(.small)}
                Text(model.actionHint.isEmpty ? model.syncText:model.actionHint).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(model.useSmart ? "\(model.categoryCounts.count) 类":"\(entries.count) 个目录")
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,15).frame(height:31)
        }
    }
}

private typealias HoverState = SwiftUI.State<Bool>
struct DocumentRow:View {
    let file:Entry
    @ObservedObject var model:Model
    var compact=false
    var update:RecentUpdate?
    @HoverState private var hover = false
    var icon:NSImage {
        if file.type=="dir" || file.type=="alias" {return workspace.icon(for:.folder)}
        let ext=(file.name as NSString).pathExtension
        return workspace.icon(for:UTType(filenameExtension:ext) ?? .data)
    }
    var body:some View {
        HStack(spacing:9) {
            SwiftUI.Group {
                HStack(spacing:10) {
                    if model.batch.active {SelectionMark(selected:model.batch.has(file))}
                    Image(nsImage:icon).resizable().scaledToFit().frame(width:24,height:24)
                    Text(file.type=="alias" ? display(file.name):file.name)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:2)
                    if update==nil {EditionBadge(model:model,file:file)}
                    SourceBadge(entry:file)
                    if !compact,let size=file.bytes {
                        Text(ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file))
                            .font(.caption).foregroundStyle(.secondary).frame(width:63,alignment:.trailing)
                    }
                    if let update {UpdateStamp(item:update)}
                    else if !compact,let modified=file.modified {
                        Text(file.time88).help(modified.formatted())
                            .font(.caption).foregroundStyle(.secondary).frame(width:87,alignment:.trailing)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).frame(height:34).contentShape(Rectangle())
            }.overlay {FileGesture(model:model,file:file)}
            if file.previewable {
                Button{model.preview?(file)} label:{Image(systemName:"eye")}.buttonStyle(.borderless).opacity(hover ? 1:0.48).help("快速查看 · 空格")
            }
            Button {model.mark(file)} label:{
                Image(systemName:model.shelf.pinned(file.path) ? "pin.fill":model.shelf.contains(file.path) ? "star.fill":"star")
                    .foregroundStyle(model.shelf.contains(file.path) ? Color.orange:Color.secondary)
            }.buttonStyle(.borderless).help(model.shelf.contains(file.path) ? "取消收藏":"加入收藏")

            Button {model.act(file,reveal:true)} label:{
                Image.revealInFinder.foregroundStyle(hover ? Color.accentColor:Color.secondary)
                    .frame(width:24,height:24).contentShape(Rectangle())
            }.buttonStyle(.plain).help("在访达中显示").accessibilityLabel("在访达中显示"+file.name)
        }.padding(.horizontal,7)
        .background((model.batch.has(file) || model.highlight==file.path) ? Color.accentColor.opacity(0.18):hover ? Color.accentColor.opacity(0.09):Color.clear,in:RoundedRectangle(cornerRadius:7))
        .onHover{inside in
            hover=inside
            if inside {model.hoveredFile=file.path}
            else if model.hoveredFile==file.path {model.hoveredFile=nil}
        }.onDisappear{if model.hoveredFile==file.path {model.hoveredFile=nil}}
        .contextMenu{
            if let key=model.learning.feedbackTopic(file) {
                Button("确认关联「"+NavKey.title(key)+"」"){model.learning.feedback(file,key,true)}
                Button("与「"+NavKey.title(key)+"」无关"){model.learning.feedback(file,key,false)}
                Divider()
            }
            if file.canGraph {Button("查看关联图谱"){model.toGraph?(file)}}
            if file.previewable {Button("快速查看 · 空格"){model.preview?(file)}}
            if file.canGraph && (file.isExternal || LibraryDisk.allowed(file.path)){Button("调整关联…"){model.editFileLinks(file)}}
            if let r=model.searchEngine,let d=model.insights.byPath[file.path]{ImageScanButton(d:d,r:r)}
            ChoiceMenu(model:model,file:file)
            SaveMenu(model:model,entry:file)
            OriginalActions(model:model,file:file)
            Divider()
            if file.type != "reveal" {Button("打开"){model.act(file)}}
            Button("在访达中显示"){model.act(file,reveal:true)}
            if file.previewable {Button("拷贝文件"){model.copyFile(file)}}
            Button("复制路径"){
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(file.originalURL.path,forType:.string)
            }
        }
    }
}

struct Documents:View {
    @VState private var selectionHeight:CGFloat=0
    @VState private var expandedQuery:String?
    var selection:SearchResult? {
        guard model.searchActive,let r=model.searchEngine,r.rule.asking,r.rule.query==model.query else{return nil}
        return r.displayFindings
    }
    @ObservedObject var model:Model
    func relativeTitle(_ path:String)->String {
        if model.virtual && !model.searchActive {return path.split(separator:"/").map{display(String($0))}.joined(separator:"  ›  ")}
        let trimmed = !model.searchActive && path.hasPrefix(model.sub+"/") ? String(path.dropFirst(model.sub.count+1)) : path
        if !model.searchActive && path==model.sub {return model.heading}
        return trimmed.split(separator:"/").map{display(String($0))}.joined(separator:"  ›  ")
    }
    @ViewBuilder private var documentContents:some View {
        if model.batch.active {
            BatchToolbar(model:model)
        } else {
            HStack(spacing:8) {
                Image(systemName:model.searchActive ? "magnifyingglass":"folder.fill")
                    .font(.system(size:19)).foregroundStyle(Color.accentColor)
                Text(model.heading).font(.title3.bold()).lineLimit(1).truncationMode(.middle)
                Text("\(model.count) 项").foregroundStyle(.secondary).fixedSize()
                Spacer(minLength:0)
                if !model.virtual && !model.searchActive,let dir=model.catalog.folders[model.sub],LibraryDisk.allowed(dir.path) {
                    Menu{FolderActions(model:model,dir:dir)}label:{Image(systemName:"folder.badge.plus")}
                        .fixedSize().help("在当前目录新建文件夹或导入文件")
                }
                if let folder=model.activeFolder {
                    Button{model.folder(folder)}label:{Image(systemName:"folder")}.help("在访达中打开")
                }
                if let r=model.searchEngine {
                    if selection==nil || expandedQuery==model.query || r.shortlist.isEmpty {
                        ResultTools(r:r,model:model,mode:.columns)
                    } else {FilterButton(r:r,model:model,columns:true)}
                }
            }.padding(.horizontal,14).frame(height:50)
            if let r=model.searchEngine {FilterStrip(r:r)}
        }
        Divider().padding(.horizontal,16)
        FavoriteReturn(model:model)
        if let r=model.searchEngine { OCRStatus(r:r) }
        if model.searchActive,let r=model.searchEngine,!r.rule.hasFilters {
            SearchStatus(r:r,columns:true)
        }
        if model.groups.isEmpty {
            if model.busy {ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity)}
            else {
                ContentUnavailableView(model.searchActive ? "没有匹配的资料":model.virtual ? "暂无资料":"当前目录没有可显示的资料",systemImage:model.searchActive ? "magnifyingglass":"folder",
                    description:Text(model.searchActive ? "试试其他文件名、品牌或格式" : model.emptyHint))
            }
        } else {
            ScrollViewReader{proxy in ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    let task=selection
                    let picks=model.searchEngine?.shortlist ?? []
                    if let r=model.searchEngine,let task {
                        if let hint=task.planHint {
                            Label(hint,systemImage:"info.circle").font(.callout).foregroundStyle(.secondary).padding(.top,12)
                        }
                        if !picks.isEmpty {
                            TaskSelection(r:r,model:model,picks:picks,total:task.notes.count,expanded:expandedQuery==model.query,columns:true){
                                expandedQuery=expandedQuery==model.query ? nil:model.query
                            }
                        }
                    }
                    if picks.isEmpty || expandedQuery==model.query {
                    ForEach(model.groups){group in
                        let folded=model.collapsedGroups.contains(group.id)
                        HStack(spacing:4) {
                        SelectGroup(model:model,files:group.files)
                        Button {model.toggleGroup(group.id)} label:{
                            HStack(spacing:7){
                                Image(systemName:folded ? "chevron.right":"chevron.down").font(.caption2).frame(width:10)
                                Image(systemName:"folder.fill").foregroundStyle(Color.accentColor)
                                Text(relativeTitle(group.id)).lineLimit(1).truncationMode(.middle)
                                Text("\(group.files.count)").foregroundStyle(.tertiary)
                                Spacer()

                            }.font(.system(size:12,weight:.semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal,9).frame(height:30)

                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).help((folded ? "展开 ":"收起 ")+group.id)
                        if let folder=model.catalog.folders[group.id] {
                            let saved=model.shelf.contains(folder.path)
                            Button{model.mark(folder)}label:{
                                Image(systemName:saved ? "star.fill":"star").frame(width:22,height:24)
                                    .foregroundStyle(saved ? Color.orange:Color.secondary)
                            }.buttonStyle(.borderless).help(saved ? "取消收藏文件夹":"收藏文件夹")
                        }
                        Button{model.folder(group.id)}label:{Image(systemName:"arrow.up.right").frame(width:26,height:26)}
                            .buttonStyle(.borderless).padding(.trailing,4).help("在访达中打开 "+group.id)
                        }.background(Color(nsColor:.quaternarySystemFill),in:RoundedRectangle(cornerRadius:7)).padding(.top,10).padding(.bottom,2)
                        .libraryDrop(model,!model.virtual && !model.searchActive && LibraryDisk.allowed(group.id) ? model.catalog.folders[group.id].map(LibraryDrop.folder):nil)
                        .contextMenu{
                            if let dir=model.catalog.folders[group.id] {FolderActions(model:model,dir:dir);SaveMenu(model:model,entry:dir)}
                        }
                        if !folded {ForEach(group.files,id: \.path) {file in
                            VStack(alignment:.leading,spacing:1) {
                                DocumentRow(file:file,model:model)
                                if model.searchActive,let r=model.searchEngine,let d=model.insights.byPath[file.path] {
                                    PageLine(d:d,r:r).padding(.leading,42)
                                }
                            }.id(file.path)
                        }}
                    }
                    }
                }.padding(.horizontal,16).padding(.bottom,16)
                .frame(maxWidth:.infinity,minHeight:selectionHeight,alignment:.topLeading)
                .background(Color.clear.contentShape(Rectangle()).onTapGesture{model.finishSelection()})
            }.overlay{SelectionCanvas(model:model)}
            .onScrollGeometryChange(for:CGFloat.self){$0.containerSize.height} action:{_,h in selectionHeight=h}
            .id([model.branch,model.sub,model.query,model.scope])
            .task(id:model.revealSerial){
                guard let path=model.highlight else{return}
                await Task.yield()
                if !Task.isCancelled {proxy.scrollTo(path,anchor:.center)}
            }}

        }
    }
    var body:some View {
        VStack(spacing:0) {
            if model.inUpdates {
                RecentUpdates(model:model)
            } else if model.inFavoriteLibrary,let r=model.searchEngine {
                FavoriteLibrary(model:model,relation:r,graph:false)
            } else {
                documentContents
            }
        }
        .libraryDrop(model,model.groups.isEmpty && !model.virtual && !model.searchActive && LibraryDisk.allowed(model.sub) ? model.catalog.folders[model.sub].map(LibraryDrop.folder):nil)
        .onChange(of:model.query){_,_ in expandedQuery=nil;model.taskRowsExpanded=false}
        .onChange(of:expandedQuery){_,value in model.taskRowsExpanded=value==model.query}
        .onChange(of:model.order){_,_ in if selection != nil {expandedQuery=model.query}}
        .alert("MindDots",isPresented:Binding(get:{!model.message.isEmpty},set:{if !$0 {model.message=""}})){
            Button("好",role:.cancel){model.message=""}
        } message:{Text(model.message)}
    }
}
