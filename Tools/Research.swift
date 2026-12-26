import Foundation

@main struct Batch {
    static func main() throws {
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        let tape = try Store.read(file)
        let out = URL(fileURLWithPath: CommandLine.arguments[2])
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var summary = "symbol,period,strategy,final,cagr,drawdown,sharpe,orders,fees\n"
        var daily = "# 六个标的的收盘观察\n\n"
        for s in symbols {
            let bars = tape[s]!
            let engine = LabEngine(bars)
            let x = Experiment(engine, symbol: s)
            daily += x.daily(bars) + "\n\n"
            for (suffix, str) in [(".md", x.markdown), ("-equity.csv", x.curveCSV), ("-orders.csv", x.ordersCSV)] {
                try str.write(to: out.appendingPathComponent(s + suffix), atomically: true, encoding: .utf8)
            }
            for p in Period.allCases {
                for r in Rule.allCases.compactMap({ engine.run($0, period: p) }) {
                    summary +=
                        [
                            s, p.rawValue, r.rule.rawValue, String(r.final), String(r.cagr), String(r.worst),
                            r.sharpe.map { String($0) } ?? "", String(r.orders.count), String(r.fees),
                        ].joined(separator: ",") + "\n"
                }
            }
        }
        let start = tape["SPY"]!.firstIndex(where: { $0.date >= "2020" })!
        var demo = PaperBook(tape: tape, index: start - 1, created: tape["SPY"]![start].date)
        try demo.advance(tape, through: tape["SPY"]!.count - 1)
        try demo.csv.write(to: out.appendingPathComponent("Replay.csv"), atomically: true, encoding: .utf8)
        try daily.write(to: out.appendingPathComponent("Daily.md"), atomically: true, encoding: .utf8)
        try summary.write(to: out.appendingPathComponent("summary.csv"), atomically: true, encoding: .utf8)
    }
}
