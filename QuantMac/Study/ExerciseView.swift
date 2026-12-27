import SwiftUI

struct ExerciseView: View {
    let lesson: Lesson
    @Bindable var lab: LabModel
    @Bindable var store: Study
    @Environment(AppModel.self) private var app
    @ViewState private var setting: Int?
    @ViewState private var fraction = 10
    @ViewState private var rank = MomentumSettings()
    @ViewState private var report: RankReport?
    @ViewState private var failure: String?
    @ViewState private var running = false

    var body: some View {
        let config = Drill.setup(lesson.id)
        let v = setting ?? config.initial
        let actual = ["python", "strategy", "backtest"].contains(lesson.id)
        let answer = Drill.evaluate(lesson.id, v, lab.bars, lab.period, lab.width)
        Text(lesson.exercise).font(.title3.bold())
        if actual {
            HStack {
                Picker("标的", selection: $lab.symbol) { ForEach(symbols, id: \.self) { Text($0).tag($0) } }
                    .frame(width: 133)
                Picker("区间", selection: $lab.period) {
                    ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.frame(width: 192)
                Spacer()
                Text("研究页共用参数").font(.caption).foregroundStyle(Theme.muted)
            }
        } else {
            Text("教学示例 · 与账户隔离").font(.callout).foregroundStyle(Theme.gold)
        }
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(config.knob)
                Slider(
                    value: Binding(get: { Double(v) }, set: { setting = Int($0) }),
                    in: Double(config.range.lowerBound)...Double(config.range.upperBound), step: 1)
                Text("\(v) " + config.unit).frame(minWidth: 52).monospacedDigit()
            }
            DrillPlot(answer: answer)
        }.padding(16).quantCard()
        Text(answer.hint).foregroundStyle(Theme.muted).lineSpacing(4).textSelection(.enabled)
        HStack {
            Button("保存观察") {
                let market =
                    actual
                    ? "\(lab.symbol) · \(lab.period.rawValue) · 日线至 \(lab.latest) · 均线 \(lab.width) 日\n\n"
                    : "教学示例\n\n"
                let body =
                    market + config.knob + " \(v) " + config.unit + "\n\n" + answer.result + "\n\n"
                    + answer.hint
                note(lesson.exercise, body)
            }.disabled(answer.a.isEmpty)
            Button("重置滑块") {
                setting = nil
                fraction = 10
            }
            Spacer()
            Button("开始测验") { store.part = .test }
        }
        if lesson.id == "risk" {
            Divider()
            Text("固定胜率下的仓位实验").font(.headline)
            let k = Drill.kelly(fraction)
            HStack {
                Slider(
                    value: Binding(get: { Double(fraction) }, set: { fraction = Int($0) }), in: 1...40, step: 1)
                Text("每次 \(fraction)%")
            }
            DrillPlot(answer: k)
            Text(k.hint).foregroundStyle(Theme.muted)
            Button("记录这条路径") { note("仓位实验", "每次 \(fraction)%\n\n" + k.result + "\n\n" + k.hint) }
        }
        if lesson.id == "strategy" { ranking }
    }
    private func note(_ name: String, _ body: String) {
        store.add(
            StudyNote(
                title: name, body: "## 假设\n\n\n## 实验\n\n" + body + "\n\n## 结论与反例\n\n", lesson: lesson.id,
                origin: "QuantMac · " + lesson.title))
        app.selection = .notes
    }
    @ViewBuilder private var ranking: some View {
        Divider()
        Text("横截面动量 · 470 只股票").font(.title3.bold())
        Text("旧课周线样本 2013–2018。按同一周的历史涨幅排序，在下一周收盘分组买入。每次换期假设全部卖出再买入，按两次交易扣费。").foregroundStyle(Theme.muted)
            .lineSpacing(3)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Stepper("回看 \(rank.weeks) 周", value: $rank.weeks, in: 4...52)
                Stepper("跳过 \(rank.skip) 周", value: $rank.skip, in: 0...4)
                Stepper("持有 \(rank.holding) 周", value: $rank.holding, in: 1...8)
            }
            HStack {
                Stepper("\(rank.groups) 组", value: $rank.groups, in: 3...10)
                Stepper("单边 \(rank.cost) bp", value: $rank.cost, in: 0...30)
                Spacer()
                Button("默认参数") { rank = MomentumSettings() }
                Button(running ? "计算中…" : "计算排名") { calculate() }.buttonStyle(.borderedProminent)
            }
        }.disabled(running).onChange(of: rank) { _, _ in
            report = nil
            failure = nil
        }
        if let failure { Text(failure).foregroundStyle(Theme.gold) }
        if let r = report {
            Text(r.summary).textSelection(.enabled).lineSpacing(4)
            VStack(spacing: 7) {
                ForEach(r.groups.indices, id: \.self) { j in
                    HStack {
                        Text("第 \(j+1) 组").frame(width: 55, alignment: .leading)
                        GeometryReader { g in
                            let scale = max(0.0001, r.groups.map { abs($0) }.max() ?? 1)
                            let size = g.size.width * abs(r.groups[j]) / scale * 0.50
                            let negative = r.groups[j] < 0
                            Rectangle().fill(Theme.muted).frame(width: 1).offset(x: g.size.width / 2)
                            RoundedRectangle(cornerRadius: 3).fill(negative ? Theme.danger : Theme.accent)
                                .frame(width: size)
                                .offset(x: g.size.width / 2 - (negative ? size : 0))
                        }.frame(height: 12)
                        Text(percent(r.groups[j])).monospacedDigit().frame(width: 76, alignment: .trailing)
                    }
                }
            }.padding(14).quantCard()
            Text("Rank IC 比较分数排名与随后收益排名的相关性。正值表示高分组总体表现更好。组别按分数从低到高排列，年化按 52 周计算。").foregroundStyle(Theme.muted)
            Button("保存排名实验") {
                note(
                    "横截面动量 · 470 股周线样本",
                    rank.description + "\n\n" + r.summary + "\n\n2013–2018 存续样本，信号后延一周执行，整组换仓。含幸存者偏差。")
            }
        }
        if let info = lesson.lab {
            Text("数据有幸存者偏差，缺少股息，本实验仅供学习。").foregroundStyle(Theme.gold)
            DisclosureGroup("练习步骤和数据局限") {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(info.steps + info.caveats, id: \.self) { line in Text(line).textSelection(.enabled)
                    }
                }
            }
        }
        Link(
            "原始数据说明 · Cam Nugent",
            destination: URL(string: "https://www.kaggle.com/datasets/camnugent/sandp500")!)
    }
    private func calculate() {
        let settings = rank
        running = true
        failure = nil
        report = nil
        Task {
            defer { running = false }
            do {
                let value = try await Task.detached { try WeeklySample.bundled.get().run(settings) }.value
                if settings == rank { report = value }
            } catch { failure = error.localizedDescription }
        }
    }
}

