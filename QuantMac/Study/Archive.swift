import Foundation

struct StudyImport: Identifiable {
    let id = UUID()
    var notes = [StudyNote]()
    var passed = Set<String>()
    var scores = [String: Int]()
    var label: String
    var warnings = [String]()
    var read = [String: Set<Int>]()
    typealias Object = [String: Any]

    static func blocks(_ rows: [Object], depth: Int = 0) -> String {
        guard depth < 12 else { return "[嵌套过深，请核对原件]" }
        return rows.map { b in
            let title = (b["rich"] as? [Object] ?? []).compactMap { $0["text"] as? String }.joined()
            var out = title
            if let child = b["children"] as? [Object] { out += "\n" + blocks(child, depth: depth + 1) }
            return out
        }.joined(separator: "\n")
    }
    static func decode(_ bytes: Data, filename: String) throws -> StudyImport {
        guard bytes.count <= 16_000_000 else { throw Issue("文件过大，请分批导入 16 MB 以内的文件。") }
        var result = StudyImport(label: filename)
        if !filename.lowercased().hasSuffix(".json") {
            guard let text = String(data: bytes, encoding: .utf8),
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw Issue("请使用带正文的 UTF-8 Markdown 或文本文件。") }
            let title = String(text.split(separator: "\n").first?.prefix(90) ?? "")
            let heading = title.hasPrefix("# ") ? String(title.dropFirst(2)) : filename
            result.notes = [
                StudyNote(
                    title: heading, body: text, origin: filename, importedKey: "markdown:" + Study.hash(bytes))
            ]
            return result
        }
        guard let doc = try JSONSerialization.jsonObject(with: bytes) as? Object else {
            throw Issue("无法识别的学习记录。")
        }
        if doc["version"] != nil && doc["notes"] != nil {
            let s = try JSONDecoder().decode(StudyData.self, from: bytes)
            guard s.version == 1 else { throw Issue("新版本的笔记需要更新应用才能导入。") }
            result.passed = s.completed.intersection(Course.keys)
            result.read = s.read.filter { Course.keys.contains($0.key) }
            result.scores = s.scores.filter { Course.keys.contains($0.key) && (0...4).contains($0.value) }
            for var item in s.notes {
                item.importedKey = "backup:" + item.id.uuidString + Study.hash(item.markdown)
                result.notes.append(item)
            }
            return result
        }
        let allowed = ["kb.notes.v1", "kb.basket.v1", "kb.progress.v1", "kb.lab.draft.v1", "kb.lab.code.v1"]
        guard !doc.isEmpty, Set(doc.keys).isSubset(of: Set(allowed)) else {
            throw Issue("只接受旧站五类学习记录。请勿导出浏览器会话或登录信息。")
        }
        if let p = doc["kb.progress.v1"] as? Object {
            for key in Course.keys {
                if ((p["done"] as? Object)?[key] as? NSNumber)?.boolValue == true { result.passed.insert(key) }
                if let score = (p["quiz"] as? Object)?[key] as? Int, (0...4).contains(score) {
                    result.scores[key] = score
                    if score >= 3 { result.passed.insert(key) }
                }
            }
        }
        for key in allowed where doc[key] != nil && !(doc[key] is NSNull) {
            let list = key == "kb.notes.v1" || key == "kb.basket.v1"
            guard list ? doc[key] is [Object] : doc[key] is Object else { throw Issue("旧站记录格式有误。" + key) }
        }
        for key in ["kb.notes.v1", "kb.basket.v1"] {
            for row in doc[key] as? [Object] ?? [] {
                let title = (row["title"] as? String) ?? "未命名笔记"
                let body =
                    (row["text"] as? String) ?? (row["snippet"] as? String)
                    ?? blocks(row["blocks"] as? [Object] ?? [])
                let link = (row["url"] as? String) ?? (row["href"] as? String)
                let suffix = key == "kb.basket.v1" ? " · 收藏" : ""
                let raw = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
                var n = StudyNote(
                    title: title + suffix, body: body, lesson: row["stage"] as? String ?? "",
                    origin: link ?? "Knowledge", importedKey: key + Study.hash(raw))
                if let ms = row["updated"] as? Double, ms > 0, ms < 4e12 {
                    n.updated = Date(timeIntervalSince1970: ms / 1000)
                }
                if row["truncated"] as? Bool == true { result.warnings.append("原记录 \(title) 有截断标记。") }
                if body.isEmpty { result.warnings.append("「\(title)」仅有标题或引用。") }
                result.notes.append(n)
            }
        }
        for key in ["kb.lab.draft.v1", "kb.lab.code.v1"] {
            for (name, value) in (doc[key] as? Object ?? [:]).sorted(by: { $0.key < $1.key }) {
                let body: String
                if let code = value as? String {
                    body = code
                } else {
                    let raw = try JSONSerialization.data(
                        withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed])
                    body = String(decoding: raw, as: UTF8.self)
                }
                let title = (key.contains("code") ? "代码备份 · " : "实验草稿 · ") + name
                result.notes.append(
                    StudyNote(
                        title: title, body: body, lesson: "strategy", origin: "Knowledge",
                        importedKey: key + name + Study.hash(body)))
            }
        }
        guard !result.notes.isEmpty || !result.passed.isEmpty || !result.scores.isEmpty else {
            throw Issue("没有找到可导入的笔记或进度。")
        }
        return result
    }
}

extension Study {
    func merge(_ input: StudyImport) {
        var added = 0
        if edit({ d in
            var ids = Set(d.notes.map(\.id))
            var keys = Set(d.notes.compactMap(\.importedKey))
            var incoming = [StudyNote]()
            for var item in input.notes {
                if let key = item.importedKey, !keys.insert(key).inserted { continue }
                if ids.contains(item.id) {
                    if d.notes.contains(where: { $0.id == item.id && $0.markdown == item.markdown }) {
                        continue
                    }
                    item.id = UUID()
                    item.title += " · 副本"
                }
                ids.insert(item.id)
                incoming.append(item)
            }
            d.notes.insert(contentsOf: incoming, at: 0)
            added = incoming.count
            d.completed.formUnion(input.passed)
            for (key, best) in input.scores { d.scores[key] = max(d.scores[key] ?? 0, best) }
            for (key, items) in input.read { d.read[key, default: []].formUnion(items) }
        }) {
            if let n = data.notes.first(where: { !$0.archived }) { select(n) }
            status = "导入 \(added) 条，跳过 \(input.notes.count-added) 条重复内容。原笔记已保留。"
        }
    }
    func backup() {
        do {
            var d = data
            d.receipts = [:]
            d.parent = ""
            let text = String(decoding: try JSONEncoder().encode(d), as: UTF8.self)
            save(text, name: "QuantMac-study.json")
        } catch { self.error = error.localizedDescription }
    }
}
