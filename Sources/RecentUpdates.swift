import SwiftUI

enum UpdateStatus:String,CaseIterable {
    case all="全部", added="仅新增", changed="仅修改"
}

enum UpdateKind:String,CaseIterable {
    case all="全部类型",slides="PPT / Keynote",pdf="PDF",writing="文档",sheet="表格",web="网页",media="图片与音视频",other="其他"
    static func kind(_ ext:String)->Self {
        switch ext {
        case "ppt","pptx","key","keynote":return .slides
        case "pdf":return .pdf
        case "docx","doc","pages","txt","md","rtf":return .writing
        case "xls","xlsx","numbers","csv":return .sheet
        case "html","htm":return .web
        case "png","jpg","jpeg","webp","gif","heic","mp4","mov","m4v","mp3","wav","m4a":return .media
        default:return .other
        }
    }
}

struct UpdateFilter:Equatable {
    var status=UpdateStatus.all
    var kind=UpdateKind.all
    var day:Date?
}

struct RecentUpdate:Identifiable {
    let file:Entry
    let time:Date
    let day:Date
    let added:Bool
    let kind:UpdateKind
    var id:String {file.path}

    // Compute once during the existing background scan. Never use index arrival
    // time: an initial scan or a reindex must not make old files look new.
    static func collect(_ entries:[Entry],now:Date=Date(),calendar:Calendar = .current)->[Self] {
        let today=calendar.startOfDay(for:now)
        guard let start=calendar.date(byAdding:.day,value:-6,to:today) else{return []}
        let noise:Set<String>=["tmp","temp","cache","caches","build","dist","node_modules","__pycache__",
                               "deriveddata","preview","previews","thumbnails","qa","screenshots","renders","临时文件","缓存"]
        let output:Set<String>=["output","outputs","export","exports","deliverables","交付","交付物","成果"]
        let scratch:Set<String>=["vendor","runtime","fixtures","tests","backups","assets","work","intermediate","intermediates"]
        let office:Set<String>=["ppt","pptx","key","keynote","pdf","doc","docx","pages","xlsx","xls","numbers"]
        var seen=Set<String>()
        var rows=[Self]()
        for e in entries where e.type=="file" && (e.bytes ?? 1)>0 {
            let created=e.created.flatMap{$0<=now ? $0:nil}
            let modified=e.modified.flatMap{$0<=now ? $0:nil}
            let time=max(created ?? .distantPast,modified ?? .distantPast)
            guard time>=start,!e.name.hasPrefix("~$"),!e.name.hasPrefix(".") else{continue}
            let ext=(e.name as NSString).pathExtension.lowercased()
            guard allowed.contains(ext) else{continue}
            let kind=UpdateKind.kind(ext)
            let parts=e.parent.lowercased().split(separator:"/").map(String.init)
            guard noise.isDisjoint(with:parts) else{continue}
            // Only change visibility in this timeline, never indexing or disk access.
            // An explicit output folder may itself be nested in a project workspace.
            let project = !e.isExternal && parts.first==roots[1]
            let outputIndex=parts.lastIndex(where:output.contains)
            if project || parts.contains("codex") || outputIndex != nil {
                let relative=parts.dropFirst(outputIndex.map{$0+1} ?? 0)
                if !scratch.isDisjoint(with:relative) || relative.contains(where:{$0.hasSuffix(".backup")}) {continue}
                if project && outputIndex==nil && !office.contains(ext){continue}
            }
            guard seen.insert(e.selectionID).inserted else{continue}
            let day=calendar.startOfDay(for:time)
            rows.append(Self(file:e,time:time,day:day,added:created.map{$0>=day} ?? false,kind:kind))
        }
        return rows.sorted{a,b in a.time==b.time ? a.id<b.id:a.time>b.time}
    }
    static func dayTitle(_ day:Date)->String {
        if Calendar.current.isDateInToday(day){return "今天"}
        if Calendar.current.isDateInYesterday(day){return "昨天"}
        return day.formatted(.dateTime.month().day().weekday().locale(Locale(identifier:"zh_CN")))
    }
}

extension Model {
    var inUpdates:Bool {
        guard branch==NavKey.updates,sub==branch else{return false}
        guard let rule=searchEngine?.rule else{return true}
        return rule.chosen.isEmpty && !rule.hasFilters && !rule.asking
    }
    func updateRows(allDays:Bool=false)->[RecentUpdate] {
        let filter=updateFilter
        let terms=query.split(whereSeparator:{$0.isWhitespace}).map{normalized(String($0))}
        return catalog.updates.filter{item in
            (allDays || filter.day==nil || filter.day==item.day) &&
            (filter.kind == .all || filter.kind==item.kind) &&
            (filter.status == .all || (filter.status == .added)==item.added) &&
            terms.allSatisfy{item.file.searchKey.contains($0) || searchable[item.file.path]?.contains($0)==true}
        }
    }
    func updateSelection(_ path:String?)->Entry? {
        guard let path else{return nil}
        return updateRows().first{$0.id==path}?.file
    }
}

