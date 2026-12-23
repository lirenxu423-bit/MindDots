import AppKit
import SwiftUI
import ServiceManagement

let args=CommandLine.arguments
// Release preflight runs in a fresh process, without UI, cached session or HTTP.
if args == [args[0], "--check-deepseek-access"] {
    do {
        try Vault.check()
        print("DeepSeek 钥匙串可静默访问，未测试网络。")
        exit(0)
    } catch {print(error.localizedDescription)}
    print("DeepSeek 钥匙串未通过新进程授权检查。")
    exit(12)
}
let login=SMAppService.mainApp
if args.contains("--login-status") || args.contains("--enable-login") {
    if args.contains("--enable-login") && (login.status == .notRegistered || login.status == .notFound) {
        do {try login.register()} catch {print("Login error:",error as NSError)}
    }
    print("Login status:",login.status.rawValue,login.status == .enabled ? "enabled" : "inactive")
    exit(login.status == .enabled ? 0 : 1)
}

@MainActor
final class Controller:NSObject,NSApplicationDelegate,NSWindowDelegate,NSToolbarDelegate,NSSearchFieldDelegate {
    #if DISTRIBUTION
    private lazy var updates = AppUpdates()
    #endif
    let model=Model()
    let relation=Relations()
    var pendingGraph:Entry?
    var pendingRule=RuleSet()
    var browsing=false
    lazy var browser:NSHostingController<Browse>={
        let h=NSHostingController(rootView:Browse(r:relation,model:model))
        h.sizingOptions=[]
        return h
    }()
    private var columnItems=[NSSplitViewItem]()
    private lazy var graphItem=NSSplitViewItem(viewController:browser)
    private var middleWidth:CGFloat=255
    // Keep the sidebar controller, selection, expansion and scroll position alive.
    private func swapContent(graph:Bool){
        if model.batch.active {
            // A mode switch may narrow the scope. Never keep invisible items selected.
            let available=Set(selectionScope(visible:false).map(\.selectionID))
            if !available.isSuperset(of:model.batch.rows.keys) {model.finishSelection()}
        }
        let splitView=split.splitView
        let width=sidebarWidth()
        if graph {
            columnItems=Array(split.splitViewItems.dropFirst())
            middleWidth=columnItems[0].viewController.view.frame.width
            for item in columnItems.reversed(){split.removeSplitViewItem(item)}
            split.addSplitViewItem(graphItem)
        } else {
            split.removeSplitViewItem(graphItem)
            for item in columnItems {split.addSplitViewItem(item)}
        }
        splitView.layoutSubtreeIfNeeded()
        if width>0 {splitView.setPosition(width,ofDividerAt:0)}
        if !graph {splitView.setPosition(width+middleWidth+splitView.dividerThickness,ofDividerAt:1)}
    }
    private func sidebarWidth()->CGFloat {
        guard let first=split.splitViewItems.first,!first.isCollapsed else{return 0}
        return first.viewController.view.frame.width
    }
    func browserNav(){
        guard browsing else{return}
        previousItem?.isEnabled = !relation.stack.isEmpty || !model.stack.isEmpty || model.searchActive
        nextItem?.isEnabled = !relation.forward.isEmpty || !model.future.isEmpty
        if typingTask==nil && !composingText && search.searchField.stringValue.trimmingCharacters(in:.whitespacesAndNewlines) != relation.rule.query {
            search.searchField.stringValue=relation.rule.query
        }
    }
    @objc func settings(){
        showMap();showRelations()
        DispatchQueue.main.async {self.relation.pane = .settings}
    }
    @objc func showRelations(){
        mode.selectedSegment=2
        guard !browsing else{return}
        let frame=window.frame
        browsing=true;model.hoveredFile=nil
        swapContent(graph:true)
        window.setFrame(frame,display:false)
        window.contentView?.layoutSubtreeIfNeeded()
        browserNav()
        if !testing {UserDefaults.standard.set(true,forKey:"Relations6")}
    }
    var window:NSWindow!
    let previewer=FilePreview()
    var keyMonitor:Any?
    var fileCopyBoard:NSPasteboard = .general
    let popover=NSPopover()
    var shelfRecent=false
    let starButton=NSButton()
    let recentButton=NSButton()
    var fallbackTimer:Timer?
    lazy var watcher=LibraryWatcher{[weak self] in self?.model.refresh()}
    let split=NSSplitViewController()
    var menuItem:NSStatusItem?
    let toolbar=NSToolbar(identifier:"MapToolbar")
    var typingTask:Task<Void,Never>?
    let search=NSSearchToolbarItem(itemIdentifier:.init("query"))
    var previousItem:NSToolbarItem?
    var nextItem:NSToolbarItem?
    var background=false
    let mode=ModeSwitch(frame:NSRect(x:0,y:0,width:226,height:32))
    @objc func selectMode(){if mode.selectedSegment==2 {showRelations()}else{showColumns()}}
    @objc func showColumns(){
        pendingGraph=nil
        mode.selectedSegment=0
        guard browsing else{return}
        browsing=false
        if !testing {UserDefaults.standard.set(false,forKey:"Relations6")}
        let frame=window.frame
        model.hoveredFile=nil
        syncColumns()
        swapContent(graph:false)
        window.setFrame(frame,display:false)
        window.contentView?.layoutSubtreeIfNeeded()
    }

