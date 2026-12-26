import Foundation

enum QuoteService {
    static let stockSource = "Yahoo Finance chart API (query1.finance.yahoo.com)"
    static let stockDelay = "公开网页行情，美股通常延迟约 15 分钟，并非交易所直连实时行情。"
    static let cryptoSource = "CoinGecko public API (api.coingecko.com)"
    static let cryptoDelay = "CoinGecko 聚合报价，通常延迟约 1 分钟，无经纪商账户。"
    static let alphaSource = "Alpha Vantage GLOBAL_QUOTE"
    static let alphaDelay = "取决于 Alpha Vantage 免费额度，通常为延迟或日终数据。"

    static let defaultWatchlist: [WatchlistItem] = [
        WatchlistItem(symbol: "AAPL", assetClass: .usEquity),
        WatchlistItem(symbol: "MSFT", assetClass: .usEquity),
        WatchlistItem(symbol: "NVDA", assetClass: .usEquity),
        WatchlistItem(symbol: "SPY", assetClass: .usEquity),
        WatchlistItem(symbol: "BTC", assetClass: .crypto),
        WatchlistItem(symbol: "ETH", assetClass: .crypto),
        WatchlistItem(symbol: "SOL", assetClass: .crypto)
    ]

    static func fetch(watchlist: [WatchlistItem], alphaVantageKey: String?) async -> [QuoteSnapshot] {
        var results: [QuoteSnapshot] = []
        let stocks = watchlist.filter { $0.assetClass == .usEquity }
        let cryptos = watchlist.filter { $0.assetClass == .crypto }

        for item in stocks {
            if let key = alphaVantageKey, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let quote = await fetchAlphaVantage(symbol: item.symbol, key: key) {
                    results.append(quote)
                    continue
                }
            }
            results.append(await fetchYahoo(symbol: item.symbol))
        }

