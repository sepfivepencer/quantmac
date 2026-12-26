import SwiftUI

let inks: [Color] = [Color(red: 0.40, green: 0.72, blue: 1.0), Theme.gold, Theme.accent]
private func axis(
    _ c: inout GraphicsContext, _ label: String, _ x: CGFloat, _ y: CGFloat, _ anchor: UnitPoint = .leading
) {
    c.draw(
        Text(label).font(.system(size: 11, design: .rounded).monospacedDigit()).foregroundColor(Theme.muted),
        at: CGPoint(x: x, y: y), anchor: anchor)
}
private func segment(
    _ c: inout GraphicsContext, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ color: Color,
    _ width: Double = 1
) {
    var p = Path()
    p.move(to: CGPoint(x: x1, y: y1))
    p.addLine(to: CGPoint(x: x2, y: y2))
    c.stroke(p, with: .color(color), lineWidth: width)
}
struct ComparisonPlot: View {
    let series: [Simulation]
    let width: Int
    @ViewState private var cursor: Int?
    private var dates: [String] { series[0].dates }
    var body: some View {
        let i = min(cursor ?? dates.count - 1, dates.count - 1)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 18) {
                Text(dates[i]).foregroundStyle(Theme.muted).monospacedDigit()
                ForEach(series.indices, id: \.self) { j in
                    let r = series[j]
                    HStack(spacing: 6) {
                        Text(r.label(width)).fontWeight(.medium)
                        Text(dollars(r.equity[i])).bold()
                        Text(percent(r.drawdowns[i], 1)).font(.caption)
                    }.foregroundStyle(inks[j]).monospacedDigit()
                }
            }.font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.8)
            Canvas { c, size in
                let w = size.width - 82
                let top = 12.0
                let mainH = size.height * 0.59
                let base = mainH + 42
                let subH = size.height - base - 26
                let high = max(10000, series.compactMap { $0.equity.max() }.max()!) * 1.04
                let low = min(10000, series.compactMap { $0.equity.min() }.min()!) * 0.94
                let depth = max(0.01, -series.map(\.worst).min()! * 1.05)
                func x(_ k: Int) -> Double { Double(k) * w / Double(dates.count - 1) }
                func y(_ v: Double) -> Double { top + (high - v) / (high - low) * mainH }
                for k in 0...4 {
                    let f = Double(k) / 4
                    let yy = top + f * mainH
                    segment(&c, 0, yy, w, yy, Theme.cardStroke)
                    axis(&c, "$" + decimal(high - f * (high - low), 0), w + 9, yy)
                }
                for k in 0...2 {
                    let f = Double(k) / 2
                    let yy = base + f * subH
                    segment(&c, 0, yy, w, yy, Theme.cardStroke)
                    axis(&c, percent(k == 0 ? 0 : -f * depth, 1), w + 9, yy)
                }
                axis(&c, "回撤", 0, base - 14)
                for k in 0...5 {
                    let n = (dates.count - 1) * k / 5
                    axis(
                        &c, String(dates[n].prefix(7)), x(n), size.height - 8,
                        k == 0 ? .leading : (k == 5 ? .trailing : .center))
                }
                for (j, s) in series.enumerated() {
                    var line = Path()
                    var loss = Path()
                    for n in dates.indices {
                        let a = CGPoint(x: x(n), y: y(s.equity[n]))
                        let b = CGPoint(x: x(n), y: base - subH * s.drawdowns[n] / depth)
                        if n == 0 {
                            line.move(to: a)
                            loss.move(to: b)
                        } else {
                            line.addLine(to: a)
                            loss.addLine(to: b)
                        }
                    }
                    let dash: [CGFloat] = j == 1 ? [5, 3] : (j == 2 ? [9, 2] : [])
                    c.stroke(
                        line, with: .color(inks[j]),
                        style: StrokeStyle(lineWidth: 1.7, lineJoin: .round, dash: dash))
                    c.stroke(loss, with: .color(inks[j].opacity(0.87)), lineWidth: 1.1)
                    if j == 0 {
                        loss.addLine(to: CGPoint(x: w, y: base))
                        loss.addLine(to: CGPoint(x: 0, y: base))
                        loss.closeSubpath()
                        c.fill(loss, with: .color(inks[j].opacity(0.09)))
                    }
                    c.fill(
                        Path(ellipseIn: CGRect(x: x(i) - 3, y: y(s.equity[i]) - 3, width: 6, height: 6)),
                        with: .color(inks[j]))
                }
                if cursor != nil { segment(&c, x(i), top, x(i), base + subH, Theme.muted) }
            }
            .frame(height: 282)
            .overlay {
                GeometryReader { g in
                    Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                        if case .active(let p) = phase {
                            cursor = max(
                                0,
                                min(
                                    dates.count - 1,
                                    Int((p.x / max(1, g.size.width - 82) * Double(dates.count - 1)).rounded())))
                        } else {
                            cursor = nil
                        }
                    }
                }
            }
            .accessibilityLabel("账户余额与回撤。下方表格列出各策略的期末值与最大跌幅。")
        }.padding(16).quantCard()
    }
}

