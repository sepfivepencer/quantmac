import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class LabModel {
    private(set) var tape: Tape = [:]
    private(set) var experiment: Experiment?
    var symbol = "SPY" { didSet { if oldValue != symbol { recalculate() } } }
    var period: Period = .full { didSet { recalculate() } }
    var bps = 5 { didSet { recalculate() } }
    var width = 200 { didSet { recalculate() } }
    var selected: Rule = .trend
    var span = 120
    var offset = 0
    var busy = false
    var message = "正在读取本机日线…"
    var error: String?
    private(set) var paper: PaperBook?
    private(set) var demo: PaperBook?
    var replay = false
    var replayYear = 2020 { didSet { if !bars.isEmpty { replayHistory() } } }
    var replayEnd = 0
    var replayStart: Int { max(0, (bars.firstIndex(where: { $0.date >= String(replayYear) }) ?? 1) - 1) }
    var replayLimit: Int { max(0, bars.count - 1 - replayStart) }
    func replayHistory(steps: Int? = nil) {
        let start = replayStart
        replayEnd = max(0, min(steps ?? replayLimit, replayLimit))
        var history = PaperBook(tape: tape, index: start, created: bars[start + 1].date)
        do {
            try history.advance(tape, through: start + replayEnd)
            demo = history
        } catch {
            demo = nil
            self.error = error.localizedDescription
        }
    }
    var account: PaperBook? { replay ? demo : paper }
    var bars: [Bar] { tape[symbol] ?? [] }
    var latest: String { bars.last?.date ?? "—" }
    var root: URL
    var cache: URL { root.appendingPathComponent("daily.sqlite") }
    var ledger: URL { root.appendingPathComponent("paper.json") }
    var daily: String { experiment?.daily(bars) ?? "" }
    var paperError: String?
    private var loaded = false
    var scheduled = false
    var lastAttempt: Date?

    static func lastComplete(_ now: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        var date = now
        if day(now, format: "HHmm") < "1830" {
            date = calendar.date(byAdding: .day, value: -1, to: date)!
        }
        while calendar.isDateInWeekend(date) || Market.closed.contains(day(date)) {
            date = calendar.date(byAdding: .day, value: -1, to: date)!
        }
        return day(date)
    }

    func shouldRefresh(_ now: Date) -> Bool {
        guard scheduled, loaded, !busy, paperError == nil,
            (bars.last?.date ?? "") < Self.lastComplete(now)
        else { return false }
        return lastAttempt.map { now.timeIntervalSince($0) >= 1800 } ?? true
    }

    func pollSchedule() async {
        while scheduled && !Task.isCancelled {
            let now = Date()
            if shouldRefresh(now) {
                lastAttempt = now
                await update()
            }
            do { try await Task.sleep(for: .seconds(180)) } catch { return }
        }
    }
    init(root: URL? = nil) {
        self.root =
            root
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuantMac/Lab")
    }

    func load() async {
        guard !loaded && !busy else { return }
        loaded = true
        busy = true
        defer { busy = false }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let files = [cache, Bundle.main.url(forResource: "market", withExtension: "sqlite")].compactMap {
                $0
            }
            var warning: String?
            for file in files where FileManager.default.fileExists(atPath: file.path) {
                do {
                    let snapshot = try await Task.detached { try Store.read(file) }.value
                    accept(snapshot)
                    if let warning { error = warning }
                    return
                } catch { warning = "本地行情库读取失败。" + error.localizedDescription }
            }
            self.error = warning
            message = "请点更新日线，首次加载需要联网。"
        } catch { self.error = error.localizedDescription }
    }

    func update() async {
        guard !busy else { return }
        busy = true
        error = nil
        message = "正在核对六组日线，完成前保留原数据…"
        defer { busy = false }
        do {
            let previous = tape
            let url = cache
            let fresh = try await Task.detached {
                let next = try await Market.download()
                if !previous.isEmpty {
                    try Market.checkUpdate(next, previous: previous)
                    if next["SPY"]?.last?.date == previous["SPY"]?.last?.date { return previous }
                }
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Store.write(next, to: url)
                return next
            }.value
            accept(fresh)
        } catch {
            self.error = error.localizedDescription + "。原数据未被替换。"
            message = tape.isEmpty ? "暂无行情，请重试。" : "日线截至 " + latest + " · 更新失败，沿用本机快照"
        }
    }

    func accept(_ snapshot: Tape) {
        tape = snapshot
        offset = 0
        recalculate()
        message = "日线截至 \(latest)（纽约） · 仅模拟 · 不连接券商"
        let end = bars.count - 1
        replayHistory()
        paperError = nil
        do {
            var book: PaperBook
            if FileManager.default.fileExists(atPath: ledger.path) {
                book = try Ledger.load(ledger)
                try book.advance(tape, through: end)
            } else {
                // Never create a fill for an opening auction that already happened.
                book = PaperBook(tape: tape, index: end, created: Self.nextEligible())
            }
            try Ledger.save(book, to: ledger)
            paper = book
        } catch {
            paper = nil
            paperError = "模拟账本暂停。" + error.localizedDescription
        }
    }
    static func nextEligible(_ now: Date = Date()) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        var d = day(now, format: "HHmm") < "0930" ? now : cal.date(byAdding: .day, value: 1, to: now)!
        while cal.isDateInWeekend(d) || Market.closed.contains(day(d)) {
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        return day(d)
    }
    func recalculate() {
        guard !bars.isEmpty else { return }
        let x = Experiment(LabEngine(bars), symbol: symbol, period: period, bps: bps, width: width)
        if !x.results.contains(where: { $0.rule == selected }) { selected = .trend }
        experiment = x
    }
    func halt() {
        guard var book = paper else { return }
        let effective = Self.nextEligible()
        book.halt("手动停止，最早退出日 " + effective, effective: effective)
        do {
            try Ledger.save(book, to: ledger)
            paper = book
        } catch { self.error = error.localizedDescription }
    }
    func restart() {
        guard let book = paper, book.stopped != nil, book.positions.isEmpty else { return }
        do {
            try Ledger.save(book, to: root.appendingPathComponent("archive-" + UUID().uuidString + ".json"))
            let fresh = PaperBook(tape: tape, index: bars.count - 1, created: Self.nextEligible())
            try Ledger.save(fresh, to: ledger)
            paper = fresh
            message = "原账本已归档，新账本从下一次可用开盘开始。"
        } catch { self.error = error.localizedDescription }
    }
    func export(_ text: String, _ file: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                message = "已保存 " + url.lastPathComponent
            } catch { self.error = error.localizedDescription }
        }
    }
}
