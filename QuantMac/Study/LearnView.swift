import SwiftUI

struct StudyChrome: View {
    @Environment(AppModel.self) private var app
    @Bindable var store: Study
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: app.selection.symbol).foregroundStyle(Theme.accent)
                Text(app.selection.title).font(.headline)
                Divider().frame(height: 14)
                Text("已通过 \(store.data.completed.count) / \(store.lessons.count) 章").foregroundStyle(
                    Theme.muted)
                ProgressView(value: Double(store.data.completed.count), total: 8).tint(Theme.accent).frame(
                    width: 92)
                Spacer()
                if let back = store.routeBack, app.selection == .learn {
                    Button("返回" + back.title) {
                        app.selection = back
                        store.routeBack = nil
                    }
                }
                if app.selection == .learn {
                    TextField("查讲义或术语", text: $store.query).textFieldStyle(.roundedBorder).frame(width: 200)
                } else if app.selection == .notes {
                    Button("新建笔记", systemImage: "square.and.pencil") {
                        store.add(StudyNote(title: "", body: ""))
                    }
                    Button("从当前实验创建") { store.capture(app.lab) }.disabled(app.lab.experiment == nil)
                    Button("备份笔记与进度") { store.backup() }
                } else {
                    Button("选择笔记") { app.selection = .notes }
                }
            }.padding(.horizontal, 20).padding(.vertical, 12).background(Theme.sidebar)
            Divider()
            Group {
                switch app.selection {
                case .learn: LearnView(store: store)
                case .notes: NotebookView(store: store)
                default: NotionView(store: store, desk: app.notion)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Image(systemName: store.error == nil ? "internaldrive" : "exclamationmark.triangle")
                Text(store.error ?? store.status).lineLimit(2).textSelection(.enabled)
                Spacer()
                Text("选中 \(store.basket.count) 条").monospacedDigit()
            }.font(.caption).foregroundStyle(store.error == nil ? Theme.muted : Theme.gold)
                .padding(.horizontal, 20).padding(.vertical, 8).background(Theme.sidebar)
        }
    }
}

