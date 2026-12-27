import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @ViewState private var importerPresented = false
    @AppStorage("autoPaperClose") private var autoPaperClose = false

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            if model.selection.isStudy {
                StudyChrome(store: model.study).background(Theme.bg)
            } else {
                VStack(spacing: 0) {
                    if model.selection.isLab {
                        LabBar(lab: model.lab, section: model.selection)
                    } else {
                        toolbar
                    }
                    Divider().overlay(Theme.cardStroke)
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if model.selection.isLab { LabFoot(lab: model.lab) } else { statusBar }
                }
                .background(Theme.bg)
            }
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
                if model.selection.isLab { model.lab.error = error.localizedDescription }
            }
        }
        .task { await model.lab.load() }
        .task(id: autoPaperClose) {
            model.lab.scheduled = autoPaperClose && model.usesPersonalStorage
            if model.lab.scheduled { await model.lab.pollSchedule() }
        }
    }

    private var importTypes: [UTType] {
        var types: [UTType] = [.commaSeparatedText, .json, .plainText, .data]
        if let xlsx = UTType(filenameExtension: "xlsx") { types.append(xlsx) }
        if let tsv = UTType(filenameExtension: "tsv") { types.append(tsv) }
        return types
    }

    private var sidebar: some View {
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

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    sidebarGroup("策略实验", SidebarItem.allCases.filter(\.isLab))
                    sidebarGroup("学习与记录", [.learn, .notes, .notion])
                    sidebarGroup("导入报告", [.overview, .import, .performance, .blotter, .positions, .rolling])
                    sidebarGroup("工具", [.quotes, .agent, .settings])
                }.padding(.horizontal, 10)
            }
            Spacer()
            Text("研究工具，不构成投资建议")
                .font(.system(size: 10))
                .foregroundStyle(Theme.muted)
                .padding(16)
        }
        .background(Theme.sidebar)
        .navigationSplitViewColumnWidth(min: 178, ideal: 192, max: 236)
    }

    private func sidebarGroup(_ name: String, _ items: [SidebarItem]) -> some View {
        Group {
            Text(name).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.muted).padding(.leading, 10).padding(.top, 10).padding(.bottom, 3)
            ForEach(items) { item in
                let selected = item == model.selection
                Button {
                    model.selection = item
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol).frame(width: 18)
                            .foregroundStyle(selected ? Theme.accent : Theme.muted)
                        Text(item.title).fontWeight(selected ? .semibold : .regular)
                        Spacer()
                    }.padding(.horizontal, 10).frame(height: 31)
                        .foregroundStyle(selected ? Theme.accent : Theme.text)
                        .background(
                            selected ? Theme.accent.opacity(0.14) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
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
        case .lab, .candles, .evidence, .paper, .journal: LabScreen(lab: model.lab, section: model.selection)
        case .learn, .notes, .notion: EmptyView()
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
