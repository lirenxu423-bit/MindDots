import AppKit

extension Controller {
    func sampleTest() {
        model.complete = nil
        guard testing, let fixture else { exit(40) }
        let m = model, r = relation
        m.learning.connect(r,m)
        let samples = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Samples")
        let folder = fixture.appendingPathComponent("Examples")
        do {
            try manager.copyItem(at:samples,to:folder)
            var sources = Sources.load()
            guard sources.rootsForScan().isEmpty else { exit(41) }
            sources.paths[Origin.documents.rawValue] = folder.path
            sources.excludedNames.remove(Origin.documents.rawValue)
            m.sources = sources
            m.catalog = Catalog(scanning:true,sources:sources)
            r.finish(try indexDocs(m.catalog.items,r.storage!,[:]))
            m.updateTopics(r.docs)
            m.chooseMenu(NavKey.everywhere)
            guard r.docs.count == 12, r.docs.allSatisfy({$0.e.isExternal}) else { print("FAIL sample library",r.docs.count); exit(42) }
            let brand=NavKey.tag("品牌","青岚咖啡")
            m.focus=[brand,NavKey.tag("品牌","星屿茶社")]
            m.chooseMenu(brand)
            search.searchField.stringValue="方案"
            updateSearch()
            let paths=Set(m.groups.flatMap{$0.files.map(\.path)})
            showRelations()
            guard !paths.isEmpty,m.selectedSidebar==brand,Set(r.boardData.list.map(\.e.path))==paths else {print("FAIL pinned search to graph");exit(50)}
            showColumns()
            guard m.selectedSidebar==brand,m.query=="方案",m.count==paths.count else {print("FAIL pinned search to columns");exit(51)}
            print("PASS pinned brand with search across modes",paths.count)
            m.chooseMenu(NavKey.everywhere)
            m.search("青岚咖啡")
            guard m.count >= 3 else { print("FAIL sample retrieval"); exit(43) }
            print("PASS sample library, local results", m.count)
            m.search("")
            showRelations()
            r.graphMode = true
            r.board.display(0)
            let previous=m.shelf
            for d in r.docs {m.shelf.star(d.e)}
            guard m.recentFavoriteFiles.count==10,m.sidebarFavorites.count==2,
                  m.favorites.count==14 else {print("FAIL sample favorites");exit(52)}
            print("PASS twelve files keep two sidebar topics and ten quick files")
            m.shelf=previous
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            Task { @MainActor in
                try? await Task.sleep(for:.milliseconds(850))
                let data = r.boardData
                guard data.branches.count >= 3 else { print("FAIL sample groups"); exit(47) }
                print("PASS sample groups", data.branches.count)
                for branch in data.branches {
                    if let file = branch.items.first(where:{$0.title.contains("青岚咖啡") && $0.title.contains("小红书方案")}) {
                        r.board.select(branch.id,file.id)
                        let scene = BoardScene(data,r.board.options,r.board.pick)
                        guard scene.matches.count >= 2, r.prefs.calls == 0 else {print("FAIL sample matches");exit(44)}
                        print("PASS sample links",scene.matches.count)
                        try? await Task.sleep(for:.milliseconds(600))
                        if let view = window.contentView?.superview, let image = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                            window.displayIfNeeded()
                            view.cacheDisplay(in:view.bounds,to:image)
                            guard let png = image.representation(using:.png,properties:[:]) else {exit(48)}
                            do { try png.write(to:URL(fileURLWithPath:"build/preview.png")) }
                            catch { print("FAIL sample preview",error); exit(49) }
                        }
                        finishTests()
                        return
                    }
                }
                print("FAIL example document missing"); exit(45)
            }
        } catch { print("FAIL samples",error); exit(46) }
    }
}
