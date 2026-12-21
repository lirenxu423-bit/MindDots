import AppKit
extension Controller {
    func checkFileSelection(_ original:URL,_ ck:(Bool,String)->Void)throws{
        guard testing,let fixture,original.path.hasPrefix(fixture.path+"/") else{exit(64)}
        let m=model,r=relation
        let files=m.groups.flatMap(\.files)
        guard let local=files.first(where:{$0.originalURL.path==original.path}),
              let alias=files.first(where:{$0.isShortcut}),
              let remote=files.first(where:{$0.origin == .desktop}),
              let blocked=files.first(where:{$0.origin == .documents}),
              files.allSatisfy({$0.originalURL.path.hasPrefix(fixture.path+"/")}) else{exit(65)}
        let ordered=[local,alias,remote,blocked]
        var selection=FileSelection()
        selection.anchor=local.identity
        selection.select(remote,.command,order:ordered)
        ck(selection.rows.count==2 && selection.has(local) && selection.has(remote),"command extends single selection")
        selection.select(local,.shift,order:ordered)
        ck(selection.rows.count==3 && selection.has(alias),"shift selects inclusive range")
        selection.select(alias,.command,order:ordered)
        ck(selection.rows.count==2 && !selection.has(alias),"command deselect")
        m.selectFiles(ordered+[local])
        ck(m.batch.rows.count==4 && r.marked.count==4,"dedup across branches")
        m.selectFiles([local,alias],asGroup:true)
        ck(m.batch.rows.count==2 && m.batch.has(remote),"deselect group only")
        m.finishSelection()
        ck(m.batch.rows.isEmpty && !m.batch.active && r.marked.isEmpty,"escape clears both modes")
        ck(selectionScope(visible:false).count==files.count,"all columns in selection scope")
        m.selectFiles(ordered)
        showRelations()
        ck(m.batch.rows.count==4 && selectionScope(visible:false).count==files.count,"same scope keeps graph selection")
        r.graphMode=false
        ck(m.batch.rows.count==4 && selectionScope(visible:false).count==files.count,"same scope keeps list selection")
        showColumns()
        ck(m.batch.rows.count==4,"same scope keeps column selection")
        r.graphMode=true
        m.finishSelection()
        let board=NSPasteboard.withUniqueName()
        m.copyFiles(ordered,board:board)
        ck(board.pasteboardItems?.count==4,"batch clipboard")
        let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL]
        ck(urls?.map(\.path)==ordered.map{$0.originalURL.path},"clipboard contains original file URLs")
        board.releaseGlobally()
        var box=MarqueeRows()
        box.record(local,NSRect(x:0,y:0,width:80,height:30))
        box.record(local,NSRect(x:100,y:0,width:80,height:30))
        box.record(remote,NSRect(x:100,y:34,width:80,height:30))
        let hit=box.selection(in:NSRect(x:70,y:10,width:42,height:28),seed:FileSelection())
        ck(hit.rows.count==2 && hit.has(local) && hit.has(remote),"cross-column marquee deduplicates")
        let small=box.selection(in:NSRect(x:108,y:50,width:1,height:80),seed:FileSelection())
        ck(small.rows.count==1 && small.has(remote),"shrinking marquee removes old hits")
        box.record(blocked,NSRect(x:100,y:1200,width:80,height:30))
        let extended=box.selection(in:NSRect(x:101,y:1200,width:1,height:10),seed:hit)
        ck(extended.rows.count==3 && extended.has(blocked),"command marquee keeps seed")
        ck(box.selection(in:NSRect(x:106,y:12,width:1,height:1210),seed:FileSelection()).rows.count==3,"marquee retains offscreen rows")
        m.starFiles([local,remote])
        ck(m.shelf.contains(local.path) && m.shelf.contains(remote.path),"batch star")
        m.undoFiles()
        ck(!m.shelf.contains(local.path) && !m.shelf.contains(remote.path),"undo star")
        m.classifyFiles([local,remote],as:"临时分类")
        ck([local,remote].allSatisfy{m.insights.policy.locked[$0.identity]=="临时分类"},"batch classification")
        m.undoFiles()
        ck([local,remote].allSatisfy{m.insights.policy.locked[$0.identity]==nil},"undo classification")
        let tag=Edge("主题","选择测试","")
        m.tagFiles([local,remote],edge:tag,add:true)
        ck([local,remote].allSatisfy{r.notes.plus[$0.identity]?.contains(where:{$0.id==tag.id})==true},"batch tag")
        m.tagFiles([local,remote],edge:tag,add:false)
        ck([local,remote].allSatisfy{r.notes.minus[$0.identity]?.contains(tag.id)==true},"unlink preserves original")
        m.undoFiles()
        ck([local,remote].allSatisfy{r.notes.plus[$0.identity]?.contains(where:{$0.id==tag.id})==true},"undo unlink")
        ck(!m.trashEnabled(.desktop) && m.diskPlan(ordered).eligible.count==2,"external trash off by default")
        m.setTrashGrant(.desktop,true)
        ck(m.diskPlan(ordered).eligible.count==3 && (try? m.trashURL(blocked))==nil,"authorization isolated by source")
        let saved=m.sources
        m.sources.paths[Origin.desktop.rawValue]=fixture.appendingPathComponent("Changed").path
        ck((try? m.trashURL(remote))==nil,"changing source invalidates authorization")
        m.sources=saved
        let externalUndo=try m.diskStep(remote,to:nil)
        ck(!manager.fileExists(atPath:remote.originalURL.path) && diskIdentity(externalUndo.from)==remote.identity,"authorized external fixture in Trash")
        try externalUndo.restore()
        ck(diskIdentity(remote.originalURL)==remote.identity,"restore external fixture")
        m.setTrashGrant(.desktop,false)
        ck((try? m.trashURL(remote))==nil,"revocation enforced again")
        let shortcutUndo=try m.diskStep(alias,to:nil)
        ck(diskIdentity(original)==local.identity && diskIdentity(shortcutUndo.from)==alias.identity,"shortcut trash preserves target")
        try shortcutUndo.restore()
        let localUndo=try m.diskStep(local,to:nil)
        try "collision".write(to:original,atomically:true,encoding:.utf8)
        ck((try? localUndo.restore())==nil && (try? m.trashURL(local))==nil,"restore never overwrites replacement, stale selection denied")
        try manager.removeItem(at:original)
        try localUndo.restore()
        ck(diskIdentity(original)==local.identity,"original restored")
        var hidden=saved
        hidden.hiddenFiles=[remote.identity]
        let hiddenCatalog=Catalog(scanning:true,sources:hidden)
        ck(hiddenCatalog.lookup[remote.path]==nil && diskIdentity(remote.originalURL)==remote.identity,"exclusion leaves external file intact")
        let newFolder=original.deletingLastPathComponent().appendingPathComponent("批量测试")
        try manager.createDirectory(at:newFolder,withIntermediateDirectories:false)
        let catalog=Catalog(scanning:true,sources:saved)
        guard let dir=catalog.folders[LibraryDisk.relative(newFolder)!] else{exit(66)}
        let pasted=try LibraryDisk.pasteCopy(original,identity:local.identity,to:dir)
        ck(diskIdentity(original)==local.identity && diskIdentity(pasted) != local.identity && manager.contentsEqual(atPath:pasted.path,andPath:original.path),"paste copies local file without moving")
        ck((try? LibraryDisk.pasteCopy(original,identity:local.identity,to:dir))==nil,"paste never overwrites")
        ck((try? LibraryDisk.pasteCopy(alias.originalURL,identity:alias.identity,to:dir))==nil,"paste does not follow alias")
        ck((try? LibraryDisk.pasteCopy(remote.originalURL,identity:"stale",to:dir))==nil,"paste rejects changed identity")
        let outside=manager.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString+".txt")
        try "paste test".write(to:outside,atomically:true,encoding:.utf8)
        defer{try? manager.removeItem(at:outside)}
        let outsideID=diskIdentity(outside)
        let imported=try LibraryDisk.pasteCopy(outside,identity:outsideID,to:dir)
        ck(diskIdentity(outside)==outsideID && diskIdentity(imported) != outsideID,"paste keeps external original")
        try manager.removeItem(at:imported)
        try manager.removeItem(at:pasted)
        let moveUndo=try m.diskStep(local,to:dir)
        ck(diskIdentity(moveUndo.from)==local.identity,"batch move into library")
        try moveUndo.restore()
        try manager.removeItem(at:newFolder)
        ck(diskIdentity(original)==local.identity,"undo move")
    }
}
