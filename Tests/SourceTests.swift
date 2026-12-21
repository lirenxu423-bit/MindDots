import AppKit
extension Controller{
    func sourceTests(){
        let m=model,r=relation
        m.complete=nil
        guard testing else{return}
        func ck(_ ok:Bool,_ label:String){
            print(ok ? "PASS":"FAIL","sources",label)
            fflush(stdout)
            if !ok{exit(31)}
        }
        func index(_ options:Sources)throws{
            m.sources=options
            m.catalog=Catalog(scanning:true,sources:options)
            let rows=m.catalog.items
            let b=try indexDocs(rows,r.storage!,r.notes.aliases)
            r.finish(b)
            m.chooseMenu(m.allKey)
        }
        m.learning.connect(r,m)
        do{
            if let f=fixture {
                let home=f.appendingPathComponent("Other")
                let paths:[Origin:String]=[.downloads:"Downloads",.documents:"Documents",.vault:"Documents/Obsidian Vault",.wechat:"Downloads/微信接收",.feishu:"飞书下载",.desktop:"Desktop"]
                var o=Sources()
                for (kind,dir) in paths{
                    let u=home.appendingPathComponent(dir)
                    try manager.createDirectory(at:u,withIntermediateDirectories:true)
                    o.paths[kind.rawValue]=u.path
                    try "青岚咖啡全案和渠道复盘 同时比较渠道案例 \(kind.rawValue)".write(to:u.appendingPathComponent("测试-"+kind.rawValue+".md"),atomically:true,encoding:.utf8)
                }
                let artifacts=home.appendingPathComponent("Documents/Codex/2026/example/outputs/web/public/assets")
                try manager.createDirectory(at:artifacts,withIntermediateDirectories:true)
                try "image".write(to:artifacts.appendingPathComponent("image.png"),atomically:true,encoding:.utf8)
                let ref=home.appendingPathComponent("Downloads/微信接收/测试-微信附件.md")
                let other=home.appendingPathComponent("飞书下载/相同副本.md")
                try manager.copyItem(at:ref,to:other)
                let library=f.appendingPathComponent(roots[0]+"/原件.md")
                try "青岚咖啡方案和渠道复盘".write(to:library,atomically:true,encoding:.utf8)
                let shortcut=library.deletingLastPathComponent().appendingPathComponent("工程入口")
                let bookmark=try library.bookmarkData(options:.suitableForBookmarkFile,includingResourceValuesForKeys:nil,relativeTo:nil)
                try URL.writeBookmarkData(bookmark,to:shortcut)
                let download=home.appendingPathComponent("Downloads")
                try manager.createSymbolicLink(at:download.appendingPathComponent("替身.md"),withDestinationURL:ref)
                for dir in ["db","Cache",".obsidian","openclaw","聊天数据库","node_modules"]{
                    let u=download.appendingPathComponent(dir)
                    try manager.createDirectory(at:u,withIntermediateDirectories:true)
                    try "ignore".write(to:u.appendingPathComponent("不要索引.md"),atomically:true,encoding:.utf8)
                }
                for file in ["private_key.txt","secret.md","未完成.pdf.crdownload","临时.sqlite","~$副本.docx"]{
                    try "ignore".write(to:download.appendingPathComponent(file),atomically:true,encoding:.utf8)
                }
                try index(o)
                ck(!Sources.validRoot(download.appendingPathComponent("db"),.wechat),"reject database root")
                ck(m.count==9 && m.groups.flatMap{$0.files}.contains{$0.type=="alias" && m.validURL($0)==library},"columns retain a working Finder alias")
                ck(r.docs.count==8 && r.libraryCount==9 && r.boardData.total==9 && r.listFiles.count==9,"sidebar, graph and list include the shortcut")
                let second=library.deletingLastPathComponent().appendingPathComponent("另一个入口")
                try URL.writeBookmarkData(bookmark,to:second)
                try index(o)
                let links=r.boardData.branches.first{$0.name=="快捷方式"}?.items ?? []
                ck(links.count==2 && links.allSatisfy{$0.e.isShortcut && $0.raw.text.isEmpty && m.validURL($0.e)==library},"two independent shortcuts to the same target")
                ck(r.docs.count==8 && r.libraryCount==10 && r.listFiles.count==10 && !r.docs.contains{$0.e.isShortcut},"shortcut targets never reindexed")
                for axis in ["品牌","原始目录","智能分组"] {
                    r.board.options.axis=axis
                    ck(r.boardData.total==10 && r.boardData.branches.first{$0.name=="快捷方式"}?.items.count==2,"shortcut group under "+axis)
                }
                try manager.removeItem(at:second)
                try index(o)
                ck(r.libraryCount==9 && r.boardData.total==9 && r.listFiles.filter{$0.e.isShortcut}.count==1,"shortcut removal updates all views")
                ck(m.catalog.source.details[.vault]?.count==1 && m.catalog.source.details[.documents]?.count==1,"vault counted once")
                ck(m.catalog.source.details[.feishu]?.count==2 && m.catalog.source.details[.wechat]?.count==1,"both attachment roots")
                ck(r.copies.values.contains(2),"duplicate check across origins")
                let file=r.docs.first{$0.e.origin == .wechat}!
                ck(m.validURL(file.e)?.path==ref.path && file.e.canGraph,"attachment open and graph")
                ck(r.docs.filter{$0.e.isExternal}.allSatisfy{Inquiry.excerpt($0,r.prefs)==nil && $0.blocked(r.prefs) != nil},"no cloud text")
                ck(!LibraryDisk.allowed(file.e.path) && (try? LibraryDisk.checked(file.e))==nil,"file operations denied for attachments")
                try checkFileSelection(library,ck)
                m.search("同时比较渠道案例")
                ck(m.count==7,"snippet search across origins")
                m.chooseMenu(Origin.feishu.key)
                ck(m.count==2,"virtual origin filter")
                try m.link(file.e,"@主题:外部资料测试")
                ck(diskIdentity(ref)==file.id && m.topics.paths["@主题:外部资料测试"]?.contains(file.e.path)==true,"read-only manual association")
                let next=home.appendingPathComponent("Desktop/移动.md")
                try manager.moveItem(at:ref,to:next)
                try index(o)
                ck(m.topics.paths["@主题:外部资料测试"]?.contains("桌面/移动.md")==true && m.validURL(file.e)==nil,"move retains tag and stale path is rejected")
                o.excludedNames.insert(Origin.vault.rawValue)
                try index(o)
                ck(!r.docs.contains{$0.e.path.contains("Obsidian")},"disabled nested source excluded")
                m.sourcesChanged?()
                ck(m.watching,"multi-root watcher")
                m.indexed={rows in r.update(rows)}
                let fresh=download.appendingPathComponent("增量自动同步.md")
                let serial=diskIdentity(library)
                r.onLoaded={
                    guard r.docs.contains(where:{$0.e.originalURL.path==fresh.path}) else{return}
                    r.onLoaded=nil
                    ck(diskIdentity(library)==serial && r.prefs.calls==0,"external addition auto-indexed, original unchanged")
                    Task { @MainActor in await self.checkLiveSearch();self.finishTests() }
                }
                try "同步新增".write(to:fresh,atomically:true,encoding:.utf8)
                DispatchQueue.main.asyncAfter(deadline:.now()+15){ck(false,"watch timeout")}
            }
        }catch{print("FAIL sources",error);exit(32)}
    }
}

