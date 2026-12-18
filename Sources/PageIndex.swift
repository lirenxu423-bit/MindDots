import Foundation
import PDFKit
import Vision
import ImageIO

// Separate from raw.text, the existing short input used by cloud rules and classification.
struct LocalPage:Codable,Identifiable {
    let id:Int
    var text:String
    var sheet:String?
    var member:String?
    var hidden=false
    var ocr=false
    var label:String {
        let name=sheet.map{"工作表 · "+$0} ?? "第 \(id) 页"
        return name+(hidden ? " · 隐藏":"")+(ocr ? " · OCR":"")
    }
}
struct PageIndex:Codable {
    static let format=1
    var formatVersion=Self.format
    var pages=[LocalPage]()
    var partial=false
    var searchText:PageText {PageText(pages)}
    static let formats:Set<String>=["pptx","xlsx","pdf"]
    static func read(_ url:URL,_ ext:String)->PageIndex {
        var result=PageIndex(),budget=12_000_000
        func add(_ page:LocalPage){
            var p=page
            if p.text.utf8.count>budget {result.partial=true;p.text=String(decoding:p.text.utf8.prefix(max(0,budget)),as:UTF8.self)}
            budget-=p.text.utf8.count
            result.pages.append(p)
        }
        if ext=="pdf" {
            guard let doc=PDFDocument(url:url),!doc.isLocked else{return PageIndex(partial:true)}
            for i in 0..<doc.pageCount {
                if budget<=0{result.partial=true;break}
                autoreleasepool{
                    guard let page=doc.page(at:i) else{result.partial=true;return}
                    add(LocalPage(id:i+1,text:squash(page.string ?? "")))
                }
            }
            return result
        }
        let ppt=ext=="pptx",base=ppt ? "ppt":"xl",main=ppt ? "presentation.xml":"workbook.xml"
        let folder=ppt ? "ppt/slides/slide":"xl/worksheets/sheet"
        var parts=[String:XMLPart]()
        let complete=readParts(url,accept:{path in
            path==base+"/"+main || path==base+"/_rels/"+main+".rels" ||
            (!ppt && path=="xl/sharedStrings.xml") || (path.hasPrefix(folder) && path.hasSuffix(".xml") && Int(path.dropFirst(folder.count).dropLast(4)) != nil)
        }){path,data in
            let part=XMLPart()
            if !part.read(data){result.partial=true}
            parts[path]=part
        }
        if !complete {result.partial=true}
        let order=parts[base+"/"+main]?.order ?? []
        let rels=parts[base+"/_rels/"+main+".rels"]?.rels ?? [:]
        let strings=parts["xl/sharedStrings.xml"]?.strings ?? []
        if order.isEmpty {result.partial=true}
        for (i,item) in order.enumerated(){
            guard budget>0 else{result.partial=true;break}
            guard let path=rels[item.0].map({partPath(base,$0)}),let p=parts[path] else{result.partial=true;continue}
            var text=p.content
            if !ppt {
                var lines=[String](),left=budget
                for cell in p.cells {
                    var value=cell.1
                    if cell.2 {
                        guard let index=Int(value),strings.indices.contains(index) else{result.partial=true;continue}
                        value=strings[index]
                    }
                    if value.isEmpty {continue}
                    let line=cell.0+" "+value
                    left-=line.utf8.count
                    if left<0{result.partial=true;break}
                    lines.append(line)
                }
                text=lines.joined(separator:"\n")
            }
            add(LocalPage(id:i+1,text:ppt ? squash(text):text,sheet:item.1,member:path,hidden:item.2 || p.hidden))
        }
        return result
    }
}
func partPath(_ base:String,_ target:String)->String {
    var parts=target.hasPrefix("/") ? []:base.split(separator:"/").map(String.init)
    for c in target.split(separator:"/"){
        if c==".." {if !parts.isEmpty {parts.removeLast()}}
        else if c != "." {parts.append(String(c))}
    }
    return parts.joined(separator:"/")
}
private final class XMLPart:NSObject,XMLParserDelegate {
    var order=[(String,String?,Bool)](),rels=[String:String](),strings=[String]()
    var content="",hidden=false,cells=[(String,String,Bool)]()
    var reading=false,value="",kind="",ref="",shared=false,cell=false
    func read(_ data:Data)->Bool{
        guard !String(decoding:data.prefix(4096),as:UTF8.self).contains("<!DOCTYPE") else{return false}
        let p=XMLParser(data:data)
        p.delegate=self;p.shouldResolveExternalEntities=false
        return p.parse()
    }
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes a:[String:String]=[:]){
        let tag=name.split(separator:":").last
        switch tag {
        case "Relationship":
            if let id=a["Id"],let path=a["Target"],a["TargetMode"] != "External" {rels[id]=path}
        case "sldId","sheet":
            if let id=a["r:id"] ?? a.first(where:{$0.key.hasSuffix(":id")})?.value {
                order.append((id,a["name"],["hidden","veryHidden"].contains(a["state"] ?? "")))
            }
        case "sld":hidden=["0","false"].contains(a["show"] ?? "")
        case "si":shared=true;value=""
        case "c":cell=true;ref=a["r"] ?? "";kind=a["t"] ?? "";value=""
        case "t","v":reading=true
        default:break
        }
    }
    func parser(_ parser:XMLParser,foundCharacters string:String){
        guard reading else{return}
        if shared || cell {value+=string}else{content+=string}
    }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?){
        switch name.split(separator:":").last{
        case "t","v":reading=false
        case "p":content+=" "
        case "si":strings.append(value);shared=false
        case "c":if !value.isEmpty {cells.append((ref,value,kind=="s"))};cell=false
        default:break
        }
        if cells.count>250000 || strings.count>250000 {parser.abortParsing()}
    }
}

