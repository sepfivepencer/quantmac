import SwiftUI

struct AccountScreen: View {
    @Bindable var lab: LabModel
    @AppStorage("autoPaperClose") private var autoPaperClose = false
    @ViewState private var stopConfirm = false
    @ViewState private var restartConfirm = false
    var body: some View {
        HStack {
            SectionHeader(
                title: lab.replay ? "历史演练" : "前瞻模拟",
                subtitle: lab.replay ? "按交易日回放历史信号和风控，使用独立账本。" : "更新完整日线后结算新交易日。初始资金为虚拟美元。")
            Spacer()
            Picker("账户", selection: $lab.replay) {
                Text("历史演练").tag(true)
                Text("前瞻模拟").tag(false)
            }.labelsHidden().pickerStyle(.segmented).frame(width: 214)
        }
        if !lab.replay {
            HStack {
                Toggle("收盘后自动模拟", isOn: $autoPaperClose).toggleStyle(.switch)
                Text("纽约交易日 18:30 后检查。仅在应用窗口运行且 Mac 唤醒时更新，休眠后可补算。")
                    .foregroundStyle(Theme.muted).font(.caption)
                Spacer(minLength: 0)
            }
        }
        if lab.replay {
            HStack {
                Picker("起点", selection: $lab.replayYear) {
                    ForEach([2008, 2011, 2018, 2020, 2022, 2023, 2024, 2025, 2026], id: \.self) { year in
                        Text(String(year)).tag(year)
                    }
                }.frame(width: 115)
                Button("期初") { lab.replayHistory(steps: 0) }
                Button {
                    lab.replayHistory(steps: lab.replayEnd - 1)
                } label: {
                    Image(systemName: "chevron.left")
                }.disabled(lab.replayEnd == 0)
                Slider(
                    value: Binding(get: { Double(lab.replayEnd) }, set: { lab.replayHistory(steps: Int($0)) }),
                    in: 0...Double(max(1, lab.replayLimit)), step: 1)
                Button {
                    lab.replayHistory(steps: lab.replayEnd + 1)
                } label: {
                    Image(systemName: "chevron.right")
                }.disabled(lab.replayEnd == lab.replayLimit)
                Button("最新") { lab.replayHistory() }
            }
        }
        if let book = lab.account {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                VStack(alignment: .leading) {
                    Text("账户资产   /   " + book.latest.date).foregroundStyle(Theme.muted)
                    Text(dollars(book.value)).font(.system(size: 30, weight: .semibold, design: .rounded))
                }
                Spacer()
                ForEach(["可用现金", "已投入", "累计收益", "当前回撤"], id: \.self) { s in
                    VStack(alignment: .trailing, spacing: 9) {
                        Text(s).foregroundStyle(Theme.muted)
                        Text(reading(s, book)).font(.title3.bold())
                    }
                }
            }.monospacedDigit().padding(18).quantCard()
            if let reason = book.stopped {
                Label(
                    reason + (book.positions.isEmpty ? " · 已空仓" : " · 待下一开盘退出"),
                    systemImage: "pause.circle.fill"
                ).foregroundStyle(Theme.gold)
            } else {
                Label("模拟中 · 最早可成交日 " + book.created, systemImage: "checkmark.shield").foregroundStyle(
                    Theme.accent)
            }
            Grid(alignment: .trailing, horizontalSpacing: 20, verticalSpacing: 9) {
                GridRow {
                    Text("标的").gridColumnAlignment(.leading)
                    ForEach(["收盘市值", "当前占比", "均线目标"], id: \.self) {
                        Text($0).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }.foregroundStyle(Theme.muted)
                Divider()
                ForEach(symbols, id: \.self) { s in
                    let amt = book.positions[s] ?? 0
                    GridRow {
                        Text(s).bold()
                        Text(dollars(amt))
                        Text(percent(amt / book.value))
                        Text(book.targets.contains(s) ? "持有" : "现金").foregroundStyle(
                            book.targets.contains(s) ? Theme.accent : Theme.muted)
                    }
                }
            }.monospacedDigit().padding(16).quantCard()
            Text("模拟规则固定。入场 12%，开盘单标的上限 15%，总仓位上限 75%。日亏达 3% 或从高点回撤达 10% 触发暂停。收盘触发时在下个开盘退出，跳空可能使损失超出限制。")
                .foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("导出全部账户记录") { lab.export(book.csv, lab.replay ? "replay.csv" : "paper.csv") }
                if !lab.replay {
                    Button("打开账本目录") { NSWorkspace.shared.open(lab.root) }
                    Spacer()
                    if book.stopped == nil {
                        Button("紧急停止", role: .destructive) { stopConfirm = true }
                            .confirmationDialog("停止新订单并在下一开盘模拟退出？", isPresented: $stopConfirm) {
                                Button("停止模拟", role: .destructive) { lab.halt() }
                            }
                    } else if book.positions.isEmpty {
                        Button("归档并重新开始") { restartConfirm = true }
                            .confirmationDialog("保留原文件并新建模拟账户？", isPresented: $restartConfirm) {
                                Button("归档并新建") { lab.restart() }
                            }
                    }
                }
            }
            Text("最近交易与风控记录").font(.headline)
            ForEach(book.entries.filter { !$0.details.isEmpty }.suffix(30).reversed(), id: \.date) { e in
                HStack(alignment: .top) {
                    Text(e.date).foregroundStyle(Theme.muted).monospacedDigit()
                    Text(e.details.joined(separator: "   /   ")).textSelection(.enabled)
                    Spacer()
                    Text(dollars(e.equity)).monospacedDigit()
                }
                Divider()
            }
        } else {
            Text(lab.paperError ?? "账本不可用").foregroundStyle(Theme.gold)
            Button("打开账本目录") { NSWorkspace.shared.open(lab.root) }
        }
    }
    func reading(_ key: String, _ book: PaperBook) -> String {
        switch key {
        case "可用现金": return dollars(book.cash)
        case "已投入": return dollars(book.invested)
        case "累计收益": return percent(book.value / PaperBook.seed - 1)
        default: return percent(book.latest.drawdown)
        }
    }
}
