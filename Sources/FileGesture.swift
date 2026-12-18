import SwiftUI
import AppKit

// Keep a single owner for press, drag and release so a drag never also opens a file.
struct FileGesture:NSViewRepresentable {
    let model:Model
    let file:Entry
    func makeNSView(context:Context)->FileTarget {FileTarget()}
    func updateNSView(_ view:FileTarget,context:Context){
        view.file=file;view.model=model
        view.setAccessibilityLabel(file.name)
        view.toolTip=file.path+"  ·  悬停按空格预览，拖动文件名可发送"
    }
}

final class FileTarget:NSView,NSDraggingSource {
    weak var model:Model?
    var file:Entry?
    var pressed:Entry?
    var start=NSPoint.zero
    override var acceptsFirstResponder:Bool {true}
    override func accessibilityRole()->NSAccessibility.Role?{.button}
    override func isAccessibilityElement()->Bool{true}
    override func accessibilityPerformPress()->Bool{
        if let file {model?.act(file);return true}
        return false
    }
    override func mouseDown(with event:NSEvent) {
        if event.modifierFlags.contains(.control){rightMouseDown(with:event);return}
        window?.makeFirstResponder(self)
        start=event.locationInWindow
        pressed=file
        model?.highlight=file?.path
    }
    override func mouseDragged(with event:NSEvent) {
        let point=event.locationInWindow
        guard let e=pressed,abs(start.x-point.x)+abs(start.y-point.y)>4 else{return}
        pressed=nil
        if let item=model?.dragItem(e,at:convert(point,from:nil)) {
            beginDraggingSession(with:[item],event:event,source:self)
        }
    }
    override func mouseUp(with event:NSEvent){
        defer{pressed=nil}
        guard let e=pressed,e.path==file?.path,bounds.contains(convert(event.locationInWindow,from:nil)),event.clickCount==2 else{return}
        model?.act(e)
    }
    override func menu(for event:NSEvent)->NSMenu? {
        guard let file,let model else{return nil}
        let menu=NSMenu()
        func add(_ text:String,_ action:Selector) {
            menu.addItem(withTitle:text,action:action,keyEquivalent:"").target=self
        }
        if let key=model.learning.feedbackTopic(file) {
            add("确认关联「"+NavKey.title(key)+"」",#selector(acceptTopic))
            add("与「"+NavKey.title(key)+"」无关",#selector(rejectTopic))
            menu.addItem(.separator())
        }
        if file.isExternal{add("调整关联…",#selector(editLinks))}
        if file.canGraph {add("查看关联图谱",#selector(links))}
        if file.previewable {add("快速查看 · 空格",#selector(preview))}
        if file.type != "reveal" {add("打开",#selector(open))}
        add("在访达中显示   ⌘R",#selector(reveal))
        menu.addItem(.separator())
        add(model.shelf.contains(file.path) ? "取消收藏":"加入收藏",#selector(star))
        add(model.shelf.pinned(file.path) ? "取消置顶":"置顶到收藏",#selector(pin))
        if file.previewable {add("拷贝文件   ⌘C",#selector(copyFile))}
        add("复制路径   ⌥⌘C",#selector(path))
        if let d=model.insights.byPath[file.path] {
            menu.addItem(.separator())
            if let book=d.raw.book,!book.emptyPages.isEmpty {
                add("本机识别图片页（\(book.emptyPages.count) 页）",#selector(scanPages))
            }
            let choice=menu.addItem(withTitle:"指定分类",action:nil,keyEquivalent:"")
            let sub=NSMenu()
            choice.submenu=sub
            for name in ["恢复自动分类"]+model.choices {
                let item=sub.addItem(withTitle:name,action:#selector(assignClass(_:)),keyEquivalent:"")
                item.target=self;item.representedObject=name
                if name==model.insights.policy.locked[d.id]{item.state = .on}
            }
            sub.addItem(withTitle:"新建分类…",action:#selector(newClass),keyEquivalent:"").target=self
            add(model.insights.policy.finals[d.id]==d.raw.stamp ? "取消定稿":"标记为定稿",#selector(markFinal))
            if let v=model.insights.versions[file.path]{add("对照 \(v.paths.count) 个版本…",#selector(editions))}
        }
        if file.previewable && LibraryDisk.allowed(file.path) {
            menu.addItem(.separator())
            add("调整关联…",#selector(editLinks))
            add(model.focus.contains(NavKey.tag("文件",file.identity)) ? "取消文件关注":"固定文件到核心关注",#selector(focusFile))
            menu.addItem(.separator())
            add("重命名原件…",#selector(renameFile))
            add("移动原件到…",#selector(moveFile))
            add("移到废纸篓…",#selector(trashFile))
        }
        return menu
    }
    @objc func assignClass(_ sender:NSMenuItem){
        if let file,let name=sender.representedObject as? String{model?.assign(file,name=="恢复自动分类" ? nil:name)}
    }
    @objc func newClass(){if let file{model?.newClass(file)}}
    @objc func markFinal(){if let file{model?.finalize(file)}}
    @objc func editions(){if let file{model?.versionsOf(file)}}
    @objc func editLinks(){if let file{model?.editFileLinks(file)}}
    @objc func focusFile(){if let file,let model {let key=NavKey.tag("文件",file.identity);model.setPinned(key,!model.focus.contains(key))}}
    @objc func renameFile(){if let file {model?.renameOriginal(file)}}
    @objc func moveFile(){if let file {model?.chooseDestination(file)}}
    @objc func trashFile(){if let file {model?.trashOriginal(file)}}
    @objc func acceptTopic(){if let file,let model{model.learning.feedback(file,model.branch,true)}}
    @objc func rejectTopic(){if let file,let model{model.learning.feedback(file,model.branch,false)}}
    @objc func links(){if let file{model?.toGraph?(file)}}
    @objc func preview(){if let file {model?.preview?(file)}}
    @objc func open(){if let file {model?.act(file)}}
    @objc func scanPages(){if let file,let d=model?.insights.byPath[file.path]{model?.searchEngine?.scanImages(d)}}
    @objc func reveal(){if let file {model?.act(file,reveal:true)}}
    @objc func star(){if let file {model?.mark(file)}}
    @objc func pin(){if let file {model?.mark(file,pin:true)}}
    @objc func copyFile(){if let file {model?.copyFile(file)}}
    @objc func path(){
        if let file {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(file.originalURL.path,forType:.string)
        }
    }
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext)->NSDragOperation {.copy}
}
