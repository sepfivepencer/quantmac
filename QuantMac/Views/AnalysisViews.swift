import SwiftUI

struct PerformanceView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "绩效分析表", subtitle: "收益、风险与交易质量指标。无风险利率可在设置中调整。")
            if let metrics = model.metrics {
                Table(performanceRows(metrics)) {
                    TableColumn("指标 Metric") { row in Text(row.metric) }
                    TableColumn("数值 Value") { row in
                        Text(row.value).monospacedDigit().foregroundStyle(row.tone)
                    }
                    TableColumn("说明 Note") { row in
                        Text(row.note).foregroundStyle(.secondary)
                    }
                }
                .tableStyle(.inset)
            } else {
                placeholder
            }
        }
        .padding(22)
        .background(Theme.bg)
    }

    private var placeholder: some View {
        Text("导入数据后生成绩效表。")
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func performanceRows(_ m: PerformanceMetrics) -> [MetricRow] {
        [
            MetricRow("区间 Start / End", "\(Formatters.day(m.startDate)) → \(Formatters.day(m.endDate))", "样本起止日期"),
            MetricRow("累计收益 Total Return", Formatters.pct(m.totalReturn), "期末净值 / 期初净值 - 1", signedColor(m.totalReturn)),
            MetricRow("年化收益 CAGR", Formatters.pct(m.cagr), "按实际日历年化", signedColor(m.cagr)),
            MetricRow("年化波动 Volatility", Formatters.pct(m.volatility), "样本标准差 × √\(Int(m.periodsPerYear))"),
            MetricRow("夏普比率 Sharpe", Formatters.num(m.sharpe), "超额收益 / 波动，rf=\(Formatters.pct(m.riskFreeRate))", signedColor(m.sharpe)),
            MetricRow("索提诺 Sortino", Formatters.num(m.sortino), "超额收益 / 下行偏差", signedColor(m.sortino)),
            MetricRow("最大回撤 Max Drawdown", Formatters.pct(m.maxDrawdown), "峰值到随后谷值", Theme.danger),
            MetricRow("卡玛比率 Calmar", Formatters.num(m.calmar), "CAGR / |MaxDD|"),
            MetricRow("胜率 Win Rate", Formatters.pct(m.winRate), "盈利笔数 / 有盈亏的成交"),
            MetricRow("盈亏比 Profit Factor", m.profitFactor?.isInfinite == true ? "∞" : Formatters.num(m.profitFactor), "总盈利 / |总亏损|"),
            MetricRow("成交笔数 Trades", "\(m.tradeCount)", "盈利 \(m.winningTrades) / 亏损 \(m.losingTrades)"),
            MetricRow("总盈利 Gross Profit", Formatters.money(m.grossProfit), "盈利成交合计"),
            MetricRow("总亏损 Gross Loss", Formatters.money(m.grossLoss), "亏损成交绝对值合计")
        ]
    }
}

struct BlotterView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "成交明细 Trade Blotter", subtitle: "按时间排序的成交记录。")
            if let trades = model.dataset?.trades, !trades.isEmpty {
                Table(trades) {
                    TableColumn("日期") { Text(Formatters.day($0.date)).monospacedDigit() }
                    TableColumn("代码") { Text($0.symbol) }
                    TableColumn("方向") { Text($0.side) }
                    TableColumn("数量") { Text(Formatters.num(abs($0.quantity), digits: 4)).monospacedDigit() }
                    TableColumn("价格") { Text(Formatters.money($0.price)).monospacedDigit() }
                    TableColumn("名义本金") { Text(Formatters.money($0.notional)).monospacedDigit() }
                    TableColumn("盈亏 PnL") { trade in
                        Text(Formatters.money(trade.pnl)).monospacedDigit().foregroundStyle(signedColor(trade.pnl))
                    }
                    TableColumn("费用") { Text(Formatters.money($0.fee)).monospacedDigit() }
                }
            } else {
                Text("当前数据集没有成交记录。")
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(22)
        .background(Theme.bg)
    }
}

struct PositionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "持仓与敞口 Positions / Exposure", subtitle: "市值优先，否则用数量 × 价格估算。")
            if let positions = model.dataset?.positions, !positions.isEmpty {
                let gross = positions.reduce(0.0) { $0 + abs($1.exposure) }
                Table(positions) {
                    TableColumn("代码") { Text($0.symbol) }
                    TableColumn("数量") { Text(Formatters.num($0.quantity, digits: 4)).monospacedDigit() }
                    TableColumn("成本") { Text(Formatters.money($0.avgCost)).monospacedDigit() }
                    TableColumn("市值") { Text(Formatters.money($0.marketValue ?? $0.exposure)).monospacedDigit() }
                    TableColumn("敞口 Exposure") { Text(Formatters.money($0.exposure)).monospacedDigit() }
                    TableColumn("权重 Weight") { position in
                        let weight = gross == 0 ? nil : abs(position.exposure) / gross
                        Text(Formatters.pct(weight)).monospacedDigit()
                    }
                }
            } else {
                Text("当前数据集没有持仓，且无法从成交轧差。")
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(22)
        .background(Theme.bg)
    }
}

struct RollingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "滚动指标 Rolling Metrics", subtitle: "默认 21 期窗口：区间收益、年化波动、夏普、窗口内回撤。")
            if !model.rolling.isEmpty {
                Table(model.rolling) {
                    TableColumn("日期") { Text(Formatters.day($0.date)).monospacedDigit() }
                    TableColumn("窗口收益") { Text(Formatters.pct($0.windowReturn)).monospacedDigit().foregroundStyle(signedColor($0.windowReturn)) }
                    TableColumn("滚动波动") { Text(Formatters.pct($0.rollingVolatility)).monospacedDigit() }
                    TableColumn("滚动夏普") { Text(Formatters.num($0.rollingSharpe)).monospacedDigit() }
                    TableColumn("窗口回撤") { Text(Formatters.pct($0.rollingDrawdown)).monospacedDigit().foregroundStyle(Theme.danger) }
                }
            } else {
                Text("净值点不足以计算 21 期滚动指标。")
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(22)
        .background(Theme.bg)
    }
}

private struct MetricRow: Identifiable {
    let id = UUID()
    let metric: String
    let value: String
    let note: String
    let tone: Color

    init(_ metric: String, _ value: String, _ note: String, _ tone: Color = Theme.text) {
        self.metric = metric
        self.value = value
        self.note = note
        self.tone = tone
    }
}
