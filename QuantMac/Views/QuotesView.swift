import SwiftUI

struct QuotesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(
                title: "公开行情 Live Quotes",
                subtitle: "美股默认 Yahoo Finance 公开接口；加密货币默认 CoinGecko。均无需经纪商账户，存在延迟。"
            )

            HStack {
                TextField("代码，如 AAPL 或 BTC", text: $model.newSymbol)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                Picker("类别", selection: $model.newAssetClass) {
                    Text("美股").tag(AssetClass.usEquity)
                    Text("加密货币").tag(AssetClass.crypto)
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                Button("加入自选") { model.addWatchSymbol() }
                Button("刷新报价") {
                    Task { await model.refreshQuotes() }
                }
                .buttonStyle(.borderedProminent)
                Spacer()
            }

            if model.quotes.isEmpty {
                Text("点击“刷新报价”获取最新公开行情。")
                    .foregroundStyle(Theme.muted)
            } else {
                Table(model.quotes) {
                    TableColumn("代码") { Text($0.symbol) }
                        .width(min: 60, ideal: 70)
                    TableColumn("名称") { Text($0.name) }
                        .width(min: 90, ideal: 140)
                    TableColumn("类别") { Text($0.assetClass == .crypto ? "Crypto" : "US Equity") }
                        .width(min: 70, ideal: 90)
                    TableColumn("最新价") { Text(Formatters.money($0.price, digits: 4)).monospacedDigit() }
                        .width(min: 90, ideal: 110)
                    TableColumn("涨跌%") { quote in
                        Text(Formatters.pct(quote.changePercent)).monospacedDigit().foregroundStyle(signedColor(quote.changePercent))
                    }
                    .width(min: 70, ideal: 80)
                    TableColumn("时间") { Text(Formatters.dateTime($0.asOf)).monospacedDigit() }
                        .width(min: 150, ideal: 170)
                    TableColumn("来源") { Text($0.source).lineLimit(2) }
                        .width(min: 220, ideal: 280)
                    TableColumn("状态") { quote in
                        Text(quote.error ?? "OK").foregroundStyle(quote.error == nil ? Theme.positive : Theme.danger)
                    }
                    .width(min: 50, ideal: 60)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("数据源与延迟")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("美股：\(QuoteService.stockSource)。\(QuoteService.stockDelay) 若 Yahoo 失败，会回退到 Stooq 公开 CSV。")
                Text("加密货币：\(QuoteService.cryptoSource)。\(QuoteService.cryptoDelay)")
                Text("可选：在设置中填写 Alpha Vantage API Key，仅保存在本机 UserDefaults，不会写入仓库。")
                if !model.watchlist.isEmpty {
                    Text("自选：\(model.watchlist.map(\.symbol).joined(separator: ", "))")
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Theme.muted)
            .padding(14)
            .quantCard()

            Spacer()
        }
        .padding(22)
        .background(Theme.bg)
    }
}
