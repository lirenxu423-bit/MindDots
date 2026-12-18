import AppKit

// Keep both primary destinations visible, independently of the active subview.
final class ModeSwitch:NSStackView {
    weak var target:AnyObject?
    var action:Selector?
    var selectedSegment=0 { didSet{updateStyle()} }
    override var intrinsicContentSize:NSSize {NSSize(width:226,height:32)}
    override init(frame:NSRect) {
        super.init(frame:frame)
        orientation = .horizontal
        edgeInsets=NSEdgeInsets(top:3,left:3,bottom:3,right:3)
        spacing=0
        for (idx,title) in ["三栏浏览","关联图谱"].enumerated().reversed(){
            let button=NSButton(title:title,target:self,action:#selector(pressed(_:)))
            button.tag=idx*2
            button.toolTip=title+(idx==0 ? "  ⌘1":"  ⌘5")
            button.image=NSImage(systemSymbolName:idx==0 ? "rectangle.split.3x1":"point.3.connected.trianglepath.dotted",accessibilityDescription:nil)
            button.isBordered=false
            button.imagePosition = .imageLeft
            button.setAccessibilityLabel(title)
            button.widthAnchor.constraint(equalToConstant:110).isActive=true
            button.heightAnchor.constraint(equalToConstant:26).isActive=true
            addArrangedSubview(button)
        }
        updateStyle()
    }
    required init?(coder:NSCoder){fatalError()}
    func activate(_ value:Int){
        selectedSegment=value
        if let action {NSApp.sendAction(action,to:target,from:self)}
    }
    @objc func pressed(_ b:NSButton){activate(b.tag)}
    func updateStyle(){
        for case let b as NSButton in arrangedSubviews {
            let selected=(selectedSegment==2)==(b.tag==2)
            let color:NSColor=selected ? .controlAccentColor:.labelColor
            b.contentTintColor=color
            b.attributedTitle=NSAttributedString(string:b.tag==0 ? " 三栏浏览":" 关联图谱",attributes:[.font:NSFont.systemFont(ofSize:13,weight:selected ? .semibold:.regular),.foregroundColor:color])
            b.setAccessibilityValue(selected ? "已选中":"未选中")
        }
        needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect){
        NSColor.labelColor.withAlphaComponent(0.055).setFill()
        NSBezierPath(roundedRect:bounds,xRadius:16,yRadius:16).fill()
        if arrangedSubviews.count==2{
            NSColor.controlBackgroundColor.setFill()
            NSBezierPath(roundedRect:arrangedSubviews[selectedSegment==2 ? 0:1].frame,xRadius:13,yRadius:13).fill()
        }
    }
}
