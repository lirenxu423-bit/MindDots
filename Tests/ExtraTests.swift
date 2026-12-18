import AppKit
extension Controller {
    func extraTests(){
        guard testing,let f=fixture else{exit(6)}
        let m=model,r=relation
        m.complete=nil;m.learning.connect(r,m)
        func check(_ ok:Bool,_ title:String){print(ok ? "PASS":"FAIL",title);fflush(stdout);if !ok{exit(19)}}
        do{
            check((mode.arrangedSubviews.first as? NSButton)?.tag==2 && (mode.arrangedSubviews.last as? NSButton)?.tag==0,"graph comes first, existing command tags preserved")
            var userNotes = try JSONDecoder().decode(Notes.self,from:Data(#"{"plus":{},"minus":{},"saved":{},"aliases":{}}"#.utf8))
            check(userNotes.pins.isEmpty,"old notes can load without pins")
            userNotes.pinTopic("  Example  ")
            userNotes.pinTopic("example")
            userNotes.pinTopic("Example",axis:"品牌")
            let reload = try JSONDecoder().decode(Notes.self,from:JSONEncoder().encode(userNotes))
            check(reload.pins.count==2 && reload.pins.first?.rule.query=="Example" && reload.pins.last?.rule.filters["品牌"]==["Example"],"custom and exact pins survive restart without duplicates")
            userNotes.saved["小红书复盘"]=RuleSet(filters:["渠道":["小红书"],"材料类型":["复盘"]])
            userNotes.saved["My search"]=RuleSet(query:"coffee")
            userNotes.removeDefaultExample()
            check(userNotes.saved.count==1 && userNotes.saved["My search"]?.query=="coffee","retire seeded filter only")
            userNotes.saved["小红书复盘"]=RuleSet(query:"custom")
            userNotes.removeDefaultExample()
            check(userNotes.saved["小红书复盘"]?.query=="custom","keep edited filter with same name")
            try checkLocalPages(f,check)
            let dir=f.appendingPathComponent(roots[0])
            let a=dir.appendingPathComponent("项目演示文件.txt"),b=dir.appendingPathComponent("项目演示文件 (1).txt")
            let body=(0..<150).map{"独立样本\($0)测试"}.joined()
            try body.write(to:a,atomically:true,encoding:.utf8)
            try manager.copyItem(at:a,to:b)
            try (body+"改动").write(to:dir.appendingPathComponent("相似内容.txt"),atomically:true,encoding:.utf8)
            for (i,k) in ["初稿","V3","内部讨论修改"].enumerated(){
                let u=dir.appendingPathComponent("测试品牌渠道方案_"+k+".md")
                try "独立内容 \(i)".write(to:u,atomically:true,encoding:.utf8)
                try manager.setAttributes([.modificationDate:Date(timeIntervalSince1970:1700000000+Double(i*60))],ofItemAtPath:u.path)
            }
            m.catalog=Catalog(scanning:true)
            r.finish(try indexDocs(m.catalog.items,r.storage!,[:]))
            m.flipSmart(true);m.chooseMenu(NavKey.everywhere)
            let info=m.insights
            let all=Review88(info,m.shelf,m.focus,r.notes)
            if all.exact.count != 1 || all.exact.first?.safe.count != 1 { print("fixture", m.catalog.items.map(\.path), "groups", all.exact.count, "eligible", all.exact.first?.safe.count ?? 0) }
            check(all.exact.count==1 && all.exact[0].safe.count==1,"only confirmed copy suggested")
            check(!all.close.isEmpty && all.close.allSatisfy{$0.safe.isEmpty},"near-match read only")
            let g=all.exact[0],keep=g.files[0],dup=g.files[1]
            check(dup.e.name==b.lastPathComponent,"prefer original")
            check(m.originalLocation(keep.e)?.path==a.path && m.originalLocation(dup.e)?.path==b.path,"cleanup resolves each row to its own original")
            let beforeReveal=m.tests.count
            m.act(keep.e,reveal:true)
            m.act(dup.e,reveal:true)
            check(Array(m.tests.dropFirst(beforeReveal))==["reveal","reveal"],"graph and columns reveal both files without opening them")
            try Review88.verify(g,dup)
            check((try? Review88.verify(g,keep))==nil,"cannot trash keeper")
            var pinned=Shelf();pinned.star(dup.e);pinned.star(keep.e)
            check(Review88(info,pinned,m.focus,r.notes).exact[0].safe.isEmpty,"favorites protected")
            let tmp=dir.appendingPathComponent("renamed.txt")
            try manager.moveItem(at:a,to:tmp)
            check(m.originalLocation(keep.e)==nil,"missing file cannot reveal a different copy")
            check((try? Review88.verify(g,dup))==nil,"missing keeper blocked")
            try manager.moveItem(at:tmp,to:a)
            try "已修改".write(to:b,atomically:true,encoding:.utf8)
            check(m.originalLocation(dup.e)==nil,"do not reveal replacement at same path")
            check((try? Review88.verify(g,dup))==nil,"changed copy blocked")
            check(all.older.count==1 && all.older[0].files.count==3,"version family")
            let version=all.older[0].files
            let v=info.versions[version[0].e.path]!
            check(v.pick.contains("V3") && v.latest.contains("内部讨论修改"),"distinguish preferred and latest")
            let sample=version[1]
            m.finalize(sample.e)
            check(m.insights.versions[sample.e.path]?.pick==sample.e.path,"confirmed final first")
            for d in version{m.assign(d.e,"展示与传播")}
            check(m.insights.labels[sample.e.path]=="展示与传播","manual category wins")
            let p=Insights.plan(r.docs,m.insights.policy,m.topics)
            check(p.patterns["材料类型 · 方案"]=="展示与传播","learn repeated corrections")
            var x=Preferences88();x.apply(p,now:Date());x.undo()
            check(x.paused && x.policy==ClassPlan(),"rule rollback")
            check(m.categoryCounts.values.reduce(0,+)==6 && r.boardData.total==6,"smart scope parity")
            m.choose(NavKey.tag("分类","展示与传播"),subfolder:true)
            check(m.count==3 && m.activeFolder==nil,"logical filter cannot move files")
            m.flipSmart(false)
            check(m.count==6 && m.categoryEntries.count==1,"original directory available")
            let board=NSPasteboard.withUniqueName()
            m.copyLocation(keep.e,to:board)
            check(board.string(forType:.string)==a.path,"copy absolute path")
            m.copyFile(keep.e,to:board)
            check(board.string(forType:.fileURL)==a.absoluteString,"copy file URL")
            board.releaseGlobally()
            m.hoveredFile=keep.e.path
            window.makeFirstResponder(nil)
            let reveal=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.command],timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"r",charactersIgnoringModifiers:"r",isARepeat:false,keyCode:15)!
            check(handleKey(reveal) && m.tests.last=="reveal","command R routes to Finder")
            check(manager.fileExists(atPath:a.path) && manager.fileExists(atPath:b.path) && r.prefs.calls==0,"no trash or API")
            try checkReflection()
            testBoardLinks(r.boardData)
            let batch = AtlasHarness.make(r.docs,m.shelf,r.notes,r.prefs,[:],m.learning.state,m.focus,Date())
            _ = try AtlasHarness.run(batch,r.docs,Bundle.main.bundleURL)
            check(true,"local topic engine")
            finishTests()
        }catch{print("FAIL",error);exit(16)}
    }
}
