import SwiftUI

private struct Outgoing: Identifiable {
    let id = UUID()
    let parent: NotionPage
    let title, body: String
}
struct NotionView: View {
    @Bindable var store: Study
    @Bindable var desk: NotionDesk
    @Environment(AppModel.self) private var app
    @ViewState private var importing = false
    @ViewState private var outgoing: Outgoing?
    @ViewState private var unlock = false
    @ViewState private var removeKey = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    SectionHeader(title: "Notion 笔记", subtitle: "在本机预览，确认后再传输。只读取指定页面，写入时新建子页。")
                    Spacer()
                    if desk.busy { ProgressView().controlSize(.small) }
                    Button("结束会话") {
                        desk.token = ""
                        desk.clearPreview()
                    }.disabled(desk.busy || desk.token.isEmpty)
                }
                connection
                if !desk.status.isEmpty {
                    Label(desk.status, systemImage: desk.problem ? "exclamationmark.triangle" : "info.circle")
                        .foregroundStyle(desk.problem ? Theme.gold : Theme.accent).textSelection(.enabled)
                }
                if let p = desk.page {
                    HStack {
                        Text("已核对").foregroundStyle(Theme.accent)
                        Text(p.title).fontWeight(.medium)
                        Text(String(p.id.suffix(8))).font(.caption.monospaced()).foregroundStyle(Theme.muted)
                        Spacer()
                        Link("在 Notion 打开", destination: p.url)
                    }
                }
                Picker("操作", selection: $importing) {
                    Text("导出笔记").tag(false)
                    Text("导入页面").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 242)
                if importing { inbox } else { outbox }
                Divider()
                Text("无需连接也能使用文件").font(.headline)
                Text("在「研究笔记」导入 Notion 导出的 Markdown，或下载所选笔记，再到 Notion 中导入文件。图片、附件和数据库关系请在原页面查看。")
                    .foregroundStyle(Theme.muted).lineSpacing(4)
                HStack {
                    Button("打开研究笔记") { app.selection = .notes }
                    Link(
                        "Notion 文件导入说明",
                        destination: URL(string: "https://www.notion.com/help/import-data-into-notion")!)
                }
            }.padding(22).frame(maxWidth: 970, alignment: .leading)
        }.frame(maxWidth: .infinity)
            .sheet(item: $outgoing) { draft in
                VStack(alignment: .leading, spacing: 14) {
                    Text("确认新建 Notion 子页").font(.title2.bold())
                    Text("父页面 · " + draft.parent.title)
                    Text(draft.parent.url.absoluteString).textSelection(.enabled).font(.caption.monospaced())
                    Text("能查看父页面的人也可能看到新内容。只发送下列标题和正文，标题层级之外按普通文本写入。").foregroundStyle(Theme.gold)
                    Text(draft.title).font(.headline)
                    ScrollView {
                        Text(verbatim: draft.body).textSelection(.enabled).frame(
                            maxWidth: .infinity, alignment: .leading)
                    }
                    HStack {
                        Spacer()
                        Button("取消") { outgoing = nil }.keyboardShortcut(.cancelAction)
                        Button("确认发送并新建") {
                            outgoing = nil
                            Task {
                                await desk.submit(
                                    store, parent: draft.parent, name: draft.title, body: draft.body,
                                    service: NotionService(token: desk.token))
                            }
                        }.disabled(desk.busy || desk.page != draft.parent || store.locked)
                    }
                }.frame(width: 540, height: 458).padding(22)
            }
    }
    private var connection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                SecureField("Notion 内部连接令牌，仅本次会话", text: $desk.token).textFieldStyle(.roundedBorder)
                Menu("钥匙串") {
                    Button("从本机钥匙串读取") {
                        desk.keyAction({ desk.token = try NotionKey.load() }, "已载入令牌，请核对页面。")
                    }
                    Button("保存或更新本机令牌") {
                        desk.keyAction({ try NotionKey.store(desk.token) }, "已保存到本机钥匙串。")
                    }.disabled(desk.token.isEmpty || desk.page == nil)
                    Button("移除本机令牌") { removeKey = true }
                }.fixedSize()
                    .confirmationDialog("仅移除 QuantMac 保存在本机钥匙串中的令牌？", isPresented: $removeKey) {
                        Button("移除本机令牌", role: .destructive) {
                            desk.keyAction(
                                {
                                    try NotionKey.remove()
                                    desk.token = ""
                                }, "已移除。撤销授权请前往 Notion。")
                        }
                    }
            }
            HStack {
                TextField("粘贴普通页面链接或 ID", text: $desk.link).textFieldStyle(.roundedBorder)
                Button("核对页面") { Task { await desk.verify(store) } }.disabled(
                    desk.token.isEmpty || desk.link.isEmpty)
            }
            DisclosureGroup("首次连接说明") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. 在 Notion 新建个人研究页，检查共享范围。在开发者门户建立内部连接，勾选读取内容和插入内容。")
                    Text("2. 在研究页的「•••」菜单中添加该连接。将令牌填入上方密码框，粘贴该页链接并点「核对页面」。")
                    Text("3. 应用只记住已核对的页面 ID。若需要下次继续使用，手动选择钥匙串保存。不要把令牌放进笔记、聊天或代码。")
                    HStack {
                        Link(
                            "Notion 开发者门户",
                            destination: URL(string: "https://app.notion.com/developers/connections")!)
                        Link(
                            "权限说明",
                            destination: URL(
                                string: "https://developers.notion.com/guides/authorization/overview")!)
                    }
                }.padding(.top, 7)
            }.foregroundStyle(Theme.muted)
        }.padding(16).quantCard().disabled(desk.busy)
    }
    @ViewBuilder private var inbox: some View {
        HStack {
            Text("当前页面的 Markdown 文本").font(.headline)
            Spacer()
            Button("读取并预览") { Task { await desk.preview() } }.disabled(desk.page == nil || desk.busy)
        }
        if let note = desk.incoming {
            Text(verbatim: note.body).textSelection(.enabled).lineSpacing(4).frame(
                maxWidth: .infinity, alignment: .leading
            ).padding(14).quantCard()
            Button("保存本机副本") {
                store.add(note)
                app.selection = .notes
            }.disabled(store.locked)
        } else {
            Text("读取前请核对标题。已导入的同一版本不会覆盖本机编辑。").foregroundStyle(Theme.muted)
        }
    }
    @ViewBuilder private var outbox: some View {
        if store.basket.isEmpty {
            Text("先在「研究笔记」勾选要导出的内容。").foregroundStyle(Theme.muted)
            Button("去选笔记") { app.selection = .notes }
        } else {
            let body = store.bundled
            TextField("新子页标题", text: $desk.title).textFieldStyle(.roundedBorder)
            HStack {
                Text("预览 \(store.selected.count) 条笔记 · \(body.count) 字符").foregroundStyle(Theme.muted)
                Spacer()
                Button("复制 Markdown") { copyStudy(body) }
                Button("存为文件") { store.save(body, name: "QuantMac-notes.md") }
                Button("核对并导出…") {
                    guard let parent = desk.page else { return }
                    do {
                        _ = try NotionService.payload(parent: parent, title: desk.title, body: body)
                        outgoing = Outgoing(parent: parent, title: desk.title, body: body)
                    } catch {
                        desk.status = error.localizedDescription
                        desk.problem = true
                    }
                }.disabled(desk.page == nil || desk.busy || store.locked || desk.title.isEmpty)
            }
            if let parent = desk.page {
                let key = NotionDesk.key(parent, desk.title, body)
                if store.data.receipts[key] == "pending" {
                    Button("已人工核对父页面，解除重复保护…") { unlock = true }.disabled(desk.busy)
                        .confirmationDialog("仅在确认页面未创建时解除保护。重试可能生成重复副本。", isPresented: $unlock) {
                            Button("已核对，允许手动重试") {
                                store.edit { $0.receipts.removeValue(forKey: key) }
                                desk.status = "可以重新预览，尚未发送。"
                                desk.problem = false
                            }
                        }
                }
            }
            if let made = desk.receipt { Link("打开已导出的子页 · " + made.title, destination: made.url) }
            Text(verbatim: body).textSelection(.enabled).lineSpacing(4).frame(
                maxWidth: .infinity, alignment: .leading
            ).padding(15).quantCard()
        }
    }
}
