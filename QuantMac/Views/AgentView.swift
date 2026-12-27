import SwiftUI

struct AgentView: View {
    @Environment(AppModel.self) private var model
    @ViewState private var authStatus = ""

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(
                title: "本地 Agent CLI",
                subtitle: "把当前数据摘要和分析表通过标准输入发给本机命令，并显示返回结果。外部工具可能联网或收费，请先核对下方内容。"
            )

            HStack {
                Text("命令")
                    .foregroundStyle(Theme.muted)
                TextField("例如 /opt/homebrew/bin/claude 或 ollama", text: $model.agentCommand)
                    .textFieldStyle(.roundedBorder)
                TextField("参数，如 -p 或 run llama3.2", text: $model.agentArguments)
                    .textFieldStyle(.roundedBorder)
                Button("检测 CLI") { model.detectCLIs() }
                Button("填入回测") {
                    model.agentPromptPreview =
                        model.lab.daily + "\n\n" + (model.lab.experiment?.markdown ?? "")
                        + "\n\n请核查假设与风险，列出反例和可复现实验。仅分析，不执行交易。"
                }.disabled(model.lab.experiment == nil)
                Button("发送分析") {
                    Task { await model.runAgent() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isBusy || model.agentPromptPreview.isEmpty)
            }

            if model.agentCommand.hasSuffix("codex") && model.agentArguments.isEmpty {
                HStack {
                    Button("检查 ChatGPT 登录") {
                        let command = model.agentCommand
                        Task {
                            let ready = await Task.detached { (try? AgentCLI.checkChatGPT(command)) != nil }
                                .value
                            authStatus = ready ? "已登录 ChatGPT" : "未确认，请在终端运行 codex login"
                        }
                    }
                    Text(authStatus).foregroundStyle(Theme.accent)
                    Text("空参数仅用 ChatGPT 登录，手动发送会消耗套餐用量。").foregroundStyle(Theme.gold)
                }.onChange(of: model.agentCommand) { _, _ in authStatus = "" }
            }
            if model.detectedCLIs.isEmpty {
                Text("未检测到常见 CLI。请安装后重试，或在上方填写可执行路径。未配置时会明确失败。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.gold)
            } else {
                Text("已检测到：\(model.detectedCLIs.map { "\($0.name) (\($0.path))" }.joined(separator: "  ·  "))")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
            }

            HSplitView {
                VStack(alignment: .leading) {
                    Text("发送内容 Prompt")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                    TextEditor(text: $model.agentPromptPreview)
                        .font(.system(size: 11, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .quantCard()
                }
                VStack(alignment: .leading) {
                    Text("CLI 返回")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                    ScrollView {
                        Text(model.agentResponse.isEmpty ? "尚未调用。" : model.agentResponse)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .quantCard()
                }
            }
        }
        .padding(22)
        .background(Theme.bg)
        .onAppear {
            if model.agentPromptPreview.isEmpty {
                model.agentPromptPreview = AgentCLI.buildPrompt(
                    dataset: model.dataset,
                    metrics: model.metrics,
                    rolling: model.rolling,
                    quotes: model.quotes
                )
            }
            model.detectCLIs()
        }
    }
}