struct CandlePlot: View {
    let data: [Bar]
    let avg: [Double?]
    let window: Int
    @ViewState private var cursor: Int?
    var body: some View {
        let n = data.count
        let index = min(cursor ?? n - 1, n - 1)
        let b = data[index]
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 14) {
                Text(b.date).bold()
                Text("开 " + decimal(b.open))
                Text("高 " + decimal(b.high))
                Text("低 " + decimal(b.low))
                Text("收 " + decimal(b.close))
                Text("量 " + b.volume.formatted())
                Text("MA\(window) " + decimal(avg[index])).foregroundStyle(Theme.gold)
            }.lineLimit(1).minimumScaleFactor(0.8).monospacedDigit()
            Canvas { c, size in
                let w = size.width - 70
                let h = size.height * 0.70
                let unit = w / Double(n)
                let base = size.height - 30
                let high = max(data.map(\.high).max()!, avg.compactMap { $0 }.max() ?? 0)
                let low = min(data.map(\.low).min()!, avg.compactMap { $0 }.min() ?? high)
                let vol = Double(data.map(\.volume).max()!)
                func y(_ v: Double) -> Double { 12 + (high - v) / max(high - low, 0.001) * h }
                func x(_ i: Int) -> Double { (Double(i) + 0.5) * unit }
                for k in 0...5 {
                    let v = low + (high - low) * Double(k) / 5
                    segment(&c, 0, y(v), w, y(v), Theme.cardStroke)
                    axis(&c, decimal(v), w + 9, y(v))
                    let i = (n - 1) * k / 5
                    axis(
                        &c, data[i].date, x(i), size.height - 9, k == 0 ? .leading : (k == 5 ? .trailing : .center)
                    )
                }
                var line = Path()
                for (i, b) in data.enumerated() {
                    let ink = b.close >= b.open ? Theme.accent : Theme.danger
                    segment(&c, x(i), y(b.high), x(i), y(b.low), ink)
                    segment(
                        &c, x(i), y(b.open), x(i), y(b.close) + (b.open == b.close ? 1 : 0), ink,
                        max(1, unit * 0.72))
                    segment(
                        &c, x(i), base, x(i), base - Double(b.volume) / vol * size.height * 0.16,
                        ink.opacity(0.65), max(1, unit * 0.72))
                    if let price = avg[i] {
                        let point = CGPoint(x: x(i), y: y(price))
                        if line.isEmpty { line.move(to: point) } else { line.addLine(to: point) }
                    }
                }
                c.stroke(line, with: .color(Theme.gold), lineWidth: 1.6)
                axis(&c, "成交量", w + 9, base - 16)
                if cursor != nil {
                    segment(&c, x(index), 0, x(index), base, Theme.muted)
                    segment(&c, 0, y(b.close), w, y(b.close), Theme.muted.opacity(0.55))
                }
            }
            .frame(height: 365)
            .overlay {
                GeometryReader { g in
                    Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                        if case .active(let p) = phase {
                            cursor = max(0, min(n - 1, Int(p.x / max(1, g.size.width - 70) * Double(n))))
                        } else {
                            cursor = nil
                        }
                    }
                }
            }
            .accessibilityLabel("日线价格与成交量")
        }.padding(18).quantCard()
    }
}
