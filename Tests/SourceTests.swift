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
                ck(m.count==8 && r.docs.count==8,"unified view, no overlapping roots or private caches")
                ck(m.catalog.source.details[.vault]?.count==1 && m.catalog.source.details[.documents]?.count==1,"vault counted once")
                ck(m.catalog.source.details[.feishu]?.count==2 && m.catalog.source.details[.wechat]?.count==1,"both attachment roots")
                ck(r.copies.values.contains(2),"duplicate check across origins")
                let file=r.docs.first{$0.e.origin == .wechat}!
                ck(m.validURL(file.e)?.path==ref.path && file.e.canGraph,"attachment open and graph")
                ck(r.docs.filter{$0.e.isExternal}.allSatisfy{Inquiry.excerpt($0,r.prefs)==nil && $0.blocked(r.prefs) != nil},"no cloud text")
                ck(!LibraryDisk.allowed(file.e.path) && (try? LibraryDisk.checked(file.e))==nil,"file operations denied for attachments")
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
                    self.finishTests()
                }
                try "同步新增".write(to:fresh,atomically:true,encoding:.utf8)
                DispatchQueue.main.asyncAfter(deadline:.now()+15){ck(false,"watch timeout")}
            }
        }catch{print("FAIL sources",error);exit(32)}
    }
}
