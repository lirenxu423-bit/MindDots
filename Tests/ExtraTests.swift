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
            try checkRecentUpdates(f,check)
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
            let sidebar=split.splitViewItems[0]
            showRelations()
            check(split.splitViewItems.count==2 && split.splitViewItems[0]===sidebar && r.boardData.total==3,"same sidebar and smart category in graph")
            r.show(RuleSet(filters:["材料类型":["方案"]],query:"测试品牌"))
            let preset=r.savedRule
            let paths=Set(r.boardData.list.map(\.e.path))
            showColumns()
            check(!paths.isEmpty && split.splitViewItems[0]===sidebar && Set(m.groups.flatMap{$0.files.map(\.path)})==paths,"query and tag survive return to columns")
            showRelations()
            check(r.savedRule==preset && Set(r.boardData.list.map(\.e.path))==paths,"graph round trip preserves filtered results")
            showColumns()
            m.chooseMenu(NavKey.everywhere)
            check(r.rule==RuleSet() && r.navigationPaths==nil && m.count==6,"home clears both views")
            m.flipSmart(false)
            r.restoreFilter(preset)
            check(r.savedRule==preset && m.count==paths.count,"saved search includes category and filters")
            var combined=r.rule
            combined.reachLimit=1
            r.board.options.axis="品牌"
            r.applyFilters(combined)
            r.board.display(1)
            let limited=r.savedRule
            check(r.board.options.axis=="品牌" && r.board.options.reach==1 && r.rule.chips.count==2,"expand preserves toolbar filters and grouping")
            check(limited.favoriteID != preset.favoriteID,"favorite distinguishes association ranges")
            let restored=try JSONDecoder().decode(RuleSet.self,from:JSONEncoder().encode(limited))
            m.chooseMenu(NavKey.everywhere)
            r.restoreFilter(restored)
            showRelations();r.graphMode=false
            let filtered=Set(r.listFiles.map(\.e.path))
            showColumns()
            check(!filtered.isEmpty && filtered==Set(m.groups.flatMap{$0.files.map(\.path)}) && r.board.options.reach==1,"saved toolbar facets and reach survive list and columns")
            var cleared=r.rule
            cleared.removeChip(.reach(1))
            check(cleared.filters==preset.filters && cleared.reachLimit==nil,"remove one chip independently")
            cleared.resetFilters()
            r.applyFilters(cleared)
            check(r.rule.query==preset.query && r.savedRule.savedSub==preset.savedSub && r.board.options.reach==3 && r.rule.chips.isEmpty,"clear filters keeps search text and navigation")
            r.graphMode=true
            r.restoreFilter(preset)
            var legacy=try JSONDecoder().decode(Shelf.self,from:Data(#"{"stars":[],"recent":[]}"#.utf8))
            check(legacy.topics.isEmpty,"read favorites from prior versions")
            legacy.star(keep.e)
            legacy.saveTopic(preset)
            legacy.saveTopic(preset)
            legacy.saveTopic(RuleSet(query:"temporary",scope:"已选资料"))
            let saved=try JSONDecoder().decode(Shelf.self,from:JSONEncoder().encode(legacy))
            check(saved.topics.count==1 && saved.stars.count==1,"deduplicate topics separately from files")
            m.toggleTopic(preset)
            m.chooseMenu(NavKey.everywhere)
            showRelations()
            m.openTopic?(saved.topics[0])
            check(r.savedRule==preset && search.searchField.stringValue==preset.query && Set(r.boardData.list.map(\.e.path))==paths,"favorite topic restores search and category in graph")
            showColumns()
            check(m.count==paths.count && m.query==preset.query,"favorite topic follows column navigation")
            m.toggleTopic(preset)
            check(m.shelf.topics.isEmpty && m.shelf.stars.isEmpty,"remove topic without favoriting its results")
            let folder=m.catalog.folders[roots[0]]!
            m.mark(folder)
            m.chooseMenu(NavKey.favorites)
            check(m.inFavoriteLibrary && m.favoriteResults.contains(where: \.folder) && selectionScope(visible:false).isEmpty && m.groups.isEmpty,"folder link remains separate from batch files")
            m.openSaved?(folder)
            check(m.sub==folder.path && m.favoriteFolder?.path==folder.path,"open favorite folder at the original directory")
            m.mark(folder)
            let priorFocus=m.focus,priorNotes=r.notes,priorShelf=m.shelf
            let brand=NavKey.tag("品牌","测试品牌")
            m.focus=[brand,folder.path,NavKey.tag("文件",keep.e.identity)]
            m.shelf.star(folder)
            m.shelf.star(keep.e)
            let query=RuleSet(query:"AI 应用")
            m.shelf.saveTopic(query)
            var sameName=query
            sameName.savedBranch=brand;sameName.savedSub=brand
            m.shelf.saveTopic(sameName)
            var notes=priorNotes
            notes.pinTopic("测试品牌",axis:"品牌")
            notes.pinTopic("ai 应用")
            notes.saved["自定义名称"]=query
            r.notes=notes
            let merged=m.favorites
            check(merged.count==5 && merged.filter{$0.id==query.favoriteID}.first?.title=="自定义名称","unified favorites merge legacy pins and duplicate rules, keep scope")
            check(merged.first?.tagKey==brand && merged[1].folder,"brand and directory have distinct actions")
            check(m.sidebarFavorites.count==4 && m.sidebarFavorites.allSatisfy{$0.file==nil},"legacy individual files stay off the sidebar")
            check(m.recentFavoriteFiles.compactMap(\.file).map(\.path)==[keep.e.path],"star popover only lists available files")
            let originalShelf=m.shelf
            var bulk=m.shelf
            for i in 1...100 {
                let path="missing-\(i)"
                bulk.star(Entry(identity:path,path:path,type:"file",id:i,name:path,parent:"",searchKey:"",modified:nil,bytes:nil))
            }
            m.shelf=bulk
            check(m.sidebarFavorites.count==4 && m.recentFavoriteFiles.count==1 && m.favorites.count==105,"offline files stay manageable without filling sidebar or quick access")
            m.shelf=originalShelf
            m.mark(keep.e,pin:true)
            check(m.shelf.pinned(keep.e.path) && m.sidebarFavorites.count==4,"pinning in favorites does not pin to sidebar")
            m.toggleSidebarFile(keep.e)
            m.shelf=try JSONDecoder().decode(Shelf.self,from:JSONEncoder().encode(m.shelf))
            check(m.sidebarFavorites.first?.file?.path==keep.e.path && m.favorites.count==5,"explicit sidebar pin survives restart without duplication")
            m.toggleSidebarFile(keep.e)
            check(m.shelf.pinned(keep.e.path) && m.sidebarFavorites.count==4 && m.favorites.count==5,"removing sidebar shortcut keeps star and pin")
            m.shelf=originalShelf
            m.shelf.star(dup.e)
            m.shelf.stars[m.shelf.stars.count-1].seen=Date(timeIntervalSinceNow:60)
            m.chooseMenu(NavKey.favorites)
            check(m.inFavoriteLibrary && m.favoriteResults.count==6 && m.favoriteResults.first?.file?.path==dup.e.path,"open all favorites newest first")
            m.favoriteView.category = .files
            check(selectionScope(visible:false).map(\.path)==[dup.e.path,keep.e.path],"files tab preserves visible selection order")
            m.highlight=keep.e.path
            check(singleSelection()?.path==keep.e.path,"single file keyboard actions in favorites")
            let copyBoard=NSPasteboard.withUniqueName()
            fileCopyBoard=copyBoard
            func copyKey(_ flags:NSEvent.ModifierFlags = .command)->NSEvent{
                NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"c",charactersIgnoringModifiers:"c",isARepeat:false,keyCode:8)!
            }
            func pastedFiles()->[String]{
                let files=copyBoard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL]
                return files?.map(\.path) ?? []
            }
            window.makeFirstResponder(nil)
            m.hoveredFile=dup.e.path
            check(handleKey(copyKey()) && pastedFiles()==[a.path] && copyBoard.string(forType:.string)==nil,"favorite command C copies selected attachment over hover")
            check(handleKey(copyKey([.command,.option])) && pastedFiles().isEmpty && copyBoard.string(forType:.string)==a.path,"option command C remains plain path")
            let editor=NSTextView(frame:.zero)
            window.contentView?.addSubview(editor)
            let revision=copyBoard.changeCount
            check(window.makeFirstResponder(editor) && !handleKey(copyKey()) && revision==copyBoard.changeCount,"text editing keeps native copy")
            window.makeFirstResponder(nil)
            editor.removeFromSuperview()
            showRelations()
            m.hoveredFile=nil
            check(handleKey(copyKey()) && pastedFiles()==[a.path],"favorite selection copies in graph without hover")
            let action = #selector(copySelectedFiles(_:))
            check(NSStringFromSelector(action)=="copy:" && responds(to:action),"Edit menu has a file copy responder")
            showColumns()
            m.selectFiles(selectionScope(visible:false))
            // The earlier cleanup test replaced b on disk. The old selection must fail intact.
            let oldError=m.onError,oldCatalog=m.catalog,oldRevision=copyBoard.changeCount
            var refused=false
            m.onError={_ in refused=true;return true}
            check(handleKey(copyKey()) && refused && oldRevision==copyBoard.changeCount,"stale selection never copies a replacement or a partial batch")
            m.onError=oldError
            m.catalog=Catalog(scanning:true)
            m.selectFiles(selectionScope(visible:false))
            check(handleKey(copyKey()) && pastedFiles().count==2 && Set(pastedFiles())==[a.path,b.path],"multi-selection copies each original once after refresh")
            m.catalog=oldCatalog
            fileCopyBoard = .general
            copyBoard.releaseGlobally()
            m.favoriteView.query="(1).txt"
            check(!m.batch.active && singleSelection()==nil && selectionScope(visible:false).map(\.path)==[dup.e.path],"search drops hidden selections")
            showRelations()
            check(m.inFavoriteLibrary && selectionScope(visible:true).map(\.path)==[dup.e.path],"graph mode respects favorite search")
            m.favoriteView.query=""
            m.favoriteView.category = .folders
            check(m.favoriteResults.map(\.id)==[merged[1].id] && selectionScope(visible:false).isEmpty,"folder tab never selects files")
            m.favoriteView.category = .topics
            check(m.favoriteResults.count==3 && selectionScope(visible:false).isEmpty,"topics include brand and saved rules")
            m.favoriteView.query="自定义"
            check(m.favoriteResults.map(\.id)==[query.favoriteID],"search by custom filter title")
            m.chooseMenu(NavKey.favorites)
            check(m.favoriteResults.count==6 && m.favoriteView==FavoriteViewState(),"reopen favorites clears category and keyword")
            m.favoriteView.grouped=true
            check(!m.inFavoriteLibrary && Set(r.boardData.list.map(\.e.path))==[keep.e.path,dup.e.path],"grouped favorites preserve graph navigation")
            m.resetFavorites()
            showColumns()
            let hiddenIndex=m.favorites.firstIndex{$0.file?.path==keep.e.path}
            let shortcuts=m.sidebarFavorites
            m.shiftFavorite(shortcuts[1],by:1)
            check(m.sidebarFavorites[2].id==shortcuts[1].id && m.favorites.firstIndex{$0.file?.path==keep.e.path}==hiddenIndex,"sidebar drag skips hidden files without changing their positions")
            m.shelf=originalShelf
            let named=merged.first{$0.id==query.favoriteID}!
            m.pinFavorite(named)
            check(m.favorites.first?.pinned==true && m.favorites.first?.id==named.id,"pin a named filter above the entire list")
            m.moveFavorites(IndexSet(integer:3),to:0,in:m.favorites)
            let ids=m.favorites.map(\.id)
            check(ids[0]==named.id && ids[1]==merged[2].id,"drag across types respects pin boundary")
            m.shelf=try JSONDecoder().decode(Shelf.self,from:JSONEncoder().encode(m.shelf))
            check(m.favorites.map(\.id)==ids && m.favorites.first?.pinned==true,"custom order and pins persist")
            m.openFavorite(m.favorites.first!)
            check(r.rule.query==query.query && search.searchField.stringValue==query.query,"open saved filter from favorites")
            m.removeFavorite(m.favorites.first!)
            check(!m.favorites.contains{$0.id==query.favoriteID} && m.favorites.contains{$0.id==sameName.favoriteID},"unstar removes duplicate references only")
            m.mark(folder)
            check(!m.focus.contains(folder.path) && !m.favorites.contains{$0.folder},"folder unstar clears old focus")
            m.focus=priorFocus;r.notes=priorNotes;m.shelf=priorShelf
            m.chooseMenu(NavKey.everywhere)
            m.shelf.star(keep.e)
            m.chooseMenu(NavKey.favorites)
            showRelations()
            check(r.boardData.list.map(\.e.path)==[keep.e.path],"favorites in graph match the shared sidebar")
            showColumns()
            check(m.branch==NavKey.favorites && m.count==1,"favorites survive mode switch")
            m.shelf.star(keep.e)
            m.chooseMenu(NavKey.everywhere)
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

