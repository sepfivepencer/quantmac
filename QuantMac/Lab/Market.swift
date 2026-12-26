import CryptoKit
import Foundation
import SQLite3

struct Issue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

let symbols = ["SPY", "QQQ", "GLD", "AAPL", "MSFT", "NVDA"]
let names = ["SPY": "标普 500", "QQQ": "纳斯达克 100", "GLD": "黄金信托", "AAPL": "苹果", "NVDA": "英伟达", "MSFT": "微软"]
struct Bar: Codable {
    let date: String
    let open, high, low, close, adj: Double
    let volume: Int
    var month: String { String(date.prefix(7)) }
    var adjustedOpen: Double { open * adj / close }
}
typealias Tape = [String: [Bar]]
func day(_ date: Date = Date(), format: String = "yyyy-MM-dd") -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "America/New_York")
    f.dateFormat = format
    return f.string(from: date)
}

private struct Response: Decodable {
    struct Chart: Decodable {
        struct Result: Decodable {
            struct Info: Decodable { let symbol, currency, exchangeTimezoneName: String }
            struct DataSet: Decodable {
                struct OHLC: Decodable {
                    let open, high, low, close: [Double?]
                    let volume: [Int?]
                }
                struct Adjusted: Decodable { let adjclose: [Double?] }
                let quote: [OHLC]
                let adjclose: [Adjusted]
            }
            let meta: Info
            let timestamp: [Double]
            let indicators: DataSet
        }
        let result: [Result]?
    }
    let chart: Chart
}

enum Market {
    // https://www.nyse.com/markets/hours-calendars
    // Published NYSE full-day closures. Do not silently trade through a shared gap.
    static let closed: Set<String> = [
        "2026-01-01", "2026-01-19", "2026-02-16", "2026-04-03", "2026-05-25",
        "2026-06-19", "2026-07-03", "2026-09-07", "2026-11-26", "2026-12-25",
        "2027-01-01", "2027-01-18", "2027-02-15", "2027-03-26", "2027-05-31",
        "2027-06-18", "2027-07-05", "2027-09-06", "2027-11-25", "2027-12-24",
        "2028-01-17", "2028-02-21", "2028-04-14", "2028-05-29", "2028-06-19",
        "2028-07-04", "2028-09-04", "2028-11-23", "2028-12-25",
    ]
    static func fetch(_ symbol: String) async throws -> [Bar] {
        guard symbols.contains(symbol) else { throw Issue("不支持此标的") }
        let url = URL(
            string:
                "https://query1.finance.yahoo.com/v8/finance/chart/\(symbol)?period1=1167609600&period2=\(Int(Date().timeIntervalSince1970))&interval=1d&events=div%2Csplits"
        )!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 8_000_000,
            let r = try JSONDecoder().decode(Response.self, from: data).chart.result?.first,
            r.meta.symbol == symbol, r.meta.currency == "USD", r.meta.exchangeTimezoneName == "America/New_York",
            let q = r.indicators.quote.first, let a = r.indicators.adjclose.first?.adjclose,
            [q.open.count, q.close.count, q.high.count, q.low.count, q.volume.count, a.count].allSatisfy({
                $0 == r.timestamp.count
            })
        else { throw Issue("\(symbol) 数据源响应不完整") }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "yyyy-MM-dd"
        let today = day()
        let ready = day(format: "HHmm") >= "1830"
        var bars = [Bar]()
        for (i, t) in r.timestamp.enumerated() {
            let date = f.string(from: Date(timeIntervalSince1970: t))
            if date < "2007-01-01" || date > today || (date == today && !ready) { continue }
            guard let o = q.open[i], let h = q.high[i], let l = q.low[i], let c = q.close[i], let v = q.volume[i],
                let adj = a[i]
            else { throw Issue("\(symbol) \(date) 缺失数据") }
            bars.append(Bar(date: date, open: o, high: h, low: l, close: c, adj: adj, volume: v))
        }
        return bars
    }

