import Foundation
import PDFKit
import CryptoKit

func digest(_ data:Data)->String {SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
func signature(_ value:String)->String{digest(Data(value.utf8))}
func squash(_ s:String)->String {s.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")}
let inbox="01_资料库/00_存入"
let axes=["品牌","项目","渠道","材料类型","主题","品类","部门","年度","参考项目","收录于","格式"]
let icons=["tag","folder","megaphone","doc.text","lightbulb","cube","person.2","calendar","link","tray","doc"]

// Read only whitelisted, size-bounded XML parts. No unpacking, macros or network.
@_silgen_name("archive_read_new") private func arNew()->OpaquePointer?
@_silgen_name("archive_read_support_format_zip") private func arZip(_ a:OpaquePointer)->Int32
@_silgen_name("archive_read_open_filename") private func arOpen(_ a:OpaquePointer,_ s:UnsafePointer<CChar>,_ block:Int)->Int32
@_silgen_name("archive_read_next_header") private func arNext(_ a:OpaquePointer,_ e:UnsafeMutablePointer<OpaquePointer?>)->Int32
@_silgen_name("archive_entry_pathname") private func arPath(_ e:OpaquePointer)->UnsafePointer<CChar>?
@_silgen_name("archive_read_data") private func arRead(_ a:OpaquePointer,_ p:UnsafeMutableRawPointer,_ size:Int)->Int
@_silgen_name("archive_read_free") private func arFree(_ a:OpaquePointer)->Int32
private final class Pieces:NSObject,XMLParserDelegate {
    var open=false, text="",names=[String]()
    func parser(_ parser:XMLParser,didStartElement elementName:String,namespaceURI:String?,qualifiedName:String?,attributes attributeDict:[String:String]=[:]){
        open=elementName=="t" || elementName.hasSuffix(":t")
        if elementName=="sheet" || elementName.hasSuffix(":sheet"),let name=attributeDict["name"] {names.append(name)}
    }
    func parser(_ parser:XMLParser,foundCharacters string:String){if open {text+=string}}
    func parser(_ parser:XMLParser,didEndElement elementName:String,namespaceURI:String?,qualifiedName:String?){
        if open {text+=" ";open=false}
        if text.utf8.count>12000 {parser.abortParsing()}
    }
}
func office(_ u:URL,_ ext:String)->String{
    guard let a=arNew() else{return ""}
    defer{_ = arFree(a)}
    guard arZip(a)==0,arOpen(a,u.path,65536)==0 else{return ""}
    var e:OpaquePointer?,pages=[Int:String](),count=0
    var buf=[UInt8](repeating:0,count:32768)
    while count<15000 && arNext(a,&e)==0 {
        count+=1
        guard let e,let path=arPath(e) else{break}
        let s=String(cString:path)
        var num=1
        if ext=="pptx" {
            guard s.hasPrefix("ppt/slides/slide"),s.hasSuffix(".xml"),let n=Int(s.dropFirst(16).dropLast(4)),(1...14).contains(n) else{continue}
            num=n
        } else if ext=="docx" {guard s=="word/document.xml" else{continue}}
        else {guard s=="xl/workbook.xml" || s=="xl/sharedStrings.xml" else{continue};num=s=="xl/workbook.xml" ? 1:2}
        var data=Data()
        while data.count<2_097_152 {
            let n=buf.withUnsafeMutableBytes{arRead(a,$0.baseAddress!,$0.count)}
            if n<=0 {break};data.append(contentsOf:buf.prefix(n))
        }
        guard !data.isEmpty,!String(decoding:data.prefix(2048),as:UTF8.self).contains("<!DOCTYPE") else{continue}
        let p=XMLParser(data:data),d=Pieces()
        p.delegate=d;p.shouldResolveExternalEntities=false;_ = p.parse()
        let t=squash((d.names+[d.text]).joined(separator:" "))
        let label=ext=="pptx" ? "幻灯片\(num)":ext=="docx" ? "文档":num==1 ? "工作表":"共享文本"
        if !t.isEmpty {pages[num]="[\(label)] "+String(t.prefix(ext=="pptx" ? 650:3600))}
    }
    return pages.keys.sorted().compactMap{pages[$0]}.joined(separator:"\n")
}
func extract(_ u:URL)->String {
    let ext=u.pathExtension.lowercased()
    switch ext {
    case "pptx","docx","xlsx":return office(u,ext)
    case "pdf":
        guard let pdf=PDFDocument(url:u),!pdf.isLocked else{return ""}
        return (0..<min(10,pdf.pageCount)).compactMap{i -> String? in
            let t=squash(pdf.page(at:i)?.string ?? "")
            return t.isEmpty ? nil:"[P\(i+1)] "+String(t.prefix(700))
        }.joined(separator:"\n")
    case "html","htm","md","txt","csv":
        guard let f=try? FileHandle(forReadingFrom:u) else{return ""}
        defer{try? f.close()}
        guard let d=try? f.read(upToCount:524288) else{return ""}
        var t=String(decoding:d,as:UTF8.self)
        if ext.hasPrefix("htm") {
            t=t.replacingOccurrences(of:"(?is)<(style|script|noscript|svg)\\b[^>]*>.*?(</\\1\\s*>|\\z)",with:" ",options:.regularExpression)
            t=t.replacingOccurrences(of:"<[^>]*>",with:" ",options:.regularExpression)
        }
        return String(squash(t).prefix(5200))
    default:return ""
    }
}
struct Edge:Codable,Hashable,Identifiable {
    var axis:String
    var value:String
    var why:String
    var id:String{axis+" · "+value}
    init(_ a:String,_ v:String,_ w:String){axis=a;value=v;why=w}
}
struct Extracted:Codable{
    var stamp:String
    var text:String
    var first:Date?
    var hash:String?
    var prior:String
    var book:PageIndex?
}
struct Clip:Identifiable {
    let e:Entry
    var raw:Extracted
    var id:String{e.identity.isEmpty ? e.path:e.identity}
    var ext:String{(e.name as NSString).pathExtension.lowercased()}
    var cloudText:String{String(raw.text.prefix(3200))}
    var pilotKey:String{"pilot:"+signature(id+"|"+raw.text)}
    var token:String{signature("flash-1:"+cloudText)}
    var local=[Edge]()
    var tags=[Edge]()
    var summary=""
    var suggestions=[Edge]()
    var key=""
    var pageText=PageText()
    var conflict=false
    var hasAI=false
    func values(_ a:String)->[String]{tags.filter{$0.axis==a}.map(\.value)}
    var needsReview:Bool{conflict || !suggestions.isEmpty}
    var title:String{(e.name as NSString).deletingPathExtension}
}
// Optional local vocabulary. User-confirmed aliases remain the primary source.
let brands = UserDefaults.standard.stringArray(forKey: "BrandTerms") ?? ["青岚咖啡", "星屿茶社"]
let dictionaries:[(String,[String])]=[
    ("渠道",["小红书","抖音","天猫","京东","淘宝","快手","视频号","山姆","微信","私域","B站"]),
    ("材料类型",["复盘","方案","报告","预算","合同","协议","手册","需求","介绍","规划","培训","测算","汇报","纪要","简报","报价","课程","模板","索引"]),
    ("主题",["AI","种草","营销","投放","UGC","OKR","GEO","经营","战略","管理","学习","增长","市场分析","内容创作","视频","认知","数据分析","费用"]),
    ("品类",["奶酪","芝士","乳制品","儿童食品","奶粉","益生菌","软糖","母婴","酸奶","营养","护肤"]),
    ("部门",["营销部","总经办","总办","财务部","人力资源部","市场部"]),
    ("年度",(2019...2032).map(String.init))]
func yearHints(_ title:String)->Set<String> {
    let rule = #"(?<![0-9])20(?:19|2[0-9]|3[0-2])(?=(?:(?:0[1-9]|1[0-2])(?:0[1-9]|[12][0-9]|3[01]))?(?![0-9]))"#
    guard let re=try? NSRegularExpression(pattern:rule) else{return []}
    return Set(re.matches(in:title,range:NSRange(title.startIndex...,in:title)).compactMap{hit in
        Range(hit.range,in:title).map{String(title[$0])}
    })
}
func derive(_ clip:Clip,aliases:[String:String])->[Edge]{
    var a=[Edge]()
    func add(_ axis:String,_ v:String,_ why:String){
        if !v.isEmpty && !a.contains(where:{$0.axis==axis && $0.value==v}) {a.append(Edge(axis,v,why))}
    }
    if let origin=clip.e.origin{add("收录于",origin.rawValue,"本机来源 · 只读")}
    let parts=clip.e.path.split(separator:"/").map(String.init)
    let name=normalized(clip.title)
    let begin=String(clip.raw.text.prefix(200))
    let title=normalized(begin)
    func contains(_ n:String,_ k:String)->Bool{
        if ["AI","UGC","GEO","OKR"].contains(k){
            return n.range(of:"(?<![a-z])"+k+"(?![a-z])",options:[.regularExpression,.caseInsensitive]) != nil
        }
        return n.contains(normalized(k))
    }
    if !clip.ext.isEmpty {add("格式",clip.ext.uppercased(),"扩展名")}
    for (k,v) in aliases.sorted(by:{$0.key<$1.key}) where name.contains(normalized(k)) {add("品牌",v,"已确认别名 · "+k)}
    let byName=brands.filter{contains(name,$0)}
    let brandHints=byName.isEmpty ? brands.filter{contains(title,$0)}:byName
    let owner=parts.count>=4 && parts[1]=="10_项目" ? parts[2]:""
    if !owner.isEmpty {
        add("收录于",owner,"原目录 · 仅代表收录位置")
        if parts.count>=5 && !parts[3].hasPrefix("00_"){
            let project=display(parts[3])
            let different=byName.contains{$0 != owner}
            let generic=parts.contains("原始材料") || parts.contains("01_来源") || parts.contains("行业资料") || name.contains("模板")
            add(different || generic ? "参考项目":"项目",project,different || generic ? "项目收录的参考材料":"原项目目录 · 非交付证明")
        }
    }
    if brandHints.count==1 {
        for b in brandHints {
            add("品牌",b,byName.isEmpty ? "正文开头 · "+String(begin.prefix(90)):"文件名 · "+b)
        }
    } else {for b in brandHints{add("提及",b,"出现多个主体，未断言归属")}}
    if parts.count>3 && parts[1]=="20_经营与职责" {add("收录于",parts[2],"原职责目录")}
    if parts.contains("营销部"){add("部门","营销部","原部门目录")}
    if parts.contains("04_复盘"){add("材料类型","复盘","原复盘目录")}
    if name.contains("xhs"){add("渠道","小红书","文件名 · XHS")}
    if name.contains("report"){add("材料类型","报告","文件名 · report")}
    if name.contains("brief"){add("材料类型","需求","文件名 · brief")}
    for (axis,terms) in dictionaries {
        if axis=="年度"{
            for year in yearHints(clip.title).sorted(){add(axis,year,"文件名中的年份 · 不代表交付日期")}
            continue
        }
        for term in terms {
            if contains(name,term) {add(axis,term,"文件名 · "+term)}
            else if ["主题","品类","渠道"].contains(axis) && contains(title,term) {add(axis,term,"正文开头 · "+String(begin.prefix(100)))}
        }
    }
    return a
}

// Stream selected OOXML parts in memory. Never materialize paths from an archive.
@discardableResult func readParts(_ url:URL,accept:(String)->Bool,consume:(String,Data)->Void)->Bool {
    guard let a=arNew() else{return false}
    defer{_ = arFree(a)}
    guard arZip(a)==0,arOpen(a,url.path,65536)==0 else{return false}
    var e:OpaquePointer?,buf=[UInt8](repeating:0,count:65536),total=0,complete=true
    for _ in 0..<50000 {
        let result=arNext(a,&e)
        if result==1{return complete}
        guard result==0,let e,let path=arPath(e) else{return false}
        let name=String(cString:path)
        guard accept(name) else{continue}
        var data=Data()
        while true{
            let n=buf.withUnsafeMutableBytes{arRead(a,$0.baseAddress!,$0.count)}
            if n==0 {break}
            if n<0{return false}
            total+=n
            if total>128*1024*1024{return false}
            if data.count+n>24*1024*1024 {complete=false;data=Data();break}
            data.append(contentsOf:buf.prefix(n))
        }
        if !data.isEmpty {autoreleasepool{consume(name,data)}}
    }
    return false
}
