import Foundation

enum Formatters {
    static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let isoDateTime: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static let usDay: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "MM/dd/yyyy"
        return f
    }()

    static let displayDay: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_CN")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let displayDateTime: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_CN")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func parseDate(_ raw: String) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        if let d = ISO8601DateFormatter().date(from: text) { return d }
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: text) { return d }
        if let d = isoDateTime.date(from: text) { return d }
        if let d = isoDay.date(from: text) { return d }
        if let d = usDay.date(from: text) { return d }
        if let epoch = Double(text), epoch > 1_000_000_000 {
            return Date(timeIntervalSince1970: epoch > 10_000_000_000 ? epoch / 1000 : epoch)
        }
        return nil
    }

    static func parseNumber(_ raw: String) -> Double? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        text = text.replacingOccurrences(of: ",", with: "")
        text = text.replacingOccurrences(of: "%", with: "")
        text = text.replacingOccurrences(of: "$", with: "")
        text = text.replacingOccurrences(of: "¥", with: "")
        return Double(text)
    }

    static func pct(_ value: Double?, digits: Int = 2) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.\(digits)f%%", value * 100)
    }

    static func num(_ value: Double?, digits: Int = 2) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.\(digits)f", value)
    }

    static func money(_ value: Double?, digits: Int = 2) -> String {
        guard let value, value.isFinite else { return "—" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = digits
        formatter.maximumFractionDigits = digits
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.\(digits)f", value)
    }

    static func day(_ date: Date?) -> String {
        guard let date else { return "—" }
        return displayDay.string(from: date)
    }

    static func dateTime(_ date: Date?) -> String {
        guard let date else { return "—" }
        return displayDateTime.string(from: date)
    }
}

enum ColumnAlias {
    static func normalize(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
    }

    static let date = ["date", "time", "datetime", "timestamp", "tradedate", "日期", "时间", "成交日期"]
    static let equity = ["equity", "nav", "value", "portfoliovalue", "balance", "aum", "净值", "权益", "资产", "组合净值"]
    static let close = ["close", "price", "last", "adjclose", "收盘", "价格", "收盘价"]
    static let symbol = ["symbol", "ticker", "code", "asset", "instrument", "代码", "标的", "证券代码"]
    static let side = ["side", "direction", "action", "buysell", "方向", "买卖"]
    static let quantity = ["quantity", "qty", "size", "shares", "amount", "数量", "股数", "仓位"]
    static let price = ["price", "fillprice", "avgprice", "tradeprice", "成交价", "价格"]
    static let pnl = ["pnl", "profit", "pl", "realizedpnl", "netpnl", "盈亏", "收益", "实现盈亏"]
    static let fee = ["fee", "fees", "commission", "手续费", "佣金"]
    static let marketValue = ["marketvalue", "mktvalue", "notional", "市值", "名义本金"]
    static let avgCost = ["avgcost", "cost", "averagecost", "成本", "成本价", "均价"]
    static let weight = ["weight", "权重", "占比"]

    static func match(_ header: String, aliases: [String]) -> Bool {
        let n = normalize(header)
        return aliases.contains { normalize($0) == n }
    }

    static func index(in headers: [String], aliases: [String]) -> Int? {
        headers.firstIndex { match($0, aliases: aliases) }
    }
}
