import SwiftUI

struct LabBar: View {
    @Environment(AppModel.self) private var app
    @Bindable var lab: LabModel
    let section: SidebarItem
    var body: some View {
        HStack(spacing: 12) {
            if section != .paper {
                Picker("标的", selection: $lab.symbol) {
                    ForEach(symbols, id: \.self) { s in Text(s + "   " + (names[s] ?? "")).tag(s) }
                }.labelsHidden().frame(width: 165)
                if section != .candles {
                    Picker("区间", selection: $lab.period) {
                        ForEach(Period.allCases, id: \.self) { p in Text(p.rawValue).tag(p) }
                    }.labelsHidden().frame(width: 145)
                }
                Picker("均线", selection: $lab.width) {
                    ForEach([20, 50, 100, 150, 180, 200, 220, 250], id: \.self) { Text("\($0) 日").tag($0) }
                }.frame(width: 118)
                if section != .candles {
                    Picker("单边成本", selection: $lab.bps) {
                        ForEach([0, 1, 5, 10, 20, 50], id: \.self) { Text(percent(Double($0) / 10000)).tag($0) }
                    }.frame(width: 143)
                }
            } else {
                Text("六个标的 · 固定 200 日均线 · 单边成本 0.05%").foregroundStyle(Theme.muted)
            }
            Spacer()
            Menu {
                Button("市场与成本") { app.learn("market", index: 5) }
                Button("从表格到均线") { app.learn("python", index: 5) }
                Button("复权与行情") { app.learn("data", index: 2) }
                Button("策略与动量实验") { app.learn("strategy", part: .practice) }
                Button("如何排查未来数据") { app.learn("backtest", index: 2) }
                Button("回撤与回本") { app.learn("risk", part: .practice) }
                Button("模拟风控") { app.learn("live", part: .practice) }
                Button("逻辑回归与标签") { app.learn("ml", index: 0) }
            } label: {
                Image(systemName: "book")
            }.fixedSize().help("学习相关概念").accessibilityLabel("学习相关概念")
            if lab.busy { ProgressView().controlSize(.small) }
            Button {
                Task { await lab.update() }
            } label: {
                Label("更新日线", systemImage: "arrow.clockwise")
            }.disabled(lab.busy)
                .help("下载并检查六组历史日线，同时推进前瞻模拟账户。快捷键 ⌘R")
        }.padding(.horizontal, 20).padding(.vertical, 12).background(Theme.sidebar)
    }
}
struct LabFoot: View {
    let lab: LabModel
    var body: some View {
        HStack {
            Image(systemName: lab.error == nil ? "internaldrive" : "exclamationmark.triangle")
            Text(lab.error ?? lab.message).lineLimit(2).textSelection(.enabled)
            Spacer()
            if lab.error != nil { Button("关闭提示") { lab.error = nil }.buttonStyle(.plain) }
            Text("Yahoo Finance · USD").foregroundStyle(Theme.muted)
        }.font(.system(size: 11)).foregroundStyle(lab.error == nil ? Theme.muted : Theme.gold)
            .padding(.horizontal, 20).padding(.vertical, 8).background(Theme.sidebar)
    }
}
struct LabScreen: View {
    @ViewState private var viewFills = false
    @ViewState private var explain = false
    @Bindable var lab: LabModel
    let section: SidebarItem
    var body: some View {
        if let x = lab.experiment, !x.results.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch section {
                    case .lab: comparison(x)
                    case .candles: history
                    case .evidence: evidence(x)
                    case .paper: AccountScreen(lab: lab)
                    default: journal(x)
                    }
                }.padding(.horizontal, 24).padding(.vertical, 20).frame(
                    maxWidth: .infinity, alignment: .leading)
            }.id(section)
        } else {
            ContentUnavailableView {
                Label(lab.busy ? "正在读取行情" : "需要历史日线", systemImage: "chart.xyaxis.line")
            } description: {
                Text("下载六个标的的历史行情后即可离线研究。没有券商接口。")
            } actions: {
                Button("下载并校验") { Task { await lab.update() } }.disabled(lab.busy)
            }
        }
    }
    private func exportMenu(_ x: Experiment) -> some View {
        Menu("导出") {
            Button("研究报告 · Markdown") { lab.export(x.markdown, x.symbol + "-研究.md") }
            Button("每日资产和回撤 · CSV") { lab.export(x.curveCSV, x.symbol + "-equity.csv") }
            Button("全部成交 · CSV") { lab.export(x.ordersCSV, x.symbol + "-orders.csv") }
        }.fixedSize()
    }
    @ViewBuilder func comparison(_ x: Experiment) -> some View {
        let base = x.results[0]
        let selected = x.results.first(where: { $0.rule == lab.selected }) ?? base
        let series = x.results.filter { $0.rule == .hold || $0.rule == .monthly || $0.rule == selected.rule }
        HStack(alignment: .center) {
            SectionHeader(
                title: "\(lab.symbol)  ·  一万美元的策略对比",
                subtitle: "\(base.dates[0]) 至 \(base.dates.last!)   /   期初资金相同，未投入的现金计入账户。")
            Spacer()
            Button("读懂结果", systemImage: "questionmark.circle") { explain = true }
                .popover(isPresented: $explain, arrowEdge: .bottom) {
                    ResultHelp(run: selected, width: x.width)
                }
            Button("记实验", systemImage: "square.and.pencil") {
                appCapture()
            }
            exportMenu(x)
        }
        ComparisonPlot(series: series, width: x.width)
        HStack {
            Text("策略表现").font(.headline)
            Text("点选策略，在图中对照资金和回撤").font(.caption).foregroundStyle(Theme.muted)
            Spacer()
            Button("成交明细 · \(selected.orders.count)") { viewFills = true }
                .sheet(isPresented: $viewFills) {
                    FillsView(lab: lab, experiment: x, run: selected)
                }
            Button("查看最深回撤") {
                lab.span = 120
                lab.offset = max(
                    0,
                    lab.bars.count - 1
                        - (lab.bars.firstIndex(where: { $0.date == selected.dates[selected.trough] }) ?? 0) - 60
                )
                model.selection = .candles
            }
            .disabled(selected.worst >= 0).help("查看回撤谷底前后的标的日线行情")
        }
        Grid(alignment: .trailing, horizontalSpacing: 15, verticalSpacing: 0) {
            GridRow {
                Text("策略").gridColumnAlignment(.leading)
                ForEach(["期末资产", "年化收益", "最大回撤", "波动率", "夏普", "订单", "总成本"], id: \.self) {
                    Text($0).frame(maxWidth: .infinity, alignment: .trailing)
                }
            }.font(.caption).foregroundStyle(Theme.muted).padding(.vertical, 7)
            Divider()
            ForEach(x.results, id: \.rule) { r in
                GridRow {
                    HStack(spacing: 7) {
                        Circle().fill(color(r)).frame(width: 7, height: 7)
                        Text(r.label(x.width)).fontWeight(.medium)
                    }.frame(width: 110, alignment: .leading)
                    Text(dollars(r.final)).bold()
                    Text(percent(r.cagr))
                    Text(percent(r.worst)).foregroundStyle(Theme.danger)
                    Text(percent(r.vol))
                    Text(decimal(r.sharpe))
                    Text(String(r.orders.count))
                    Text(dollars(r.fees))
                }
                .padding(.vertical, 7).foregroundStyle(selected.rule == r.rule ? Theme.accent : Theme.text)
                .contentShape(Rectangle()).onTapGesture { lab.selected = r.rule }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
                .accessibilityAction { lab.selected = r.rule }
                Divider()
            }
        }.monospacedDigit().font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.76)
        Text(selected.rule.detail).foregroundStyle(Theme.muted)
        if selected.worst < 0 {
            Text("最深回撤从 \(selected.peak) 到 \(selected.dates[selected.trough])，恢复时间为 \(selected.recovery)。")
                .textSelection(.enabled)
        }
        if lab.period == .crisis { Text("危机时段的预热数据不足，已跳过年度动量和逻辑回归。").foregroundStyle(Theme.gold) }
        if lab.period == .recent { Text("含未完整年份，年化结果受短期波动影响较大。").foregroundStyle(Theme.gold) }
    }
    @Environment(AppModel.self) private var model
    private func appCapture() {
        model.study.capture(lab, lesson: lab.selected == .online ? "ml" : "strategy")
        model.selection = .notes
    }
    private func color(_ r: Simulation) -> Color {
        if r.rule == .hold { return inks[0] }
        if r.rule == .monthly { return inks[1] }
        return lab.selected == r.rule ? inks[2] : Theme.muted.opacity(0.4)
    }
    @ViewBuilder var history: some View {
        let bars = lab.bars
        let n = min(bars.count, lab.span)
        let end = bars.count - min(lab.offset, bars.count - n)
        let slice = Array(bars[(end - n)..<end])
        let avg: [Double?] = ((end - n)..<end).map { i in
            guard i + 1 >= lab.width else { return nil }
            return bars[(i + 1 - lab.width)...i].reduce(0) { $0 + $1.close } / Double(lab.width)
        }
        HStack {
            SectionHeader(
                title: "\(lab.symbol)   " + dollars(slice.last!.close),
                subtitle: "\(slice.first!.date) 至 \(slice.last!.date)   /   每根 K 线代表一个交易日")
            Spacer()
            Picker("交易日", selection: $lab.span) {
                ForEach([30, 60, 120, 250, 500], id: \.self) { Text("\($0) 日").tag($0) }
            }.labelsHidden().pickerStyle(.segmented).frame(width: 320)
        }
        CandlePlot(data: slice, avg: avg, window: lab.width)
        HStack {
            Button("更早") { lab.offset = min(bars.count - n, lab.offset + n / 2) }.disabled(end == n)
            Slider(
                value: Binding(get: { Double(end) }, set: { lab.offset = bars.count - Int($0) }),
                in: Double(n)...Double(bars.count), step: 1)
            Button("更近") { lab.offset = max(0, lab.offset - n / 2) }.disabled(end == bars.count)
            Button("最新") { lab.offset = 0 }.disabled(end == bars.count)
        }
        Text("绿色为上涨或持平，红色为下跌，金线是拆股调整收盘价的均线。策略回测还考虑分红，两者数值可能有差异。").foregroundStyle(Theme.muted)
        Button("导出当前区间日线") {
            let csv =
                "date,open,high,low,close,adjusted_close,volume\n"
                + slice.map { "\($0.date),\($0.open),\($0.high),\($0.low),\($0.close),\($0.adj),\($0.volume)" }
                .joined(separator: "\n")
            lab.export(csv, lab.symbol + "-bars.csv")
        }
    }
    @ViewBuilder func evidence(_ x: Experiment) -> some View {
        HStack {
            SectionHeader(title: "规则经得起变化吗？", subtitle: "分段重新投入一万美元，按相同规则执行。数字为年化收益和最大回撤。")
            Spacer()
            exportMenu(x)
        }
        Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 11) {
            GridRow {
                Text("策略").gridColumnAlignment(.leading)
                ForEach(x.slices.indices, id: \.self) { i in
                    Text(x.slices[i].0.rawValue).frame(maxWidth: .infinity, alignment: .trailing)
                }
            }.foregroundStyle(Theme.muted)
            Divider()
            ForEach(Rule.allCases, id: \.self) { rule in
                GridRow {
                    Text(rule == .trend ? "\(x.width) 日均线" : rule.title)
                    ForEach(x.slices.indices, id: \.self) { i in
                        if let r = x.slices[i].1.first(where: { $0.rule == rule }) {
                            HStack {
                                Text(percent(r.cagr))
                                Text(percent(r.worst)).foregroundStyle(Theme.danger)
                            }
                        } else {
                            Text("—")
                        }
                    }
                }
            }
        }.monospacedDigit().padding(16).quantCard()
        Text("均线压力测试   /   " + lab.period.rawValue).font(.headline)
        Text("改变单边费用或均线长度，观察结论是否改变。1 bp 为 0.01%。").foregroundStyle(Theme.muted)
        Grid(alignment: .trailing, horizontalSpacing: 20, verticalSpacing: 9) {
            GridRow {
                Text("窗口与费用").gridColumnAlignment(.leading)
                ForEach(["期末资产", "年化收益", "最大回撤", "夏普", "订单数"], id: \.self) { t in
                    Text(t).frame(maxWidth: .infinity, alignment: .trailing)
                }
            }.foregroundStyle(Theme.muted)
            Divider()
            ForEach(x.stress.indices, id: \.self) { i in
                let row = x.stress[i]
                let r = row.1
                GridRow {
                    Text(row.0)
                    Text(dollars(r.final))
                    Text(percent(r.cagr))
                    Text(percent(r.worst))
                    Text(decimal(r.sharpe))
                    Text(String(r.orders.count))
                }
            }
        }.monospacedDigit().padding(16).quantCard()
        Text("历史区间已经公开，不能把反复查看的测试结果当成全新证据。交易成本提高、市场变化或样本选择，都可能改变排序。").foregroundStyle(Theme.gold)
    }
    @ViewBuilder func journal(_ x: Experiment) -> some View {
        SectionHeader(title: "收盘研究   /   " + lab.latest, subtitle: "本地计算 · 每次更新日线后重算 · 最近一个完整交易日")
        Text(
            lab.daily.components(separatedBy: "\n").dropFirst().joined(separator: "\n").trimmingCharacters(
                in: .whitespacesAndNewlines)
        )
        .font(.system(size: 15)).lineSpacing(5).textSelection(.enabled).frame(
            maxWidth: .infinity, alignment: .leading
        ).padding(18).quantCard()
        HStack {
            Button("记入笔记") {
                model.study.add(
                    StudyNote(
                        title: lab.symbol + " 收盘研究 · " + lab.latest, body: lab.daily, record: LabRecord(lab)))
                model.selection = .notes
            }
            Button("保存收盘简报") { lab.export(lab.daily, lab.symbol + "-" + lab.latest + ".md") }
            exportMenu(x)
            Button("准备 Agent 分析") {
                model.agentPromptPreview = lab.daily + "\n\n" + x.markdown + "\n请独立审查风险、过拟合和失效情形。仅分析，不执行交易。"
                model.selection = .agent
            }
            Text("只生成预览，需手动发送。").font(.caption).foregroundStyle(Theme.muted)
        }
        ContextView(symbol: lab.symbol).id(lab.symbol)
        Text("各策略怎样工作").font(.title3.bold())
        ForEach(x.results, id: \.rule) { r in
            HStack(alignment: .top) {
                Text(r.label(x.width)).bold().frame(width: 115, alignment: .leading)
                Text(r.rule.detail).foregroundStyle(Theme.muted)
            }
        }
        Divider()
        Text("历史日线含分红复权，昨日收盘判断，下一交易日开盘执行。闲置现金无息。年化波动采用 252 日，夏普以零为基准。未计税、汇率和市场冲击。").foregroundStyle(Theme.muted)
        Text("论文思路的简化复现").font(.headline)
        HStack {
            Link(
                "Faber · 十月均线",
                destination: URL(
                    string:
                        "https://mebfaber.com/2017/12/13/episode-86-quantitative-approach-tactical-asset-allocation/"
                )!)
            Link(
                "Moskowitz 等 · 时间序列动量",
                destination: URL(
                    string: "https://www.aqr.com/Insights/Research/Journal-Article/Time-Series-Momentum")!)
        }
    }
}

