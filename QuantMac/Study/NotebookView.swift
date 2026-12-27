import SwiftUI
import UniformTypeIdentifiers

struct NotebookView: View {
    @Environment(AppModel.self) private var app
    @Bindable var store: Study
    @ViewState private var search = ""
    @ViewState private var pending: StudyImport?
    var visible: [StudyNote] {
        store.data.notes.filter { note in
            note.archived == store.showArchived
                && (search.isEmpty || (note.title + "\n" + note.body).localizedCaseInsensitiveContains(search))
        }
    }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 11) {
                TextField("搜索笔记", text: $search).textFieldStyle(.roundedBorder)
                Picker("分类", selection: $store.showArchived) {
                    Text("我的笔记").tag(false)
                    Text("已归档").tag(true)
                }.labelsHidden().pickerStyle(.segmented)
                    .onChange(of: store.showArchived) { _, _ in store.noteID = visible.first?.id }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(visible) { note in row(note) }
                        if visible.isEmpty { Text("没有匹配的笔记").foregroundStyle(Theme.muted).padding(.top, 14) }
                    }
                }
                Divider()
                Button("导入 Markdown 或旧站备份", systemImage: "square.and.arrow.down") { pick() }
                    .buttonStyle(.plain)
                Button("在访达中打开笔记目录") {
                    do {
                        try FileManager.default.createDirectory(
                            at: store.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(store.folder)
                    } catch { store.error = error.localizedDescription }
                }.buttonStyle(.link)
            }.padding(14).frame(width: 244).background(Theme.sidebar.opacity(0.4))
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                if let note = store.currentNote {
                    editor(note).id(note.id)
                } else {
                    ContentUnavailableView {
                        Label("记录第一次实验", systemImage: "book.pages")
                    } description: {
                        Text("从课程摘录、导入 Notion 文件，或把当前回测的参数和结果一起存下来。")
                    } actions: {
                        HStack {
                            Button("写一条笔记") { store.add(StudyNote(title: "", body: "")) }
                            Button("导入文件") { pick() }
                        }
                    }.frame(maxHeight: .infinity)
                }
                Divider()
                HStack {
                    Text("导出篮 \(store.basket.count)").fontWeight(.medium)
                    Button("清空选择") { store.basket.removeAll() }.disabled(store.basket.isEmpty)
                    Spacer()
                    Button("导出所选 .md") { store.save(store.bundled, name: "QuantMac-notes.md") }.disabled(
                        store.basket.isEmpty)
                    Button("预览 Notion 导出") { startNotion() }.disabled(store.basket.isEmpty)
                }
            }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(item: $pending) { input in
            VStack(alignment: .leading, spacing: 14) {
                Text("确认导入到本机").font(.title2.bold())
                Text(input.label).foregroundStyle(Theme.muted)
                Text("\(input.notes.count) 条笔记或收藏  ·  \(input.passed.count) 章已通过  ·  \(input.scores.count) 项成绩")
                Text("相同来源和内容只保留一份，内容改变则保留为新副本。不会执行代码或上传资料。")
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(input.warnings.indices, id: \.self) { i in
                            Text(input.warnings[i]).foregroundStyle(Theme.gold)
                        }
                        ForEach(input.notes) { n in
                            Text(n.title).font(.headline)
                            Text(verbatim: String(n.body.prefix(260))).foregroundStyle(Theme.muted)
                            Divider()
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Spacer()
                    Button("取消") { pending = nil }.keyboardShortcut(.cancelAction)
                    Button("合并到本机") {
                        store.merge(input)
                        pending = nil
                    }.disabled(store.locked)
                }
            }.padding(22).frame(width: 565, height: 435)
        }
    }
    private func row(_ n: StudyNote) -> some View {
        HStack(spacing: 8) {
            if !n.archived {
                Toggle(
                    "加入导出篮",
                    isOn: Binding(
                        get: { store.basket.contains(n.id) },
                        set: { on in
                            if on { store.basket.insert(n.id) } else { store.basket.remove(n.id) }
                        })
                ).labelsHidden().toggleStyle(.checkbox).help("加入导出篮")
            }
            Button {
                store.select(n)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(n.title.isEmpty ? "未命名笔记" : n.title).fontWeight(.medium).lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 5) {
                        Image(systemName: n.record != nil ? "chart.xyaxis.line" : "doc.text")
                        Text(n.updated.formatted(date: .abbreviated, time: .shortened)).lineLimit(1)
                    }.font(.caption).foregroundStyle(Theme.muted)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(9).background(
            store.noteID == n.id ? Theme.accent.opacity(0.13) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8))
    }
    private func binding(_ n: StudyNote, _ path: WritableKeyPath<StudyNote, String>) -> Binding<String> {
        Binding(
            get: { store.data.notes.first(where: { $0.id == n.id })?[keyPath: path] ?? "" },
            set: { value in
                store.update(n.id) { $0[keyPath: path] = value }
            })
    }
    @ViewBuilder private func editor(_ note: StudyNote) -> some View {
        TextField("笔记标题", text: binding(note, \.title)).font(.system(size: 21, weight: .semibold))
            .textFieldStyle(.plain).disabled(note.archived)
        HStack {
            if let s = store.lessons.first(where: { $0.id == note.lesson }) {
                Button(s.title) { app.learn(s.id) }.buttonStyle(.link)
            }
            Text(note.updated.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Theme.muted)
                .font(.caption)
            Spacer()
            Button("复制") { copyStudy(note.markdown) }
            Button("导出 .md") { store.save(note.markdown, name: "QuantMac-note.md") }
            Button(note.archived ? "恢复" : "归档") { store.archive(note) }
        }
        if let origin = note.origin {
            Text(verbatim: "来源 · " + origin).foregroundStyle(Theme.muted).font(.caption).lineLimit(2)
                .textSelection(.enabled)
        }
        if let record = note.record {
            HStack {
                Text(verbatim: record.summary).font(.system(size: 12)).monospacedDigit().lineSpacing(4)
                    .textSelection(.enabled)
                Spacer()
                Button("重做实验") {
                    do {
                        try record.restore(app.lab)
                        app.selection = .lab
                    } catch { store.error = error.localizedDescription }
                }
            }.padding(13).quantCard()
        }
        TextEditor(text: binding(note, \.body)).scrollContentBackground(.hidden).font(.system(size: 15))
            .lineSpacing(5).padding(12).quantCard().disabled(note.archived || store.locked)
        HStack {
            if !note.archived {
                Button(store.basket.contains(note.id) ? "移出导出篮" : "加入导出篮") {
                    if !store.basket.insert(note.id).inserted { store.basket.remove(note.id) }
                }
                Button("仅预览这条笔记") {
                    store.basket = [note.id]
                    startNotion()
                }
            }
            Spacer()
            Text("本机自动保存").font(.caption).foregroundStyle(Theme.muted)
        }
    }
    private func startNotion() {
        app.notion.title = store.selected.count == 1 ? store.selected[0].title : "QuantMac 研究笔记"
        app.selection = .notion
    }
    private func pick() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            .json, .plainText, UTType(filenameExtension: "md") ?? .text,
            UTType(filenameExtension: "markdown") ?? .text,
        ]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 16_000_000 else { throw Issue("请选择不超过 16 MB 的单个文件。") }
            pending = try StudyImport.decode(Data(contentsOf: url), filename: url.lastPathComponent)
        } catch { store.error = error.localizedDescription }
    }
}
