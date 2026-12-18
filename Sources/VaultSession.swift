import Foundation

enum KeyAccessError:LocalizedError {
    case missing, permission, invalid
    var errorDescription:String?{
        switch self {
        case .permission:return "请在智能分析设置中授权钥匙串"
        case .missing:return "请在智能分析设置中保存 DeepSeek 密钥"
        case .invalid:return "无法读取密钥，请在智能分析设置中更新"
        }
    }
}

@MainActor extension Relations {
    func connectKey(interactive:Bool, retry:Bool=false, setup:Bool=false) {
        guard !authorizing && !testing && !processing && !searching else{return}
        authorizing=true
        let original=rule
        report=interactive ? "请在系统窗口选择「始终允许」":"正在检查本机授权"
        Task {
            do {
                let persistent=try await Task.detached(priority:.userInitiated){
                    try Vault.check(interactive:interactive)
                    return Vault.verifySilentAccess()
                }.value
                if setup {
                    let ok=await Task.detached {
                        (0..<3).allSatisfy{_ in Vault.verifySilentAccess()}
                    }.value
                    print("repeat read success:",ok);fflush(stdout)
                }
                self.needsAccess=false
                self.authorizing=false
                self.report=persistent ? "钥匙串已授权 · 可直接使用":"本次运行已授权，退出后可能需要重新连接"
                if setup {print("Keychain session ready. Persistent access:",persistent);fflush(stdout);self.notice=self.report}
                if retry && self.rule==original && original.asking && self.prefs.askCloud==true {self.ask()}
                self.drain()
            }catch{
                self.needsAccess=true
                self.authorizing=false
                self.report=error.localizedDescription
                if setup {print("Keychain authorization needed");fflush(stdout)}
                if setup && !interactive, case KeyAccessError.permission=error {
                    self.connectKey(interactive:true,setup:true)
                }
            }
        }
    }
}
