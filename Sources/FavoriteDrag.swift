import AppKit
import SwiftUI

// Keep reordering independent of the file URL drops used to associate documents.
struct FavoriteDrag: NSViewRepresentable {
    let model:Model
    let row:Favorite
    let limit:Int
    let height:CGFloat
    var library=false
    func makeNSView(context:Context)->FavoriteGrip {FavoriteGrip()}
    func updateNSView(_ view:FavoriteGrip,context:Context){
        view.model=model
        view.id=row.id
        view.visibleCount=limit
        view.library=library
        view.rowHeight=height
        view.toolTip="拖动排序 · 置顶项始终排在前面"
    }
}

final class FavoriteGrip:NSView {
    weak var model:Model?
    var id=""
    var library=false
    var visibleCount=0
    var rowHeight:CGFloat=32
    private var start:CGFloat?
    private var offset=0
    private var marker:NSView?
    override var mouseDownCanMoveWindow:Bool {false}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func resetCursorRects(){addCursorRect(bounds,cursor:.openHand)}
    override func draw(_ dirtyRect:NSRect){
        NSColor.tertiaryLabelColor.setFill()
        for x:CGFloat in [-2,2] {
            for y:CGFloat in [-4,0,4] {
                NSBezierPath(ovalIn:NSRect(x:bounds.midX+x-1,y:bounds.midY+y-1,width:2,height:2)).fill()
            }
        }
    }
    override func mouseDown(with event:NSEvent){
        guard event.buttonNumber==0 else{return}
        start=event.locationInWindow.y
        offset=0
        var parent=superview
        while let v=parent {
            if let table=v as? NSTableView {
                let index=table.row(for:self)
                if index>=0 {rowHeight=table.rect(ofRow:index).height}
                break
            }
            parent=v.superview
        }
    }
    override func mouseDragged(with event:NSEvent){
        guard let start,let host=window?.contentView,let model else{return}
        NSCursor.closedHand.set()
        let rows=Array((library ? model.favoriteResults:model.sidebarFavorites).prefix(visibleCount))
        guard let index=rows.firstIndex(where:{$0.id==id}) else{return}
        let pinned=rows.prefix{$0.pinned}.count
        let target=index+Int(((start-event.locationInWindow.y)/max(1,rowHeight)).rounded())
        let next=rows[index].pinned ? min(pinned-1,max(0,target)):min(rows.count-1,max(pinned,target))
        guard next-index != offset else{return}
        offset=next-index
        marker?.removeFromSuperview()
        guard offset != 0 else{return}
        let bar=NSView()
        bar.wantsLayer=true;bar.layer?.backgroundColor=NSColor.controlAccentColor.cgColor
        let center=convert(NSPoint(x:bounds.midX,y:bounds.midY),to:nil)
        let y=center.y-(CGFloat(offset)+(offset>0 ? 0.5:-0.5))*rowHeight
        let point=host.convert(NSPoint(x:center.x,y:y),from:nil)
        bar.frame=NSRect(x:max(4,point.x-132),y:point.y-1,width:136,height:2)
        host.addSubview(bar);marker=bar
    }
    override func mouseUp(with event:NSEvent){
        defer {start=nil;offset=0;marker?.removeFromSuperview();marker=nil;NSCursor.arrow.set()}
        guard start != nil,let model,offset != 0,let row=(library ? model.favoriteResults:model.sidebarFavorites).first(where:{$0.id==id}) else{return}
        model.shiftFavorite(row,by:offset,library:library)
    }
    override func viewWillMove(toWindow newWindow:NSWindow?){
        if newWindow==nil {marker?.removeFromSuperview();marker=nil;start=nil}
        super.viewWillMove(toWindow:newWindow)
    }
}
