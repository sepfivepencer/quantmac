import SwiftUI

struct ImportView: View {
    @Environment(AppModel.self) private var model
    @Binding var importerPresented: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeader(title: "导入本地报告", subtitle: "支持 CSV、TSV、JSON，以及 Excel .xlsx。列名可用中英文别名。")

                HStack(spacing: 12) {
                    Button("选择文件…") { importerPresented = true }
                        .buttonStyle(.borderedProminent)
                    Button("加载内置示例") { model.loadSampleData() }
                }

                VStack(alignment: .leading, spacing: 10) {
                    formatRow("CSV / TSV", "净值序列、成交明细或持仓表。识别 date/日期、equity/净值、symbol/代码、pnl/盈亏 等列。")
                    formatRow("JSON", "对象数组，或包含 equity、trades、positions 的报告对象。")
                    formatRow("Excel .xlsx", "读取工作簿中的工作表；按表名或列名识别净值、成交、持仓。旧版 .xls 请先另存。")
                }
                .padding(16)
                .quantCard()

                if let dataset = model.dataset {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("当前数据集")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Text(dataset.sourcePath)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.muted)
                            .textSelection(.enabled)
                        HStack(spacing: 18) {
                            stat("净值点", dataset.equity.count)
                            stat("成交", dataset.trades.count)
                            stat("持仓", dataset.positions.count)
                        }
                    }
                    .padding(16)
                    .quantCard()
                }
            }
            .padding(22)
        }
        .background(Theme.bg)
    }

    private func formatRow(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.gold)
            Text(detail).font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
    }

    private func stat(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.muted)
            Text("\(value)").font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
        }
    }
}
