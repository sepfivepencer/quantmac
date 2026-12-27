import CryptoKit
import Foundation
import SwiftUI

struct Course: Decodable {
    let version: Int
    let stages: [Lesson]
    static let keys = ["market", "python", "data", "strategy", "backtest", "risk", "live", "ml"]

    static func resource(_ file: String) throws -> URL {
        // Permit source fixtures in the tests, never load course files from an app's working directory.
        if Bundle.main.bundleURL.pathExtension != "app" {
            return URL(fileURLWithPath: "QuantMac/Study").appendingPathComponent(file)
        }
        if let url = Bundle.main.url(forResource: file, withExtension: nil) { return url }
        throw Issue("应用缺少学习资料，请重新安装完整版本。")
    }
    static func load() throws -> Course {
        let data = try Data(contentsOf: resource("course.json"))
        let c = try JSONDecoder().decode(Course.self, from: data)
        guard c.version == 1, c.stages.map(\.id) == keys else { throw Issue("课程目录版本不兼容。") }
        for (i, s) in c.stages.enumerated() {
            guard s.n == i + 1, !s.sections.isEmpty, !s.sources.isEmpty, s.quiz.count == 4,
                s.quiz.allSatisfy({ $0.options.count == 4 && $0.options.indices.contains($0.answer) })
            else {
                throw Issue("请核对第 \(s.n) 章的题目与来源。")
            }
        }
        return c
    }
}

struct Lesson: Decodable, Identifiable {
    struct Paragraph: Decodable {
        let heading: String
        let body, bullets: [String]
        let formula, example: String?
        var text: String {
            (body + bullets.map { "- " + $0 } + [formula, example].compactMap { $0 }).joined(separator: "\n\n")
        }
    }
    struct Term: Decodable { let term, def: String }
    struct Question: Decodable {
        let q, explain: String
        let options: [String]
        let answer: Int
    }
    struct Sample: Decodable { let title, lang, src: String }
    struct Source: Decodable {
        let name, url: String
        let note: String?
    }
    struct Casework: Decodable {
        struct Trap: Decodable {
            let title, symptom, why, check: String
            let src: [Int]
        }
        struct Failure: Decodable {
            let title, body: String
            let src: [Int]
        }
        struct Interview: Decodable {
            let q, level, followup: String
            let points: [String]
            let src: [Int]
        }
        let intro: String
        let pitfalls: [Trap]
        let failures: [Failure]
        let interview: [Interview]
        let sources: [Source]
    }
    struct Lab: Decodable { let steps, caveats: [String] }
    let id, title, summary: String
    let n: Int
    let sections: [Paragraph]
    let terms: [Term]
    let quiz: [Question]
    let keywords, goals, pitfalls: [String]
    let resources, sources: [Source]
    let code: Sample
    let practice: Casework?
    let lab: Lab?
    var route: SidebarItem {
        switch id {
        case "python", "data": return .candles
        case "backtest", "ml": return .evidence
        case "live": return .paper
        default: return .lab
        }
    }
    var exercise: String {
        switch id {
        case "market": return "成交量大了，能买到同一个价格吗？"
        case "python": return "窗口变长，均线为什么会落后？"
        case "data": return "除息日的下跌都算亏损吗？"
        case "strategy": return "同一段行情，三种规则会怎样？"
        case "backtest": return "提前知道收盘价，回测会高估多少？"
        case "risk": return "从谷底涨多少，才能回到前高？"
        case "live": return "触发暂停后，为什么还会亏钱？"
        default: return "学得越细，下一段预测就越准吗？"
        }
    }
    func score(_ answers: [Int: Int]) -> Int? {
        guard quiz.indices.allSatisfy({ quiz[$0].options.indices.contains(answers[$0] ?? -1) }) else {
            return nil
        }
        return quiz.indices.filter { quiz[$0].answer == answers[$0] }.count
    }
}

