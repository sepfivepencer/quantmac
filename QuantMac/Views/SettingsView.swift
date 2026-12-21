import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section("分析 Analysis") {
                HStack {
                    Text("无风险利率 Risk-free rate")
                    Spacer()
                    TextField("0", value: $model.riskFreeRate, format: .percent.precision(.fractionLength(2)))
                        .frame(width: 100)
                        .multilineTextAlignment(.trailing)
                }
                Button("重新计算指标") { model.recompute() }
            }

            Section("行情 API") {
                SecureField("可选 Alpha Vantage API Key", text: $model.alphaVantageKey)
                Text("密钥只保存在本机，不会提交到 Git。留空则使用 Yahoo Finance / CoinGecko 公开接口。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Agent CLI") {
                TextField("命令或绝对路径", text: $model.agentCommand)
                TextField("额外参数", text: $model.agentArguments)
                Button("检测常见 CLI") { model.detectCLIs() }
                if model.detectedCLIs.isEmpty {
                    Text("未检测到 claude / codex / gemini / ollama / llm 等命令。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.detectedCLIs, id: \.path) { item in
                        Button("使用 \(item.name)") {
                            model.agentCommand = item.path
                        }
                    }
                }
            }

            Section("自选 Watchlist") {
                ForEach(model.watchlist) { item in
                    HStack {
                        Text(item.symbol)
                        Spacer()
                        Text(item.assetClass == .crypto ? "Crypto" : "US")
                            .foregroundStyle(.secondary)
                        Button("移除") { model.removeWatch(item) }
                    }
                }
            }

            Button("保存设置") { model.saveSettings() }
                .buttonStyle(.borderedProminent)
        }
        .padding(20)
        .formStyle(.grouped)
    }
}