    func applicationWillFinishLaunching(_ notification:Notification) {
        let event=NSAppleEventManager.shared().currentAppleEvent
        background=args.contains("--background") || event?.paramDescriptor(forKeyword:AEKeyword(keyAELaunchedAsLogInItem)) != nil
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        if launchEvent?.paramDescriptor(forKeyword:AEKeyword(keyAELaunchedAsLogInItem)) != nil {
            background=true
        }
        if let fixture {
            for name in roots {try! manager.createDirectory(at:fixture.appendingPathComponent(name),withIntermediateDirectories:true)}
        }
        buildMenu()
        enableMenuBar()
        buildWindow()
        model.updateToolbar={ [weak self] in
            guard let self=self else{return}
            if self.browsing {self.browserNav();return}
            let current=self.model
            self.previousItem?.isEnabled = !current.stack.isEmpty || current.searchActive
            self.nextItem?.isEnabled = !current.future.isEmpty && !current.searchActive
            if self.typingTask==nil && !self.composingText && current.query.isEmpty && !self.search.searchField.stringValue.isEmpty {
                self.search.searchField.stringValue=""
                if !self.relation.rule.query.isEmpty {self.relation.typing("")}
            }
        }
        model.onError={ [weak self] text in
            guard let self, self.browsing else{return false}
            let alert=NSAlert()
            alert.messageText="MindDots"
            alert.informativeText=text
            alert.beginSheetModal(for:self.window)
            return true
        }
        if !testing || args.contains("--harness-check") {model.learning.connect(relation,model)}
        model.refreshTopics={ [weak self] in guard let self,!self.relation.docs.isEmpty else{return};self.model.updateTopics(self.relation.docs);self.model.learning.schedule() }
        relation.onMemberships={ [weak self] docs in self?.model.receiveIndex(docs) }
        routeModules()
        configureTools()
        relation.navChanged={ [weak self] in
            guard let self,self.browsing else{return}
            self.browserNav()
        }
        relation.changed={ [weak self] in
            guard let self else{return}
            self.cancelTyping()
            self.syncColumns()
        }
        if !testing || args.contains("--test-index") {model.indexed={ [weak self] rows in self?.relation.update(rows) }}
        if !testing {
            for folder in roots {
                do { try manager.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true) }
                catch { relation.notice = "无法建立应用资料库，请检查文件夹权限。" }
            }
            let home=root.appendingPathComponent(roots[0])
            if manager.fileExists(atPath:home.path) && !manager.fileExists(atPath:root.appendingPathComponent(inbox).path) {
                do{try manager.createDirectory(at:root.appendingPathComponent(inbox),withIntermediateDirectories:false)}
                catch{relation.notice="无法创建存入目录，请检查资料库权限。"}
            }
        }
        if !testing && !background && args.count==3 && args[1]=="--ask" {
            let question=args[2]
            relation.onLoaded={ [weak self] in
                guard let self else{return}
                self.relation.onLoaded=nil
                self.showRelations()
                self.relation.show(RuleSet(query:question,intent:true))
                self.relation.ask()
            }
        }
        if !testing && ((UserDefaults.standard.object(forKey:"Relations6") as? Bool) ?? false){showRelations()}
        if testing {
            #if TEST_BUILD
            model.complete = { [weak self] in
                if args.contains("--sample-test") { self?.sampleTest() }
                else if args.contains("--extra-tests") { self?.extraTests() }
                else if args.contains("--sources-test") { self?.sourceTests() }
                else { self?.testLive() }
            }
            window.orderFrontRegardless()
            #endif
        } else if !background {
            showMap()
            if UserDefaults.standard.data(forKey: Sources.storageKey) == nil {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    let alert = NSAlert()
                    alert.messageText = "欢迎使用 MindDots"
                    alert.informativeText = "选择文件夹，MindDots 会在本机建立只读索引，把分散的方案、需求和复盘关联起来。原件留在原处，随时可在「收录范围」调整来源。"
                    alert.addButton(withTitle: "选择文件夹")
                    alert.addButton(withTitle: "稍后再说")
                    if alert.runModal() == .alertFirstButtonReturn { self.model.selectFolder(.documents) }
                    if UserDefaults.standard.data(forKey: Sources.storageKey) == nil {
                        UserDefaults.standard.set(try? JSONEncoder().encode(self.model.sources), forKey: Sources.storageKey)
                    }
                }
            }
        }
        if !testing && !background && args.contains("--connect-deepseek") {
            showRelations()
            relation.connectKey(interactive:false,setup:true)
        }
        if testing || background {model.refresh()}
    }
    func buildMenu(){
        let bar=NSMenu()
        func submenu(_ name:String)->NSMenu{
            let item=bar.addItem(withTitle:name,action:nil,keyEquivalent:"")
            let menu=NSMenu(title:name)
            item.submenu=menu
            return menu
        }
        let main=submenu("MindDots")
        main.addItem(withTitle:"关于MindDots",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        main.addItem(withTitle:"智能分析设置…",action:#selector(settings),keyEquivalent:",").target=self
        #if DISTRIBUTION
        updates.add(to: main)
        #endif
        main.addItem(.separator())
        main.addItem(withTitle:"隐藏MindDots",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        main.addItem(withTitle:"退出MindDots",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file=submenu("文件")
        file.addItem(withTitle:"打开资料库",action:#selector(openLibrary),keyEquivalent:"o").target=self
        file.addItem(withTitle:"关闭窗口",action:#selector(closeWindow),keyEquivalent:"w").target=self
        let edit=submenu("编辑")
        for (title,selector,key) in [("撤销","undo:","z"),("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {
            edit.addItem(withTitle:title,action:Selector(selector),keyEquivalent:key)
        }
        edit.addItem(withTitle:"搜索资料",action:#selector(find),keyEquivalent:"f").target=self
        let view=submenu("显示")
        view.addItem(withTitle:"三栏浏览",action:#selector(showColumns),keyEquivalent:"1").target=self
        view.addItem(withTitle:"关联图谱",action:#selector(showRelations),keyEquivalent:"5").target=self
        view.addItem(.separator())
        view.addItem(withTitle:"我的收藏",action:#selector(favorites(_:)),keyEquivalent:"3").target=self
        view.addItem(withTitle:"最近访问",action:#selector(recents(_:)),keyEquivalent:"4").target=self
        view.addItem(.separator())
        for (title,action,key) in [("后退",#selector(back),"["),("前进",#selector(forward),"]"),("刷新",#selector(refresh),"r")] {
            view.addItem(withTitle:title,action:action,keyEquivalent:key).target=self
        }
        let windows=submenu("窗口")
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"缩放",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        NSApp.windowsMenu=windows
        NSApp.mainMenu=bar
    }
    func buildWindow(){
        let frame=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1470,height:860)
        let width=min(1350,frame.width-60),height=min(800,frame.height-58)
        let libraryView=NSHostingController(rootView:Sidebar(model:model,relation:relation))
        let topicsView=NSHostingController(rootView:Topics(model:model))
        let filesView=NSHostingController(rootView:Documents(model:model))
        libraryView.sizingOptions=[]
        topicsView.sizingOptions=[]
        filesView.sizingOptions=[]
        let sidebar=NSSplitViewItem(sidebarWithViewController:libraryView)
        sidebar.minimumThickness=186
        sidebar.maximumThickness=290
        sidebar.preferredThicknessFraction=0.17
        sidebar.canCollapse=true
        let topics=NSSplitViewItem(contentListWithViewController:topicsView)
        topics.minimumThickness=186
        topics.maximumThickness=380
        topics.preferredThicknessFraction=0.195
        topics.canCollapse=false
        let detail=NSSplitViewItem(viewController:filesView)
        detail.minimumThickness=480
        split.splitView.isVertical=true
        split.splitView.dividerStyle = .thin
        split.addSplitViewItem(sidebar)
        split.addSplitViewItem(topics)
        split.addSplitViewItem(detail)
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:width,height:height),styleMask:[.titled,.resizable,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.contentViewController=split
        window.delegate=self
        window.isReleasedWhenClosed=false
        window.title="MindDots"
        window.toolbarStyle = .unified
        window.minSize=NSSize(width:900,height:530)
        toolbar.delegate=self
        toolbar.displayMode = .iconOnly
        window.toolbar=toolbar
        window.setFrame(NSRect(x:frame.midX-width/2,y:frame.midY-height/2,width:width,height:height),display:false)
        if !testing {window.setFrameAutosaveName("LibraryMapMain")}
        split.splitView.layoutSubtreeIfNeeded()
        split.splitView.setPosition(min(218,window.frame.width*0.20),ofDividerAt:0)
        split.splitView.setPosition(min(473,window.frame.width*0.41),ofDividerAt:1)
    }
    func toolbarDefaultItemIdentifiers(_ toolbar:NSToolbar)->[NSToolbarItem.Identifier]{
        [.toggleSidebar,.sidebarTrackingSeparator,.init("back"),.init("forward"),.init("mode"),.flexibleSpace,.init("favorites"),.init("recent"),.init("library"),.init("refresh"),.init("query")]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar:NSToolbar)->[NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
    func toolbar(_ toolbar:NSToolbar,itemForItemIdentifier id:NSToolbarItem.Identifier,willBeInsertedIntoToolbar flag:Bool)->NSToolbarItem? {
        if id.rawValue=="favorites" || id.rawValue=="recent" {
            let star=id.rawValue=="favorites"
            let b=star ? starButton:recentButton
            let label=star ? "我的收藏":"最近访问"
            b.image=NSImage(systemSymbolName:star ? "star":"clock",accessibilityDescription:label)
            b.imagePosition = .imageOnly;b.title="";b.bezelStyle = .toolbar
            b.target=self;b.action=star ? #selector(favorites(_:)):#selector(recents(_:))
            b.toolTip=label+(star ? "  ⌘3":"  ⌘4")
            let item=NSToolbarItem(itemIdentifier:id)
            item.label=label;item.view=b;item.visibilityPriority = .high
            return item
        }
        if id.rawValue=="mode" {
            let item=NSToolbarItem(itemIdentifier:id)
            mode.selectedSegment=browsing ? 2:0
            mode.target=self;mode.action=#selector(selectMode)
            item.isBordered=false
            item.view=mode;item.label="视图";item.visibilityPriority = .user
            return item
        }
        if id.rawValue=="query"{
            search.searchField.placeholderString="搜索资料，或描述工作任务"
            search.searchField.delegate=self
            search.searchField.target=self
            search.searchField.action=#selector(submit)
            search.preferredWidthForSearchField=260
            search.resignsFirstResponderWithCancel=true
            return search
        }
        let item=NSToolbarItem(itemIdentifier:id)
        let label:String,symbol:String
        switch id.rawValue {
        case "back": label="后退";symbol="chevron.left";item.action=#selector(back);previousItem=item
        case "forward":label="前进";symbol="chevron.right";item.action=#selector(forward);nextItem=item
        case "library":label="打开资料库";symbol="folder";item.action=#selector(openLibrary)
        case "refresh":label="刷新目录";symbol="arrow.clockwise";item.action=#selector(refresh)
        default:return nil
        }
        item.target=self
        item.autovalidates=false
        item.label=label
        item.toolTip=label
        item.image=NSImage(systemSymbolName:symbol,accessibilityDescription:label)
        return item
    }
    @objc func find(){search.beginSearchInteraction()}
    @objc func refresh(){model.refresh()}
    @objc func back(){if browsing && !relation.stack.isEmpty {relation.history(true)}else{model.history(back:true)}}
    @objc func forward(){if browsing && !relation.forward.isEmpty {relation.history(false)}else{model.history(back:false)}}
    @objc func submit(){
        guard let event=NSApp.currentEvent,event.type == .keyDown,[36,76].contains(event.keyCode),
              !composingText else{return}
        scheduleSearch(submit:true)
    }
    var composingText:Bool {(search.searchField.currentEditor() as? NSTextView)?.hasMarkedText()==true}
    func controlTextDidChange(_ obj:Notification) {
        scheduleSearch()
    }
    func searchFieldDidEndSearching(_ sender:NSSearchField){
        if sender.stringValue.isEmpty {scheduleSearch()}
    }
    @objc func closeWindow(){window.performClose(nil)}
    func enableMenuBar(){
        let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        guard let button=item.button else{return}
        menuItem=item
        button.image=NSImage(systemSymbolName:"folder",accessibilityDescription:"MindDots")
        button.title=" 资料"
        button.toolTip="MindDots · 点击打开，右键查看更多"
        button.target=self
        button.action=#selector(statusClick)
        button.sendAction(on:[.leftMouseUp,.rightMouseUp])
    }
    @objc func statusClick(_ button:NSStatusBarButton){
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control)==true {
            let menu=NSMenu()
            menu.addItem(withTitle:"打开MindDots",action:#selector(showMap),keyEquivalent:"").target=self
            menu.addItem(withTitle:"智能分析设置…",action:#selector(settings),keyEquivalent:"").target=self
            #if DISTRIBUTION
            updates.add(to: menu)
            #endif
            menu.addItem(withTitle:"在访达中打开资料库",action:#selector(openLibrary),keyEquivalent:"").target=self
            menu.addItem(.separator())
            let toggle=menu.addItem(withTitle:"登录时启动",action:#selector(toggleLogin),keyEquivalent:"")
            toggle.target=self
            toggle.state=login.status == .enabled ? .on : .off
            menu.addItem(.separator())
            menu.addItem(withTitle:"退出MindDots",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q").target=NSApp
            menu.popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.maxY),in:button)
        }else{showMap()}
    }
    @objc func toggleLogin(){
        do {
            switch login.status {
            case .enabled:try login.unregister()
            case .requiresApproval:SMAppService.openSystemSettingsLoginItems()
            default:try login.register()
            }
        } catch {NSAlert(error:error).runModal()}
    }
    @objc func openLibrary(){workspace.open(root.appendingPathComponent(roots[0]))}
    @objc func showMap(){
        let reload = (!window.isVisible || model.catalog.folders.isEmpty) && !testing
        if !testing && NSApp.activationPolicy() != .regular {NSApp.setActivationPolicy(.regular)}
        if window.isMiniaturized {window.deminiaturize(nil)}
        window.makeKeyAndOrderFront(nil)
        if !testing {NSApp.activate(ignoringOtherApps:true)}
        if reload {model.refresh()}
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        showMap();return false
    }
    func windowWillClose(_ notification:Notification){
        previewer.close();popover.performClose(nil)
        if !testing && menuItem != nil {NSApp.setActivationPolicy(.accessory)}
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {menuItem==nil}
    func applicationWillTerminate(_ notification:Notification){
        watcher.stop();fallbackTimer?.invalidate()
        if testing,fixture==nil,relation.folder.deletingLastPathComponent().lastPathComponent.hasPrefix("MapTests-"){
            try? manager.removeItem(at:relation.folder.deletingLastPathComponent())
        }
        if let keyMonitor {NSEvent.removeMonitor(keyMonitor)}
        if testing,let fixture,fixture.lastPathComponent.hasPrefix("AtlasTests-") {try? manager.removeItem(at:fixture)}
    }
    #if TEST_BUILD
    func finishTests(){
                self.window.close()
                print("closed",!self.window.isVisible,self.menuItem?.button != nil)
                self.menuItem?.button?.performClick(nil)
                print("reopened",self.window.isVisible)
                NSApp.terminate(nil)
    }
    #endif
}
let app=NSApplication.shared
let delegate=MainActor.assumeIsolated { Controller() }
app.delegate=delegate
app.setActivationPolicy(.accessory)
app.run()
