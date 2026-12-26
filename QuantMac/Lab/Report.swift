import Foundation

func decimal(_ x: Double?, _ digits: Int = 2) -> String {
    guard let x, x.isFinite else { return "—" }
    return String(format: "%.*f", digits, x)
}
func percent(_ x: Double?, _ digits: Int = 2) -> String {
    guard let x else { return "—" }
    return decimal(x * 100, digits) + "%"
}
func dollars(_ x: Double) -> String {
    x.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")).precision(.fractionLength(2)))
}

struct Experiment {
    let symbol: String
    let period: Period
    let bps, width: Int
    let results: [Simulation]
    let stress: [(String, Simulation)]
    let slices: [(Period, [Simulation])]
    init(_ engine: LabEngine, symbol: String, period: Period = .full, bps: Int = 5, width: Int = 200) {
        self.symbol = symbol
        self.period = period
        self.bps = bps
        self.width = width
        results = Rule.allCases.compactMap { engine.run($0, period: period, bps: bps, width: width) }
        let costs = bps == 0 ? [0, 5, 10] : [0, bps, bps * 2]
        let neighbors = width == 20 ? [10, 40] : [width - 20, width + 20]
        stress = (costs.map { ($0, width) } + neighbors.map { (bps, $0) }).compactMap { cost, w in
            guard let r = engine.run(.trend, period: period, bps: cost, width: w) else { return nil }
            return ("\(w) 日 · \(cost) bp", r)
        }
        slices = [Period.train, .validation, .test].map { p in
            (p, Rule.allCases.compactMap { engine.run($0, period: p, bps: bps, width: width) })
        }
    }
    var conclusion: String {
        guard let hold = results.first, let ma = results.first(where: { $0.rule == .trend }) else {
            return "该窗口没有足够的预热数据。"
        }
        let diff = ma.final - hold.final
        let dd = ma.worst - hold.worst
        return
            "均线策略期末比持有\(diff>=0 ? "多":"少") \(dollars(abs(diff)))，最大回撤幅度\(dd>=0 ? "缩小":"增加") \(decimal(abs(dd)*100)) 个百分点。"
    }
    var markdown: String {
        guard let first = results.first else { return "无可用结果" }
        var lines = [
            "# \(symbol) 策略对照 · \(first.dates[0]) 至 \(first.dates.last!)",
            "", conclusion, "",
            "同样的 10,000 美元本金。每次买卖按成交额扣 \(bps) 个基点（\(percent(Double(bps)/10000))）。闲钱不计息，允许碎股。分批策略把期初现金分给整个区间的每个月。信号只用上一交易日及之前的数据，当天开盘成交。期末按收盘估值，不强平。",
            "",
            "|策略|期末美元|累计收益|年化收益|最大回撤|年化波动|夏普|索提诺|订单数|已平仓胜率|盈亏因子|费用美元|持仓天数占比|年换手倍数|",
            "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
        ]
        for r in results {
            lines.append(
                "|"
                    + [
                        r.label(width), decimal(r.final), percent(r.total), percent(r.cagr), percent(r.worst),
                        percent(r.vol), decimal(r.sharpe), decimal(r.sortino), String(r.orders.count),
                        percent(r.win), decimal(r.factor), decimal(r.fees), percent(r.exposure),
                        decimal(r.turnover),
                    ].joined(separator: "|") + "|")
        }
        lines += ["", "## 最深一次回撤", "", "|策略|前高|谷底|恢复前高|", "|---|---|---|---|"]
        for r in results { lines.append("|\(r.label(width))|\(r.peak)|\(r.dates[r.trough])|\(r.recovery)|") }
        lines += ["", "## 分段验证（固定历史区间，每段重新投入）", "", "|时期|策略|年化收益|最大回撤|夏普|", "|---|---|---:|---:|---:|"]
        for (p, rs) in slices {
            for r in rs {
                lines.append(
                    "|\(p.rawValue)|\(r.label(width))|\(percent(r.cagr))|\(percent(r.worst))|\(decimal(r.sharpe))|"
                )
            }
        }
        lines += ["", "## 当前区间的均线压力测试", "", "|天数与单边成本|期末美元|年化收益|最大回撤|夏普|", "|---|---:|---:|---:|---:|"]
        for (s, r) in stress {
            lines.append("|\(s)|\(decimal(r.final))|\(percent(r.cagr))|\(percent(r.worst))|\(decimal(r.sharpe))|")
        }
        lines += ["", "## 方法和局限", ""]
        lines += results.map { "- " + $0.label(width) + "。" + $0.rule.detail }
        lines += [
            "",
            "来源为 Yahoo Finance 日线，含分红复权收益，开盘用当日复权比例近似。不包含税、外汇、流动性限制和市场冲击。回撤按收盘计算，日内损失可能更深。收益波动按 252 个交易日年化，基准利率为零。完整自然年按年月数计算复合增长率，未完年度按交易日折算，短样本年化可能失真。年换手为双边成交额除以平均资产及年数。胜率仅计已平仓交易。盈亏因子为正收益总和除以负收益绝对值总和。没有平仓或没有亏损时相应比率记为 —。危机区间缺少历史的策略跳过。",
            "",
            "分段测试属于事后研究。重复看过的测试数据无法再充当全新的证据。样本存在幸存者偏差。单资产规则仅为论文思想的简化实验，历史收益不保证未来结果。", "",
        ]
        return lines.joined(separator: "\n")
    }
    var curveCSV: String {
        var lines = [
            "date,"
                + results.flatMap { [$0.rule.rawValue, $0.rule.rawValue + "_drawdown"] }.joined(separator: ",")
        ]
        if let first = results.first {
            for (i, d) in first.dates.enumerated() {
                lines.append(
                    d + ","
                        + results.flatMap { [String($0.equity[i]), String($0.drawdowns[i])] }.joined(
                            separator: ","))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
    var ordersCSV: String { orderFile(results) }
    func orderFile(_ rows: [Simulation]) -> String {
        var lines = [
            "date,symbol,strategy,side,split_adjusted_open,notional_usd,cost_usd,closed_pnl_usd,signal_close,window_days,cost_bps"
        ]
        for r in rows {
            for t in r.orders {
                let window = r.rule == .trend ? String(width) : ""
                let line = [
                    t.date, symbol, r.rule.rawValue, t.buy ? "BUY" : "SELL", String(t.price),
                    String(t.amount), String(t.cost), t.pnl.map { String($0) } ?? "",
                    t.decision ?? "preset", window, String(bps),
                ]
                lines.append(line.joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
    func daily(_ bars: [Bar]) -> String {
        let b = bars.last!
        let prev = bars[bars.count - 2]
        let avg = bars.suffix(width).reduce(0) { $0 + $1.adj } / Double(width)
        let rtn = b.adj / prev.adj - 1
        let drift = b.adj / avg - 1
        let vol = bars.suffix(21).map(\.adj)
        let returns = zip(vol.dropFirst(), vol).map { $0 / $1 - 1 }
        let mean = returns.reduce(0, +) / 20
        let deviation = sqrt(returns.reduce(0) { $0 + pow($1 - mean, 2) } / 19 * 252)
        return """
            # \(symbol) 收盘研究 · \(b.date)

            收盘 \(dollars(b.close))，含分红日收益 \(percent(rtn))。当日最低 \(dollars(b.low))，最高 \(dollars(b.high))，成交量 \(b.volume)。
            最近 20 个交易日的年化波动率为 \(percent(deviation))。当前复权收盘距 \(width) 日均线 \(percent(drift))，按该规则下一开盘的模拟目标为\(drift>0 ? "持有":"现金")。这只描述历史规则，不预测价格。

            \(period.rawValue) 的对比结果：\(conclusion)

            仅使用 Yahoo Finance 已完成日线。请注意行情截止日期，未分析新闻、财报或盘中价格。
            """
    }
}