private struct ResultHelp: View {
    let run: Simulation
    let width: Int

    private var growthText: String {
        let total = percent(run.total)
        let annual = percent(run.cagr)
        return "期末资产包含现金和仍持有的仓位。总回报为 \(total)，把增长平均分到每一年并按复利计算，就得到年化收益 \(annual)。"
    }

    private var drawdownText: String {
        let bottom = run.equity[run.trough]
        let peak = bottom / (1 + run.worst)
        let rebound = percent(-run.worst / (1 + run.worst))
        return """
            最大回撤是从前高到随后低点的最大跌幅。本次从 \(dollars(peak)) 跌至 \(dollars(bottom))，\
            跌幅 \(percent(-run.worst))。要回到前高，需从低点上涨 \(rebound)。
            """
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(run.label(width) + " · 如何阅读").font(.headline)
            Text(run.rule.detail)
            Text(verbatim: growthText)
            if run.worst < 0 {
                Text(verbatim: drawdownText)
            }
            Text("波动率衡量每日涨跌的分散程度。夏普比率衡量每单位波动换来的平均超额收益，这里按无风险利率为零计算。")
            Text("订单数包含买和卖。未卖出时没有已实现盈亏，不能把订单数当作完整交易次数。")
            Text("回测看的是过去，不保证未来收益。").font(.callout).foregroundStyle(Theme.gold)
        }.frame(width: 360, alignment: .leading).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            .padding(20)
    }
}
private struct FillsView: View {
    @Environment(\.dismiss) private var dismiss
    let lab: LabModel
    let experiment: Experiment
    let run: Simulation
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(experiment.symbol + " · " + run.label(experiment.width) + " · 模拟成交").font(.title2.bold())
                Spacer()
                Button("导出所选策略") {
                    lab.export(
                        experiment.orderFile([run]), experiment.symbol + "-" + run.rule.rawValue + "-orders.csv"
                    )
                }
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Text(
                "共 \(run.orders.count) 笔 · 成本 \(dollars(run.fees)) · 已平仓胜率 \(percent(run.win)) · 盈亏因子 \(decimal(run.factor))"
            )
            .monospacedDigit()
            Text("预设买入按固定日历执行。其余规则先在收盘后判断，再按下一交易日开盘价模拟成交。").foregroundStyle(.secondary)
            Table(run.orders) {
                TableColumn("信号收盘") { t in Text(t.decision ?? "预设买入") }.width(min: 95, ideal: 105)
                TableColumn("成交日期") { t in Text(t.date) }.width(min: 95, ideal: 105)
                TableColumn("方向") { t in
                    Text(t.buy ? "买" : "卖").foregroundStyle(t.buy ? Theme.accent : Theme.gold)
                }.width(40)
                TableColumn("开盘价") { t in Text(decimal(t.price, 4)) }.width(min: 74, ideal: 80)
                TableColumn("成交额") { t in Text(dollars(t.amount)) }
                TableColumn("费用") { t in Text(decimal(t.cost, 4)) }
                TableColumn("平仓盈亏") { t in Text(t.pnl.map(dollars) ?? "—").foregroundStyle(signedColor(t.pnl)) }
            }.monospacedDigit()
            Text("单位为美元。价格已调整拆股，收益含股息再投资。平仓盈亏含买卖两次成本，期末持有部分按收盘估值。").font(.caption).foregroundStyle(.secondary)
        }.padding(22).frame(width: 880, height: 530)
    }
}
