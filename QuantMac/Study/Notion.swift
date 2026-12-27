import Foundation
import Observation
import Security

enum NotionKey {
    static let base: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.quantmac.desktop.notion",
        kSecAttrAccount as String: "notebook",
    ]
    static func load() throws -> String {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess,
            let bytes = value as? Data, let secret = String(data: bytes, encoding: .utf8)
        else { throw Issue("未找到可读取的连接令牌。可在本次会话中直接输入。") }
        return secret
    }
    static func store(_ value: String) throws {
        guard !value.isEmpty else { throw Issue("请先输入令牌。") }
        let change = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(base as CFDictionary, change as CFDictionary)
        if status == errSecItemNotFound {
            var q = base
            q[kSecValueData as String] = Data(value.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Issue("无法保存到钥匙串。仍可仅在本次会话使用。") }
    }
    static func remove() throws {
        let s = SecItemDelete(base as CFDictionary)
        if s != errSecSuccess && s != errSecItemNotFound { throw Issue("钥匙串未允许移除。") }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
}
struct NotionPage: Equatable {
    let id, title: String
    var url: URL { URL(string: "https://www.notion.so/" + id.replacingOccurrences(of: "-", with: ""))! }
}
struct NotionService {
    typealias Object = [String: Any]
    typealias Transport = (URLRequest) async throws -> (Int, Data)
    let token: String
    let transport: Transport
    init(token: String, transport: @escaping Transport = NotionService.send) {
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.transport = transport
    }
    static func send(_ request: URLRequest) async throws -> (Int, Data) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
    static func pageID(_ raw: String) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var part = value
        if let u = URL(string: value), let scheme = u.scheme {
            guard scheme == "https", let host = u.host?.lowercased(), u.user == nil, u.password == nil,
                u.port == nil,
                ["notion.so", "notion.com", "notion.site"].contains(where: {
                    host == $0 || host.hasSuffix("." + $0)
                })
            else { throw Issue("请输入 Notion 页面网址或页面 ID。") }
            part = u.lastPathComponent
            if UUID(uuidString: part) == nil { part = String(part.suffix(32)) }
        }
        if part.count == 32 && part.allSatisfy(\.isHexDigit) {
            for index in [20, 16, 12, 8] { part.insert("-", at: part.index(part.startIndex, offsetBy: index)) }
        }
        guard let id = UUID(uuidString: part), part.count == 36 else {
            throw Issue("请从普通 Notion 页面复制带页面 ID 的链接。")
        }
        return id.uuidString.lowercased()
    }
    private func request(_ path: String, body: Object? = nil) async throws -> Object {
        guard !token.isEmpty, !token.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            throw Issue("请在本机填入有效的 Notion 令牌。")
        }
        let url = URL(string: "https://api.notion.com/v1/pages" + path)!
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 24)
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue("2026-12-01", forHTTPHeaderField: "Notion-Version")
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let status: Int
        let bytes: Data
        do { (status, bytes) = try await transport(req) } catch { throw Issue("未收到 Notion 的完整响应。请检查网络和目标页面。") }
        switch status {
        case 200...299: break
        case 401: throw Issue("Notion 令牌无效或已过期。")
        case 403, 404: throw Issue("页面不可访问。请检查页面链接、连接的共享范围和权限。")
        case 429: throw Issue("Notion 请求过于频繁，稍后再试。")
        case 400, 413: throw Issue("Notion 未接受该页面内容。请检查页面类型或改用较短的文本。")
        default: throw Issue("Notion 返回 \(status)，未自动重试。")
        }
        guard bytes.count <= 5_000_000, let json = try? JSONSerialization.jsonObject(with: bytes) as? Object
        else { throw Issue("Notion 返回的内容过大或格式不完整。") }
        return json
    }
    func inspect(_ input: String) async throws -> NotionPage {
        let id = try Self.pageID(input)
        let page = try await request("/" + id)
        guard page["object"] as? String == "page", let actual = page["id"] as? String,
            try Self.pageID(actual) == id,
            page["in_trash"] as? Bool != true, page["archived"] as? Bool != true,
            let props = page["properties"] as? [String: Object],
            let title = props.values.first(where: { $0["type"] as? String == "title" })?["title"] as? [Object]
        else { throw Issue("请选择未移入废纸篓的普通 Notion 页面。") }
        let name = title.compactMap { $0["plain_text"] as? String }.joined()
        return NotionPage(id: id, title: name.isEmpty ? "未命名页面" : name)
    }
    func read(_ page: NotionPage) async throws -> StudyNote {
        let id = try Self.pageID(page.id)
        let result = try await request("/" + id + "/markdown")
        guard let text = result["markdown"] as? String,
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            result["truncated"] as? Bool != true, (result["unknown_block_ids"] as? [String] ?? []).isEmpty
        else { throw Issue("页面为空、被截断或含无法读取的区块。请用 Notion 导出的 Markdown 文件导入。") }
        return StudyNote(
            title: page.title, body: text, origin: page.url.absoluteString,
            importedKey: "notion:" + id + ":" + Study.hash(page.title + "\n" + text))
    }
    // Encode only text, never mentions, embeds or executable blocks from imported notes.
    static func blocks(_ body: String) throws -> [Object] {
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, body.utf8.count <= 240_000
        else { throw Issue("正文为空或过长，请拆分笔记后再导出。") }
        var result = [Object]()
        func push(_ kind: String, _ text: String) {
            let rich: Object = ["type": "text", "text": ["content": text]]
            result.append(["object": "block", "type": kind, kind: ["rich_text": [rich]]])
        }
        for paragraph in body.components(separatedBy: "\n\n") {
            var raw = paragraph
            if raw.isEmpty { continue }
            var kind = "paragraph"
            if !raw.contains("\n") {
                for (prefix, style) in [("### ", "heading_3"), ("## ", "heading_2"), ("# ", "heading_1")]
                where raw.hasPrefix(prefix) {
                    raw.removeFirst(prefix.count)
                    kind = style
                    break
                }
            }
            var line = ""
            var length = 0
            for ch in raw {
                let n = String(ch).utf16.count
                guard n <= 1750 else { throw Issue("笔记包含过长的组合字符。") }
                if n + length > 1750 {
                    push(kind, line)
                    kind = "paragraph"
                    line = ""
                    length = 0
                }
                line.append(ch)
                length += n
            }
            if !line.isEmpty { push(kind, line) }
            guard result.count <= 100 else { throw Issue("超过 100 个区块。请减少选择或改用 Markdown 导出。") }
        }
        guard !result.isEmpty else { throw Issue("请先选择有内容的笔记。") }
        return result
    }
    static func payload(parent: NotionPage, title: String, body: String) throws -> Object {
        let id = try pageID(parent.id)
        guard title.utf16.count <= 500, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Issue("请填写 500 字符以内的标题。")
        }
        let heading: Object = ["type": "text", "text": ["content": title]]
        let json: Object = [
            "parent": ["type": "page_id", "page_id": id],
            "properties": ["title": ["type": "title", "title": [heading]]], "children": try blocks(body),
        ]
        guard try JSONSerialization.data(withJSONObject: json).count < 480_000 else {
            throw Issue("内容过大，请拆分笔记。")
        }
        return json
    }
    func create(_ parent: NotionPage, title: String, body: String) async throws -> NotionPage {
        let page = try await request("", body: Self.payload(parent: parent, title: title, body: body))
        guard let raw = page["id"] as? String, page["object"] as? String == "page" else {
            throw Issue("无法确认新页面，请打开父页面核对。")
        }
        let id = try Self.pageID(raw)
        guard id != parent.id else { throw Issue("未收到新的子页面 ID。") }
        return NotionPage(id: id, title: title)
    }
}

