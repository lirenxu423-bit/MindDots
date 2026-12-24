import AppKit
import WebKit
import QuickLookUI
import UniformTypeIdentifiers

extension Controller {
    func testLive() {
        guard let fixture else{return}
        let m=model
        m.complete=nil
        func check(_ message:String,_ ok:Bool){
            print(ok ? "PASS":"FAIL",message)
            fflush(stdout)
            if !ok {NSApp.terminate(nil)}
        }
        check("real FSEvents subscription",m.watching)
        showColumns()
        let dir=roots[0]+"/10_项目/测试A"
        let original=dir+"/原始文件.txt"
        let relocated=roots[1]+"/样例/改名.txt"
        let a=fixture.appendingPathComponent(original),b=fixture.appendingPathComponent(relocated)
        let newFolder=roots[0]+"/10_项目/新文件夹"
        let fresh=fixture.appendingPathComponent(newFolder)
        DispatchQueue.main.asyncAfter(deadline:.now()+16){print("FAIL live timeout");fflush(stdout);NSApp.terminate(nil)}
        let start=Date()
        m.complete={ [weak self] in
            guard let self,let file=m.catalog.lookup[original],let parent=m.catalog.lookup[dir] else{return}
            m.complete=nil
            print("event delay",Date().timeIntervalSince(start))
            check("add nested files in columns",m.catalog.lookup[original]?.parent==dir)
            check("timeline refreshes on file event",m.catalog.updates.contains{$0.id==original})
            m.mark(parent);m.mark(file,pin:true);m.visit(file);m.visit(file)
            check("pin and deduplicate",m.shelf.stars.first?.path==original && m.shelf.stars[0].pinned && m.shelf.recent.count==1)
            let suite="test.mindmyfiles."+UUID().uuidString
            let defaults=UserDefaults(suiteName:suite)!
            m.shelf.write(defaults)
            check("saved shelf",Shelf.read(defaults)==m.shelf)
            defaults.removePersistentDomain(forName:suite)
            let ns=m.dragItem(file,at:.zero)?.item as? NSURL
            let board=NSPasteboard.withUniqueName()
            let ok=board.writeObjects([ns!])
            let output=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL]
            check("native pasteboard transfer",ok && output?.first?.path==a.path)
            m.copyFile(file,to:board)
            check("copy as file",board.string(forType:.fileURL)==a.absoluteString)
            board.releaseGlobally()
            self.starButton.performClick(nil)
            check("favorite toolbar button",self.popover.isShown)
            self.popover.close()
            self.showColumns()
            self.recentButton.performClick(nil)
            check("recents toolbar button",self.popover.isShown && self.shelfRecent)
            self.popover.close()
            m.openSaved?(parent)
            check("saved folder in columns",m.sub==dir && m.favoriteFolder?.path==dir)
            let refresh=m.refreshTopics
            var refreshed=false
            DispatchQueue.main.async{m.refreshTopics={refreshed=true}}
            m.hoveredFile=original
            self.window.makeFirstResponder(nil)
            let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:self.window.windowNumber,context:nil,characters:" ",charactersIgnoringModifiers:" ",isARepeat:false,keyCode:49)!
            let handled=self.handleKey(event)
            check("space opens native Quick Look",handled && self.previewer.panel?.isVisible==true && (self.previewer.quick?.previewItem as? NSURL)?.path==a.path)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.65){
                self.model.refreshTopics=refresh
                check("preview keeps the existing graph",!refreshed)
                check("space closes preview",self.handleKey(event) && self.previewer.panel?.isVisible != true)
                check("recents include preview",m.shelf.recent.first?.path==original)
                m.complete={
                    guard let updated=m.catalog.lookup[relocated],m.catalog.lookup[newFolder] != nil else{return}
                    m.complete=nil
                    check("move, rename and new folder",m.catalog.lookup[original]==nil && m.groups.isEmpty)
                    check("favorites follow moved file",m.shelf.pinned(relocated) && m.shelf.recent.first?.path==relocated)
                    m.search("改名")
                    check("search after move",m.groups.flatMap{$0.files}.contains{$0.path==relocated})
                    m.hoveredFile=relocated
                    self.window.makeFirstResponder(nil)
                    check("search space preview",self.handleKey(event) && self.previewer.current?.path==b.path)
                    self.previewer.close()
                    m.mark(updated,pin:true)
                    check("unpin retains favorite",m.shelf.contains(relocated) && !m.shelf.pinned(relocated))
                    m.mark(updated)
                    check("remove favorite",!m.shelf.contains(relocated))
                    m.search("")
                    m.openSaved?(m.catalog.folders[roots[0]]!)
                    check("favorite opens root in columns",m.sub==roots[0] && !self.browsing)
                    m.openSaved?(parent)
                    check("favorite opens nested folder",m.sub==dir)
                    m.complete={
                        guard m.catalog.lookup[relocated]==nil && m.catalog.lookup[newFolder]==nil else{return}
                        m.complete=nil
                        check("deletion preserves navigation",m.sub==dir && m.groups.isEmpty)
                        Task { @MainActor in
                            do { try await self.checkHTML(fixture,check:check) }
                            catch { print("FAIL HTML preview",error);fflush(stdout);exit(32) }
                            print("LIVE TESTS COMPLETE");fflush(stdout)
                            NSApp.terminate(nil)
                        }
                    }
                    try! manager.removeItem(at:b)
                    try! manager.removeItem(at:fresh)
                }
                try! manager.createDirectory(at:b.deletingLastPathComponent(),withIntermediateDirectories:true)
                try! manager.createDirectory(at:fresh,withIntermediateDirectories:true)
                try! manager.moveItem(at:a,to:b)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25){
            try! manager.createDirectory(at:a.deletingLastPathComponent(),withIntermediateDirectories:true)
            try! "MindDots · 本机预览验证".write(to:a,atomically:true,encoding:.utf8)
        }
    }
    @MainActor
    private func checkHTML(_ folder: URL, check: (String,Bool)->Void) async throws {
        let file=folder.appendingPathComponent("deck.HTML")
        let css=folder.appendingPathComponent("theme.css")
        try "body{margin:0}main{width:1600px;height:3600px}".write(to:css,atomically:true,encoding:.utf8)
        try """
        <!doctype html><meta charset="utf-8"><link rel="stylesheet" href="theme.css">
        <main><button onclick="document.title='next'">Next</button></main>
        <script>document.title='ready'</script>
        """.write(to:file,atomically:true,encoding:.utf8)
        let doc=PreviewDocument(file:file)
        let link=folder.appendingPathComponent("alias.css")
        try manager.createSymbolicLink(at:link,withDestinationURL:css)
        let base=PreviewDocument.entry
        check("HTML local asset boundaries",doc.resource(base.deletingLastPathComponent().appendingPathComponent("alias.css"))==nil &&
              doc.resource(URL(string:"https://example.org/style.css")!)==nil &&
              doc.resource(URL(string:"minddots-preview://local/%2E%2E%2Fother.css")!)==nil &&
              doc.resource(URL(string:"minddots-preview://local/hidden.txt")!)==nil)
        previewer.show(file,parent:window,book:nil,open:{})
        defer {previewer.close()}
        guard let html=previewer.html,let panel=previewer.panel else{throw AtlasError("missing HTML preview")}
        for _ in 0..<100 {
            if html.web.title=="ready", !html.web.isLoading, html.web.pageZoom<1 {break}
            try await Task.sleep(nanoseconds:40_000_000)
        }
        let fitted=html.web.pageZoom
        // The CSS viewport excludes the space reserved for a non-overlay scrollbar.
        let viewport=try await html.web.evaluateJavaScript("document.documentElement.clientWidth") as? NSNumber
        check("HTML fits fixed width with relative stylesheet",html.web.title=="ready" && fitted<1 && abs((viewport?.doubleValue ?? 0)-1600)<2)
        let blocked:Bool=await withCheckedContinuation { continuation in
            html.web.callAsyncJavaScript("try { await fetch('data:text/plain,probe'); return false } catch { return true }",arguments:[:],in:nil,in:.page) { result in
                continuation.resume(returning:(try? result.get()) as? Bool==true)
            }
        }
        check("HTML preview enforces connect-src policy",blocked)
        let scrolled=try await html.web.evaluateJavaScript("window.scrollTo(0,500);document.querySelector('button').click();window.scrollY>100 && document.title==='next'")
        check("HTML scroll and slide controls",scrolled as? Bool==true)
        func sendKey(_ char:String,_ code:UInt16)->Bool{
            let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,windowNumber:panel.windowNumber,context:nil,characters:char,charactersIgnoringModifiers:char,isARepeat:false,keyCode:code)!
            return handleKey(key)
        }
        check("HTML zoom in",sendKey("=",24) && html.web.magnification>1)
        check("HTML zoom out",sendKey("-",27) && sendKey("-",27) && html.web.magnification<1)
        check("HTML reset",sendKey("0",29) && html.web.magnification==1)
        previewer.close()
        check("HTML preview released on close",previewer.html==nil && previewer.panel==nil)
    }
}