    static func download() async throws -> Tape {
        var tape = Tape()
        for s in symbols {
            do { tape[s] = try await fetch(s) } catch { throw Issue("\(s) 更新失败。\(error.localizedDescription)") }
        }
        try validate(tape)
        guard tape["SPY"]!.last!.date >= day(Date().addingTimeInterval(-7 * 86400)) else {
            throw Issue("行情延迟超过一周")
        }
        return tape
    }
    static func validate(_ tape: Tape) throws {
        guard let spy = tape["SPY"], spy.count > 4000, spy.first!.date < "2009-12", spy.last!.date >= "2026-01-05"
        else { throw Issue("历史数据长度不足") }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = cal.timeZone
        fmt.dateFormat = "yyyy-MM-dd"
        let annual = [
            251, 253, 252, 252, 252, 250, 252, 252, 252, 252, 251, 251, 252, 253, 252, 251, 250, 252, 250,
        ]
        let counts = Dictionary(grouping: spy, by: { $0.date.prefix(4) })
        for (offset, count) in annual.enumerated() {
            let year = String(2007 + offset)
            guard counts[year[...]]?.count == count else { throw Issue("\(year) 交易日数量异常") }
        }
        var prev: Date?
        for b in spy {
            guard let date = fmt.date(from: b.date), fmt.string(from: date) == b.date, !cal.isDateInWeekend(date)
            else { throw Issue("交易日无效 \(b.date)") }
            if let p = prev, !(86400...86400 * 7).contains(date.timeIntervalSince(p)) {
                throw Issue("日期顺序或缺口异常 \(b.date)")
            }
            if let p = prev, b.date >= "2026", b.date < "2029" {
                var next = p.addingTimeInterval(86400)
                while cal.isDateInWeekend(next) || closed.contains(fmt.string(from: next)) {
                    next = next.addingTimeInterval(86400)
                }
                guard next == date else { throw Issue("交易日缺失或多余，预期 " + fmt.string(from: next)) }
            }
            prev = date
        }
        for s in symbols {
            guard let bars = tape[s], bars.count == spy.count else { throw Issue("\(s) 交易日数量不一致") }
            for (i, b) in bars.enumerated() {
                guard b.date == spy[i].date, b.volume > 0,
                    [b.open, b.high, b.low, b.close, b.adj].allSatisfy({ $0.isFinite && $0 > 0 }),
                    b.low <= min(b.open, b.close) + 0.0001, b.high >= max(b.open, b.close) - 0.0001
                else {
                    throw Issue("\(s) \(b.date) 行情异常，拒绝写入")
                }
                if i > 0 && abs(b.adj / bars[i - 1].adj - 1) > 0.7 { throw Issue("\(s) \(b.date) 复权跳变") }
            }
        }
    }
    static func checkUpdate(_ new: Tape, previous: Tape) throws {
        try validate(new)
        for symbol in symbols {
            let bars = new[symbol]!
            let old = previous[symbol]!
            guard bars.last!.date >= old.last!.date, let i = bars.firstIndex(where: { $0.date == old.last!.date }),
                i >= 252, bars[i - 252...i].map(\.date) == old.suffix(253).map(\.date),
                abs(bars[i].adj / bars[i - 1].adj / (old.last!.adj / old[old.count - 2].adj) - 1) < 0.005
            else {
                throw Issue("\(symbol) 新数据日期倒退、缺失或历史修订幅度异常")
            }
        }
    }
}

// A versioned SQLite snapshot. Each symbol stores one checksummed JSON array.
enum Store {
    static func write(_ tape: Tape, to file: URL) throws {
        try Market.validate(tape)
        let temp = file.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        var db: OpaquePointer?
        guard sqlite3_open(temp.path, &db) == SQLITE_OK else {
            sqlite3_close(db)
            throw Issue("无法创建行情库")
        }
        do {
            defer { sqlite3_close(db) }
            guard
                sqlite3_exec(
                    db, "CREATE TABLE market(symbol TEXT PRIMARY KEY, bars BLOB, digest TEXT);", nil, nil, nil)
                    == SQLITE_OK
            else { throw Issue("建表失败") }
            for s in symbols {
                let encoder = JSONEncoder()
                encoder.outputFormatting = .sortedKeys
                let data = try encoder.encode(tape[s]!)
                let hash = SHA256.hash(data: data).description
                var stmt: OpaquePointer?
                defer { sqlite3_finalize(stmt) }
                guard sqlite3_prepare_v2(db, "INSERT INTO market VALUES(?,?,?)", -1, &stmt, nil) == SQLITE_OK
                else { throw Issue("无法写入") }
                let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(stmt, 1, s, -1, copy)
                _ = data.withUnsafeBytes { sqlite3_bind_blob(stmt, 2, $0.baseAddress, Int32(data.count), copy) }
                sqlite3_bind_text(stmt, 3, hash, -1, copy)
                guard sqlite3_step(stmt) == SQLITE_DONE else { throw Issue("保存行情失败") }
            }
        }
        _ = try read(temp)
        try Data(contentsOf: temp).write(to: file, options: .atomic)
    }
    static func read(_ file: URL) throws -> Tape {
        var db: OpaquePointer?
        var stmt: OpaquePointer?
        defer {
            sqlite3_finalize(stmt)
            sqlite3_close(db)
        }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
            sqlite3_prepare_v2(db, "SELECT symbol,bars,digest FROM market", -1, &stmt, nil) == SQLITE_OK
        else { throw Issue("无法读取行情库") }
        var tape = Tape()
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let key = sqlite3_column_text(stmt, 0), let ptr = sqlite3_column_blob(stmt, 1),
                let digest = sqlite3_column_text(stmt, 2)
            else { throw Issue("行情库记录缺失") }
            let data = Data(bytes: ptr, count: Int(sqlite3_column_bytes(stmt, 1)))
            guard SHA256.hash(data: data).description == String(cString: digest) else { throw Issue("行情校验失败") }
            tape[String(cString: key)] = try JSONDecoder().decode([Bar].self, from: data)
        }
        try Market.validate(tape)
        return tape
    }
}
