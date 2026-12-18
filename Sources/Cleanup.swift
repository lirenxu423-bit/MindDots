import SwiftUI
import AppKit

func difference88(_ first:Clip,_ second:Clip)->String {
    guard !first.raw.text.isEmpty,!second.raw.text.isEmpty else{return "未提取到足够正文，请预览原件"}
    let a=Array(first.raw.text),b=Array(second.raw.text)
    let i=zip(a,b).prefix(while:{$0==$1}).count
    if i==a.count && i==b.count{return "索引片段相同，仍需核对完整文件"}
    let l=max(0,i-8)
    return "片段首处差异 · "+String(a.dropFirst(l).prefix(48))+" → "+String(b.dropFirst(l).prefix(48))
}
struct CleanSet:Identifiable {
    let id:String,files:[Clip],why:String
    var safe=Set<String>()
    var bytes:Int{files.reduce(0){$0+(safe.contains($1.id) ? $1.e.bytes ?? 0:0)}}
}
struct Review88 {
    var exact=[CleanSet](),close=[CleanSet](),older=[CleanSet](),misc=[CleanSet]()
    static func manageable(_ d:Clip)->Bool {
        !d.e.isExternal && LibraryDisk.allowed(d.e.path) && d.e.previewable && !d.e.identity.isEmpty &&
        allowed.contains(d.ext) && !["xml","html","htm","md"].contains(d.ext)
    }
    init(){}
    init(_ info:Insights,_ shelf:Shelf,_ focus:[String],_ notes:Notes){
        let docs=Array(info.byPath.values)
        let pins=Set(focus)
        func protected(_ d:Clip)->Bool{
            shelf.contains(d.e.path) || pins.contains(NavKey.tag("文件",d.id)) || info.policy.finals[d.id] != nil ||
            info.policy.locked[d.id] != nil || notes.plus[d.id]?.isEmpty==false ||
            ["确认版","定稿","终稿","签署","最终版","正式版","合同","发票"].contains(where:d.title.contains)
        }
        func priority(_ d:Clip)->Int {
            (Self.manageable(d) ? 1000:0)+(protected(d) ? 200:0)+(d.e.path.contains("/10_项目/") ? 50:0)+(d.title.range(of:#"(\(\d+\)|（\d+）|副本|拷贝)$"#,options:.regularExpression)==nil ? 15:0)
        }
        for (hash,list) in Dictionary(grouping:docs.filter{$0.raw.hash != nil},by:{$0.raw.hash!}) where list.count>1{
            let ordered=list.sorted{a,b in
                let x=priority(a),y=priority(b)
                return x==y ? a.e.path<b.e.path:x>y
            }
            let keep=ordered[0]
            let eligible=ordered.dropFirst().filter{d in
                Self.manageable(keep) && Self.manageable(d) && !protected(d) && keep.ext==d.ext && d.e.bytes==keep.e.bytes
            }
            let why=eligible.isEmpty ? "只供核查 · 受保护、外部来源或格式不同" : "内容哈希一致 · 优先保留受保护、项目内或非副本命名的原件"
            exact.append(CleanSet(id:hash,files:ordered,why:why,safe:Set(eligible.map(\.id))))
        }
        exact.sort{$0.bytes==$1.bytes ? $0.id<$1.id:$0.bytes>$1.bytes}
        for d in docs.sorted(by:{$0.e.path<$1.e.path}) {
            if let v=info.versions[d.e.path],v.pick==d.e.path{
                older.append(CleanSet(id:d.id,files:([v.pick]+v.paths.filter{$0 != v.pick}).compactMap{info.byPath[$0]},why:"疑似同一系列 · 首项为推荐，按时间核对差异"))
            }
            if d.e.bytes==0 || d.ext=="textclipping" || ["tmp","bak","part","download"].contains(d.ext){
                misc.append(CleanSet(id:d.id,files:[d],why:d.e.bytes==0 ? "空文件，请核实是否为占位符":"临时文件或剪贴片段，请核实用途"))
            }
        }
        // Local sampled shingles are only a lead, never evidence for removal.
        var buckets=[Int:[Int]](),sets=[Set<String>](),rows=[Clip]()
        for d in docs.sorted(by:{$0.id<$1.id}) where d.raw.text.count>=160 {
            let chars=Array(normalized(String(d.raw.text.prefix(1200))))
            guard chars.count>=140 else{continue}
            let bag=Set(stride(from:0,through:chars.count-7,by:1).map{String(chars[$0..<$0+7])})
            guard bag.count>=70 else{continue}
            let keys=bag.map{$0.hashValue}.sorted().prefix(16)
            let possible=Set(keys.flatMap{buckets[$0] ?? []})
            var best=0.0,hit:Clip?
            for i in possible.sorted(){
                let other=rows[i]
                if d.raw.hash != nil && d.raw.hash==other.raw.hash{continue}
                if info.versions[d.e.path]?.paths.contains(other.e.path)==true{continue}
                let overlap=bag.intersection(sets[i]).count
                let j=Double(overlap)/Double(bag.count+sets[i].count-overlap)
                if j>=0.76 && j>best{best=j;hit=other}
            }
            if let hit{
                close.append(CleanSet(id:d.id,files:[hit,d],why:"可提取的开头文本相似约 \(Int(best*100))% · 不代表整份文件一致"))
            }
            for k in keys{buckets[k,default:[]].append(rows.count)}
            sets.append(bag);rows.append(d)
        }
    }
    static func verify(_ pair:CleanSet,_ item:Clip)throws {
        guard let keep=pair.files.first,pair.safe.contains(item.id),keep.id != item.id,
              manageable(keep),manageable(item),keep.ext==item.ext,
              item.raw.hash==pair.id,keep.raw.hash==pair.id else{throw AtlasError("不符合清理条件")}
        for d in [item,keep] {
            let url=try LibraryDisk.checked(d.e)
            let attrs=try manager.attributesOfItem(atPath:url.path)
            guard attrs[.referenceCount] as? Int == 1,stillCurrent(d.e),fingerprint(url)==pair.id else{throw AtlasError("文件状态或内容变化")}
        }
        guard stillCurrent(item.e),stillCurrent(keep.e) else{throw AtlasError("文件已变化")}
    }
}
extension Model {
    func cleanupLocation(_ entry:Entry) -> URL? {
        guard !entry.identity.isEmpty, let url=validURL(entry),
              url.standardizedFileURL.path == entry.originalURL.standardizedFileURL.path,
              diskIdentity(url) == entry.identity else { return nil }
        return url
    }
}

struct CleanupView:View {
    @ObservedObject var model:Model
    @ObservedObject var r:Relations
    @VState private var review=Review88()
    @VState private var tab=0
    @VState private var selected=Set<String>()
    @VState private var busy=false
    @VState private var loading=true
    @VState private var msg=""
    @VState private var confirm=false
    var groups:[CleanSet] {[review.exact,review.close,review.older,review.misc][tab]}
    var jobs:[(CleanSet,Clip)]{review.exact.flatMap{g in g.files.filter{g.safe.contains($0.id) && selected.contains($0.id)}.map{(g,$0)}}}
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text("完全重复 \(review.exact.count) 组").font(.headline)
                Text("可选副本合计 "+byteText(review.exact.reduce(0){$0+$1.bytes})).foregroundStyle(.secondary)
                Spacer()
                if busy || loading {ProgressView().controlSize(.small)}
                Menu("操作记录"){
                    if model.insights.policy.log.isEmpty{Text("暂无记录")}
                    ForEach(model.insights.policy.log.indices,id:\.self){i in Text(model.insights.policy.log[i])}
                }.fixedSize()
            }
            Picker("类型",selection:$tab){
                Text("完全重复 \(review.exact.count)").tag(0)
                Text("相似文本 \(review.close.count)").tag(1)
                Text("历史版本 \(review.older.count)").tag(2)
                Text("待核查 \(review.misc.count)").tag(3)
            }.labelsHidden().pickerStyle(.segmented)
            Text("仅完全重复的库内副本可选。外部来源、工程和受保护文件仅供查看。移入废纸篓后仍占用空间。").font(.callout).foregroundStyle(.secondary)
            ScrollView{
                LazyVStack(alignment:.leading,spacing:14){
                    if groups.isEmpty && !loading {Text("没有符合条件的文件").padding()}
                    ForEach(groups){g in
                        VStack(alignment:.leading,spacing:9){
                            Text(g.why).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                            ForEach(g.files){d in row(g,d)}
                        }.padding(12).background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:10))
                    }
                }
            }.frame(height:325).id(tab)
            if !msg.isEmpty{Text(msg).font(.callout).foregroundStyle(.secondary)}
            if tab==0{
                HStack{
                    Button(selected.isEmpty ? "选中建议副本":"取消选择"){
                        selected=selected.isEmpty ? Set(review.exact.flatMap{$0.safe}):[]
                    }.disabled(!review.exact.contains{!$0.safe.isEmpty})
                    Spacer()
                    Text("已选 \(jobs.count) 份 · "+byteText(jobs.reduce(0){$0+($1.1.e.bytes ?? 0)})).foregroundStyle(.secondary)
                    Button("移至废纸篓…",role:.destructive){confirm=true}.disabled(jobs.isEmpty || r.busy || model.busy)
                }
            }
        }.disabled(busy || loading).interactiveDismissDisabled(busy)
        .alert("将选中的 \(jobs.count) 个磁盘原件移到废纸篓？",isPresented:$confirm){
            Button("取消",role:.cancel){}
            Button("核验并移至废纸篓",role:.destructive){perform()}
        }message:{Text("关联入口将同时失效。每份副本及其保留件会再次核验，发生变化则跳过。可从访达废纸篓恢复。\n"+jobs.prefix(5).map{$0.1.e.path}.joined(separator:"\n")+(jobs.count>5 ? "\n…":""))}
        .task(id:r.indexID){
            guard !busy else{return}
            await refresh()
        }
    }
    func refresh()async {
        loading=true;selected=[]
        let info=model.insights,shelf=model.shelf,focus=model.focus,notes=r.notes
        let new=await Task.detached(priority:.utility){Review88(info,shelf,focus,notes)}.value
        if !Task.isCancelled {review=new;loading=false}
    }
    func row(_ g:CleanSet,_ d:Clip)->some View{
        HStack(spacing:10){
            if tab==0{
                if g.safe.contains(d.id){
                    Toggle("建议清理",isOn:Binding(get:{selected.contains(d.id)},set:{if $0{selected.insert(d.id)}else{selected.remove(d.id)}})).toggleStyle(.checkbox).frame(width:87)
                }else{
                    Text(g.files.first?.id==d.id && !g.safe.isEmpty ? "保留原件":"仅查看").font(.callout).foregroundStyle(.secondary).frame(width:87)
                }
            }
            VStack(alignment:.leading,spacing:2){
                Text(d.e.name).lineLimit(1).truncationMode(.middle)
                Meta88(model:model,file:d.e)
                Text(d.e.originalURL.path).lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary).help(d.e.originalURL.path)
                if tab==1 || tab==2,let first=g.files.first {
                    Text(first.id==d.id ? String(d.raw.text.prefix(100)):difference88(first,d)).lineLimit(2).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if tab==2{Button("设为定稿"){model.finalize(d.e);Task{await refresh()}}.disabled(model.insights.badges[d.e.path]=="确认定稿")}
            Button{model.preview?(d.e)}label:{Image(systemName:"eye")}.help("预览")
            Button {
                guard let file=model.cleanupLocation(d.e) else {
                    msg="文件已移动、被替换或无法访问，请刷新后重试。"
                    return
                }
                if testing { model.tests.append("reveal"); return }
                msg=""
                // The cleanup sheet stays open, including its checkbox selections.
                if let finder=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder").first {
                    NSApp.yieldActivation(to:finder)
                }
                if !workspace.selectFile(file.path, inFileViewerRootedAtPath:"") {
                    workspace.activateFileViewerSelecting([file])
                    msg="已请求访达定位，可右键复制原始路径。"
                }
            } label: { Image.revealInFinder.frame(width:28,height:18).contentShape(Rectangle()) }
            .help("在访达中选中这份文件").accessibilityLabel("在访达中显示 "+d.e.name)
            .contextMenu {
                Button("复制原始路径") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(d.e.originalURL.path,forType:.string)
                }
            }
        }
    }
    func perform(){
        guard !busy,!testing else{return}
        let chosen=jobs
        busy=true;r.cleaning=true
        Task{@MainActor in
            var done=0
            for (group,d) in chosen {
                msg="正在核验 "+d.e.name
                let ok=await Task.detached(priority:.utility){(try? Review88.verify(group,d)) != nil}.value
                guard ok,let keep=group.files.first,stillCurrent(keep.e),stillCurrent(d.e),
                      !model.shelf.contains(d.e.path),model.insights.policy.finals[d.id]==nil,
                      model.insights.policy.locked[d.id]==nil,model.insights.byPath[d.e.path]?.id==d.id,
                      !model.focus.contains(NavKey.tag("文件",d.id)) else{continue}
                do{
                    _=try LibraryDisk.checked(keep.e)
                    _=try LibraryDisk.trash(d.e)
                    let text=Date().formatted()+" · "+d.e.path
                    model.change88{$0.log=Array(([text]+$0.log).prefix(60))}
                    done+=1
                }catch{continue}
            }
            selected=[];busy=false;r.cleaning=false
            msg="已移至废纸篓 \(done) 份，跳过 \(chosen.count-done) 份。"
            if done>0{review=Review88();model.refresh()}else{await refresh()}
        }
    }
}
