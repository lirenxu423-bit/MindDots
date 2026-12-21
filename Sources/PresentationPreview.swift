import AppKit
import SwiftUI
import QuickLookUI
import ImageIO

/// Owns only the private working directory created for this preview.
final class PresentationSource:Sendable {
    let url:URL
    private let temporary:URL?
    var repaired:Bool {temporary != nil}
    private init(_ url:URL,temporary:URL?=nil){self.url=url;self.temporary=temporary}
    deinit {
        if let temporary {try? FileManager.default.removeItem(at:temporary)}
    }

    // Quick Look fails on some exports with a notes master relationship
    // but no corresponding list in presentation.xml. Leave other decks alone.
    static func repairedXML(_ data:Data,_ relationships:Data)->Data? {
        guard let xml=String(data:data,encoding:.utf8),
              !xml.contains("notesMasterIdLst"),!xml.contains("<!DOCTYPE"),
              xml.contains("xmlns:r="),let end=xml.range(of:"</p:sldMasterIdLst>"),
              let rels=String(data:relationships,encoding:.utf8),!rels.contains("<!DOCTYPE"),
              let root=(try? XMLDocument(xmlString:rels,options:.nodeLoadExternalEntitiesNever))?.rootElement()
        else{return nil}
        let ids=(root.children ?? []).compactMap{node->String? in
            guard let rel=node as? XMLElement,rel.localName=="Relationship",
                  rel.attribute(forName:"Type")?.stringValue?.hasSuffix("/notesMaster")==true,
                  rel.attribute(forName:"TargetMode")?.stringValue != "External" else{return nil}
            return rel.attribute(forName:"Id")?.stringValue
        }
        guard ids.count==1,let id=ids.first,id.range(of:"^[A-Za-z0-9_.-]+$",options:.regularExpression) != nil else{return nil}
        let tag="<p:notesMasterIdLst><p:notesMasterId r:id=\"\(id)\"/></p:notesMasterIdLst>"
        var updated=xml
        updated.insert(contentsOf:tag,at:end.upperBound)
        return Data(updated.utf8)
    }

    static func prepare(_ original:URL)throws->PresentationSource {
        let plain=PresentationSource(original)
        guard original.pathExtension.lowercased()=="pptx" else{return plain}
        let main="ppt/presentation.xml",relations="ppt/_rels/presentation.xml.rels"
        var parts=[String:Data]()
        let ok=readParts(original,accept:{$0==main || $0==relations}){parts[$0]=$1}
        try Task.checkCancellation()
        guard ok,let xml=parts[main],let rels=parts[relations] else{throw CocoaError(.fileReadCorruptFile)}
        guard let fixed=repairedXML(xml,rels) else{return plain}
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent("MindDots-preview-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let copy=dir.appendingPathComponent("preview.pptx")
        let result=PresentationSource(copy,temporary:dir)
        try fm.createDirectory(at:dir.appendingPathComponent("ppt"),withIntermediateDirectories:false)
        try fixed.write(to:dir.appendingPathComponent(main),options:.atomic)
        try fm.copyItem(at:original,to:copy)
        guard try copy.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]).isRegularFile==true,
              try copy.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else{throw CocoaError(.fileReadUnknown)}
        try Task.checkCancellation()
        // Replace the one known member. Never extract archive-supplied paths.
        let zip=Process()
        zip.currentDirectoryURL=dir
        zip.executableURL=URL(fileURLWithPath:"/usr/bin/zip")
        zip.arguments=["-q","-X",copy.lastPathComponent,main]
        zip.environment=["PATH":"/usr/bin:/bin"]
        zip.standardInput=FileHandle.nullDevice
        try zip.run()
        zip.waitUntilExit()
        try Task.checkCancellation()
        guard zip.terminationStatus==0 else{throw CocoaError(.fileWriteUnknown)}
        return result
    }
}

private struct SlideView:NSViewRepresentable {
    let source:PresentationSource
    func makeNSView(context:Context)->QLPreviewView {
        let view=QLPreviewView(frame:.zero,style:.normal)!
        // SwiftUI may dismantle on a mode switch OR after the panel closes.
        // Give dismantle sole ownership of closing this instance.
        view.shouldCloseWithWindow=false
        view.autostarts=false
        view.previewItem=source.url as NSURL
        return view
    }
    func updateNSView(_ view:QLPreviewView,context:Context){}
    static func dismantleNSView(_ view:QLPreviewView,coordinator:()){
        view.close()
    }
}

