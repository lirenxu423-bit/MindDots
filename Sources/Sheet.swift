import SwiftUI
typealias VState<T> = SwiftUI.State<T>
struct Sheet:View {
    @ObservedObject var r:Relations
    let model:Model
    let kind:Pane
    @VState var key=""
    @VState var value=""
    @VState var axis="品牌"
    @VState var alias=""
    @VState var confirm=false
    @VState var erase=false
    @VState var tab=0
    @VState var selected=""
    var title:String{
        switch kind{case .cleanup:return "清理建议";case .policy:return "智能分类";case .coverage:return "收录范围";case .editions:return "版本对照";case .settings:return "MindDots设置";case .review:return "发送前预览";case .edit:return "调整关联";case .save:return "收藏当前筛选"}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{
                Text(title).font(.title2.bold())
                Spacer()
                Button("完成"){r.pane=nil}.keyboardShortcut(.cancelAction).disabled(r.cleaning)
            }
            switch kind{
            case .cleanup:CleanupView(model:model,r:r)
            case .coverage:Coverage(model:model,r:r)
            case .policy:PolicyView(model:model)
            case .editions:EditionView(model:model,r:r)
            case .settings:settings
            case .review:review
            case .edit:editing
            case .save:saving
            }
        }.disabled(r.authorizing).padding(22).frame(width:[Pane.cleanup,.policy,.coverage,.editions].contains(kind) ? 750 : (kind == .settings || kind == .review ? 660:510))
        .onAppear{if kind == .settings && r.showSources{tab=4;r.showSources=false}}.onDisappear{key="";r.queue=[]}
    }
    @ViewBuilder var saving:some View {
        let exists=model.favorites.contains{$0.id==r.savedRule.favoriteID}
        Text(exists ? "已在「我的收藏」中，无需重复添加。":"将当前搜索和筛选条件加入「我的收藏」，自动显示最新匹配。").foregroundStyle(.secondary)
        TextField("名称，例如 小红书投放复盘",text:$value)
        HStack{
            Spacer()
            Button("保存"){
                var n=r.notes;let rule=r.savedRule
                n.saved[squash(value)]=rule;r.commit(n)
                if r.notes.saved[squash(value)]==rule {model.shelf.dateLink(rule.favoriteID)}
                r.pane=nil
            }.buttonStyle(.borderedProminent).disabled(exists || squash(value).isEmpty || r.notes.saved[squash(value)] != nil)
        }
    }
    @ViewBuilder var editing:some View {
        if let d=r.docs.first(where:{$0.id==r.selectedSheetID}){
            Text(d.e.name).lineLimit(2).foregroundStyle(.secondary)
            HStack{
                Picker("",selection:$axis){ForEach(Array(axes.dropLast(2)),id:\.self){Text($0)}}.frame(width:126)
                TextField("填写属性",text:$value)
                Button("添加"){r.edit(d.id,Edge(axis,squash(value),""),accept:true);value=""}.disabled(squash(value).isEmpty)
            }
            if axis=="品牌" {
                HStack{
                    TextField("可选，品牌在文件名中的别名",text:$alias)
                    Button("将别名应用到全库"){
                        var n=r.notes;n.aliases[squash(alias)]=squash(value);r.commit(n);alias=""
                    }.disabled(squash(alias).count<2 || squash(value).isEmpty)
                }
            }
            Text("移除只影响这份文件。收录位置和文件格式来自磁盘。").font(.caption).foregroundStyle(.secondary)
            ScrollView{
                VStack(alignment:.leading){
                    ForEach(d.tags.filter{!["收录于","格式"].contains($0.axis)}){edge in
                        HStack{Text(edge.id);Spacer();Button("移除"){r.edit(d.id,edge,accept:false)}}
                    }
                    ForEach((r.notes.minus[d.id] ?? []).sorted(),id:\.self){k in
                        HStack{Text(k).strikethrough().foregroundStyle(.secondary);Spacer();Button("恢复"){var n=r.notes;n.minus[d.id]?.remove(k);r.commit(n)}}
                    }
                }
            }.frame(height:215)
            if let n=r.undoNotes {Button("撤销上次调整"){r.commit(n)}}
        }
    }
    @ViewBuilder var settings:some View{
        Picker("",selection:$tab){
            Text("智能分析").tag(0);Text("范围与预算").tag(1);Text("本地索引").tag(2);Text("自主学习").tag(3);Text("资料来源").tag(4)
        }.labelsHidden().pickerStyle(.segmented)
        ScrollView{
            VStack(alignment:.leading,spacing:15){
                if tab==0 {connection}
                else if tab==1 {automation}
                else if tab==4 {SourcePanel(model:model)}
                else if tab==3 {LearningPanel(learning:model.learning)}
                else {local}
            }.padding(.horizontal,4).padding(.vertical,6).frame(maxWidth:.infinity,alignment:.leading)
        }.frame(height:335)
        Divider()
        HStack{
            VStack(alignment:.leading){
                Text(r.report).lineLimit(2)
                Text("本月 \(r.prefs.calls) 次 · \(r.prefs.tokens) tokens · 保守预估 ¥\(String(format:"%.4f",r.prefs.cost)) / \(Int(r.prefs.monthly))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if r.prefs.enabled || r.processing || r.prefs.askCloud==true {Button("停止并关闭"){r.pause()}}
        }
    }
    @ViewBuilder var connection:some View{
        HStack{
            Label("DeepSeek    /    deepseek-flash",systemImage:"sparkles").font(.headline)
            Spacer()
            Button("授权钥匙串"){r.connectKey(interactive:true)}.disabled(r.authorizing || r.searching || r.processing)
        }
        Text("密钥保存在本机钥匙串。重新构建或更换签名后，macOS 可能要求再次授权。").font(.callout).foregroundStyle(.secondary)
        Text("密钥仅保存在本机钥匙串。测试会将一条虚构咖啡简报发给 DeepSeek，按 API 用量计费。保存密钥不会发送资料。").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        HStack{
            SecureField("输入或更换 API Key",text:$key)
            Button("保存密钥"){
                do{try Vault.save(squash(key));r.pause();key="";r.report="已存入钥匙串 · 云端分析关闭"}
                catch{r.report=error.localizedDescription}
            }.disabled(key.isEmpty || r.processing || r.authorizing || r.searching)
        }
        HStack{
            Button("测试连接"){r.send([.example])}.disabled(r.processing)
            Button("移除密钥",role:.destructive){erase=true}.confirmationDialog("从钥匙串移除此密钥并停用分析？",isPresented:$erase){
                Button("移除密钥",role:.destructive){do{r.pause();try Vault.remove();r.report="已移除"}catch{r.report=error.localizedDescription}}
            }
        }
        Divider()
        Toggle("回车提交问题给 DeepSeek，并复核符合条件的候选片段",isOn:Binding(get:{r.prefs.askCloud==true},set:{v in
            r.stopQuestion();r.prefs.askCloud=v;r.write("prefs",r.prefs)
        })).toggleStyle(.switch)
        Text("输入过程中只在本机匹配。提交自然语言问题时发送问题及筛选后的正文短摘，不含路径。仅本地搜索可关闭此项。敏感词过滤不能识别所有商业信息。").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        Picker("提问时的候选范围",selection:Binding(get:{r.prefs.askFolder ?? ""},set:{v in
            r.prefs.askFolder=v;r.write("prefs",r.prefs);r.resetQuestion();r.requestScores()
        })){
            Text("资料库中通过筛选的材料").tag("")
            Text("仅发送问题，不发候选短摘").tag("question-only")
            ForEach(model.catalog.folders.keys.filter{$0.hasPrefix("01_资料库/") && !$0.contains("/40_工程入口")}.sorted(),id:\.self){Text(String($0.dropFirst(roots[0].count+1))).tag($0)}
        }.disabled(r.searching)
        Text("每次最多复核 8 份，每份最多 260 字。候选和问题受额外排除词、单批及月度上限约束。").font(.caption).foregroundStyle(.secondary)
        Toggle("允许手动选择并预览后发送",isOn:Binding(get:{r.prefs.enabled},set:{v in
            if v {r.prefs.enabled=true;r.write("prefs",r.prefs)}else{let keep=r.prefs.askCloud;r.pause();r.prefs.askCloud=keep;r.write("prefs",r.prefs)}
        })).toggleStyle(.switch)
        Text("手动分类仅发送预览中的正文片段及固定分类指令。片段可能包含商业信息，敏感词过滤无法识别所有风险。默认不发送原件、磁盘路径、其他文件或收藏记录。").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        Link("DeepSeek 官方计费说明",destination:URL(string:"https://api-docs.deepseek.com/zh-cn/quick_start/pricing/")!)
    }
    @ViewBuilder var automation:some View{
        Stepper("每月预估预算上限    ¥\(Int(r.prefs.monthly))",value:$r.prefs.monthly,in:1...500,step:1).onChange(of:r.prefs.monthly){_,_ in r.write("prefs",r.prefs)}
        Stepper("单批上限    \(r.prefs.limit) 份",value:$r.prefs.limit,in:1...50).onChange(of:r.prefs.limit){_,_ in r.write("prefs",r.prefs)}
        Text("按输入 ¥2、输出 ¥8 / 百万 tokens 保守估算，含未结算请求预留。实际扣费以平台为准。").font(.caption).foregroundStyle(.secondary)
        Divider()
        Toggle("允许后台自动发送新文件片段",isOn:Binding(get:{r.prefs.automatic},set:{v in
            if v{confirm=true}else{r.prefs.automatic=false;r.delayed=[];r.write("prefs",r.prefs)}
        })).toggleStyle(.switch).disabled(!r.prefs.enabled || r.prefs.folder.isEmpty || r.processing)
        .confirmationDialog("将来此目录内符合条件的文件片段将自动发给 DeepSeek 并计费。只选可外发资料的目录。",isPresented:$confirm){
            Button("允许自动发送"){r.prefs.from=Date();r.prefs.automatic=true;r.write("prefs",r.prefs)}
        } message:{Text(r.prefs.folder+" 及子目录 · "+(r.prefs.automaticEdits ? "新增与内容变化":"仅新增")+" · 不补发旧库")}
        SwiftUI.Group{
            Picker("指定目录",selection:$r.prefs.folder){
                Text("先开启手动分析，再选择目录").tag("")
                ForEach(model.catalog.folders.keys.filter{$0.hasPrefix("01_资料库/") && !$0.contains("/40_工程入口")}.sorted(),id:\.self){Text(String($0.dropFirst(roots[0].count+1))).tag($0)}
            }.onChange(of:r.prefs.folder){_,_ in r.write("prefs",r.prefs)}
            Toggle("也分析之后正文发生变化的文件",isOn:$r.prefs.automaticEdits).onChange(of:r.prefs.automaticEdits){_,_ in r.write("prefs",r.prefs)}
            TextField("额外排除词，逗号分隔",text:$r.prefs.excluded).onChange(of:r.prefs.excluded){_,_ in r.write("prefs",r.prefs);model.learning.schedule()}
        }.disabled(r.prefs.automatic || r.processing || r.searching)
        Text("默认排除合同、预算、人事、凭证等敏感关键词。未提取正文时不发送。调整范围前先暂停自动发送。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
    }
    @ViewBuilder var local:some View{
        Text(r.status).font(.headline)
        Text("索引资料库和已启用的外部来源。正文为有限选段，图片、视频及扫描件仅有本地属性。工程与替身继续使用原有入口。").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        HStack{
            Button("重新提取正文"){r.update(model.catalog.items,rebuild:true)}.disabled(r.busy || r.prefs.automatic)
            Button("导出修正"){r.transfer(importing:false)}
            Button("恢复修正"){r.transfer(importing:true)}
        }
        Button("清除本机模型结果…"){erase=true}.disabled(r.processing || r.prefs.automatic).confirmationDialog("删除本地模型结果？手动确认和原件会保留。",isPresented:$erase){
            Button("清除结果",role:.destructive){r.clearSearchCache();model.learning.clear(resetWork:false);r.answers=[:];r.write("answers",r.answers);r.recompute()}
        }
        Divider()
        Text("品牌别名 · \(r.notes.aliases.count)").font(.headline)
        ForEach(r.notes.aliases.keys.sorted(),id:\.self){k in
            HStack{Text(k+" → "+(r.notes.aliases[k] ?? ""));Spacer();Button("移除"){var n=r.notes;n.aliases[k]=nil;r.commit(n)}}
        }
        if let n=r.undoNotes {Button("撤销上次修正"){r.commit(n)}}
    }
    @ViewBuilder var review:some View{
        if let d=r.queue.first(where:{$0.id==selected}) ?? r.queue.first{
            Text(r.report).foregroundStyle(.secondary)
            Picker("查看片段",selection:Binding(get:{d.id},set:{selected=$0})){
                ForEach(r.queue){item in Text((item.path as NSString).lastPathComponent).tag(item.id)}
            }
            ScrollView{Text(verbatim:d.text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(10)}.frame(height:235).background(.quaternary.opacity(0.4),in:RoundedRectangle(cornerRadius:10))
            Text("仅发送列表中每份文件的上述选段及固定分类指令给 DeepSeek。请确认有权外发。发送后无法撤回。").fixedSize(horizontal:false,vertical:true)
            HStack{
                Button("从本批移除"){r.queue.removeAll{$0.id==d.id};if r.queue.isEmpty{r.pane=nil}}
                Spacer()
                Button("发送 \(r.queue.count) 份并计费"){let list=r.queue;r.pane=nil;r.send(list)}.buttonStyle(.borderedProminent).disabled(!r.prefs.enabled || r.processing)
            }
        }
    }
}
