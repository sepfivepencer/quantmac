import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var importerPresented = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(spacing: 0) {
                toolbar
                Divider().overlay(Theme.cardStroke)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                statusBar
            }
            .background(Theme.bg)
        }
        .navigationSplitViewStyle(.balanced)
        .background(Theme.bg)
        .preferredColorScheme(.dark)
        .fileImporter(
            isPresented: $importerPresented,
            allowedContentTypes: importTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    model.importFile(url: url)
                }
            case .failure(let error):
                model.errorMessage = error.localizedDescription
            }
        }
        .onAppear {
            if model.dataset == nil {
                model.loadSampleData()
            }
        }
    }

    private var importTypes: [UTType] {
        var types: [UTType] = [.commaSeparatedText, .json, .plainText, .data]
        if let xlsx = UTType(filenameExtension: "xlsx") { types.append(xlsx) }
        if let tsv = UTType(filenameExtension: "tsv") { types.append(tsv) }
        return types
    }

    private var sidebar: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.accent.opacity(0.18))
                    .frame(width: 32, height: 32)
                    .overlay(
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .foregroundStyle(Theme.accent)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text("QuantMac")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text("策略研究工作台")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)

            List(SidebarItem.allCases, selection: $model.selection) { item in
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                        Text(item.english)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Theme.muted)
                    }
                } icon: {
                    Image(systemName: item.symbol)
                }
                .tag(item)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            Spacer()
            Text("研究工具，不构成投资建议")
                .font(.system(size: 10))
                .foregroundStyle(Theme.muted)
                .padding(16)
        }
        .background(Theme.sidebar)
        .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 260)
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Button {
                importerPresented = true
            } label: {
                Label("导入报告", systemImage: "square.and.arrow.down")
            }
            Button {
                model.loadSampleData()
            } label: {
                Label("示例数据", systemImage: "doc.text")
            }
            Button {
                Task { await model.refreshQuotes() }
            } label: {
                Label("刷新行情", systemImage: "arrow.clockwise")
            }
            Spacer()
            if model.isBusy {
                ProgressView()
                    .controlSize(.small)
            }
            Text(model.dataset?.sourceName ?? "未导入")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.muted)
        }
        .buttonStyle(.bordered)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Theme.sidebar)
    }

    @ViewBuilder
    private var detail: some View {
        switch model.selection {
        case .overview: OverviewView()
        case .import: ImportView(importerPresented: $importerPresented)
        case .performance: PerformanceView()
        case .blotter: BlotterView()
        case .positions: PositionsView()
        case .rolling: RollingView()
        case .quotes: QuotesView()
        case .agent: AgentView()
        case .settings: SettingsView()
        }
    }

    private var statusBar: some View {
        HStack {
            Text(model.errorMessage ?? model.statusMessage)
                .font(.system(size: 11))
                .foregroundStyle(model.errorMessage == nil ? Theme.muted : Theme.danger)
                .lineLimit(2)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.sidebar)
    }
}
