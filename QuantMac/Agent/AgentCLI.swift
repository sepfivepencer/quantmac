import Foundation

enum AgentCLI {
    static let commonCommands = [
        "claude",
        "codex",
        "gemini",
        "cursor-agent",
        "agent",
        "ollama",
        "llm",
        "aichat",
        "sgpt",
    ]

    static func detectInstalled() -> [AgentCLIInfo] {
        var found: [AgentCLIInfo] = []
        var seen = Set<String>()
        let pathEnv =
            ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin"
        let extras = [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS",
            "/Applications/Codex.app/Contents/Resources",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            NSHomeDirectory() + "/.local/bin",
            NSHomeDirectory() + "/.npm-global/bin",
        ]
        let dirs = pathEnv.split(separator: ":").map(String.init) + extras
        for name in commonCommands {
            for dir in dirs {
                let path = (dir as NSString).appendingPathComponent(name)
                if FileManager.default.isExecutableFile(atPath: path), !seen.contains(path) {
                    found.append(AgentCLIInfo(name: name, path: path))
                    seen.insert(path)
                    break
                }
            }
        }
        return found
    }

    static func resolve(command: String) -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if trimmed.contains("/") {
            return FileManager.default.isExecutableFile(atPath: trimmed) ? trimmed : nil
        }
        let detected = detectInstalled()
        if let match = detected.first(where: { $0.name == trimmed }) {
            return match.path
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        process.arguments = [trimmed]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let path =
                String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if process.terminationStatus == 0, FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        } catch {
            return nil
        }
        return nil
    }

    static func checkChatGPT(_ command: String) throws {
        guard URL(fileURLWithPath: command).lastPathComponent == "codex" else {
            throw Issue("请选择本机 Codex CLI。")
        }
        let answer = try run(command: command, arguments: "login status", prompt: "", timeout: 8)
        guard answer.localizedCaseInsensitiveContains("logged in using chatgpt") else {
            throw Issue("无法确认 ChatGPT 登录，已停止。请在终端运行 codex login，以 ChatGPT 登录。")
        }
    }

    static func run(command: String, arguments: String, prompt: String, timeout: TimeInterval = 600) throws
        -> String
    {
        guard let executable = resolve(command: command) else {
            throw QuantError.cliNotConfigured
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        var args = splitArguments(arguments)
        let base = URL(fileURLWithPath: executable).lastPathComponent
        if base == "ollama", args.isEmpty {
            args = ["run", "llama3.2"]
        }
        let subscription = base == "codex" && args.isEmpty
        if subscription {
            try checkChatGPT(executable)
            args = [
                "exec", "--ignore-user-config", "-c", "forced_login_method=chatgpt", "--sandbox", "read-only",
                "--skip-git-repo-check", "--ephemeral", "--color", "never", "-",
            ]
        }
        process.arguments = args
        if base == "codex", subscription || args == ["login", "status"] {
            var env = ProcessInfo.processInfo.environment
            for key in ["OPENAI_API_KEY", "CODEX_API_KEY", "OPENAI_BASE_URL", "OPENAI_API_BASE"] {
                env.removeValue(forKey: key)
            }
            process.environment = env
        }
        // Regular files keep a verbose CLI from filling a pipe before it exits.
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(
            at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let input = dir.appendingPathComponent("prompt")
        try Data(prompt.utf8).write(to: input)
        let reader = try FileHandle(forReadingFrom: input)
        defer { try? reader.close() }
        func log(_ name: String) throws -> FileHandle {
            let file = dir.appendingPathComponent(name)
            try Data().write(to: file)
            return try FileHandle(forUpdating: file)
        }
        let stdout = try log("stdout")
        let stderr = try log("stderr")
        defer {
            try? stdout.close()
            try? stderr.close()
        }
        let workDir = dir.appendingPathComponent("work")
        try fm.createDirectory(at: workDir, withIntermediateDirectories: false)
        process.currentDirectoryURL = workDir
        process.standardInput = reader
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
        if process.isRunning {
            process.terminate()
            throw QuantError.cliFailed("超时（\(Int(timeout)) 秒）")
        }
        func read(_ file: FileHandle) throws -> String {
            try file.seek(toOffset: 0)
            let data = try file.read(upToCount: 2_000_001) ?? Data()
            return String(decoding: data.prefix(2_000_000), as: UTF8.self)
                + (data.count > 2_000_000 ? "\n[输出已截断]" : "")
        }
        let out = try read(stdout)
        let err = try read(stderr)
        if process.terminationStatus != 0 {
            let message = [out, err].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .joined(
                    separator: "\n")
            throw QuantError.cliFailed(message.isEmpty ? "退出码 \(process.terminationStatus)" : message)
        }
        let combined = out.isEmpty ? err : out
        return combined.isEmpty ? "(CLI 无输出)" : combined
    }

    static func buildPrompt(
        dataset: ImportedDataset?, metrics: PerformanceMetrics?, rolling: [RollingMetricRow],
        quotes: [QuoteSnapshot]
    ) -> String {
        var lines: [String] = []
        lines.append("You are assisting with a quantitative research review. Do not invent numbers.")
        lines.append("请基于下列 QuantMac 导出的数据摘要与分析表进行解读，指出风险与数据局限。")
        lines.append("")
        if let dataset {
            lines.append("## Dataset")
            lines.append("source: \(dataset.sourceName)")
            lines.append("importedAt: \(Formatters.dateTime(dataset.importedAt))")
            lines.append("equityPoints: \(dataset.equity.count)")
            lines.append("trades: \(dataset.trades.count)")
            lines.append("positions: \(dataset.positions.count)")
            if !dataset.notes.isEmpty {
                lines.append("notes: \(dataset.notes.joined(separator: " | "))")
            }
            lines.append("")
        } else {
            lines.append("## Dataset")
            lines.append("No report imported.")
            lines.append("")
        }
        if let metrics {
            lines.append("## Performance")
            lines.append("period: \(Formatters.day(metrics.startDate)) → \(Formatters.day(metrics.endDate))")
            lines.append("observations: \(metrics.observations)")
            lines.append("totalReturn: \(Formatters.pct(metrics.totalReturn))")
            lines.append("CAGR: \(Formatters.pct(metrics.cagr))")
            lines.append("volatility: \(Formatters.pct(metrics.volatility))")
            lines.append("Sharpe: \(Formatters.num(metrics.sharpe))")
            lines.append("Sortino: \(Formatters.num(metrics.sortino))")
            lines.append("maxDrawdown: \(Formatters.pct(metrics.maxDrawdown))")
            lines.append("Calmar: \(Formatters.num(metrics.calmar))")
            lines.append("winRate: \(Formatters.pct(metrics.winRate))")
            lines.append(
                "profitFactor: \(metrics.profitFactor?.isInfinite == true ? "inf" : Formatters.num(metrics.profitFactor))"
            )
            lines.append(
                "trades: \(metrics.tradeCount)  wins: \(metrics.winningTrades)  losses: \(metrics.losingTrades)"
            )
            lines.append("")
        }
        if let dataset, !dataset.trades.isEmpty {
            lines.append("## Trade blotter (first 25)")
            lines.append("date,symbol,side,qty,price,pnl,fee")
            for trade in dataset.trades.prefix(25) {
                lines.append(
                    "\(Formatters.day(trade.date)),\(trade.symbol),\(trade.side),\(trade.quantity),\(trade.price),\(trade.pnl.map { String($0) } ?? ""),\(trade.fee.map { String($0) } ?? "")"
                )
            }
            lines.append("")
        }
        if let dataset, !dataset.positions.isEmpty {
            lines.append("## Positions")
            lines.append("symbol,qty,avgCost,marketValue,exposure")
            for position in dataset.positions {
                lines.append(
                    "\(position.symbol),\(position.quantity),\(position.avgCost.map { String($0) } ?? ""),\(position.marketValue.map { String($0) } ?? ""),\(position.exposure)"
                )
            }
            lines.append("")
        }
        if !rolling.isEmpty {
            lines.append("## Rolling metrics (last 10 of 21-period window)")
            lines.append("date,windowReturn,vol,sharpe,drawdown")
            for row in rolling.suffix(10) {
                lines.append(
                    "\(Formatters.day(row.date)),\(Formatters.pct(row.windowReturn)),\(Formatters.pct(row.rollingVolatility)),\(Formatters.num(row.rollingSharpe)),\(Formatters.pct(row.rollingDrawdown))"
                )
            }
            lines.append("")
        }
        if !quotes.isEmpty {
            lines.append("## Live quotes")
            for quote in quotes {
                lines.append(
                    "\(quote.symbol) \(quote.price.map { String($0) } ?? "n/a") source=\(quote.source) delay=\(quote.delayNote)"
                )
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func splitArguments(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        var args: [String] = []
        var current = ""
        var quote: Character?
        for ch in trimmed {
            if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch.isWhitespace {
                if !current.isEmpty {
                    args.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { args.append(current) }
        return args
    }
}
