import SwiftUI
import AppKit

struct Concept:Identifiable {
    var edge:Edge?
    var files:[Clip]
    var why:String=""
    var inferred:Bool{!why.isEmpty}
    var id:String{edge?.id ?? "file:"+files[0].id}
    var name:String{edge?.value ?? files[0].title}
    var axis:String{edge?.axis ?? (inferred ? "相关文件":"文件")}
}
struct Neighbourhood {
    let groups:[String:[Concept]]
    init(_ q:RuleSet,_ files:[Clip],_ focus:Clip?,_ suggested:[Suggestion]){
        var map=[String:Concept]()
        for d in focus.map({[$0]}) ?? files {
            for e in d.tags where e.axis != "收录于" {
                if focus==nil && (q.filters[e.axis]?.contains(e.value)==true || normalized(e.value)==normalized(q.query)){continue}
                map[e.id,default:Concept(edge:e,files:[])].files.append(d)
            }
        }
        var g=Dictionary(grouping:map.values.sorted{a,b in
            if a.files.count != b.files.count{return a.files.count>b.files.count}
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        },by:{$0.axis})
        if focus==nil && !files.isEmpty {g["文件"]=files.map{Concept(files:[$0])}}
        if !suggested.isEmpty {g["相关文件"]=suggested.map{Concept(files:[$0.doc],why:$0.reason)}}
        groups=g
    }
}

typealias GraphData=([Clip],Clip?,[Suggestion],Neighbourhood)
extension Relations {
    func network()->GraphData{
        if let loaded=networkCache{return loaded}
        let list=visible
        let file=list.first{$0.id==rule.chosen}
        let related=rule.asking ? []:recommendations(list,file)
        let data=(list,file,related,Neighbourhood(rule,list,file,related))
        networkCache=data
        return data
    }
}
