import Foundation

struct MomentumSettings: Equatable {
    var weeks = 26, skip = 1, holding = 4, groups = 5, cost = 10
    var description: String { "回看 \(weeks) 周，跳过 \(skip) 周，持有 \(holding) 周，分 \(groups) 组，单边 \(cost) bp" }
}
struct RankReport {
    let groups: [Double]
    let scores: [Double]
    let drawdown: Double
    let periods: Int
    let first, last: String
    var mean: Double { scores.reduce(0, +) / Double(scores.count) }
    var fraction: Double { Double(scores.filter { $0 > 0 }.count) / Double(scores.count) }
    var summary: String {
        let groupsText = groups.map { percent($0) }.joined(separator: " / ")
        return """
            \(first) 至 \(last)，\(periods) 个持有期，\(scores.count) 次有效相关性。
            Rank IC 均值 \(decimal(mean,4))，正值占比 \(percent(fraction))。
            各组费用后年化收益从低分到高分为 \(groupsText)。
            高分组期末采样最大回撤 \(percent(drawdown))。
            """
    }
}
struct WeeklySample {
    let dates: [String]
    let rows: [[Double]]
    init(_ url: URL) throws {
        let lines = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: { $0.isNewline })
        let header = lines.first?.split(separator: ",") ?? []
        guard header.count == 471, Set(header).count == 471, lines.count == 263 else {
            throw Issue("周线样本维度不匹配。")
        }
        var times = [String]()
        var values = [[Double]]()
        for row in lines.dropFirst() {
            let a = row.split(separator: ",", omittingEmptySubsequences: false)
            let prices = a.dropFirst().compactMap { Double($0) }
            guard a.count == 471, prices.count == 470, prices.allSatisfy({ $0 > 0 && $0.isFinite }),
                String(a[0]) > (times.last ?? "")
            else { throw Issue("周线存在空值或日期异常，未按未来结果删除样本。") }
            times.append(String(a[0]))
            values.append(prices)
        }
        self.dates = times
        self.rows = values
    }
    static let bundled = Result { try WeeklySample(Course.resource("weekly.csv")) }
    static func ranks(_ values: [Double]) -> [Double] {
        let ids = values.indices.sorted { values[$0] < values[$1] }
        var ranks = values
        var i = 0
        while i < ids.count {
            var j = i + 1
            while j < ids.count && values[ids[i]] == values[ids[j]] { j += 1 }
            let rank = Double(i + j - 1) / 2
            for k in i..<j { ranks[ids[k]] = rank }
            i = j
        }
        return ranks
    }
    static func ic(_ a: [Double], _ b: [Double]) -> Double? {
        guard a.count == b.count, a.count > 1 else { return nil }
        let r = ranks(a)
        let s = ranks(b)
        let mid = Double(a.count - 1) / 2
        var xx = 0.0
        var yy = 0.0
        var xy = 0.0
        for i in r.indices {
            let x = r[i] - mid
            let y = s[i] - mid
            xx += x * x
            yy += y * y
            xy += x * y
        }
        guard xx * yy > 0 else { return nil }
        return xy / sqrt(xx * yy)
    }
    func run(_ p: MomentumSettings) throws -> RankReport {
        guard (4...52).contains(p.weeks), (0...4).contains(p.skip), p.skip < p.weeks,
            (1...8).contains(p.holding), (3...10).contains(p.groups), (0...30).contains(p.cost)
        else { throw Issue("跳过的周数必须小于回看窗口，请检查参数。") }
        var scores = [Double]()
        var book = Array(repeating: 1.0, count: p.groups)
        let fee = Double(p.cost) / 10000
        var high = 1.0
        var dd = 0.0
        var count = 0
        var last = ""
        // Split using past information alone. Execute one weekly close after the signal.
        for t in stride(from: p.weeks, to: rows.count - 1 - p.holding, by: p.holding) {
            let n = rows[t].count
            let factor = (0..<n).map { rows[t - p.skip][$0] / rows[t - p.weeks][$0] - 1 }
            let ids = factor.indices.sorted { factor[$0] == factor[$1] ? $0 < $1 : factor[$0] < factor[$1] }
            let entry = t + 1
            let end = entry + p.holding
            let fwd = (0..<n).map { rows[end][$0] / rows[entry][$0] - 1 }
            if let r = Self.ic(factor, fwd) { scores.append(r) }
            for g in book.indices {
                let members = ids[g * n / p.groups..<(g + 1) * n / p.groups]
                let ret = members.reduce(0.0) { $0 + fwd[$1] } / Double(members.count)
                book[g] *= (1 + ret) * (1 - fee) / (1 + fee)
            }
            let top = book[p.groups - 1]
            high = max(high, top)
            dd = min(dd, top / high - 1)
            count += 1
            last = dates[end]
        }
        guard !scores.isEmpty else { throw Issue("没有可比较的样本。") }
        let years = Double(count * p.holding) / 52
        return RankReport(
            groups: book.map { pow($0, 1 / years) - 1 }, scores: scores, drawdown: dd, periods: count,
            first: dates[p.weeks + 1], last: last)
    }
}