private struct DrillPlot: View {
    let answer: Drill.Answer
    var body: some View {
        Text(answer.result).font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit()
            .textSelection(.enabled)
        if !answer.a.isEmpty {
            let all = answer.a + answer.b
            let low = all.min() ?? 0
            let high = all.max() ?? 1
            HStack(spacing: 10) {
                VStack(alignment: .trailing) {
                    Text(decimal(high))
                    Spacer()
                    Text(decimal(low))
                }
                .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                Canvas { ctx, size in
                    for k in 0...3 {
                        let y = 6 + (size.height - 12) * Double(k) / 3
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: size.width, y: y))
                        ctx.stroke(p, with: .color(Theme.muted.opacity(0.2)), lineWidth: 1)
                    }
                    for (i, v) in [answer.a, answer.b].enumerated() where !v.isEmpty {
                        var path = Path()
                        for j in v.indices {
                            let ratio = low == high ? 0.5 : (v[j] - low) / (high - low)
                            let point = CGPoint(
                                x: Double(j) * size.width / Double(max(1, v.count - 1)),
                                y: 6 + (1 - ratio) * (size.height - 12))
                            if j == 0 { path.move(to: point) } else { path.addLine(to: point) }
                        }
                        ctx.stroke(
                            path, with: .color(i == 0 ? Theme.accent : inks[0]),
                            style: StrokeStyle(lineWidth: 2, dash: i == 0 ? [] : [5, 3]))
                    }
                }.accessibilityLabel(answer.result)
            }.frame(height: 153)
            HStack {
                Label(answer.first, systemImage: "minus").foregroundStyle(Theme.accent)
                if !answer.b.isEmpty { Label(answer.second, systemImage: "ellipsis").foregroundStyle(inks[0]) }
            }.font(.caption)
        }
    }
}
