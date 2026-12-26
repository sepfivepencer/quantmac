import Foundation

struct PaperEntry: Codable {
    let date: String
    let equity, cash, drawdown, change: Double
    let details: [String]
}
struct PaperBook: Codable {
    static let seed = 100000.0
    static let cost = 0.0005
    var cash = seed
    var positions = [String: Double]()
    var peak = seed
    var stopped: String?
    // A stop requested today cannot sell at a historical open while catching up.
    var manualExitDate: String?
    var entries: [PaperEntry]
    var targets: [String]
    let created: String
    var latest: PaperEntry { entries.last! }
    var invested: Double { positions.values.reduce(0, +) }
    var value: Double { cash + invested }
    var csv: String {
        (["date,equity,cash,drawdown,change,events"]
            + entries.map { e in
                [
                    e.date, String(e.equity), String(e.cash), String(e.drawdown), String(e.change),
                    e.details.joined(separator: " / "),
                ].joined(separator: ",")
            }).joined(separator: "\n") + "\n"
    }
    static func signals(_ tape: Tape, _ i: Int) -> [String] {
        guard i >= 199 else { return [] }
        return symbols.filter { s in
            let a = tape[s]!
            return a[i].adj > a[(i - 199)...i].reduce(0) { $0 + $1.adj } / 200
        }
    }
    init(tape: Tape, index: Int, created: String) {
        self.created = created
        targets = Self.signals(tape, index)
        entries = [
            PaperEntry(
                date: tape["SPY"]![index].date, equity: Self.seed, cash: Self.seed, drawdown: 0, change: 0,
                details: ["建账，等待下一交易日"])
        ]
    }
    mutating func halt(_ reason: String, effective: String? = nil) {
        guard stopped == nil else { return }
        stopped = reason
        manualExitDate = effective
        targets = []
        let e = latest
        entries[entries.count - 1] = PaperEntry(
            date: e.date, equity: e.equity, cash: e.cash, drawdown: e.drawdown, change: e.change,
            details: e.details + ["暂停 · " + reason])
    }
    func validate() throws {
        guard !entries.isEmpty, cash >= 0, peak >= Self.seed, peak == entries.map(\.equity).max(),
            entries.allSatisfy({ $0.equity > 0 && $0.cash >= 0 && $0.cash <= $0.equity && $0.drawdown <= 0 }),
            positions.allSatisfy({ symbols.contains($0.key) && $0.value >= 0 }),
            abs(latest.equity - value) < 0.001, abs(latest.cash - cash) < 0.001,
            Set(targets).isSubset(of: symbols),
            zip(entries, entries.dropFirst()).allSatisfy({ $0.date < $1.date })
        else { throw Issue("模拟账本校验失败，已停止写入") }
    }
    // Position values, not share counts, survive dividend and split revisions.
    mutating func advance(_ tape: Tape, through end: Int) throws {
        try validate()
        guard let spy = tape["SPY"], let start = spy.firstIndex(where: { $0.date == latest.date }), start <= end,
            end < spy.count
        else { throw Issue("行情缺少模拟账户的起始日期") }
        guard start < end else { return }
        var copy = self
        for i in (start + 1)...end {
            try copy.step(tape, i)
        }
        try copy.validate()
        self = copy
    }
    private mutating func step(_ tape: Tape, _ i: Int) throws {
        let date = tape["SPY"]![i].date
        let previous = value
        var log = [String]()
        for s in symbols {
            guard let a = tape[s], a.indices.contains(i), a[i].date == date, a[i - 1].date == latest.date,
                a[i].adjustedOpen > 0, a[i - 1].adj > 0, a[i].adj > 0,
                abs(a[i].adj / a[i - 1].adj - 1) < 0.7
            else { throw Issue("缺少有效的 \(s) 行情，暂停模拟结算") }
            if let amount = positions[s] { positions[s] = amount * a[i].adjustedOpen / a[i - 1].adj }
        }
        let base = value
        let gapStop = base / previous <= 0.97 || base / peak <= 0.90
        if gapStop && stopped == nil {
            stopped = "开盘风险限制"
            log.append("暂停 · 开盘风险限制")
        }
        let awaitingExit = manualExitDate.map { date < $0 } ?? false
        let active = stopped == nil && date >= created ? targets : []
        // Only resize on entry or when an opening cap has been exceeded.
        let resize = invested > base * 0.749
        for s in symbols {
            guard let current = positions[s] else { continue }
            if awaitingExit { continue }
            let keep =
                active.contains(s)
                ? ((resize || current > base * 0.1499) ? min(current, base * 0.12) : current) : 0
            let sell = current - keep
            if sell > 0 {
                let fee = sell * Self.cost
                cash += sell - fee
                if keep == 0 { positions.removeValue(forKey: s) } else { positions[s] = keep }
                log.append("卖出 \(s) \(decimal(sell)) 费用 \(decimal(fee))")
            }
        }
        for s in active where positions[s] == nil {
            let budget = min(base * 0.12, max(0, base * 0.749 - invested), cash / (1 + Self.cost))
            if budget > 1 {
                let fee = budget * Self.cost
                cash -= budget + fee
                positions[s] = budget
                log.append("买入 \(s) \(decimal(budget)) 费用 \(decimal(fee))")
            }
        }
        guard cash >= 0,
            awaitingExit || (invested <= 0.75 * value && positions.values.allSatisfy({ $0 <= 0.15 * value }))
        else {
            throw Issue("开盘仓位超限，模拟结算已回滚")
        }
        for s in symbols where positions[s] != nil {
            let b = tape[s]![i]
            positions[s]! *= b.close / b.open
        }
        peak = max(peak, value)
        let loss = value / previous - 1
        let draw = value / peak - 1
        if stopped == nil && (loss <= -0.03 || draw <= -0.10) {
            stopped = loss <= -0.03 ? "单日亏损达到 3%" : "累计回撤达到 10%"
            log.append("触发风控，下次开盘退出")
        }
        targets = stopped == nil ? Self.signals(tape, i) : []
        entries.append(
            PaperEntry(date: date, equity: value, cash: cash, drawdown: draw, change: loss, details: log))
    }
}

enum Ledger {
    static func load(_ url: URL) throws -> PaperBook {
        let book = try JSONDecoder().decode(PaperBook.self, from: Data(contentsOf: url))
        try book.validate()
        return book
    }
    static func save(_ book: PaperBook, to url: URL) throws {
        try book.validate()
        try JSONEncoder().encode(book).write(to: url, options: .atomic)
    }
}