extension Controller {
    func checkLiveSearch() async {
        let r=relation,m=model
        func ck(_ ok:Bool,_ name:String) {
            print(ok ? "PASS":"FAIL","live search",name)
            fflush(stdout)
            if !ok {exit(45)}
        }
        func type(_ text:String) {
            search.searchField.stringValue=text
            controlTextDidChange(Notification(name:NSControl.textDidChangeNotification))
        }
        m.choose(m.allKey)
        type("增");let first=typingTask
        type("增量");type("增量自动同步")
        ck(first?.isCancelled==true && r.rule.query.isEmpty,"debounce and supersede")
        await typingTask?.value
        ck(r.rule.query=="增量自动同步" && r.boardData.total==1 && m.count==1,"latest edit wins")
        type("不应保留");let pending=typingTask
        type("")
        await pending?.value
        ck(r.rule.home && !m.searchActive && r.boardData.total==r.libraryCount,"clear pending query")
        type("工程入口")
        await typingTask?.value
        ck(r.listFiles.contains{$0.e.isShortcut},"shortcut preserved")
        type("不会覆盖来源")
        m.choose(Origin.feishu.key)
        try? await Task.sleep(for:.milliseconds(300))
        ck(r.rule.home && m.branch==Origin.feishu.key && !m.searchActive,"navigation cancels input")
        type("渠道案例")
        await typingTask?.value
        ck(r.listFiles.count==2 && r.listFiles.allSatisfy{$0.e.origin == .feishu},"source stays constrained")
        m.choose(m.allKey)
        type("渠道案例")
        await typingTask?.value
        let ids=r.listFiles.map(\.id),columns=m.groups.flatMap(\.files).map(\.path)
        r.networkCache=nil
        m.rebuild()
        ck(r.listFiles.map(\.id)==ids && columns==m.groups.flatMap(\.files).map(\.path),"same order after cache rebuild")
        ck(!r.searching && r.prefs.calls==0,"typing remains local")
        type("")
        let size=CGSize(width:950,height:720)
        let empty=BoardWindow(.zero,size:.zero,width:950,zoom:0)
        ck(empty.area.isEmpty,"zero size before first layout")
        var opts=BoardOptions()
        opts.display=1
        var data=r.boardData
        var branch=data.branches[0]
        branch.items=Array(repeating:branch.items[0],count:900)
        data.branches=[branch]
        let layout=BoardLayout(data,opts,size.width)
        let node=layout.nodes[0]
        var passed=true
        for z:CGFloat in [0.25,0.75,1,2] {
            for y in [CGFloat(0),layout.h*z/2,max(0,layout.h*z-size.height)] {
                let viewport=CGRect(origin:CGPoint(x:0,y:y),size:size)
                let window=BoardWindow(viewport,size:size,width:layout.w,zoom:z)
                let rows=window.rows(node,height:layout.row,count:900)
                for i in 0..<900 {
                    let top=(node.frame.minY+BoardLayout.headerHeight+CGFloat(i)*layout.row)*z
                    if top < viewport.maxY && top+layout.row*z > y && !rows.contains(i) {passed=false}
                }
                if rows.count>100 {passed=false}
            }
        }
        ck(passed,"expanded rows visible at top middle bottom and four zoom levels")
    }
}
