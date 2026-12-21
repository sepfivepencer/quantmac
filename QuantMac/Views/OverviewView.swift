import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeader(
                    title: "组合概览",
                    subtitle: model.dataset.map { "来源 \($0.sourceName) · 导入于 \(Formatters.dateTime($0.importedAt))" } ?? "尚未导入报告"
                )

                if let metrics = model.metrics {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                        MetricTile(title: "累计收益", english: "Total Return", value: Formatters.pct(metrics.totalReturn), tone: signedColor(metrics.totalReturn))
                        MetricTile(title: "年化收益", english: "CAGR", value: Formatters.pct(metrics.cagr), tone: signedColor(metrics.cagr))
                        MetricTile(title: "年化波动", english: "Volatility", value: Formatters.pct(metrics.volatility))
                        MetricTile(title: "夏普比率", english: "Sharpe", value: Formatters.num(metrics.sharpe), tone: signedColor(metrics.sharpe))
                        MetricTile(title: "索提诺", english: "Sortino", value: Formatters.num(metrics.sortino), tone: signedColor(metrics.sortino))
                        MetricTile(title: "最大回撤", english: "Max Drawdown", value: Formatters.pct(metrics.maxDrawdown), tone: Theme.danger)
                        MetricTile(title: "卡玛比率", english: "Calmar", value: Formatters.num(metrics.calmar))
                        MetricTile(title: "胜率", english: "Win Rate", value: Formatters.pct(metrics.winRate))
                    }

                    HStack(alignment: .top, spacing: 12) {
                        equityCard
                        summaryCard(metrics)
                    }
                } else {
                    emptyState
                }
            }
            .padding(22)
        }
        .background(Theme.bg)
    }

    private var equityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("权益曲线 Equity")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
            EquitySparkline(points: model.dataset?.equity ?? [])
                .frame(height: 180)
            HStack {
                Text(Formatters.day(model.metrics?.startDate))
                Spacer()
                Text(Formatters.day(model.metrics?.endDate))
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Theme.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .quantCard()
    }

    private func summaryCard(_ metrics: PerformanceMetrics) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("样本摘要")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
            labeled("观测数", "\(metrics.observations)")
            labeled("起始净值", Formatters.money(metrics.startEquity))
            labeled("结束净值", Formatters.money(metrics.endEquity))
            labeled("成交笔数", "\(metrics.tradeCount)")
            labeled("Profit Factor", metrics.profitFactor?.isInfinite == true ? "∞" : Formatters.num(metrics.profitFactor))
            labeled("年化基准", "\(Int(metrics.periodsPerYear)) 期/年")
            if let notes = model.dataset?.notes, !notes.isEmpty {
                Divider().overlay(Theme.cardStroke)
                ForEach(notes, id: \.self) { note in
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .padding(16)
        .frame(width: 280, alignment: .leading)
        .quantCard()
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.muted)
            Spacer()
            Text(value).foregroundStyle(Theme.text).monospacedDigit()
        }
        .font(.system(size: 12))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("导入 CSV / JSON / Excel 报告后，这里会显示收益、回撤和风险调整后指标。")
                .foregroundStyle(Theme.muted)
        }
        .padding(20)
        .quantCard()
    }
}

struct EquitySparkline: View {
    let points: [EquityPoint]

    var body: some View {
        GeometryReader { geo in
            let values = points.map(\.equity)
            if values.count >= 2, let minV = values.min(), let maxV = values.max() {
                let span = max(maxV - minV, 0.0001)
                Path { path in
                    for (i, value) in values.enumerated() {
                        let x = geo.size.width * CGFloat(i) / CGFloat(values.count - 1)
                        let y = geo.size.height * (1 - CGFloat((value - minV) / span))
                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                }
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            } else {
                Text("净值点不足，无法绘制曲线")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
