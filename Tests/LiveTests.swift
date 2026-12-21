import AppKit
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
                        print("LIVE TESTS COMPLETE");fflush(stdout)
                        NSApp.terminate(nil)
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
}