struct LearnView: View {
    @Environment(AppModel.self) private var app
    @Bindable var store: Study
    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(store.lessons) { s in
                        let done = store.data.completed.contains(s.id)
                        let active = store.data.current == s.id
                        Button {
                            store.visit(s.id)
                        } label: {
                            HStack(spacing: 9) {
                                if done {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                                        .frame(width: 21)
                                } else {
                                    Text(String(format: "%02d", s.n)).monospacedDigit().foregroundStyle(
                                        active ? Theme.accent : Theme.muted
                                    ).frame(width: 21)
                                }
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(s.title).fontWeight(.medium)
                                    let count = store.data.read[s.id]?.count ?? 0
                                    Text(
                                        "\(count) / \(s.sections.count) 节    "
                                            + (store.data.scores[s.id].map { "测验 \($0)/4" } ?? "未测验")
                                    )
                                    .font(.caption).foregroundStyle(Theme.muted)
                                }
                                Spacer(minLength: 0)
                            }.padding(.vertical, 10).padding(.horizontal, 9).frame(
                                maxWidth: .infinity, alignment: .leading
                            )
                            .background(
                                active ? Theme.accent.opacity(0.12) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(active ? Theme.accent : Theme.text)
                    }
                    Divider().padding(.vertical, 8)
                    Button("查看研究笔记", systemImage: "book.closed") { app.selection = .notes }.buttonStyle(.link)
                        .tint(Theme.accent)
                }.padding(12)
            }.frame(width: 194).background(Theme.sidebar.opacity(0.5))
            Divider()
            if !store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                search
            } else if let s = store.active {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Text(s.title).font(.system(size: 23, weight: .semibold))
                        Spacer()
                        Button("去" + s.route.title, systemImage: "arrow.up.right") {
                            app.goToExperiment(s)
                        }
                        Button("记一笔", systemImage: "pencil") {
                            store.add(
                                StudyNote(
                                    title: s.title + " · " + s.exercise, body: "## 我的理解\n\n\n## 还想验证\n\n",
                                    lesson: s.id))
                            app.selection = .notes
                        }
                    }.padding(.top, 17)
                    Picker("章节内容", selection: $store.part) {
                        ForEach(LessonPart.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().pickerStyle(.segmented)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 15) {
                            switch store.part {
                            case .read: article(s)
                            case .terms: glossary(s)
                            case .test: quiz(s)
                            case .practice: ExerciseView(lesson: s, lab: app.lab, store: store)
                            case .links: references(s)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6).padding(
                            .bottom, 25)
                    }.id(s.id + store.part.rawValue + String(store.data.positions[s.id] ?? 0))
                }.padding(.horizontal, 21)
            } else {
                ContentUnavailableView(
                    "无法载入课程", systemImage: "book.closed", description: Text(store.error ?? "请检查应用资源。"))
            }
        }
    }
    private func excerpt(_ s: Lesson, _ title: String, _ text: String) {
        store.add(StudyNote(title: title, body: text, lesson: s.id, origin: "QuantMac 课程 · \(s.n) \(s.title)"))
        app.selection = .notes
    }
    @ViewBuilder private func article(_ s: Lesson) -> some View {
        let i = min(max(store.data.positions[s.id] ?? 0, 0), s.sections.count - 1)
        let p = s.sections[i]
        HStack {
            ForEach(s.sections.indices, id: \.self) { j in
                Button {
                    store.visit(s.id, section: j)
                } label: {
                    let read = store.data.read[s.id]?.contains(j) == true
                    HStack(spacing: 3) {
                        Text(String(j + 1)).monospacedDigit()
                        if read { Image(systemName: "checkmark").font(.caption2) }
                    }.frame(width: 34, height: 24).background(
                        i == j ? Theme.accent.opacity(0.16) : Theme.card, in: RoundedRectangle(cornerRadius: 5)
                    )
                    .foregroundStyle(i == j ? Theme.accent : Theme.text)
                }.buttonStyle(.plain).accessibilityLabel(pickTitle(s, j)).help(pickTitle(s, j))
            }
            Spacer()
            Menu("本章目录") {
                ForEach(s.sections.indices, id: \.self) { j in
                    Button(pickTitle(s, j)) { store.visit(s.id, section: j) }
                }
            }.fixedSize()
        }
        if s.id == "market" || s.id == "live" || s.id == "data" {
            Label("本章含 A 股制度示例，按旧版课程保留。美股模拟采用独立规则，交易制度请查最新原文。", systemImage: "info.circle")
                .foregroundStyle(Theme.gold).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        Text(p.heading).font(.system(size: 21, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
        ForEach(p.body.indices, id: \.self) { j in paragraph(p.body[j]) }
        if !p.bullets.isEmpty { bullets(p.bullets) }
        if let f = p.formula {
            Text(f).font(.system(size: 14, design: .monospaced)).foregroundStyle(Theme.accent).textSelection(
                .enabled
            ).padding(14).frame(maxWidth: .infinity, alignment: .leading).quantCard()
        }
        if let e = p.example {
            Text(e).lineSpacing(5).textSelection(.enabled).padding(.leading, 13).overlay(alignment: .leading) {
                Rectangle().fill(Theme.gold).frame(width: 2)
            }
        }
        HStack {
            Button("摘录本节") { excerpt(s, p.heading, p.text) }
            Button("学习目标与误区") { store.part = .links }
            Spacer()
            Button(i + 1 == s.sections.count ? "已读，去实验" : "已读，下一节") { store.mark(s, index: i, forward: true) }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
        }.padding(.top, 7)
        Divider()
        Text("本章练习").font(.callout).foregroundStyle(Theme.muted)
        Button(s.exercise) { store.part = .practice }.buttonStyle(.link).tint(Theme.accent)
    }
    private func pickTitle(_ s: Lesson, _ i: Int) -> String { String(i + 1) + "  " + s.sections[i].heading }
    private func paragraph(_ content: String) -> some View {
        Text(verbatim: content).font(.system(size: 15)).foregroundStyle(Theme.text).lineSpacing(6)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }
    private func bullets(_ list: [String]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(list.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("•").foregroundStyle(Theme.accent)
                    paragraph(list[i])
                }
            }
        }
    }
    @ViewBuilder private func glossary(_ s: Lesson) -> some View {
        Text("本章 \(s.terms.count) 个术语。顶部搜索可跨章节查找。").foregroundStyle(Theme.muted)
        ForEach(s.terms.indices, id: \.self) { j in
            let term = s.terms[j]
            HStack {
                Text(term.term).font(.title3.bold())
                Spacer()
                Button("摘录") { excerpt(s, term.term, term.def) }
            }
            paragraph(term.def)
            Divider()
        }
    }
    private func matches(_ s: Lesson) -> [Int] {
        s.sections.indices.filter {
            (s.sections[$0].heading + s.sections[$0].text).localizedCaseInsensitiveContains(store.query)
        }
    }
    private func terms(_ s: Lesson) -> [Lesson.Term] {
        s.terms.filter { ($0.term + $0.def).localizedCaseInsensitiveContains(store.query) }
    }
    private var search: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("全部讲义与术语").font(.title2.bold())
                    Spacer()
                    Button("清空搜索") { store.query = "" }
                }
                let results = store.lessons.filter {
                    !matches($0).isEmpty || !terms($0).isEmpty
                        || $0.title.localizedCaseInsensitiveContains(store.query)
                }
                if results.isEmpty { Text("没有匹配项，试试「回撤」或「滑点」。").foregroundStyle(Theme.muted) }
                ForEach(results) { s in
                    Divider()
                    Button(s.title) { store.visit(s.id) }.buttonStyle(.link).tint(Theme.accent).font(.headline)
                    ForEach(terms(s), id: \.term) { term in
                        Text(term.term + "    " + term.def).textSelection(.enabled)
                    }
                    ForEach(matches(s), id: \.self) { i in
                        Button(pickTitle(s, i)) { store.visit(s.id, section: i) }.buttonStyle(.plain)
                            .multilineTextAlignment(.leading)
                    }
                }
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    @ViewBuilder private func quiz(_ s: Lesson) -> some View {
        let graded = store.graded.contains(s.id)
        let choices = store.answers[s.id] ?? [:]
        if graded, let score = s.score(choices) {
            HStack {
                Text("本次 \(score)/4  ·  " + (score >= 3 ? "已通过" : "再试一次，答对三题即可通过")).font(.headline)
                    .foregroundStyle(score >= 3 ? Theme.accent : Theme.gold)
                Spacer()
                Button("重做") {
                    store.graded.remove(s.id)
                    store.answers[s.id] = [:]
                }
            }
        } else {
            Text("四选一，共 4 题。答对三题通过，重做保留最高分。").foregroundStyle(Theme.muted)
        }
        ForEach(s.quiz.indices, id: \.self) { i in
            let q = s.quiz[i]
            Text("\(i+1).  " + q.q).font(.headline)
            ForEach(q.options.indices, id: \.self) { j in
                let selected = choices[i] == j
                Button {
                    if !graded { store.answers[s.id, default: [:]][i] = j }
                } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Image(
                            systemName: graded && j == q.answer
                                ? "checkmark.circle.fill" : (selected ? "largecircle.fill.circle" : "circle"))
                        Text(q.options[j]).multilineTextAlignment(.leading)
                    }.foregroundStyle(
                        graded && j == q.answer ? Theme.accent : (selected ? Theme.gold : Theme.text)
                    )
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if graded { Text(q.explain).foregroundStyle(Theme.muted).lineSpacing(4).textSelection(.enabled) }
            Divider()
        }
        if !graded {
            Button("提交答案  \(choices.count)/4") { store.grade(s) }.disabled(s.score(choices) == nil).buttonStyle(
                .borderedProminent)
        } else if let score = s.score(choices) {
            Text("本次成绩 \(score)/4，最高成绩 \(store.data.scores[s.id] ?? 0)/4。").font(.headline)
            if s.n < store.lessons.count { Button("进入下一章") { store.visit(store.lessons[s.n].id) } }
        }
    }
    @ViewBuilder private func resources(_ items: [Lesson.Source]) -> some View {
        ForEach(items.indices, id: \.self) { i in
            let r = items[i]
            if let url = URL(string: r.url), url.scheme == "https" {
                Link("\(i+1).  " + r.name, destination: url).tint(inks[0])
            } else {
                Text(r.name)
            }
            if let note = r.note { Text(note).foregroundStyle(Theme.muted) }
        }
    }
    @ViewBuilder private func references(_ s: Lesson) -> some View {
        Text("学习目标").font(.headline)
        bullets(s.goals)
        Text("常见误区").font(.headline)
        bullets(s.pitfalls)
        Divider()
        HStack {
            Text(s.code.title).font(.headline)
            Spacer()
            Button("复制代码") { copyStudy(s.code.src) }
        }
        Text("示例只供阅读。应用不会执行笔记或示例中的程序。").foregroundStyle(Theme.muted)
        ScrollView(.horizontal) {
            Text(verbatim: s.code.src).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                .padding(13)
        }.quantCard()
        if let p = s.practice { casework(p) }
        Text("延伸资料").font(.headline)
        resources(s.resources)
        Text("讲义来源").font(.headline)
        resources(s.sources)
    }
    @ViewBuilder private func casework(_ p: Lesson.Casework) -> some View {
        Divider()
        Text("研究中的常见问题").font(.headline)
        paragraph(p.intro)
        ForEach(p.pitfalls, id: \.title) { item in
            DisclosureGroup(item.title) {
                bullets([item.symptom, item.why, item.check])
                citations(item.src, p)
            }
        }
        ForEach(p.failures, id: \.title) { item in
            DisclosureGroup(item.title) {
                paragraph(item.body)
                citations(item.src, p)
            }
        }
        Text("自己讲一遍").font(.headline)
        ForEach(p.interview, id: \.q) { item in
            DisclosureGroup(item.level + "   " + item.q) {
                bullets(item.points)
                paragraph(item.followup)
                citations(item.src, p)
            }
        }
    }
    private func citations(_ ids: [Int], _ p: Lesson.Casework) -> some View {
        resources(ids.compactMap { p.sources.indices.contains($0) ? p.sources[$0] : nil })
    }
}

@MainActor func copyStudy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