struct LabRecord: Codable {
    let symbol, period, rule, through, summary: String
    let width, bps: Int
    let fingerprint: String
    @MainActor init?(_ lab: LabModel) {
        guard let x = lab.experiment, let r = x.results.first(where: { $0.rule == lab.selected }) else {
            return nil
        }
        symbol = x.symbol
        period = x.period.rawValue
        rule = r.rule.rawValue
        through = lab.latest
        width = x.width
        bps = x.bps
        let lines = [
            "\(x.symbol) · \(r.label(x.width)) · \(x.period.rawValue)",
            "窗口 \(width) 日 · 单边成本 \(bps) bp · 日线至 \(through)",
            "期初 $10,000.00 · 期末 \(dollars(r.final)) · 年化 \(percent(r.cagr)) · 回撤 \(percent(r.worst))",
            "订单 \(r.orders.count) 笔 · 费用 \(dollars(r.fees)) · 低点 \(r.dates[r.trough]) · 恢复 \(r.recovery)",
        ]
        summary = lines.joined(separator: "\n")
        fingerprint = Self.digest(lab.bars)
    }
    static func digest(_ bars: [Bar]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return Study.hash((try? encoder.encode(bars)) ?? Data())
    }
    var markdown: String { "## 实验记录\n\n" + summary + "\n\nQuantMac 2 · Yahoo Finance · 数据标识 " + fingerprint }
    @MainActor func restore(_ lab: LabModel) throws {
        guard let p = Period(rawValue: period), let r = Rule(rawValue: rule), let bars = lab.tape[symbol],
            [20, 50, 100, 150, 180, 200, 220, 250].contains(width), [0, 1, 5, 10, 20, 50].contains(bps),
            LabEngine(bars).run(r, period: p, bps: bps, width: width) != nil
        else { throw Issue("缺少匹配的实验参数或行情。") }
        lab.symbol = symbol
        lab.period = p
        lab.bps = bps
        lab.width = width
        lab.selected = r
        if Self.digest(bars) != fingerprint { lab.error = "行情与原笔记不同。此处为相同参数在现有行情上的新计算。" }
    }
}

struct StudyNote: Identifiable, Codable {
    var id = UUID()
    var title: String
    var body: String
    var lesson: String = ""
    var record: LabRecord?
    var origin: String?
    var importedKey: String?
    var updated = Date()
    var archived = false
    var markdown: String {
        var parts = ["# " + (title.isEmpty ? "未命名" : title), body]
        if let record { parts.append(record.markdown) }
        if let origin { parts.append("来源 · " + origin) }
        return parts.joined(separator: "\n\n")
    }
}
struct StudyData: Codable {
    var version = 1
    var completed = Set<String>()
    var scores = [String: Int]()
    var read = [String: Set<Int>]()
    var notes = [StudyNote]()
    var receipts = [String: String]()
    var parent = ""
    var current = "market"
    var positions = [String: Int]()
}

enum LessonPart: String, CaseIterable {
    case read = "讲义"
    case practice = "动手实验"
    case terms = "术语"
    case test = "测验"
    case links = "代码与资料"
}