// Quick Look sometimes mixes objects from different slides when rendering an
// entire deck. Give it one slide at a time and keep wheel events in SwiftUI.
struct SlideOrder:Sendable {
    let before:String,after:String,ids:[String],aspect:CGFloat
    init?(_ xml:Data) {
        guard let raw=String(data:xml,encoding:.utf8),!raw.contains("<!DOCTYPE"),
              let doc=try? XMLDocument(xmlString:raw,options:.nodeLoadExternalEntitiesNever),
              let root=doc.rootElement(),
              let list=root.elements(forName:"p:sldIdLst").first,
              let start=raw.range(of:"<p:sldIdLst>"),let end=raw.range(of:"</p:sldIdLst>"),
              start.upperBound<=end.lowerBound else{return nil}
        let entries=list.elements(forName:"p:sldId").map{$0.xmlString(options:.nodeCompactEmptyElement)}
        guard !entries.isEmpty,entries.count<=10000 else{return nil}
        before=String(raw[..<start.upperBound]);after=String(raw[end.lowerBound...]);ids=entries
        let size=root.elements(forName:"p:sldSz").first
        let w=Double(size?.attribute(forName:"cx")?.stringValue ?? "") ?? 0
        let h=Double(size?.attribute(forName:"cy")?.stringValue ?? "") ?? 0
        aspect=h>0 && (0.2...6).contains(w/h) ? CGFloat(w/h):16/9
    }
    func page(_ i:Int)->Data {Data((before+ids[i]+after).utf8)}
}

