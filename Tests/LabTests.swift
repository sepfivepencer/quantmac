import Foundation

@main struct LabTests {
    static var checks = 0
    static func check(_ result: Bool, _ label: String) {
        guard result else { fatalError("FAIL: " + label) }
        checks += 1
    }
    static func rejects(_ label: String, _ work: () throws -> Void) {
        do {
            try work()
            fatalError("unexpected success: " + label)
        } catch { checks += 1 }
    }
    static func bar(_ date: String, _ price: Double, _ open: Double? = nil, _ factor: Double = 1) -> Bar {
        let start = open ?? price
        return Bar(
            date: date, open: start, high: max(price, start), low: min(price, start), close: price,
            adj: price * factor, volume: 1000)
    }
    static func all(_ bars: [Bar]) -> Tape { Dictionary(uniqueKeysWithValues: symbols.map { ($0, bars) }) }
    static func fixture() -> [Bar] {
        var rows = [Bar]()
        for y in 2007...2026 {
            for m in 1...12 {
                for d in 1...21 {
                    let i = Double(rows.count)
                    let price = 100 + i / 100 + 10 * sin(i / 17)
                    rows.append(bar(String(format: "%04d-%02d-%02d", y, m, d), price, price + cos(i)))
                }
            }
        }
        return rows
    }
    static func strategies() throws {
        let a = fixture()
        let engine = LabEngine(a)
        let dates = [
            "2010-12-28", "2010-12-29", "2010-12-30", "2010-12-31", "2011-01-03", "2011-01-04", "2011-01-05",
        ]
        let z = LabEngine(
            zip(dates, [100.0, 100, 100, 101, 90, 99, 92]).enumerated().map { i, b in
                bar(b.0, b.1, i == 4 ? 102 : 100)
            })
        let r = z.run(.trend, bps: 0, width: 2)!
        check(r.orders.map(\.date) == Array(dates.suffix(3)), "next-open entry and exit")
        check(abs(r.final - 10000 * 100 / 102 * 0.92) < 1e-8, "open vs close accounting")
        check(r.orders.map(\.decision) == dates[3..<6].map { Optional($0) }, "signal close before execution")
        check(z.run(.hold)!.orders.first!.decision == nil, "calendar entry")
        let fees = z.run(.trend, bps: 10, width: 2)!
        check(abs(fees.final - r.final * 0.999 / pow(1.001, 2)) < 1e-7, "cost both directions")
        let dividend = LabEngine([bar("2011-01-03", 100, nil, 0.98), bar("2011-01-04", 98)])
        check(abs(dividend.run(.hold, bps: 0)!.final - 10000) < 1e-7, "dividend neutrality")
        check(dividend.run(.hold, bps: 0)!.sharpe == nil, "zero variance")
        check(engine.run(.monthly)!.orders.count == 180, "180 installments")
        check(abs(engine.run(.monthly)!.fees - 10000 * 0.0005 / 1.0005) < 1e-7, "monthly cost included")
        check(engine.run(.hold)!.orders.count == 1, "one buy")
        check(engine.run(.hold, bps: -1) == nil && engine.run(.trend, width: 0) == nil, "invalid parameters")
        check(engine.run(.trend, period: .test)!.dates.first == "2023-01-01", "test split")
        // Equal opens can differ by one rounding unit if the daily close changes.
        let flat = Array(a.prefix(1000)).map { bar($0.date, 115, 123.9) }
        var ties = flat
        ties[850] = bar(ties[850].date, 115, 123.9.nextUp)
        check(LabEngine.walkForward(flat) == LabEngine.walkForward(ties), "opening tie must not be an up label")
        let k = a.firstIndex(where: { $0.date == "2024-01-01" })!
        var modified = a
        for i in k..<a.count { modified[i] = bar(a[i].date, 250 + Double(i % 21)) }
        let other = LabEngine(modified)
        check(engine.probabilities[0...k] == other.probabilities[0...k], "online label timing")
        for rule in Rule.allCases {
            let r = engine.run(rule)!
            let q = other.run(rule)!
            let n = r.dates.firstIndex(of: a[k].date)!
            check(r.equity.prefix(n) == q.equity.prefix(n), "prefix invariance " + rule.rawValue)
            check(
                r.equity.allSatisfy { $0 > 0 && $0.isFinite } && r.worst <= 0 && r.worst > -1,
                "finite " + rule.rawValue)
            check(
                r.orders.filter { $0.date <= a[k].date }.map(\.date)
                    == q.orders.filter { $0.date <= a[k].date }.map(\.date), "causal " + rule.rawValue)
        }
        let summary = Experiment(engine, symbol: "SPY")
        check(summary.stress.count == 5 && summary.slices.count == 3, "stress and validation")
        check(summary.curveCSV.split(separator: "\n").count == 3781, "curve export")
        check(summary.markdown.contains("索提诺") && summary.ordersCSV.contains("trend"), "report export")
    }

