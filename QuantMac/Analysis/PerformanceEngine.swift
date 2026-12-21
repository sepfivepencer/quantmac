import Foundation

enum PerformanceEngine {
    static func analyze(
        dataset: ImportedDataset,
        riskFreeRate: Double = 0,
        periodsPerYear: Double? = nil
    ) -> (metrics: PerformanceMetrics, rolling: [RollingMetricRow]) {
        var notes: [String] = dataset.notes
        let equity = dataset.equity.sorted { $0.date < $1.date }
        let ppy = periodsPerYear ?? inferredPeriodsPerYear(equity: equity, trades: dataset.trades)
        let series = equity.map(\.equity)
        let rets = returns(series)

        var metrics = PerformanceMetrics(
            startDate: equity.first?.date,
            endDate: equity.last?.date,
            observations: equity.count,
            startEquity: equity.first?.equity,
            endEquity: equity.last?.equity,
            totalReturn: nil,
            cagr: nil,
            volatility: nil,
            sharpe: nil,
            sortino: nil,
            maxDrawdown: nil,
            calmar: nil,
            winRate: nil,
            profitFactor: nil,
            tradeCount: dataset.trades.count,
            winningTrades: 0,
            losingTrades: 0,
            grossProfit: nil,
            grossLoss: nil,
            periodsPerYear: ppy,
            riskFreeRate: riskFreeRate,
            notes: notes
        )

        if let start = series.first, let end = series.last, start != 0, series.count >= 2 {
            metrics.totalReturn = end / start - 1
            if let first = equity.first?.date, let last = equity.last?.date {
                let years = max(last.timeIntervalSince(first) / (365.25 * 24 * 3600), 1.0 / 365.25)
                metrics.cagr = pow(end / start, 1 / years) - 1
            }
        } else if series.count < 2 {
            notes.append("净值观测不足 2 个点，收益类指标不可用。")
        }

        if rets.count >= 2 {
            let vol = stdev(rets) * sqrt(ppy)
            metrics.volatility = vol
            let mean = average(rets)
            let rfPer = riskFreeRate / ppy
            let excess = mean - rfPer
            let sd = stdev(rets)
            if sd > 0 {
                metrics.sharpe = excess / sd * sqrt(ppy)
            }
            let downside = downsideDeviation(rets, mar: rfPer)
            if downside > 0 {
                metrics.sortino = excess / downside * sqrt(ppy)
            }
        }

        if series.count >= 2 {
            let dd = maxDrawdown(series)
            metrics.maxDrawdown = dd
            if let cagr = metrics.cagr, dd < 0 {
                metrics.calmar = cagr / abs(dd)
            }
        }

        let pnls = tradePnLs(dataset)
        if !pnls.isEmpty {
            let wins = pnls.filter { $0 > 0 }
            let losses = pnls.filter { $0 < 0 }
            metrics.winningTrades = wins.count
            metrics.losingTrades = losses.count
            metrics.winRate = Double(wins.count) / Double(pnls.count)
            let gp = wins.reduce(0, +)
            let gl = abs(losses.reduce(0, +))
            metrics.grossProfit = gp
            metrics.grossLoss = gl
            if gl > 0 {
                metrics.profitFactor = gp / gl
            } else if gp > 0 {
                metrics.profitFactor = Double.infinity
                notes.append("没有亏损成交，Profit Factor 记为无穷大。")
            }
        } else if !rets.isEmpty {
            let wins = rets.filter { $0 > 0 }
            metrics.winRate = Double(wins.count) / Double(rets.count)
            notes.append("成交记录缺少盈亏字段，胜率按净值上涨期数计算。")
        } else {
            notes.append("缺少成交盈亏与净值序列，胜率和 Profit Factor 不可用。")
        }

        metrics.notes = notes
        let rolling = rollingMetrics(equity: equity, periodsPerYear: ppy, riskFreeRate: riskFreeRate, window: 21)
        return (metrics, rolling)
    }

    static func returns(_ equity: [Double]) -> [Double] {
        guard equity.count >= 2 else { return [] }
        var out: [Double] = []
        for i in 1..<equity.count {
            let prev = equity[i - 1]
            if prev == 0 { continue }
            out.append(equity[i] / prev - 1)
        }
        return out
    }

    static func maxDrawdown(_ equity: [Double]) -> Double {
        var peak = equity.first ?? 0
        var maxDD = 0.0
        for value in equity {
            peak = max(peak, value)
            if peak > 0 {
                maxDD = min(maxDD, value / peak - 1)
            }
        }
        return maxDD
    }

    static func rollingMetrics(
        equity: [EquityPoint],
        periodsPerYear: Double,
        riskFreeRate: Double,
        window: Int
    ) -> [RollingMetricRow] {
        guard equity.count > window else { return [] }
        var rows: [RollingMetricRow] = []
        for i in window..<equity.count {
            let slice = Array(equity[(i - window)...i])
            let values = slice.map(\.equity)
            let rets = returns(values)
            let windowReturn: Double?
            if let first = values.first, first != 0, let last = values.last {
                windowReturn = last / first - 1
            } else {
                windowReturn = nil
            }
            let vol = rets.count >= 2 ? stdev(rets) * sqrt(periodsPerYear) : nil
            var sharpe: Double?
            if rets.count >= 2 {
                let sd = stdev(rets)
                if sd > 0 {
                    sharpe = (average(rets) - riskFreeRate / periodsPerYear) / sd * sqrt(periodsPerYear)
                }
            }
            rows.append(
                RollingMetricRow(
                    date: equity[i].date,
                    windowReturn: windowReturn,
                    rollingVolatility: vol,
                    rollingSharpe: sharpe,
                    rollingDrawdown: maxDrawdown(values)
                )
            )
        }
        return rows
    }

    private static func tradePnLs(_ dataset: ImportedDataset) -> [Double] {
        let explicit = dataset.trades.compactMap(\.pnl)
        if !explicit.isEmpty { return explicit }
        return []
    }

    private static func inferredPeriodsPerYear(equity: [EquityPoint], trades: [Trade]) -> Double {
        let symbols = Set(equity.compactMap(\.symbol) + trades.map(\.symbol))
        let cryptoHints = ["BTC", "ETH", "SOL", "USDT", "BTC-USD", "ETH-USD"]
        if symbols.contains(where: { symbol in cryptoHints.contains(where: { symbol.uppercased().contains($0) }) }) {
            return 365
        }
        return 252
    }

    private static func average(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    private static func stdev(_ values: [Double]) -> Double {
        guard values.count >= 2 else { return 0 }
        let mean = average(values)
        let variance = values.reduce(0) { $0 + pow($1 - mean, 2) } / Double(values.count - 1)
        return sqrt(variance)
    }

    private static func downsideDeviation(_ values: [Double], mar: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let downs = values.map { min($0 - mar, 0) }
        let sumSq = downs.reduce(0) { $0 + $1 * $1 }
        return sqrt(sumSq / Double(values.count))
    }
}
