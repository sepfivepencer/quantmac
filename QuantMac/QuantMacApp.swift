import SwiftUI

@main
struct QuantMacApp: App {
    @ViewState private var model = AppModel()

    init() {
        if CommandLine.arguments.contains("--headless-verify") {
            HeadlessVerify.runAndExit()
        }
    }

    var body: some Scene {
        Window("QuantMac", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 1060, minHeight: 660)
        }
        .defaultSize(width: 1260, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("数据") {
                Button("加载示例报告") {
                    model.loadSampleData()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                Button(model.selection.isLab ? "更新日线" : "刷新行情") {
                    Task {
                        if model.selection.isLab { await model.lab.update() } else { await model.refreshQuotes() }
                    }
                }
                .keyboardShortcut("r", modifiers: [.command])
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .frame(width: 560, height: 520)
        }
    }
}