    @MainActor static func account(_ folder: URL) throws {
        let a = fixture()
        let i = 1200
        var prices = a
        for j in 0...4 { prices[i + j] = bar(a[i + j].date, j < 2 ? 150 : 140, 150) }
        let tape = all(prices)
        var book = PaperBook(tape: tape, index: i, created: a[i + 1].date)
        check(book.targets.count == 6, "signal after close")
        try book.advance(tape, through: i + 1)
        check(book.positions.count == 6 && abs(book.cash - 27964) < 0.001, "six capped entries with fees")
        let first = book.csv
        try book.advance(tape, through: i + 1)
        check(book.csv == first, "repeat is idempotent")
        let file = folder.appendingPathComponent("book.json")
        try Ledger.save(book, to: file)
        var manual = try Ledger.load(file)
        check(manual.csv == first, "ledger round trip")
        manual.halt("test")
        try manual.advance(tape, through: i + 4)
        check(manual.positions.isEmpty && manual.targets.isEmpty && manual.stopped != nil, "stop and no reentry")
        var backlog = try Ledger.load(file)
        backlog.halt("manual", effective: prices[i + 4].date)
        try backlog.advance(tape, through: i + 3)
        check(backlog.positions.count == 6, "manual exit cannot fill retroactively")
        try backlog.advance(tape, through: i + 4)
        check(backlog.positions.isEmpty, "manual exit on eligible opening")
        var incomplete = tape
        incomplete["MSFT"] = []
        rejects("missing data") { try book.advance(incomplete, through: i + 3) }
        check(book.csv == first, "failed batch rollback")
        try book.advance(tape, through: i + 2)
        check(book.stopped != nil && book.positions.count == 6, "close loss stop")
        try book.advance(tape, through: i + 3)
        check(book.positions.isEmpty, "liquidation on next open")
        var gap = try Ledger.load(file)
        prices[i + 2] = bar(a[i + 2].date, 110)
        try gap.advance(all(prices), through: i + 2)
        check(gap.stopped != nil && gap.positions.isEmpty && gap.value < 90000, "gap can exceed stop threshold")
        var late = PaperBook(tape: tape, index: i, created: a[i + 4].date)
        try late.advance(tape, through: i + 3)
        check(late.positions.isEmpty && late.cash == PaperBook.seed, "no pre-creation fills")
        try Data("{}".utf8).write(to: file)
        rejects("corrupt ledger") { _ = try Ledger.load(file) }
        let timestamp = ISO8601DateFormatter().date(from: "2026-12-24T19:00:00Z")!
        let eligible = LabModel.nextEligible(timestamp)
        check(eligible == "2026-12-28", "holiday and weekend handling")
    }

    static func imports() throws {
        let sample = URL(fileURLWithPath: "SampleData")
        for name in ["strategy_report.json", "trades.xlsx", "equity_curve.csv", "trades.csv", "positions.csv"] {
            let d = try DatasetImporter.load(url: sample.appendingPathComponent(name))
            if name.hasSuffix("xlsx") || name.hasSuffix("json") {
                check(
                    d.trades.count == 30 && d.equity.count == 180 && d.positions.count == 5, "multi-table " + name)
            } else {
                check(!d.trades.isEmpty || !d.equity.isEmpty || !d.positions.isEmpty, "import " + name)
            }
        }
        let xml =
            "<rss><channel><item><title><![CDATA[<text>]]></title><link>https://example.com/</link></item><item><title>bad</title><link>file:///tmp/test</link></item></channel></rss>"
        let items = try Reader.parse(Data(xml.utf8))
        check(items.count == 1 && items[0].text == "<text>", "only https news links, plain text")
        rejects("malformed news feed") { _ = try Reader.parse(Data("bad".utf8)) }
        let sampleText = String(repeating: "verify local input 1234567890\n", count: 20000)
        let response = try AgentCLI.run(command: "/bin/cat", arguments: "", prompt: sampleText, timeout: 5)
        check(sampleText == response, "large agent preview roundtrip")
        rejects("command failure") {
            _ = try AgentCLI.run(command: "/usr/bin/false", arguments: "", prompt: "test")
        }
        rejects("timeout") {
            _ = try AgentCLI.run(command: "/bin/sleep", arguments: "3", prompt: "", timeout: 0.15)
        }
    }

    @MainActor static func snapshot(_ url: URL, _ folder: URL) async throws {
        let tape = try Store.read(url)
        try Market.checkUpdate(tape, previous: tape)
        let model = LabModel(root: folder)
        try Store.write(tape, to: model.cache)
        await model.load()
        check(model.experiment?.results.count == 7 && model.paper != nil, "startup offline")
        check(
            model.paper!.positions.isEmpty && model.paper!.entries.count == 1, "no historical trades in new ledger"
        )
        model.replayYear = 2020
        model.replayHistory(steps: 23)
        check(model.demo?.positions.count == 6 && model.paper!.entries.count == 1, "demo isolation")
        model.replayHistory()
        check(model.demo!.stopped != nil && model.demo!.positions.isEmpty, "2020 crash")
        model.halt()
        let reloaded = LabModel(root: folder)
        await reloaded.load()
        check(reloaded.paper?.stopped != nil, "emergency stop survives relaunch")
        reloaded.restart()
        check(reloaded.paper?.stopped == nil, "archive and restart")
        var corrupt = tape
        for s in symbols { corrupt[s]!.remove(at: 1234) }
        rejects("shared historical gap") { try Market.validate(corrupt) }
        corrupt = tape
        for s in symbols { corrupt[s]!.remove(at: tape[s]!.count - 3) }
        rejects("shared recent gap") { try Market.validate(corrupt) }
        corrupt = tape
        corrupt["SPY"]![0] = bar(tape["SPY"]![0].date, -1)
        rejects("negative price") { try Store.write(corrupt, to: model.cache) }
        let intact = try Store.read(model.cache)
        check(intact["SPY"]![0].close > 0, "invalid update keeps old file")
        for s in symbols {
            let e = LabEngine(tape[s]!)
            for p in Period.allCases {
                let x = Experiment(e, symbol: s, period: p)
                check(x.results.count == (p == .crisis ? 5 : 7), "available strategies " + s + p.rawValue)
            }
        }
    }

    @MainActor static func main() async throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        try strategies()
        try account(folder)
        try imports()
        try await learning(folder)
        if CommandLine.arguments.count > 1 {
            try await snapshot(URL(fileURLWithPath: CommandLine.arguments[1]), folder)
        }
        print("PASS: \(checks) checks")
    }
}
