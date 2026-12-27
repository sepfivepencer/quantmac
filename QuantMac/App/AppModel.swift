import Foundation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    let lab = LabModel()
    let study: Study
    let usesPersonalStorage: Bool
    let notion = NotionDesk()

    func learn(_ chapter: String, part: LessonPart = .read, index: Int? = nil) {
        study.routeBack = selection.isLab ? selection : nil
        study.visit(chapter, part, section: index)
        selection = .learn
    }
    func goToExperiment(_ lesson: Lesson) {
        study.routeBack = nil
        if lesson.id == "ml" && !lab.bars.isEmpty {
            if lab.period == .crisis { lab.period = .full }
            lab.selected = .online
        }
        if lesson.id == "live" && !lab.bars.isEmpty {
            lab.replay = true
            lab.replayYear = 2020
            if let index = lab.bars.firstIndex(where: { $0.date == "2020-02-27" }) {
                lab.replayHistory(steps: index - lab.replayStart)
            }
        }
        selection = lesson.route
    }
    var selection: SidebarItem = .lab
    var dataset: ImportedDataset?
    var metrics: PerformanceMetrics?
    var rolling: [RollingMetricRow] = []
    var quotes: [QuoteSnapshot] = []
    var watchlist: [WatchlistItem] = QuoteService.defaultWatchlist
    var statusMessage: String = "导入本地报告，或加载示例数据开始分析。"
    var errorMessage: String?
    var isBusy = false
    var lastImportPath: String?

    var riskFreeRate: Double = 0
    var agentCommand: String = ""
    var agentArguments: String = ""
    var alphaVantageKey: String = ""
    var detectedCLIs: [AgentCLIInfo] = []
    var agentPromptPreview: String = ""
    var agentResponse: String = ""
    var newSymbol: String = ""
    var newAssetClass: AssetClass = .usEquity

    private let defaults = UserDefaults.standard

    init(studyRoot: URL? = nil) {
        usesPersonalStorage = studyRoot == nil
        study = Study(folder: studyRoot)
        notion.link = study.data.parent
        loadSettings()
        detectedCLIs = AgentCLI.detectInstalled()
        if agentCommand.isEmpty,
            let first = detectedCLIs.first(where: { $0.name == "codex" }) ?? detectedCLIs.first
        {
            agentCommand = first.path
            statusMessage = "检测到本地 CLI：\(first.name)。可在设置中更改。"
        }
    }

    func loadSettings() {
        riskFreeRate = defaults.object(forKey: "riskFreeRate") as? Double ?? 0
        agentCommand = defaults.string(forKey: "agentCommand") ?? ""
        agentArguments = defaults.string(forKey: "agentArguments") ?? ""
        alphaVantageKey = defaults.string(forKey: "alphaVantageKey") ?? ""
        if let data = defaults.data(forKey: "watchlist"),
            let saved = try? JSONDecoder().decode([WatchlistItem].self, from: data),
            !saved.isEmpty
        {
            watchlist = saved
        }
    }

    func saveSettings() {
        defaults.set(riskFreeRate, forKey: "riskFreeRate")
        defaults.set(agentCommand, forKey: "agentCommand")
        defaults.set(agentArguments, forKey: "agentArguments")
        defaults.set(alphaVantageKey, forKey: "alphaVantageKey")
        if let data = try? JSONEncoder().encode(watchlist) {
            defaults.set(data, forKey: "watchlist")
        }
        statusMessage = "设置已保存到本机。"
    }

    func importFile(url: URL) {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let loaded = try DatasetImporter.load(url: url)
            apply(dataset: loaded)
            lastImportPath = url.path
            statusMessage =
                "已导入 \(loaded.sourceName)：净值 \(loaded.equity.count) 点，成交 \(loaded.trades.count) 笔，持仓 \(loaded.positions.count) 条。"
            selection = .overview
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = "导入失败。"
        }
    }

    func loadSampleData() {
        errorMessage = nil
        let candidates = [
            Bundle.main.url(forResource: "strategy_report", withExtension: "json", subdirectory: "SampleData"),
            Bundle.main.resourceURL?.appendingPathComponent("SampleData/strategy_report.json"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
                "SampleData/strategy_report.json"),
        ].compactMap { $0 }

        if let url = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            importFile(url: url)
            return
        }

        // Fallback if the bundle resource is missing: write a temp JSON from the embedded sample.
        do {
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("quantmac-sample.json")
            try SampleData.embeddedJSON.write(to: temp, atomically: true, encoding: .utf8)
            importFile(url: temp)
        } catch {
            errorMessage = "无法加载示例数据：\(error.localizedDescription)"
        }
    }

    func apply(dataset: ImportedDataset) {
        self.dataset = dataset
        let result = PerformanceEngine.analyze(dataset: dataset, riskFreeRate: riskFreeRate)
        metrics = result.metrics
        rolling = result.rolling
        agentPromptPreview = AgentCLI.buildPrompt(
            dataset: dataset, metrics: result.metrics, rolling: result.rolling, quotes: quotes)
    }

    func recompute() {
        guard let dataset else { return }
        apply(dataset: dataset)
        statusMessage = "已按当前无风险利率重新计算指标。"
    }

    func refreshQuotes() async {
        isBusy = true
        errorMessage = nil
        statusMessage = "正在获取公开行情…"
        let key = alphaVantageKey
        let list = watchlist
        let snapshots = await QuoteService.fetch(watchlist: list, alphaVantageKey: key)
        quotes = snapshots
        isBusy = false
        let ok = snapshots.filter { $0.price != nil }.count
        statusMessage = "行情更新完成：\(ok)/\(snapshots.count) 个代码有报价。"
        if ok == 0 {
            errorMessage = snapshots.compactMap(\.error).first ?? "未能获取任何报价。"
        }
        agentPromptPreview = AgentCLI.buildPrompt(
            dataset: dataset, metrics: metrics, rolling: rolling, quotes: quotes)
    }

    func addWatchSymbol() {
        let symbol = newSymbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !symbol.isEmpty else { return }
        if !watchlist.contains(where: { $0.symbol == symbol && $0.assetClass == newAssetClass }) {
            watchlist.append(WatchlistItem(symbol: symbol, assetClass: newAssetClass))
            saveSettings()
        }
        newSymbol = ""
    }

    func removeWatch(_ item: WatchlistItem) {
        watchlist.removeAll { $0.id == item.id }
        saveSettings()
    }

    func detectCLIs() {
        detectedCLIs = AgentCLI.detectInstalled()
        if detectedCLIs.isEmpty {
            statusMessage = "未检测到常见 Agent CLI。请在设置中填写可执行文件路径。"
        } else {
            statusMessage = "检测到：\(detectedCLIs.map(\.name).joined(separator: ", "))"
        }
    }

    func runAgent() async {
        errorMessage = nil
        agentResponse = ""
        let command = agentCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        if command.isEmpty {
            detectCLIs()
            if let first = detectedCLIs.first {
                agentCommand = first.path
            } else {
                errorMessage = QuantError.cliNotConfigured.localizedDescription
                statusMessage = "Agent CLI 未配置。"
                return
            }
        }
        isBusy = true
        statusMessage = "正在调用本地 Agent CLI…"
        let prompt = agentPromptPreview
        let args = agentArguments
        let cmd = agentCommand
        do {
            let output = try await Task.detached(priority: .userInitiated) {
                try AgentCLI.run(command: cmd, arguments: args, prompt: prompt)
            }.value
            agentResponse = output
            statusMessage = "Agent CLI 已返回结果。"
        } catch {
            errorMessage = error.localizedDescription
            agentResponse = error.localizedDescription
            statusMessage = "Agent CLI 调用失败。"
        }
        isBusy = false
    }
}

enum SampleData {
    static let embeddedJSON = """
        {
          "equity": [],
          "trades": [],
          "positions": []
        }
        """
}
