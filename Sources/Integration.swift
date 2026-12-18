import SwiftUI

extension Entry {
    var canGraph:Bool{previewable && (isExternal || path.hasPrefix(roots[0]+"/"))}
}
extension Controller {
    func routeModules(){
        connectSearch()
        model.toGraph={ [weak self] e in self?.graphFile(e) }
        model.toColumns={ [weak self] e in self?.locate(e) }
        relation.onIndexReady={ [weak self] in
            guard let self,let e=self.pendingGraph else{return}
            self.pendingGraph=nil
            if self.browsing && self.relation.rule==self.pendingRule {self.graphFile(e,retry:false)}
        }
    }
    func graphFile(_ e:Entry,retry:Bool=true){
        guard e.canGraph else{return}
        showRelations()
        relation.graphMode=true
        relation.board.inspectID=nil
        if let doc=relation.docs.first(where:{$0.id==(e.identity.isEmpty ? e.path:e.identity)}) {
            relation.show(RuleSet(chosen:doc.id))
            pendingGraph=nil
        }else if retry {
            pendingRule=relation.rule;pendingGraph=e
            if !relation.busy {model.refresh()}
        }else{relation.notice="索引里暂时找不到这份资料，请确认文件仍在资料库中。"}
    }
    func locate(_ old:Entry){
        guard let e=model.catalog.resolve(old.path,old.identity),
            old.identity.isEmpty || e.identity==old.identity else{
            relation.notice="文件位置已变化，正在刷新。";model.refresh();return
        }
        let parts=e.parent.split(separator:"/")
        guard !parts.isEmpty else{return}
        showColumns()
        search.searchField.stringValue=""
        let next=e.origin.map{Location(branch:$0.key,sub:$0.key)} ?? Location(branch:parts.prefix(2).joined(separator:"/"),sub:parts.prefix(3).joined(separator:"/"))
        if model.location != next {model.stack.append(model.location);model.future=[]}
        model.exitFilter();model.highlight=nil;model.query="";model.scope="";model.location=next;model.rebuild()
        model.collapsedGroups.remove(e.parent)
        model.highlight=e.path;model.revealSerial+=1
        if split.splitViewItems[0].isCollapsed{split.splitViewItems[0].isCollapsed=false}
    }
}
