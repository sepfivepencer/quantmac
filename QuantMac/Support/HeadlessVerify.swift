import Foundation

private final class QuoteBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [QuoteSnapshot] = []
    func set(_ items: [QuoteSnapshot]) { lock.withLock { values = items } }
    func read() -> [QuoteSnapshot] { lock.withLock { values } }
}

enum HeadlessVerify {
    static func runAndExit() -> Never {
        let args = CommandLine.arguments
        let sampleDir =
            argumentValue("--sample-dir", in: args)
            ?? Bundle.main.resourceURL?.appendingPathComponent("SampleData").path
            ?? FileManager.default.currentDirectoryPath + "/SampleData"
        let outputPath =
            argumentValue("--out", in: args)
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("quantmac-verify.json").path

        var report: [String: Any] = [
            "ok": false,
            "sampleDir": sampleDir,
        ]

        do {
            let course = try Course.load()
            let sample = try WeeklySample.bundled.get()
            let ranking = try sample.run(.init())
            let lessonReport: [String: Any] = [
                "chapters": course.stages.count,
                "sections": course.stages.flatMap(\.sections).count,
                "questions": course.stages.flatMap(\.quiz).count,
                "symbols": sample.rows.first?.count ?? 0,
                "periods": ranking.periods,
                "meanIC": ranking.mean,
            ]
            let jsonURL = URL(fileURLWithPath: sampleDir).appendingPathComponent("strategy_report.json")
            let csvURL = URL(fileURLWithPath: sampleDir).appendingPathComponent("equity_curve.csv")
            let xlsxURL = URL(fileURLWithPath: sampleDir).appendingPathComponent("trades.xlsx")

            let jsonSet = try DatasetImporter.load(url: jsonURL)
            let csvSet = try DatasetImporter.load(url: csvURL)
            var xlsxSummary: [String: Any] = ["skipped": true]
            if FileManager.default.fileExists(atPath: xlsxURL.path) {
                let xlsxSet = try DatasetImporter.load(url: xlsxURL)
                xlsxSummary = [
                    "trades": xlsxSet.trades.count,
                    "equity": xlsxSet.equity.count,
                    "positions": xlsxSet.positions.count,
                ]
            }

            let analysis = PerformanceEngine.analyze(dataset: jsonSet, riskFreeRate: 0)
            let metrics = analysis.metrics

            let semaphore = DispatchSemaphore(value: 0)
            let buffer = QuoteBuffer()
            Task {
                let values = await QuoteService.fetch(
                    watchlist: [
                        WatchlistItem(symbol: "AAPL", assetClass: .usEquity),
                        WatchlistItem(symbol: "BTC", assetClass: .crypto),
                    ],
                    alphaVantageKey: nil
                )
                buffer.set(values)
                semaphore.signal()
            }
            _ = semaphore.wait(timeout: .now() + 30)

            let quotes = buffer.read()
            let detected = AgentCLI.detectInstalled().map { ["name": $0.name, "path": $0.path] }
            var cliStatus = "not_configured"
            var cliMessage = QuantError.cliNotConfigured.localizedDescription
            if let first = AgentCLI.detectInstalled().first {
                cliStatus = "detected"
                cliMessage = first.path
            }

            report = [
                "ok": metrics.totalReturn != nil && jsonSet.trades.count > 0 && csvSet.equity.count > 0,
                "json": [
                    "equity": jsonSet.equity.count,
                    "trades": jsonSet.trades.count,
                    "positions": jsonSet.positions.count,
                    "notes": jsonSet.notes,
                ],
                "csv": [
                    "equity": csvSet.equity.count,
                    "trades": csvSet.trades.count,
                ],
                "xlsx": xlsxSummary,
                "course": lessonReport,
                "metrics": [
                    "totalReturn": jsonValue(metrics.totalReturn),
                    "cagr": jsonValue(metrics.cagr),
                    "volatility": jsonValue(metrics.volatility),
                    "sharpe": jsonValue(metrics.sharpe),
                    "sortino": jsonValue(metrics.sortino),
                    "maxDrawdown": jsonValue(metrics.maxDrawdown),
                    "calmar": jsonValue(metrics.calmar),
                    "winRate": jsonValue(metrics.winRate),
                    "profitFactor": metrics.profitFactor?.isInfinite == true
                        ? "inf" : jsonValue(metrics.profitFactor),
                    "tradeCount": metrics.tradeCount,
                    "rollingRows": analysis.rolling.count,
                ],
                "quotes": quotes.map { quote in
                    [
                        "symbol": quote.symbol,
                        "price": jsonValue(quote.price),
                        "source": quote.source,
                        "delay": quote.delayNote,
                        "error": quote.error.map { $0 as Any } ?? NSNull(),
                    ]
                },
                "agentCLI": [
                    "detected": detected,
                    "status": cliStatus,
                    "message": cliMessage,
                ],
            ]
        } catch {
            report["ok"] = false
            report["error"] = error.localizedDescription
        }

        if let data = try? JSONSerialization.data(
            withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        {
            try? data.write(to: URL(fileURLWithPath: outputPath))
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
        let ok = (report["ok"] as? Bool) ?? false
        exit(ok ? 0 : 1)
    }

    private static func argumentValue(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func jsonValue(_ value: Double?) -> Any {
        if let value { return value }
        return NSNull()
    }
}
