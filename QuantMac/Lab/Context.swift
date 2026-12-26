import Foundation
import SwiftUI

struct Issuer {
    let date: String
    let note: String
    let question: String
    let url: String
    static let profiles: [String: Issuer] = [
        "SPY": Issuer(
            date: "标普 500 指数基金", note: "持有一篮子美国大型公司，行业权重会随市值变化。", question: "前十大持仓占了多少？它们与其他持仓是否重叠？",
            url: "https://www.ssga.com/us/en/individual/etfs/state-street-spdr-sp-500-etf-trust-spy"),
        "QQQ": Issuer(
            date: "纳斯达克 100 指数基金", note: "跟踪纳斯达克 100 指数，科技等行业集中度会影响结果。", question: "与 SPY 相比，头部公司的权重和最大回撤分别如何？",
            url: "https://www.invesco.com/us/en/financial-products/etfs/invesco-qqq-trust-series-1.html"),
        "GLD": Issuer(
            date: "黄金信托", note: "目标是跟踪扣除信托费用后的黄金价格。它没有像企业一样的营业收入和利润。", question: "股市下跌的同一段时间，黄金也下跌了吗？",
            url: "https://www.ssga.com/library-content/products/factsheets/etfs/us/factsheet-us-en-gld.pdf"),
        "AAPL": Issuer(
            date: "2026 财年第四季度 · 截至 2026-09-26", note: "苹果披露季度营收 1,145 亿美元，同比增长 12%。产品销售与服务收入有不同的利润结构。",
            question: "服务业务增长和硬件销售分别贡献了多少？",
            url: "https://www.apple.com/newsroom/2026/11/apple-reports-fourth-quarter-results/"),
        "MSFT": Issuer(
            date: "2027 财年第一季度 · 截至 2026-09-30", note: "微软披露季度营收 923 亿美元，同比增长 19%。云业务收入为 639 亿美元。",
            question: "云收入的增长能否覆盖新增设备和数据中心支出？",
            url: "https://www.microsoft.com/en-us/Investor/earnings/FY-2027-Q1/press-release-webcast"),
        "NVDA": Issuer(
            date: "2027 财年第三季度 · 截至 2026-10-25", note: "英伟达披露季度营收 1,158 亿美元，同比增长 103%。增长率本身无法说明股票估值高低。",
            question: "哪些业务带来了主要增量？毛利率是否同步改善？",
            url:
                "https://nvidianews.nvidia.com/news/nvidia-announces-financial-results-for-third-quarter-fiscal-2027"
        ),
    ]
}
struct Headline {
    let text: String
    let url: URL
    let date: String
}
final class Reader: NSObject, XMLParserDelegate {
    private var items = [Headline]()
    private var fields: [String: String]?
    private var tag = ""
    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        if elementName == "item" { fields = [:] }
        tag = elementName
    }
    func parser(_ parser: XMLParser, foundCharacters str: String) {
        if fields != nil && ["title", "link", "pubDate"].contains(tag) { fields?[tag, default: ""] += str }
    }
    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        self.parser(parser, foundCharacters: String(decoding: data, as: UTF8.self))
    }
    func parser(
        _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?
    ) {
        tag = ""
        guard elementName == "item", let item = fields else { return }
        fields = nil
        guard items.count < 6, let title = item["title"], !title.isEmpty,
            let link = item["link"], let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
            url.scheme == "https", url.host != nil, url.user == nil, url.password == nil
        else { return }
        items.append(Headline(text: String(title.prefix(200)), url: url, date: item["pubDate"] ?? "时间未知"))
    }
    static func parse(_ data: Data) throws -> [Headline] {
        let delegate = Reader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), !delegate.items.isEmpty else { throw Issue("新闻源暂时没有可用条目") }
        return delegate.items
    }
    static func request(_ path: String) async throws -> Data {
        let request = URLRequest(
            url: URL(string: path)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let (data, reply) = try await URLSession.shared.data(for: request)
        guard (reply as? HTTPURLResponse)?.statusCode == 200, data.count < 3_000_000 else { throw Issue("来源暂不可用") }
        return data
    }
    static func news(_ symbol: String) async throws -> [Headline] {
        guard symbols.contains(symbol) else { throw Issue("未知标的") }
        return try await parse(
            request("https://feeds.finance.yahoo.com/rss/2.0/headline?s=\(symbol)&region=US&lang=en-US"))
    }
    static func yieldNote() async throws -> String {
        let start = day(Date().addingTimeInterval(-60 * 86400))
        let data = try await request("https://fred.stlouisfed.org/graph/fredgraph.csv?id=DGS10&cosd=\(start)")
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: { $0.isNewline })
        let pairs: [(String, Double)] = lines.compactMap { line in
            let row = line.split(separator: ",")
            guard row.count == 2, row[0].count == 10, let rate = Double(row[1]), rate.isFinite else { return nil }
            return (String(row[0]), rate)
        }
        guard let last = pairs.last, pairs.count >= 6 else { throw Issue("暂无利率记录") }
        let change = (last.1 - pairs[pairs.count - 6].1) * 100
        return
            "\(last.0)   美国十年期国债收益率 \(decimal(last.1))%，较前五次有效观测\(change>=0 ? "上升":"下降") \(decimal(abs(change),0)) 个基点。"
    }
}

struct ContextView: View {
    let symbol: String
    @ViewState private var stories = [Headline]()
    @ViewState private var rates = ""
    @ViewState private var issue = ""
    @ViewState private var busy = false
    var body: some View {
        if let profile = Issuer.profiles[symbol] {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(symbol + "   /   " + profile.date).font(.headline)
                    Spacer()
                    Link("核对原始资料", destination: URL(string: profile.url)!)
                }
                Text(profile.note)
                Text(profile.question).foregroundStyle(Theme.gold)
                Text("资料快照，更新日线不会改变此处的财报数据。").font(.caption).foregroundStyle(Theme.muted)
            }.padding(16).quantCard()
        }
        HStack {
            Button("获取新闻和利率") {
                busy = true
                issue = ""
                stories = []
                rates = ""
                Task {
                    do { stories = try await Reader.news(symbol) } catch { issue = "新闻获取失败。" }
                    do { rates = try await Reader.yieldNote() } catch { issue += "利率获取失败。" }
                    busy = false
                }
            }.disabled(busy)
            if busy { ProgressView().controlSize(.small) }
            Text("仅供对照，新闻和利率不参与回测，也不会自动发送给 Agent。").font(.caption).foregroundStyle(Theme.muted)
        }
        if !issue.isEmpty { Text(issue).foregroundStyle(Theme.gold) }
        if !rates.isEmpty {
            Text(rates)
            Link(
                "来源  美联储理事会 H.15 · FRED DGS10",
                destination: URL(string: "https://fred.stlouisfed.org/series/DGS10")!)
        }
        ForEach(stories.indices, id: \.self) { i in
            let item = stories[i]
            Link(destination: item.url) { Text(verbatim: item.text) }
            Text((item.url.host ?? "") + "  ·  " + item.date).font(.caption).foregroundStyle(Theme.muted)
        }
    }
}
