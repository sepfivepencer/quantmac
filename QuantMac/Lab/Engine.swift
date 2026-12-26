import Foundation

enum Rule: String, CaseIterable, Codable {
    case hold, monthly, trend, faber, momentum, reversal, online
    var title: String {
        switch self {
        case .hold: return "买入持有"
        case .monthly: return "每月分批"
        case .trend: return "日均线"
        case .faber: return "十月均线"
        case .momentum: return "年度动量"
        case .reversal: return "均值回归"
        case .online: return "逻辑回归"
        }
    }
    var detail: String {
        switch self {
        case .hold: return "首日开盘投入全部本金，此后一直持有。"
        case .monthly: return "同一笔本金按月平分，每月第一个交易日开盘买入。剩余现金也计入资产。"
        case .trend: return "收盘高于指定天数的均价时，次日开盘持有，否则转为现金。"
        case .faber: return "上月收盘高于最近十个月末收盘均值，下月首日开盘持有，否则空仓。"
        case .momentum: return "上月末过去十二个月总收益为正时，下月首日开盘持有，否则空仓。"
        case .reversal: return "收盘低于 20 日均价至少 5% 时买入，回到均价时退出。均在下一开盘执行。"
        case .online: return "用四个期限的收益估计下次开盘至再下一开盘上涨的概率，超过 55% 才持有。只用已知结果更新模型。"
        }
    }
}
enum Period: String, CaseIterable {
    case full = "2011–2025"
    case train = "开发 2011–18"
    case validation = "验证 2019–22"
    case test = "测试 2023–25"
    case recent = "2026 至最新"
    case crisis = "危机 2008–09"
    var limits: (String, String) {
        switch self {
        case .full: return ("2011", "2026")
        case .train: return ("2011", "2019")
        case .validation: return ("2019", "2023")
        case .test: return ("2023", "2026")
        case .recent: return ("2026", "9999")
        case .crisis: return ("2008", "2010")
        }
    }
}

struct Execution: Identifiable {
    // At most one fill per session for a given rule.
    var id: String { date }
    let decision: String?
    let date: String
    let buy: Bool
    let price, amount, cost: Double
    let pnl: Double?
}

struct Simulation {
    let rule: Rule
    let dates: [String]
    let equity, drawdowns: [Double]
    let orders: [Execution]
    let fees, cagr, vol, worst, exposure, turnover: Double
    let sharpe, sortino, win, factor: Double?
    var final: Double { equity.last! }
    var total: Double { final / LabEngine.initial - 1 }
    var trough: Int { drawdowns.firstIndex(of: worst) ?? 0 }
    var peak: String {
        guard trough > 0, let i = equity[..<trough].indices.max(by: { equity[$0] < equity[$1] }),
            equity[i] >= LabEngine.initial
        else { return "期初" }
        return dates[i]
    }
    var recovery: String {
        let target = equity[trough] / (1 + worst)
        if let i = equity[trough...].firstIndex(where: { $0 >= target - 1e-7 }) { return dates[i] }
        return "期末未恢复"
    }
    func label(_ window: Int) -> String { rule == .trend ? "\(window) 日均线" : rule.title }
}

struct LabEngine {
    static let initial = 10000.0
    let bars: [Bar]
    let probabilities: [Double]
    let monthlyTrend, momentum, reversal: [Bool]
    let sums: [Double]
    init(_ bars: [Bar]) {
        self.bars = bars
        var sum = [0.0]
        var months = [Double]()
        var ten = [Bool]()
        var yearly = [Bool]()
        var reversion = [Bool]()
        var dip = false
        var above = false
        var positive = false
        for (i, b) in bars.enumerated() {
            sum.append(sum.last! + b.adj)
            if i > 0 && b.month != bars[i - 1].month {
                let prev = bars[i - 1].adj
                months.append(prev)
                above = months.count >= 10 && prev > months.suffix(10).reduce(0, +) / 10
                positive = months.count >= 13 && prev > months[months.count - 13]
            }
            ten.append(above)
            yearly.append(positive)
            if i >= 20 {
                let ma = (sum[i] - sum[i - 20]) / 20
                if bars[i - 1].adj <= ma * 0.95 { dip = true }
                if bars[i - 1].adj >= ma { dip = false }
            }
            reversion.append(dip)
        }
        sums = sum
        monthlyTrend = ten
        momentum = yearly
        reversal = reversion
        probabilities = Self.walkForward(bars)
    }