@MainActor @Observable
final class Study {
    let lessons: [Lesson]
    private(set) var data = StudyData()
    var error: String?
    var status = "进度与笔记仅保存在这台 Mac"
    private(set) var locked = false
    var part: LessonPart = .read
    var noteID: UUID?
    var showArchived = false
    var query = ""
    var basket = Set<UUID>()
    var answers = [String: [Int: Int]]()
    var graded = Set<String>()
    var routeBack: SidebarItem?
    var active: Lesson? { lessons.first { $0.id == data.current } ?? lessons.first }
    var currentNote: StudyNote? { data.notes.first { $0.id == noteID } }
    var selected: [StudyNote] { data.notes.filter { basket.contains($0.id) && !$0.archived } }
    var bundled: String { selected.map(\.markdown).joined(separator: "\n\n---\n\n") }
    let folder: URL
    var file: URL { folder.appendingPathComponent("study.json") }
    init(folder: URL? = nil) {
        self.folder =
            folder
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuantMac/Study")
        var stages = [Lesson]()
        var warning: String?
        do { stages = try Course.load().stages } catch { warning = "无法打开课程。" + error.localizedDescription }
        self.lessons = stages
        self.error = warning
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            let d = try JSONDecoder().decode(StudyData.self, from: Data(contentsOf: file))
            guard d.version == 1, Set(d.notes.map(\.id)).count == d.notes.count else {
                throw Issue("版本或笔记编号异常。")
            }
            data = d
            noteID = d.notes.first(where: { !$0.archived })?.id
        } catch {
            locked = true
            self.error = "学习记录读取失败，已停止写入以保护原件。" + error.localizedDescription
        }
    }
    nonisolated static func hash(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
    nonisolated static func hash(_ string: String) -> String { hash(Data(string.utf8)) }
    @discardableResult func edit(_ change: (inout StudyData) -> Void) -> Bool {
        guard !locked else { return false }
        var next = data
        change(&next)
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let bytes = try JSONEncoder().encode(next)
            try bytes.write(to: file, options: .atomic)
            data = next
            error = nil
            return true
        } catch {
            self.error = "保存失败。" + error.localizedDescription
            return false
        }
    }
    func visit(_ key: String, _ tab: LessonPart = .read, section: Int? = nil) {
        guard let s = lessons.first(where: { $0.id == key }) else { return }
        edit { d in
            d.current = key
            if let i = section, s.sections.indices.contains(i) { d.positions[key] = i }
        }
        part = tab
        query = ""
    }
    func mark(_ s: Lesson, index: Int, forward: Bool) {
        guard s.sections.indices.contains(index) else { return }
        edit { d in
            d.read[s.id, default: []].insert(index)
            if forward, index + 1 < s.sections.count { d.positions[s.id] = index + 1 }
        }
        if index + 1 == s.sections.count { part = .practice }
    }
    func grade(_ s: Lesson) {
        guard let score = s.score(answers[s.id] ?? [:]) else { return }
        if edit({ d in
            d.scores[s.id] = max(score, d.scores[s.id] ?? 0)
            if score >= 3 { d.completed.insert(s.id) }
        }) {
            graded.insert(s.id)
        }
    }
    func add(_ note: StudyNote) {
        if let key = note.importedKey, let other = data.notes.first(where: { $0.importedKey == key }) {
            select(other)
            status = "已导入过这份内容，保留现有编辑。"
            return
        }
        if edit({ $0.notes.insert(note, at: 0) }) {
            select(note)
            status = "已保存到本机。"
        }
    }
    func select(_ note: StudyNote) {
        noteID = note.id
        showArchived = note.archived
    }
    func update(_ id: UUID, _ change: (inout StudyNote) -> Void) {
        guard let i = data.notes.firstIndex(where: { $0.id == id }) else { return }
        if edit({ d in
            change(&d.notes[i])
            d.notes[i].updated = Date()
        }) {
            status = "所有更改已存到本机。"
        }
    }
    func archive(_ note: StudyNote) {
        update(note.id) { $0.archived.toggle() }
        basket.remove(note.id)
        noteID = data.notes.first(where: { $0.archived == showArchived })?.id
    }
    func capture(_ lab: LabModel, lesson: String = "") {
        guard let record = LabRecord(lab) else { return }
        let comparison =
            lab.selected == .trend || lab.selected == .hold
            ? (lab.experiment?.conclusion ?? "")
            : (lab.experiment?.results.first(where: { $0.rule == lab.selected })?.rule.detail ?? "")
        add(
            StudyNote(
                title: record.summary.components(separatedBy: "\n")[0],
                body: "## 假设\n\n我想检验……\n\n## 观察\n\n\(comparison)\n\n## 反例与下一步\n\n只改变一个参数，再看……", lesson: lesson,
                record: record))
    }
    func save(_ text: String, name: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        if panel.runModal() == .OK, let target = panel.url {
            do {
                try text.write(to: target, atomically: true, encoding: .utf8)
                status = "已导出 " + target.lastPathComponent
            } catch { self.error = error.localizedDescription }
        }
    }
}