@MainActor @Observable
final class NotionDesk {
    var token = "" { didSet { clearPreview() } }
    var link = "" { didSet { clearPreview() } }
    var busy = false
    var status = ""
    var problem = false
    var page: NotionPage?
    var incoming: StudyNote?
    var receipt: NotionPage?
    var title = "QuantMac 研究笔记"
    func clearPreview() {
        page = nil
        incoming = nil
        receipt = nil
        status = ""
        problem = false
    }
    func keyAction(_ run: () throws -> Void, _ message: String) {
        do {
            try run()
            status = message
            problem = false
        } catch {
            self.status = error.localizedDescription
            problem = true
        }
    }
    func verify(_ store: Study) async {
        guard !busy else { return }
        busy = true
        clearPreview()
        defer { busy = false }
        let address = link
        let secret = token
        do {
            let remote = try await NotionService(token: secret).inspect(address)
            guard address == link, secret == token else { return }
            page = remote
            store.edit { $0.parent = remote.id }
            status = "已验证读取权限。请检查页面标题和共享成员。"
        } catch {
            problem = true
            status = error.localizedDescription
        }
    }
    func preview() async {
        guard !busy, let page else { return }
        busy = true
        problem = false
        incoming = nil
        defer { busy = false }
        do {
            let note = try await NotionService(token: token).read(page)
            guard page == self.page else { return }
            incoming = note
            status = "仅预览。确认后保存到本机。"
        } catch {
            problem = true
            status = error.localizedDescription
        }
    }
    static func key(_ page: NotionPage, _ title: String, _ body: String) -> String {
        Study.hash(page.id + "\u{0}" + title + "\u{0}" + body)
    }
    func submit(_ store: Study, parent: NotionPage, name: String, body: String, service: NotionService) async {
        guard !busy, parent == page, !store.locked else { return }
        busy = true
        problem = false
        receipt = nil
        defer { busy = false }
        let key = Self.key(parent, name, body)
        do {
            if let id = store.data.receipts[key] {
                guard id != "pending" else { throw Issue("上次写入结果不明，请先核对父页面，避免重复。") }
                receipt = NotionPage(id: try NotionService.pageID(id), title: name)
                status = "同一内容已经导出。可打开上次的子页。"
                return
            }
            _ = try NotionService.payload(parent: parent, title: name, body: body)
            guard store.edit({ $0.receipts[key] = "pending" }) else { throw Issue("本机无法写入导出记录，未发送。") }
            let made = try await service.create(parent, title: name, body: body)
            receipt = made
            if store.edit({ $0.receipts[key] = made.id }) {
                status = "已新建子页。父页面和原笔记保持不变。"
            } else {
                status = "新页面已建立，本机回执未写入。请保存链接。"
                problem = true
            }
        } catch {
            status = error.localizedDescription
            problem = true
        }
    }
}