        if !cryptos.isEmpty {
            results.append(contentsOf: await fetchCoinGecko(symbols: cryptos.map(\.symbol)))
        }
        return results
    }

    static func fetchYahoo(symbol: String) async -> QuoteSnapshot {
        let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? symbol
        guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?interval=1d&range=1d") else {
            return failed(symbol: symbol, asset: .usEquity, source: stockSource, delay: stockDelay, message: "无效代码")
        }
        do {
            let data = try await get(url)
            guard
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let chart = json["chart"] as? [String: Any],
                let result = (chart["result"] as? [[String: Any]])?.first,
                let meta = result["meta"] as? [String: Any]
            else {
                return failed(symbol: symbol, asset: .usEquity, source: stockSource, delay: stockDelay, message: "响应无法解析")
            }
            let price = double(meta["regularMarketPrice"])
            let prev = double(meta["regularMarketPreviousClose"]) ?? double(meta["previousClose"]) ?? double(meta["chartPreviousClose"])
            let change = (price != nil && prev != nil) ? price! - prev! : nil
            let changePct = (change != nil && prev != nil && prev != 0) ? change! / prev! : nil
            let ts = double(meta["regularMarketTime"]).map { Date(timeIntervalSince1970: $0) }
            return QuoteSnapshot(
                symbol: symbol.uppercased(),
                name: (meta["shortName"] as? String) ?? (meta["symbol"] as? String) ?? symbol.uppercased(),
                assetClass: .usEquity,
                price: price,
                change: change,
                changePercent: changePct,
                currency: (meta["currency"] as? String) ?? "USD",
                asOf: ts,
                source: stockSource,
                delayNote: stockDelay,
                error: price == nil ? "未返回价格" : nil
            )
        } catch {
            return await fetchStooq(symbol: symbol, yahooError: error.localizedDescription)
        }
    }

    private static func fetchStooq(symbol: String, yahooError: String) async -> QuoteSnapshot {
        let stooq = symbol.lowercased().hasSuffix(".us") ? symbol.lowercased() : "\(symbol.lowercased()).us"
        guard let url = URL(string: "https://stooq.com/q/l/?s=\(stooq)&f=sd2t2ohlcv&h&e=csv") else {
            return failed(symbol: symbol, asset: .usEquity, source: stockSource, delay: stockDelay, message: yahooError)
        }
        do {
            let data = try await get(url)
            guard let text = String(data: data, encoding: .utf8) else {
                throw QuantError.network("Stooq 响应不是文本")
            }
            let rows = CSVParser.parse(text)
            guard rows.count >= 2 else { throw QuantError.network("Stooq 无数据") }
            let header = rows[0].map { $0.lowercased() }
            let row = rows[1]
            func col(_ name: String) -> String {
                guard let idx = header.firstIndex(of: name), idx < row.count else { return "" }
                return row[idx]
            }
            let close = Formatters.parseNumber(col("close"))
            let open = Formatters.parseNumber(col("open"))
            let change = (close != nil && open != nil) ? close! - open! : nil
            let changePct = (change != nil && open != nil && open != 0) ? change! / open! : nil
            return QuoteSnapshot(
                symbol: symbol.uppercased(),
                name: symbol.uppercased(),
                assetClass: .usEquity,
                price: close,
                change: change,
                changePercent: changePct,
                currency: "USD",
                asOf: Formatters.parseDate("\(col("date")) \(col("time"))"),
                source: "Stooq CSV fallback (stooq.com)",
                delayNote: "Yahoo 失败后的备用源。Stooq 为延迟/日终公开报价。Yahoo 错误：\(yahooError)",
                error: close == nil ? "Stooq 未返回收盘价" : nil
            )
        } catch {
            return failed(symbol: symbol, asset: .usEquity, source: stockSource, delay: stockDelay, message: "\(yahooError); Stooq: \(error.localizedDescription)")
        }
    }

    static func fetchCoinGecko(symbols: [String]) async -> [QuoteSnapshot] {
        let mapping = Dictionary(uniqueKeysWithValues: symbols.map { ($0.uppercased(), geckoID(for: $0)) })
        let ids = Array(Set(mapping.values)).joined(separator: ",")
        guard let url = URL(string: "https://api.coingecko.com/api/v3/simple/price?ids=\(ids)&vs_currencies=usd&include_24hr_change=true&include_last_updated_at=true") else {
            return symbols.map { failed(symbol: $0, asset: .crypto, source: cryptoSource, delay: cryptoDelay, message: "无效请求") }
        }
        do {
            let data = try await get(url)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw QuantError.network("CoinGecko 响应无法解析")
            }
            return symbols.map { symbol in
                let id = mapping[symbol.uppercased()] ?? geckoID(for: symbol)
                guard let row = json[id] as? [String: Any] else {
                    return failed(symbol: symbol, asset: .crypto, source: cryptoSource, delay: cryptoDelay, message: "未找到 \(id)")
                }
                let price = double(row["usd"])
                let changePctPoints = double(row["usd_24h_change"])
                let changePct = changePctPoints.map { $0 / 100 }
                let ts = double(row["last_updated_at"]).map { Date(timeIntervalSince1970: $0) }
                return QuoteSnapshot(
                    symbol: symbol.uppercased(),
                    name: id,
                    assetClass: .crypto,
                    price: price,
                    change: nil,
                    changePercent: changePct,
                    currency: "USD",
                    asOf: ts,
                    source: cryptoSource,
                    delayNote: cryptoDelay,
                    error: price == nil ? "未返回价格" : nil
                )
            }
        } catch {
            return symbols.map { failed(symbol: $0, asset: .crypto, source: cryptoSource, delay: cryptoDelay, message: error.localizedDescription) }
        }
    }

    private static func fetchAlphaVantage(symbol: String, key: String) async -> QuoteSnapshot? {
        let encodedSymbol = symbol.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? symbol
        let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
        guard let url = URL(string: "https://www.alphavantage.co/query?function=GLOBAL_QUOTE&symbol=\(encodedSymbol)&apikey=\(encodedKey)") else {
            return nil
        }
        do {
            let data = try await get(url)
            guard
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let quote = json["Global Quote"] as? [String: Any],
                let price = Formatters.parseNumber(quote["05. price"] as? String ?? "")
            else {
                return nil
            }
            let change = Formatters.parseNumber(quote["09. change"] as? String ?? "")
            let pctRaw = (quote["10. change percent"] as? String ?? "").replacingOccurrences(of: "%", with: "")
            let changePct = Formatters.parseNumber(pctRaw).map { $0 / 100 }
            return QuoteSnapshot(
                symbol: symbol.uppercased(),
                name: symbol.uppercased(),
                assetClass: .usEquity,
                price: price,
                change: change,
                changePercent: changePct,
                currency: "USD",
                asOf: Formatters.parseDate(quote["07. latest trading day"] as? String ?? ""),
                source: alphaSource,
                delayNote: alphaDelay,
                error: nil
            )
        } catch {
            return nil
        }
    }

    private static func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("Mozilla/5.0 (Macintosh) QuantMac/2.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json,text/csv,*/*", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw QuantError.network("HTTP \(http.statusCode) \(url.host ?? "")")
        }
        return data
    }

    private static func geckoID(for symbol: String) -> String {
        switch symbol.uppercased() {
        case "BTC", "XBT", "BTC-USD", "BTCUSD": return "bitcoin"
        case "ETH", "ETH-USD", "ETHUSD": return "ethereum"
        case "SOL", "SOL-USD": return "solana"
        case "BNB": return "binancecoin"
        case "XRP": return "ripple"
        case "DOGE": return "dogecoin"
        case "ADA": return "cardano"
        default: return symbol.lowercased()
        }
    }

    private static func double(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        if let i = value as? Int { return Double(i) }
        return nil
    }

    private static func failed(symbol: String, asset: AssetClass, source: String, delay: String, message: String) -> QuoteSnapshot {
        QuoteSnapshot(
            symbol: symbol.uppercased(),
            name: symbol.uppercased(),
            assetClass: asset,
            price: nil,
            change: nil,
            changePercent: nil,
            currency: "USD",
            asOf: nil,
            source: source,
            delayNote: delay,
            error: message
        )
    }
}