private actor SlideRenderer {
    let source:PresentationSource,order:SlideOrder
    private let cache=NSCache<NSNumber,CGImage>()
    init(_ source:PresentationSource,_ order:SlideOrder){
        self.source=source;self.order=order
        cache.totalCostLimit=96*1024*1024
    }
    // Serialize large deck copies. The worker owns each scratch directory, even
    // if the user scrolls away or closes the preview mid-render.
    func image(_ index:Int)throws->CGImage {
        try Task.checkCancellation()
        let key=NSNumber(value:index)
        if let cached=cache.object(forKey:key){return cached}
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent("MindDots-slide-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:dir)}
        let file=dir.appendingPathComponent("slide.pptx")
        try fm.copyItem(at:source.url,to:file)
        guard try file.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey]).isRegularFile==true,
              try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else{throw CocoaError(.fileReadUnknown)}
        try fm.createDirectory(at:dir.appendingPathComponent("ppt"),withIntermediateDirectories:false)
        try order.page(index).write(to:dir.appendingPathComponent("ppt/presentation.xml"))
        func run(_ name:String,_ args:[String])throws{
            try Task.checkCancellation()
            let process=Process()
            process.currentDirectoryURL=dir
            process.executableURL=URL(fileURLWithPath:"/usr/bin/"+name)
            process.arguments=args
            process.environment=["PATH":"/usr/bin:/bin"]
            process.standardInput=FileHandle.nullDevice
            process.standardOutput=FileHandle.nullDevice
            process.standardError=FileHandle.nullDevice
            try process.run()
            let timeout=DispatchWorkItem {if process.isRunning {process.terminate()}}
            DispatchQueue.global().asyncAfter(deadline:.now()+15,execute:timeout)
            defer {timeout.cancel()}
            process.waitUntilExit()
            try Task.checkCancellation()
            guard process.terminationStatus==0 else{throw CocoaError(.fileReadCorruptFile)}
        }
        try run("zip",["-q","-X","slide.pptx","ppt/presentation.xml"])
        try run("qlmanage",["-t","-s","1920","-o",".","slide.pptx"])
        let output=dir.appendingPathComponent("slide.pptx.png")
        guard let data=CGImageSourceCreateWithURL(output as CFURL,nil),
              let image=CGImageSourceCreateImageAtIndex(data,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
              image.width>=400,abs(CGFloat(image.width)/CGFloat(image.height)-order.aspect)<0.06 else{throw CocoaError(.fileReadCorruptFile)}
        cache.setObject(image,forKey:key,cost:image.bytesPerRow*image.height)
        return image
    }
}
private struct SlidePage:View {
    let renderer:SlideRenderer,index:Int
    let fallback:()->Void
    @VState private var bitmap:CGImage?
    @VState private var failed=false
    var body:some View {
        ZStack {
            if let bitmap {
                Image(decorative:bitmap,scale:2).resizable().scaledToFit()
            } else if failed {
                Button("第 \(index+1) 页暂不可用，切换系统预览",action:fallback)
            } else {
                ProgressView("正在载入第 \(index+1) 页…").controlSize(.small)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .accessibilityLabel("第 \(index+1) 页")
        .task {
            do {
                let result=try await renderer.image(index)
                if !Task.isCancelled {bitmap=result}
            }catch{if !Task.isCancelled {failed=true}}
        }.onDisappear{bitmap=nil}
    }
}

private struct ContinuousSlides:View {
    let renderer:SlideRenderer
    let fallback:()->Void
    var body:some View{
        GeometryReader{geo in
            let width=max(1,geo.size.width-26)
            ScrollView {
                LazyVStack(spacing:12){
                    ForEach(renderer.order.ids.indices,id:\.self){i in
                        SlidePage(renderer:renderer,index:i,fallback:fallback)
                            .frame(width:width,height:width/renderer.order.aspect)
                            .background(Color.white)
                    }
                }.padding(.vertical,10).frame(maxWidth:.infinity)
            }.background(Color(nsColor:.underPageBackgroundColor))
        }
    }
}

struct PresentationPreview:View {
    let original:URL
    let book:PageIndex?
    let open:()->Void
    @VState private var source:PresentationSource?
    @VState private var deck:SlideRenderer?
    @VState private var system=false
    @VState private var unavailable=false
    @VState private var textOnly=false
    @VState private var failed=false
    @VState private var pages:[LocalPage]?
    var body:some View {
        VStack(spacing:0){
            HStack{
                if failed {Text("暂时无法生成幻灯片预览").foregroundStyle(.secondary)}
                else if source?.repaired==true {Label("兼容预览",systemImage:"doc.badge.gearshape").help("仅调整临时副本，原件未改动")}
                else {Text("演示文稿").foregroundStyle(.secondary)}
                if let deck,!system,!textOnly {Text("· 连续阅读 · \(deck.order.ids.count) 页").foregroundStyle(.secondary)}
                Spacer()
                if source != nil && !unavailable && !textOnly {
                    Button(system ? "连续阅读":"系统预览"){system.toggle()}
                }
                if !failed && original.pathExtension.lowercased()=="pptx" {
                    Button(textOnly ? "查看幻灯片":"逐页文字"){textOnly.toggle()}
                }
                Button("打开原件",action:open)
            }.padding(.horizontal,14).padding(.vertical,8)
            Divider()
            if textOnly || failed {
                SwiftUI.Group {
                    if let pages {
                        if pages.isEmpty {
                            ContentUnavailableView("没有可显示的文字",systemImage:"doc.text",
                                description:Text("可用默认演示软件打开原件。"))
                        } else {
                            ScrollView {
                                LazyVStack(alignment:.leading,spacing:18) {
                                    ForEach(pages){page in
                                        Text(page.label).font(.headline).foregroundStyle(.secondary)
                                        Text(verbatim:page.text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                                        Divider()
                                    }
                                }.padding(24)
                            }
                        }
                    } else {ProgressView("正在读取文字…")}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .task{
                    guard pages==nil else{return}
                    let url=original,cached=book
                    let task=Task.detached(priority:.userInitiated){
                        (cached ?? PageIndex.read(url,"pptx")).pages.filter{!$0.text.isEmpty}
                    }
                    let result=await task.value
                    if !Task.isCancelled {pages=result}
                }
            } else if let deck,!system {
                ContinuousSlides(renderer:deck){system=true}
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if let source,system {
                SlideView(source:source).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ProgressView("正在准备预览…").frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.task {
            let url=original
            let task=Task.detached(priority:.userInitiated){try PresentationSource.prepare(url)}
            do {
                let prepared=try await withTaskCancellationHandler(operation:{try await task.value},onCancel:{task.cancel()})
                guard !Task.isCancelled else{return}
                source=prepared
                let render=Task.detached(priority:.userInitiated){ () throws ->SlideRenderer in
                    var order:SlideOrder?
                    guard prepared.url.pathExtension.lowercased()=="pptx",
                          readParts(prepared.url,accept:{$0=="ppt/presentation.xml"},consume:{_,data in order=SlideOrder(data)}),
                          let order else{throw CocoaError(.fileReadCorruptFile)}
                    return SlideRenderer(prepared,order)
                }
                do {
                    let result=try await withTaskCancellationHandler(operation:{try await render.value},onCancel:{render.cancel()})
                    if !Task.isCancelled {deck=result}
                } catch {if !Task.isCancelled {unavailable=true;system=true}}
            } catch {if !Task.isCancelled {failed=true}}
        }
    }
}
