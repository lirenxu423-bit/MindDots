import SwiftUI
import AppKit

extension Image {
    static var revealInFinder:Image { Image(systemName:"folder") }
}

extension Entry {
    var time88:String {
        guard let modified else{return "日期未知"}
        let t=modified.formatted(date:.omitted,time:.shortened)
        if Calendar.current.isDateInToday(modified){return "今天 "+t}
        if Calendar.current.isDateInYesterday(modified){return "昨天 "+t}
        return modified.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).locale(Locale(identifier:"zh_CN")))
    }
    var meta88:String {
        let ext=(name as NSString).pathExtension.uppercased()
        return [String(ext.prefix(7)),bytes.map{byteText($0)} ?? "大小未知",time88].filter{!$0.isEmpty}.joined(separator:" · ")
    }
}
func byteText(_ n:Int)->String{ByteCountFormatter.string(fromByteCount:Int64(n),countStyle:.file)}
struct OrderMenu:View {
    @ObservedObject var state:BoardState
    var body:some View {
        Menu {
            Picker("排序",selection:$state.options.order){
                Text("智能推荐").tag(3);Text("最近修改").tag(1);Text("文件大小").tag(2);Text("文件名称").tag(0)
            }
        }label:{Image(systemName:"arrow.up.arrow.down")}.fixedSize().help("分组内排序").accessibilityLabel("分组内排序")
    }
}
struct EditionBadge:View {
    let model:Model,file:Entry
    var body:some View {
        if let label=model.insights.badges[file.path] {
            Text(label).font(.caption2.weight(.medium)).foregroundStyle(label=="确认定稿" ? Color.green:label=="其他版本" ? Color.secondary:Color.accentColor)
                .help("右键查看相关版本或标记定稿")
        }
    }
}
struct Meta88:View {
    let model:Model,file:Entry
    var body:some View {
        HStack(spacing:5){
            Text(file.meta88).font(.system(size:11)).foregroundStyle(.secondary).help("修改时间 "+(file.modified?.formatted() ?? "未知"))
            EditionBadge(model:model,file:file)
        }.lineLimit(1).minimumScaleFactor(0.87)
    }
}
struct FileButtons:View {
    let model:Model,file:Entry
    var body:some View {
        HStack(spacing:8){
            Button{model.preview?(file)}label:{Image(systemName:"eye")}.help("快速查看 · 空格").accessibilityLabel("预览 "+file.name)
            Button{model.mark(file)}label:{Image(systemName:model.shelf.contains(file.path) ? "star.fill":"star").foregroundStyle(model.shelf.contains(file.path) ? Color.orange:Color.secondary)}.help("切换收藏")
            Button{model.act(file,reveal:true)}label:{Image.revealInFinder}.help("在访达中显示 · ⌘R").accessibilityLabel("定位 "+file.name)
        }.fixedSize().buttonStyle(.borderless).font(.system(size:13))
    }
}
extension Model {
    func copyLocation(_ file:Entry,to board:NSPasteboard = .general){
        guard validURL(file) != nil else{refresh();return}
        board.clearContents()
        board.setString(file.originalURL.path,forType:.string)
    }
    func versionsOf(_ file:Entry){
        learning.relation?.versionPath=file.path
        learning.relation?.pane = .editions
    }
    var choices:[String]{Array(Set(Insights.sections+Array(insights.labels.values))).sorted()}
    func newClass(_ file:Entry){
        guard let title=inputName("指定智能分类，不移动文件","")?.trimmingCharacters(in:.whitespacesAndNewlines),!title.isEmpty,title.count<=24,!title.contains("/") else{return}
        assign(file,title)
    }
}
struct ChoiceMenu:View {
    let model:Model,file:Entry
    var body:some View {
        if let d=model.insights.byPath[file.path] {
            Menu("指定分类"){
                Button("恢复自动分类"){model.assign(file,nil)}
                ForEach(model.choices,id:\.self){s in Button(s){model.assign(file,s)}}
                Button("新建分类…"){model.newClass(file)}
            }
            Button(model.insights.policy.finals[d.id]==d.raw.stamp ? "取消定稿":"标记为定稿"){model.finalize(file)}
            if let v=model.insights.versions[file.path] {Button("对照 \(v.paths.count) 个版本…"){model.versionsOf(file)}}
        }
    }
}
struct FileExtras:View {
    let model:Model,file:Entry
    var body:some View {
        Button("拷贝文件    ⌘C"){model.copyFile(file)}
        Button("复制路径    ⌥⌘C"){model.copyLocation(file)}
        if let r=model.searchEngine,let d=model.insights.byPath[file.path]{ImageScanButton(d:d,r:r)}
        ChoiceMenu(model:model,file:file)
        OriginalActions(model:model,file:file)
    }
}
struct PolicyView:View {
    @ObservedObject var model:Model
    var body:some View {
        let p=model.insights.policy
        let ready=model.learning.work.auto && model.learning.state.enabled
        VStack(alignment:.leading,spacing:14){
            Text("文件新增或修改后重新归类。每天评估一次主题，合并高度重叠的分组，淡出资料过少的主题。手动指定始终优先，原件位置不变。").foregroundStyle(.secondary)
            Toggle("随资料自动调整分类",isOn:Binding(get:{!p.paused && ready},set:{enabled in model.change88{$0.paused = !enabled}})).disabled(!ready)
            if !ready{Text("请先在设置里启用学习和自动调整。")}
            HStack{
                Text("手动指定 \(p.locked.count) 份 · \(p.history.count) 次可回退")
                Spacer()
                Button("立即评估"){
                    model.updateInsights(model.learning.relation?.docs ?? [],model.topics,force:true)
                    model.rebuild()
                }.disabled(p.paused || !ready)
                Button("一键回退"){model.change88{$0.undo()}}.disabled(p.history.isEmpty)
            }
            Text("回退只还原上一版自动规则，同时暂停自动调整。右键文件可指定分类，至少 3 份独立文件的纠正一致才考虑推广。").font(.callout).foregroundStyle(.secondary)
            Divider()
            Text("已采用的主题和纠正规则").font(.headline)
            ScrollView{
                VStack(alignment:.leading,spacing:7){
                    if p.policy.names.isEmpty && p.policy.patterns.isEmpty{Text("尚无达到条件的规则").foregroundStyle(.secondary)}
                    ForEach(p.policy.names.keys.sorted(),id:\.self){k in Text(NavKey.title(k)+"   →   "+(p.policy.names[k] ?? ""))}
                    ForEach(p.policy.patterns.keys.sorted(),id:\.self){k in Text(k+"   →   "+(p.policy.patterns[k] ?? ""))}
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:160)
        }
    }
}
struct Coverage:View {
    @ObservedObject var model:Model
    @ObservedObject var r:Relations
    var body:some View {
        let extra=model.outside
        Text("三栏 \(model.catalog.allCount) 项   ·   图谱 \(r.docs.count) 份   ·   未单独入图 \(extra.count) 项").font(.headline)
        Text("三栏保留原始目录入口。关联图谱按文件身份计数，工程库单独浏览。内容相同的独立副本仍各算一份。").foregroundStyle(.secondary)
        if r.busy || model.busy {ProgressView("正在同步，数量可能暂时不一致…")}
        List(extra,id:\.path){f in
            HStack{
                VStack(alignment:.leading){
                    Text(f.name);Text(f.path).foregroundStyle(.secondary).font(.caption).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Text(f.type=="alias" ? "访达替身":r.docs.contains{$0.id==f.identity} ? "同一文件的其他入口":"待同步或暂不可读").font(.callout)
                Button("定位"){if f.type=="alias" {
                    let error=model.showInFinder(f.originalURL)
                    if !error.isEmpty {model.report(error)}
                }else{model.act(f,reveal:true)}}
            }
        }.frame(height:315)
    }
}
struct EditionView:View {
    @ObservedObject var model:Model
    let r:Relations
    var body:some View {
        let v=model.insights.versions[r.versionPath]
        Text("按格式及标题主干归组。优先考虑定稿、版本号、收藏、使用和修改时间。下方只比较已提取的片段，需核对原文。").foregroundStyle(.secondary)
        List(v?.paths ?? [],id:\.self){path in
            if let d=model.insights.byPath[path]{
                HStack{
                    VStack(alignment:.leading,spacing:4){
                        Text(d.e.name).fontWeight(.medium)
                        Meta88(model:model,file:d.e)
                        Text(d.e.parent).font(.caption).foregroundStyle(.secondary)
                        if let head=v?.pick,let main=model.insights.byPath[head],head != path{
                            Text(difference88(main,d)).lineLimit(3).font(.callout)
                        }else if !d.raw.text.isEmpty{Text(String(d.raw.text.prefix(145))).lineLimit(2).font(.callout)}
                    }
                    Spacer();FileButtons(model:model,file:d.e)
                    Button(model.insights.badges[path]=="确认定稿" ? "取消定稿":"确认定稿"){model.finalize(d.e)}
                }.padding(.vertical,5)
            }
        }.frame(height:340)
    }
}