extension PageIndex {
    var emptyPages:[LocalPage]{pages.filter{$0.sheet==nil && $0.text.isEmpty && !$0.ocr}}
    private static func recognize(_ image:CGImage)throws->String {
        let request=VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages=["zh-Hans","en-US"]
        try VNImageRequestHandler(cgImage:image,options:[:]).perform([request])
        return (request.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:" ")
    }
    mutating func readImages(_ url:URL)throws {
        let empty=emptyPages
        guard !empty.isEmpty else{return}
        var texts=[Int:String]()
        if url.pathExtension.lowercased()=="pdf" {
            guard let doc=PDFDocument(url:url),!doc.isLocked else{throw AtlasError("无法读取 PDF")}
            for p in empty {
                try autoreleasepool{
                    guard let page=doc.page(at:p.id-1) else{return}
                    let image=page.thumbnail(of:NSSize(width:1600,height:1600),for:.mediaBox)
                    if let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil){texts[p.id]=try Self.recognize(cg)}
                }
            }
        }else{
            var owners=[String:[Int]]()
            for p in empty {
                if let path=p.member {owners["ppt/slides/_rels/"+(path as NSString).lastPathComponent+".rels"]=[p.id]}
            }
            var files=[String:[Int]]()
            readParts(url,accept:{owners[$0] != nil}){name,data in
                let part=XMLPart()
                if part.read(data){
                    for path in Set(part.rels.values) {
                        let target=partPath("ppt/slides",path)
                        if target.hasPrefix("ppt/media/"){files[target,default:[]]+=owners[name] ?? []}
                    }
                }
            }
            let complete=readParts(url,accept:{files[$0] != nil}){name,data in
                let options=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:2000,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary
                guard let source=CGImageSourceCreateWithData(data as CFData,nil),
                      let image=CGImageSourceCreateThumbnailAtIndex(source,0,options),
                      let result=try? Self.recognize(image) else{return}
                for id in files[name] ?? [] {texts[id,default:""]+=" "+result}
            }
            if !complete {partial=true}
        }
        for i in pages.indices{
            if let text=texts[pages[i].id],!squash(text).isEmpty {
                pages[i].text=String(squash(text).prefix(16000));pages[i].ocr=true
            }
        }
    }
}