struct Drill {
    let knob: String
    let range: ClosedRange<Int>
    let initial: Int
    let unit: String
    static func setup(_ id: String) -> Drill {
        switch id {
        case "market": return .init(knob: "买入数量", range: 1...15, initial: 6, unit: "百股")
        case "python": return .init(knob: "窗口", range: 2...60, initial: 20, unit: "日")
        case "data": return .init(knob: "每股现金分红", range: 0...10, initial: 4, unit: "美元")
        case "strategy": return .init(knob: "单边费用", range: 0...50, initial: 5, unit: "bp")
        case "backtest": return .init(knob: "观察窗口", range: 10...90, initial: 40, unit: "日")
        case "risk": return .init(knob: "下跌幅度", range: 1...90, initial: 34, unit: "%")
        case "live": return .init(knob: "隔夜再跌", range: 0...12, initial: 3, unit: "%")
        default: return .init(knob: "记忆分组数", range: 1...20, initial: 5, unit: "组")
        }
    }

    struct Answer {
        let result, hint: String
        let a, b: [Double]
        let first, second: String
        init(
            _ result: String, _ hint: String, _ a: [Double], _ first: String, _ b: [Double] = [],
            _ second: String = ""
        ) {
            self.result = result
            self.hint = hint
            self.a = a
            self.b = b
            self.first = first
            self.second = second
        }
    }
    static func points(_ y: [Double], limit: Int = 220) -> [Double] {
        if y.count <= limit { return y }
        return (0..<limit).map { y[$0 * (y.count - 1) / (limit - 1)] }
    }
    static func evaluate(_ id: String, _ v: Int, _ bars: [Bar], _ period: Period, _ width: Int) -> Answer {
        let x = Double(v)
        switch id {
        case "market":
            let prices = [10.02, 10.03, 10.05]
            var a = [Double]()
            for i in 1...v { a.append(prices[i <= 3 ? 0 : i <= 8 ? 1 : 2]) }
            let average = a.reduce(0, +) / x
            let slippage = 100 * x * (average - prices[0])
            return Answer(
                "成交均价 " + decimal(average, 4) + " 元    额外花费 " + decimal(slippage) + " 元",
                "假设卖盘 10.02 元有 300 股、10.03 元有 500 股、10.05 元有 700 股。市价买单逐档成交。试试 300 股和 600 股。", [prices[0]] + a,
                "每百股成交价", Array(repeating: prices[0], count: v + 1), "最优卖价")
        case "data":
            let close = 101 - x
            return Answer(
                "价格收益 " + percent(close / 100 - 1) + "    含分红收益 " + percent((close + x) / 100 - 1),
                "教学示例。除息前持有一股，收盘价 100 美元。次日业务价值增加 1 美元，同时派发现金。忽略税费。请比较股价和持有人的总资产。", [100, close], "收盘价",
                [100, close + x], "股价加现金")
        case "risk":
            let r = x / 100
            let samples = (0...v).map { 100 * Double($0) / Double(100 - $0) }
            return Answer(
                "100 跌到 \(100-v)，回本需要涨 " + percent(r / (1 - r)),
                "横轴从零到所选跌幅，纵轴为百分比。回本所需涨幅 = 跌幅 ÷ (1 − 跌幅)。再点策略对比中的「读懂结果」，用真实回撤复算。", samples, "回本涨幅",
                (0...v).map { Double($0) }, "原跌幅")
        case "live":
            let close = 96_500.0
            let exit = close * (1 - x / 100) * (1 - 0.0005)
            return Answer(
                "次日退出后 " + dollars(exit) + "    合计 " + percent(exit / 100000 - 1),
                "假想满仓组合，前收 10 万，今日跌 3.5% 触发暂停。次日开盘再跌并扣 0.05% 卖出成本。实际六标的账户有仓位上限。到「历史演练」核对 2020 年 2 月 27 至 28 日。",
                [100000, close, exit], "前收、触发、退出", [97000, 97000, 97000], "暂停阈值")
        case "ml":
            let train = (0..<40).map { i in sin(Double(i) * 0.11) + 0.45 * sin(Double(i) * 2.03) }
            let test = (0..<40).map { i in sin(Double(i) * 0.11 + 0.17) - 0.45 * sin(Double(i) * 2.03) }
            var a = [Double]()
            var b = [Double]()
            for k in 1...v {
                var z = 0.0
                var w = 0.0
                for j in 0..<k {
                    let indices = (j * 40 / k)..<((j + 1) * 40 / k)
                    let mean = indices.map { train[$0] }.reduce(0, +) / Double(indices.count)
                    for i in indices {
                        z += pow(train[i] - mean, 2)
                        w += pow(test[i] - mean, 2)
                    }
                }
                a.append(z / 40)
                b.append(w / 40)
            }
            return Answer(
                "训练误差 " + decimal(a.last!, 4) + "    测试误差 " + decimal(b.last!, 4),
                "教学样本。将同一周期的 40 个位置分组，记住第一周期各组均值，预测下一周期。曲线显示均方误差随组数变化。该示例独立于研究页的逻辑回归。", a, "训练期", b, "下一期")
        default: break
        }
        let (from, to) = period.limits
        let local = bars.filter { $0.date >= from && $0.date < to }
        guard local.count >= 2 else { return Answer("等待行情", "请先更新日线，或选择更长区间。", [], "") }
        switch id {
        case "python":
            let end = bars.firstIndex(where: { $0.date == local.last!.date })!
            guard end >= v - 1 else { return Answer("窗口过长", "请缩短均线窗口。", [], "") }
            let idx = max(v - 1, end - min(99, local.count - 1))...end
            let price = idx.map { bars[$0].adj }
            let smooth = idx.map { i in bars[(i + 1 - v)...i].reduce(0.0) { $0 + $1.adj } / x }
            return Answer(
                "复权价 " + decimal(price.last!) + "    移动平均 " + decimal(smooth.last!),
                "取截至当天最近 \(v) 个交易日复权收盘价的均值，只使用已发生的数据。观察窗口从 5 增至 60 时，均线如何跟随价格。", price, "复权收盘", smooth, "均线")
        case "backtest":
            let portion = Array(local.suffix(v + 1))
            var honest = [100.0]
            var peek = [100.0]
            for i in 1..<portion.count {
                let today = portion[i].adj / portion[i].adjustedOpen
                let yesterday = portion[i - 1].adj / portion[i - 1].adjustedOpen
                honest.append(honest.last! * (yesterday > 1 ? today : 1))
                peek.append(peek.last! * max(today, 1))
            }
            return Answer(
                "按前日信号 " + decimal(honest.last!) + "    偷看当天 " + decimal(peek.last!),
                "故意构造的错误对照。每天开盘决定是否买入，收盘退出，不计成本。第二条曲线提前知道当天涨跌，无法执行，不能进入账户。", honest, "前一日上涨才买", peek, "提前知道当天上涨"
            )
        default:
            let engine = LabEngine(bars)
            guard let hold = engine.run(.hold, period: period, bps: v),
                let trend = engine.run(.trend, period: period, bps: v, width: width),
                let dip = engine.run(.reversal, period: period, bps: v)
            else { return Answer("行情长度不足", "请切换历史区间。", [], "") }
            return Answer(
                "持有 " + dollars(hold.final) + "  ·  均线 " + dollars(trend.final) + "  ·  回归 "
                    + dollars(dip.final),
                "同一万美元与区间。比较 \(width) 日均线的 \(trend.orders.count) 笔订单和均值回归的 \(dip.orders.count) 笔订单。提高费率后，谁的期末资产下降更多？",
                points(trend.equity), "均线", points(dip.equity), "均值回归")
        }
    }
    static func kelly(_ fraction: Int) -> Answer {
        let p = Double(fraction) / 100
        var equity = [100.0]
        var peak = 100.0
        var dd = 0.0
        for i in 0..<100 {
            let val = equity.last! * (1 + ((i * 37) % 100 < 55 ? p : -p))
            equity.append(val)
            peak = max(peak, val)
            dd = min(dd, val / peak - 1)
        }
        return Answer(
            "终值 " + decimal(equity.last!) + "   最大回撤 " + percent(dd),
            "教学假设。固定 100 次，55 胜 45 负，赔率 1 比 1。比较每次取资金的 5%、10% 和 30%。真实胜率与赔率未知。", equity, "固定次序的示例资金")
    }
}
