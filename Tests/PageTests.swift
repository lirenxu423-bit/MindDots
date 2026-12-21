import AppKit
import PDFKit

func checkLocalPages(_ f:URL,_ check:(Bool,String)->Void)throws {
    guard testing else{return}
    let base=f.appendingPathComponent("PageFixtures")
    try manager.createDirectory(at:base,withIntermediateDirectories:true)
    func packed(_ name:String,_ members:[String:String])throws->URL{
        let folder=base.appendingPathComponent(name+"-parts")
        for (path,xml) in members{
            let url=folder.appendingPathComponent(path)
            try manager.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try xml.write(to:url,atomically:true,encoding:.utf8)
        }
        let archive=base.appendingPathComponent(name)
        let p=Process();p.executableURL=URL(fileURLWithPath:"/usr/bin/zip")
        p.currentDirectoryURL=folder;p.arguments=["-qr",archive.path,"."]
        try p.run();p.waitUntilExit()
        guard p.terminationStatus==0 else{throw AtlasError("无法创建测试资料")}
        return archive
    }
    let slides=try packed("sample.pptx",[
        "ppt/presentation.xml":#"<p:presentation xmlns:p="p" xmlns:r="r"><p:sldIdLst><p:sldId r:id="two"/><p:sldId r:id="one"/></p:sldIdLst></p:presentation>"#,
        "ppt/_rels/presentation.xml.rels":#"<Relationships><Relationship Id="one" Target="slides/slide1.xml"/><Relationship Id="two" Target="slides/slide22.xml"/></Relationships>"#,
        "ppt/slides/slide22.xml":#"<p:sld xmlns:p="p" xmlns:a="a"><a:p><a:t>晚页</a:t><a:t>样本</a:t></a:p></p:sld>"#,
        "ppt/slides/slide1.xml":#"<sld show="0"><t>内部说明</t></sld>"#])
    let order=SlideOrder(Data(#"<p:presentation xmlns:p="p" xmlns:r="r"><p:sldIdLst><p:sldId r:id="second"/><p:sldId r:id="first"/></p:sldIdLst><p:sldSz cx="400" cy="300"/></p:presentation>"#.utf8))
    check(order?.ids.count==2 && order?.aspect==CGFloat(4)/3,"slide reader honors page count and aspect")
    if let order,order.ids.count==2 {
        let single=String(decoding:order.page(0),as:UTF8.self)
        check(single.contains("second") && !single.contains("first") && SlideOrder(order.page(0))?.ids.count==1,"single page rendering respects deck order")
    }
    check(SlideOrder(Data("<!DOCTYPE html>".utf8))==nil,"unsupported slide XML falls back")
    let plain=try PresentationSource.prepare(slides)
    check(!plain.repaired && plain.url==slides,"standard PPTX stays on the native path")
    let missing=try packed("notes.pptx",[
        "ppt/presentation.xml":#"<p:presentation xmlns:p="p" xmlns:r="r"><p:sldMasterIdLst></p:sldMasterIdLst><p:sldIdLst/></p:presentation>"#,
        "ppt/_rels/presentation.xml.rels":#"<Relationships><Relationship Id="rId9" Type="test/notesMaster" Target="notesMasters/notesMaster1.xml"/></Relationships>"#])
    let before=try Data(contentsOf:missing)
    var temp:URL?
    do {
        let prepared=try PresentationSource.prepare(missing)
        temp=prepared.url
        let same=try Data(contentsOf:missing)==before
        check(prepared.repaired && prepared.url != missing && same,"notes master repair uses a private copy")
        let again=try PresentationSource.prepare(prepared.url)
        check(!again.repaired,"notes master fix is idempotent")
    }
    check(!manager.fileExists(atPath:temp!.path),"temporary preview is removed")
    let book=PageIndex.read(slides,"pptx")
    check(book.pages.count==2 && book.pages.first?.text=="晚页样本" && book.pages.last?.hidden==true && !book.partial,"slide relationships, split text runs and visibility")
    let excel=try packed("sample.xlsx",[
        "xl/workbook.xml":#"<workbook xmlns:r="r"><sheets><sheet name="业务回顾" r:id="s"/></sheets></workbook>"#,
        "xl/_rels/workbook.xml.rels":#"<Relationships><Relationship Id="s" Target="/xl/worksheets/sheet3.xml"/></Relationships>"#,
        "xl/sharedStrings.xml":"<sst><si><t>独立指标</t></si></sst>",
        "xl/worksheets/sheet3.xml":#"<sheetData><row><c r="A2" t="s"><v>0</v></c><c r="B2"><v>17</v></c><c r="D3" t="inlineStr"><is><t>本期目标</t></is></c></row></sheetData>"#])
    let sheet=PageIndex.read(excel,"xlsx")
    check(sheet.pages.first?.sheet=="业务回顾" && sheet.pages.first?.text=="A2 独立指标\nB2 17\nD3 本期目标","Excel sheet, shared strings, cached values and inline cells")
    let pdf=base.appendingPathComponent("image.pdf")
    var rect=CGRect(x:0,y:0,width:800,height:300)
    guard let ctx=CGContext(pdf as CFURL,mediaBox:&rect,nil) else{throw AtlasError("无法创建测试 PDF")}
    let image=NSImage(size:rect.size)
    image.lockFocus();NSColor.white.setFill();rect.fill()
    ("ORBIT ATLAS 2026" as NSString).draw(at:NSPoint(x:50,y:125),withAttributes:[.font:NSFont.systemFont(ofSize:62),.foregroundColor:NSColor.black])
    image.unlockFocus()
    for i in 1...12 {
        ctx.beginPDFPage(nil)
        if i==12,let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) {ctx.draw(cg,in:rect)}
        ctx.endPDFPage()
    }
    ctx.closePDF()
    var scan=PageIndex.read(pdf,"pdf")
    check(scan.pages.count==12 && scan.emptyPages.count==12,"PDF beyond ten pages, blank pages retained")
    scan.pages=Array(scan.pages.suffix(1))
    try scan.readImages(pdf)
    check(scan.pages.first?.ocr==true && scan.pages.first?.text.uppercased().contains("ATLAS")==true,"offline Vision OCR on image-only PDF page 12")
}