struct UpdateDays:View {
    @ObservedObject var model:Model
    var body:some View {
        let rows=model.updateRows(allDays:true)
        let counts=Dictionary(grouping:rows,by:\.day)
        VStack(alignment:.leading,spacing:0){
            Text("按日期查看").font(.system(size:18,weight:.semibold)).padding(.horizontal,17).frame(height:51)
            List(selection:Binding<Date?>(get:{model.updateFilter.day ?? .distantPast},set:{value in
                guard let value else{return}
                model.updateFilter.day = value == .distantPast ? nil:value
            })){
                Label("近 7 天",systemImage:"calendar").badge(rows.count).tag(Date.distantPast)
                ForEach(counts.keys.sorted(by:>),id:\.self){date in
                    Label(RecentUpdate.dayTitle(date),systemImage:"calendar.day.timeline.left")
                        .badge(counts[date]?.count ?? 0).tag(date)
                }
            }.listStyle(.inset)
        }
    }
}

struct RecentUpdates:View {
    @ObservedObject var model:Model
    @VState private var viewport:CGSize = .zero
    var body:some View {
        let rows=model.updateRows()
        let days=Dictionary(grouping:rows,by:\.day)
        VStack(spacing:0){
            if model.batch.active {
                BatchToolbar(model:model)
            } else {
                HStack(spacing:8){
                    Label("最近更新",systemImage:"clock.arrow.circlepath").font(.headline)
                    if let date=model.updateFilter.day {
                        Button{model.updateFilter.day=nil}label:{
                            Label(RecentUpdate.dayTitle(date),systemImage:"xmark.circle.fill")
                        }.buttonStyle(.link).help("返回近 7 天")
                    }else{Text("近 7 天").foregroundStyle(.secondary)}
                    Text("\(rows.count) 项").foregroundStyle(.secondary)
                    Spacer(minLength:0)
                    BatchToggle(model:model).disabled(rows.isEmpty && model.fileUndo==nil)
                }.padding(.horizontal,16).frame(height:46)
            }
            HStack(spacing:10){
                Picker("更新状态",selection:Binding(get:{model.updateFilter.status},set:{model.updateFilter.status=$0;model.updateFilter.day=nil})){
                    ForEach(UpdateStatus.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer(minLength:0)
                Picker("文件类型",selection:Binding(get:{model.updateFilter.kind},set:{model.updateFilter.kind=$0;model.updateFilter.day=nil})){
                    ForEach(UpdateKind.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }.labelsHidden().frame(width:136)
            }.padding(.horizontal,16).padding(.bottom,10)
            Divider()
            if rows.isEmpty {
                ContentUnavailableView {
                    Label("没有符合条件的文件",systemImage:"clock.arrow.circlepath")
                } description:{
                    Text("显示收录范围内近 7 天新建或修改的文件。")
                } actions:{
                    if model.updateFilter != UpdateFilter() || !model.query.isEmpty {
                        Button("清除筛选"){model.choose(NavKey.updates)}
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView{
                    LazyVStack(spacing:2,pinnedViews:[.sectionHeaders]){
                        ForEach(days.keys.sorted(by:>),id:\.self){day in
                            let files=days[day] ?? []
                            Section {
                                ForEach(files){item in
                                    DocumentRow(file:item.file,model:model,compact:viewport.width<670,update:item)
                                }
                            } header:{
                                HStack(spacing:7){
                                    Text(RecentUpdate.dayTitle(day)).fontWeight(.semibold)
                                    Text("\(files.count)").foregroundStyle(.secondary)
                                    Spacer()
                                }.padding(.horizontal,9).frame(height:31).background(.background)
                            }
                        }
                    }.padding(.horizontal,10).frame(maxWidth:.infinity,minHeight:viewport.height,alignment:.topLeading)
                        .background(Color.clear.contentShape(Rectangle()).onTapGesture{model.finishSelection()})
                }.overlay{SelectionCanvas(model:model)}
                    .onScrollGeometryChange(for:CGSize.self){$0.containerSize} action:{_,size in viewport=size}
                    .id([model.updateFilter.status.rawValue,model.updateFilter.kind.rawValue,model.query,model.updateFilter.day?.description ?? ""])
            }
        }
        .onChange(of:rows.map(\.id)){_,paths in
            if let path=model.highlight,!paths.contains(path){model.highlight=nil}
            if model.batch.active && !Set(rows.map{$0.file.selectionID}).isSuperset(of:model.batch.rows.keys){model.finishSelection()}
        }
    }
}

struct UpdateStamp:View {
    let item:RecentUpdate
    var body:some View {
        if Calendar.current.isDateInToday(item.time){
            let color:Color=item.added ? .blue:.green
            Text(item.added ? "新增":"更新").font(.caption.weight(.medium)).foregroundStyle(color)
                .padding(.horizontal,6).padding(.vertical,2).background(color.opacity(0.12),in:Capsule())
        }
        Text(item.time.formatted(.dateTime.hour(.twoDigits(amPM:.omitted)).minute().locale(Locale(identifier:"zh_CN"))))
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
            .help((item.added ? "新增 · ":"修改 · ")+item.time.formatted())
    }
}
