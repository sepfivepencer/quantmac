import SwiftUI

@main
struct QuantMacApp: App {
    @State private var model = AppModel()

    init() {
        if CommandLine.arguments.contains("--headless-verify") {
            HeadlessVerify.runAndExit()
        }
    }

    var body: some Scene {
        WindowGroup("QuantMac") {
            ContentView()
                .environment(model)
                .frame(minWidth: 1120, minHeight: 720)
        }
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("数据") {
                Button("加载示例报告") {
                    model.loadSampleData()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("刷新行情") {
                    Task { await model.refreshQuotes() }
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