extension Controller {
    func checkRecentUpdates(_ folder:URL,_ check:(Bool,String)->Void)throws {
        let calendar=Calendar.current
        let start=calendar.startOfDay(for:Date())
        let now=start.addingTimeInterval(3600)
        let edge=calendar.date(byAdding:.day,value:-6,to:start)!
        let old=edge.addingTimeInterval(-1)
        func row(_ path:String,_ created:Date?,_ modified:Date?)->Entry {
            Entry(identity:path,path:path,type:"file",id:0,name:(path as NSString).lastPathComponent,
                  parent:(path as NSString).deletingLastPathComponent,searchKey:normalized(path),
                  modified:modified,bytes:120,created:created)
        }
        let added=row(roots[1]+"/Demo/outputs/latest.pptx",now,now)
        let changed=row("Documents/earlier.pdf",old,start)
        let oldest=row("Documents/boundary.docx",edge,edge)
        let events=RecentUpdate.collect([oldest,changed,added,changed,
            row("Documents/old.pdf",old,old),row("Documents/unknown.pdf",nil,nil),
            row("Documents/~$temp.pptx",now,now),row("Documents/build/report.pdf",now,now),
            row(roots[1]+"/Demo/code.swift",now,now),row(roots[1]+"/Demo/README.md",now,now),
            row(roots[1]+"/Demo/work/temp/hidden.pptx",now,now),
            row(roots[1]+"/Demo/work/intermediate.pptx",now,now),
            row("Documents/Codex/project/work/slide.pptx",now,now),
            row("Documents/next.pdf",now.addingTimeInterval(1),nil)],now:now)
        check(events.map(\.id)==[added.path,changed.path,oldest.path],"seven calendar days, newest first, no duplicates or noise")
        let scratch=row(roots[1]+"/Demo/work/proxy.pptx",now,now)
        let final=row(roots[1]+"/Demo/work/outputs/final.pptx",now,now)
        check(RecentUpdate.collect([scratch,final],now:now).map(\.id)==[final.path],"hide project intermediates while preserving explicit output folders")
        check(events.map(\.added)==[true,false,true],"same-day creation vs later edit")
        check(!added.canGraph && events.first?.kind == .slides,"project presentation visible outside the graph index")
        let tomorrow=calendar.date(byAdding:.day,value:1,to:now)!
        check(RecentUpdate.collect([oldest,changed],now:tomorrow).map(\.id)==[changed.path],"midnight drops seventh day")
        let demo=folder.appendingPathComponent(roots[1]+"/"+UUID().uuidString)
        let output=demo.appendingPathComponent("outputs")
        try manager.createDirectory(at:output,withIntermediateDirectories:true)
        defer {try? manager.removeItem(at:demo)}
        let file=output.appendingPathComponent("sample.pptx")
        try Data("fixture".utf8).write(to:file)
        let m=model,previous=m.catalog,place=m.location,stack=m.stack,future=m.future
        let graph=browsing
        defer {
            m.finishSelection();m.updateFilter=UpdateFilter();m.catalog=previous
            m.location=place;m.stack=stack;m.future=future;m.rebuild()
            if graph {showRelations()}else{showColumns()}
        }
        m.catalog=Catalog(scanning:true)
        m.chooseMenu(NavKey.updates)
        guard let sample=m.updateRows().first(where:{$0.file.originalURL.path==file.path}) else{
            check(false,"scanned project output");return
        }
        check(sample.added && m.catalog.todayUpdates>0,"filesystem creation date and sidebar count")
        m.updateFilter.kind = .slides
        m.updateFilter.status = .added
        m.highlight=sample.id
        showRelations()
        check(m.inUpdates && singleSelection()?.path==sample.id && selectionScope(visible:true).contains{$0.path==sample.id},"graph uses filtered timeline for keyboard and selection")
        let board=NSPasteboard.withUniqueName(),prior=fileCopyBoard
        fileCopyBoard=board
        defer {fileCopyBoard=prior;board.releaseGlobally()}
        window.makeFirstResponder(nil)
        let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,
                                 windowNumber:window.windowNumber,context:nil,characters:"c",
                                 charactersIgnoringModifiers:"c",isARepeat:false,keyCode:8)!
        check(handleKey(key),"timeline handles command C")
        let pasted=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL]
        check(pasted?.map(\.path)==[file.path],"timeline copies selected file as attachment")
        showColumns()
        check(m.inUpdates && m.updateFilter.kind == .slides && singleSelection()?.path==sample.id,"switch views keeps file type and selection")
        m.beginSelection()
        m.updateFilter.status = .changed
        check(!m.batch.active && singleSelection()==nil && !selectionScope(visible:false).contains{$0.path==sample.id},"filter change clears hidden selection")
        m.chooseMenu(NavKey.recent)
        check(!m.inUpdates && !m.virtualItems().contains{$0.path==sample.id},"recently used stays separate")
    }
}
