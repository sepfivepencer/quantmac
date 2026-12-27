import Foundation

enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case lab, candles, evidence, paper, journal
    var isLab: Bool { [.lab, .candles, .evidence, .paper, .journal].contains(self) }
    case learn, notes, notion
    var isStudy: Bool { [.learn, .notes, .notion].contains(self) }
    case overview
    case `import`
    case performance
    case blotter
    case positions
    case rolling
    case quotes
    case agent
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lab: return "策略对比"
        case .candles: return "历史行情"
        case .evidence: return "实验验证"
        case .paper: return "模拟账户"
        case .journal: return "收盘研究"
        case .learn: return "学习路线"
        case .notes: return "研究笔记"
        case .notion: return "Notion"
        case .overview: return "概览"
        case .import: return "导入"
        case .performance: return "绩效"
        case .blotter: return "成交"
        case .positions: return "持仓"
        case .rolling: return "滚动指标"
        case .quotes: return "行情"
        case .agent: return "Agent"
        case .settings: return "设置"
        }
    }

    var english: String {
        switch self {
        case .lab: return "Backtest"
        case .candles: return "OHLCV"
        case .evidence: return "Validation"
        case .paper: return "Paper"
        case .journal: return "Daily"
        case .learn: return "Lessons"
        case .notes: return "Research notebook"
        case .notion: return "Notion"
        case .overview: return "Overview"
        case .import: return "Import"
        case .performance: return "Performance"
        case .blotter: return "Blotter"
        case .positions: return "Positions"
        case .rolling: return "Rolling"
        case .quotes: return "Quotes"
        case .agent: return "Agent CLI"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .lab: return "chart.line.uptrend.xyaxis"
        case .candles: return "chart.bar.xaxis"
        case .evidence: return "checkmark.seal"
        case .paper: return "wallet.bifold"
        case .journal: return "doc.text.magnifyingglass"
        case .learn: return "book"
        case .notes: return "square.and.pencil"
        case .notion: return "arrow.left.arrow.right"
        case .overview: return "square.grid.2x2"
        case .import: return "square.and.arrow.down"
        case .performance: return "chart.xyaxis.line"
        case .blotter: return "list.bullet.rectangle"
        case .positions: return "briefcase"
        case .rolling: return "waveform.path.ecg"
        case .quotes: return "dot.radiowaves.left.and.right"
        case .agent: return "terminal"
        case .settings: return "gearshape"
        }
    }
}

struct EquityPoint: Identifiable, Hashable, Codable {
    var id: UUID = UUID()
    var date: Date
    var equity: Double
    var symbol: String?

    enum CodingKeys: String, CodingKey {
        case date, equity, symbol
    }
}

struct Trade: Identifiable, Hashable, Codable {
    var id: UUID = UUID()
    var date: Date
    var symbol: String
    var side: String
    var quantity: Double
    var price: Double
    var pnl: Double?
    var fee: Double?

    var notional: Double { abs(quantity * price) }

    enum CodingKeys: String, CodingKey {
        case date, symbol, side, quantity, price, pnl, fee
    }
}

struct Position: Identifiable, Hashable, Codable {
    var id: UUID = UUID()
    var symbol: String
    var quantity: Double
    var avgCost: Double?
    var marketValue: Double?
    var lastPrice: Double?

    var exposure: Double {
        if let marketValue { return marketValue }
        if let lastPrice { return quantity * lastPrice }
        if let avgCost { return quantity * avgCost }
        return quantity
    }

    enum CodingKeys: String, CodingKey {
        case symbol, quantity, avgCost, marketValue, lastPrice
    }
}

struct ImportedDataset: Hashable {
    var sourceName: String
    var sourcePath: String
    var importedAt: Date
    var equity: [EquityPoint]
    var trades: [Trade]
    var positions: [Position]
    var notes: [String]

    var isEmpty: Bool {
        equity.isEmpty && trades.isEmpty && positions.isEmpty
    }
}

struct PerformanceMetrics: Hashable {
    var startDate: Date?
    var endDate: Date?
    var observations: Int
    var startEquity: Double?
    var endEquity: Double?
    var totalReturn: Double?
    var cagr: Double?
    var volatility: Double?
    var sharpe: Double?
    var sortino: Double?
    var maxDrawdown: Double?
    var calmar: Double?
    var winRate: Double?
    var profitFactor: Double?
    var tradeCount: Int
    var winningTrades: Int
    var losingTrades: Int
    var grossProfit: Double?
    var grossLoss: Double?
    var periodsPerYear: Double
    var riskFreeRate: Double
    var notes: [String]
}

struct RollingMetricRow: Identifiable, Hashable {
    var id: UUID = UUID()
    var date: Date
    var windowReturn: Double?
    var rollingVolatility: Double?
    var rollingSharpe: Double?
    var rollingDrawdown: Double?
}

struct QuoteSnapshot: Identifiable, Hashable {
    var id: String { symbol }
    var symbol: String
    var name: String
    var assetClass: AssetClass
    var price: Double?
    var change: Double?
    var changePercent: Double?
    var currency: String
    var asOf: Date?
    var source: String
    var delayNote: String
    var error: String?
}

enum AssetClass: String, Hashable, Codable {
    case usEquity
    case crypto
}

struct WatchlistItem: Identifiable, Hashable, Codable {
    var id: UUID = UUID()
    var symbol: String
    var assetClass: AssetClass
}

struct AgentCLIInfo: Hashable {
    var name: String
    var path: String
}

enum QuantError: LocalizedError {
    case unsupportedFormat(String)
    case emptyFile
    case parseFailed(String)
    case noDataset
    case cliNotConfigured
    case cliFailed(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "不支持的文件格式：.\(ext)。请使用 CSV、JSON 或 Excel (.xlsx)。"
        case .emptyFile:
            return "文件为空，或未能识别出净值、成交或持仓数据。"
        case .parseFailed(let message):
            return "解析失败：\(message)"
        case .noDataset:
            return "请先导入报告数据。"
        case .cliNotConfigured:
            return "尚未配置本地 Agent CLI。请在设置中填写命令，或先安装常见 CLI（claude、codex、gemini、ollama、llm）。"
        case .cliFailed(let message):
            return "Agent CLI 执行失败：\(message)"
        case .network(let message):
            return "行情请求失败：\(message)"
        }
    }
}
