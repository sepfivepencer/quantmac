import AppKit
import SwiftUI

@main struct Render {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let home = URL(fileURLWithPath: CommandLine.arguments[1])
        let temporary = home.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let model = AppModel(studyRoot: temporary)
        precondition(model.study.lessons.count == 8, "Missing course resources")
        model.lab.root = temporary
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: "Resources/market.sqlite"), to: model.lab.cache)
        await model.lab.load()
        precondition(model.lab.experiment != nil)
        model.loadSampleData()
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1240, height: 820), styleMask: [.titled, .resizable],
            backing: .buffered, defer: false)
        let v = NSHostingView(rootView: ContentView().environment(model))
        w.contentView = v
        w.appearance = NSAppearance(named: .darkAqua)
        w.setFrameOrigin(NSPoint(x: -4500, y: 30))
        w.orderBack(nil)
        for id in [
            "lab", "candles", "evidence", "paper", "journal", "overview", "agent", "paper-future", "learn",
            "learn-exercise", "learn-quiz", "notes", "notion", "lab-compact", "learn-compact",
        ] {
            model.selection = SidebarItem(rawValue: String(id.split(separator: "-")[0]))!
            if id == "learn" { model.study.visit("risk", section: 2) }
            if id == "learn-exercise" { model.study.visit("risk", .practice) }
            if id == "learn-quiz" { model.study.visit("market", .test) }
            if id == "notes" {
                model.study.capture(model.lab, lesson: "strategy")
                if let first = model.study.currentNote { model.study.basket.insert(first.id) }
            }
            if id == "learn-compact" { model.study.visit("strategy", .practice) }
            if id == "paper" {
                model.lab.replay = true
                model.lab.replayHistory(steps: 23)
            }
            if id == "paper-future" { model.lab.replay = false }
            if id == "lab-compact" {
                w.setContentSize(NSSize(width: 1060, height: 660))
                model.lab.symbol = "NVDA"
                model.lab.period = .test
                model.lab.selected = .online
            }
            try await Task.sleep(nanoseconds: 400_000_000)
            v.layoutSubtreeIfNeeded()
            let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: rep)
            let data = rep.representation(using: .png, properties: [:])!
            try data.write(to: home.appendingPathComponent(id + ".png"))
            print(id, data.count)
        }
        w.orderOut(nil)
    }
}