    // Index i is the opening auction. At close i-1 we know the outcome of
    // the trade from open i-2 to open i-1, never that of i-1 to i.
    static func walkForward(_ bars: [Bar]) -> [Double] {
        var ans = Array(repeating: 0.5, count: bars.count)
        var w = Array(repeating: 0.0, count: 5)
        func features(_ i: Int) -> [Double] {
            [1.0] + [1, 5, 20, 60].map { min(2, max(-2, 15 * (bars[i - 1].adj / bars[i - 1 - $0].adj - 1))) }
        }
        func predict(_ x: [Double]) -> Double { 1 / (1 + exp(-zip(w, x).reduce(0) { $0 + $1.0 * $1.1 })) }
        for i in bars.indices where i >= 63 && bars[i].date >= "2010" {
            let x = features(i - 2)
            // Treat machine roundoff on identical opening prices as a tie.
            let y = bars[i - 1].adjustedOpen / bars[i - 2].adjustedOpen - 1 > 1e-12 ? 1.0 : 0.0
            let delta = 0.025 * (y - predict(x))
            for j in w.indices { w[j] += delta * x[j] }
            ans[i] = predict(features(i))
        }
        return ans
    }
    func trend(_ i: Int, _ width: Int) -> Bool {
        i >= width && bars[i - 1].adj > (sums[i] - sums[i - width]) / Double(width)
    }
    func run(_ rule: Rule, period: Period = .full, bps: Int = 5, width: Int = 200) -> Simulation? {
        let (start, end) = period.limits
        guard (0...100).contains(bps), (2...500).contains(width),
            let lo = bars.firstIndex(where: { $0.date >= start }),
            let hi = bars.lastIndex(where: { $0.date < end }), hi > lo,
            lo > 0 || rule == .hold || rule == .monthly,
            rule != .online || start >= "2011", rule != .momentum || lo >= 265,
            rule != .trend || lo >= width
        else { return nil }
        let nMonths = Set(bars[lo...hi].map(\.month)).count
        let installment = Self.initial / Double(nMonths)
        let rate = Double(bps) / 10000
        var cash = Self.initial
        var qty = 0.0
        var peak = cash
        var prev = cash
        var costBasis = 0.0
        var fees = 0.0
        var dates = [String]()
        var equity = [Double]()
        var dd = [Double]()
        var orders = [Execution]()
        var returns = [Double]()
        var days = 0
        var volume = 0.0
        for i in lo...hi {
            let b = bars[i]
            let open = b.adjustedOpen
            let active: Bool
            switch rule {
            case .hold, .monthly: active = true
            case .trend: active = trend(i, width)
            case .faber: active = monthlyTrend[i]
            case .momentum: active = momentum[i]
            case .reversal: active = reversal[i]
            case .online: active = probabilities[i] > 0.55
            }
            let buy = rule == .monthly ? (i == lo || bars[i - 1].month != b.month) : active && qty == 0
            if buy && cash > 1e-7 {
                let debit = rule == .monthly ? min(cash, installment) : cash
                let amount = debit / (1 + rate)
                let cost = amount * rate
                cash -= debit
                qty += amount / open
                fees += cost
                costBasis += debit
                volume += amount
                orders.append(
                    Execution(
                        decision: rule == .hold || rule == .monthly ? nil : bars[i - 1].date, date: b.date,
                        buy: true, price: b.open, amount: amount, cost: cost, pnl: nil))
            } else if !active && qty > 0 {
                let amount = qty * open
                let cost = amount * rate
                cash += amount - cost
                qty = 0
                fees += cost
                volume += amount
                orders.append(
                    Execution(
                        decision: bars[i - 1].date, date: b.date, buy: false, price: b.open, amount: amount,
                        cost: cost, pnl: amount - cost - costBasis))
                costBasis = 0
            }
            let nav = cash + qty * b.adj
            if qty > 0 { days += 1 }
            peak = max(nav, peak)
            dates.append(b.date)
            equity.append(nav)
            dd.append(nav / peak - 1)
            returns.append(nav / prev - 1)
            prev = nav
        }
        let count = Double(equity.count)
        let avg = returns.reduce(0, +) / count
        let sd = sqrt(returns.reduce(0) { $0 + ($1 - avg) * ($1 - avg) } / (count - 1))
        let down = sqrt(returns.reduce(0) { $0 + min($1, 0) * min($1, 0) } / count)
        let pnl = orders.compactMap(\.pnl)
        let wins = pnl.filter { $0 > 0 }
        let loss = -pnl.filter { $0 < 0 }.reduce(0, +)
        let years = period == .recent ? count / 252 : Double(nMonths) / 12
        return Simulation(
            rule: rule, dates: dates, equity: equity, drawdowns: dd, orders: orders, fees: fees,
            cagr: pow(prev / Self.initial, 1 / years) - 1, vol: sd * sqrt(252), worst: dd.min()!,
            exposure: Double(days) / count, turnover: volume / (equity.reduce(0, +) / count) / years,
            sharpe: sd > 0 ? avg / sd * sqrt(252) : nil, sortino: down > 0 ? avg / down * sqrt(252) : nil,
            win: pnl.isEmpty ? nil : Double(wins.count) / Double(pnl.count),
            factor: loss > 0 ? wins.reduce(0, +) / loss : nil)
    }
}
