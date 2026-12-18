import Foundation
import Security
import LocalAuthentication

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum Vault {
    private static func query(interactive: Bool) throws -> [String: Any] {
        guard !testing else { throw KeyAccessError.permission }
        let context = LAContext()
        context.interactionNotAllowed = !interactive
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "app.mindmyfiles.mac.deepseek",
                kSecAttrAccount as String: "deepseek",
                kSecUseAuthenticationContext as String: context]
    }

    private static func read(interactive: Bool) throws -> Data {
        var q = try query(interactive: interactive)
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { throw KeyAccessError.missing }
        guard status == errSecSuccess else { throw KeyAccessError.permission }
        guard let data = item as? Data, valid(data) else { throw KeyAccessError.invalid }
        return data
    }

    private static func valid(_ data: Data) -> Bool {
        (12...512).contains(data.count) && data.allSatisfy { $0 >= 33 && $0 < 127 }
    }

    static func check(interactive: Bool = false) throws { _ = try read(interactive: interactive) }
    static func verifySilentAccess() -> Bool { (try? check()) != nil }

    static func save(_ key: String) throws {
        let data = Data(key.utf8)
        guard valid(data) else { throw KeyAccessError.invalid }
        var q = try query(interactive: true)
        let values = [kSecValueData as String: data]
        let status = SecItemUpdate(q as CFDictionary, values as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw KeyAccessError.permission }
        q[kSecValueData as String] = data
        q[kSecAttrLabel as String] = "MindMyFiles · DeepSeek"
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw KeyAccessError.permission }
    }

    static func remove() throws {
        let status = SecItemDelete(try query(interactive: true) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeyAccessError.permission }
    }

    static func send(_ body: Data) async throws -> Data {
        guard !testing, body.count <= 1_048_576,
              let input = try JSONSerialization.jsonObject(with:body) as? [String: Any],
              input["stream"] as? Bool == false,
              let limit = input["max_tokens"] as? Int, (1...4096).contains(limit),
              let model = input["model"] as? String, model.hasPrefix("deepseek-")
        else { throw AtlasError("请求无效") }
        let key = try read(interactive: false)
        var req = URLRequest(url: URL(string:"https://api.deepseek.com/chat/completions")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.httpBody = body
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.setValue("Bearer " + String(decoding:key,as:UTF8.self),forHTTPHeaderField:"Authorization")
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (response, metadata) = try await session.data(for:req)
        switch (metadata as? HTTPURLResponse)?.statusCode {
        case 200:
            guard response.count < 2_097_152, response.range(of:key) == nil else { throw AtlasError("响应无效") }
            return response
        case 401: throw AtlasError("密钥无效")
        case 402: throw AtlasError("余额不足")
        case 429: throw AtlasError("服务限流，请稍后重试")
        default: throw AtlasError("DeepSeek 网络或响应异常")
        }
    }
}
