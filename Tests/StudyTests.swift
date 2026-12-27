import Foundation

extension LabTests {
    @MainActor static func learning(_ path: URL) async throws {
        let dir = path.appendingPathComponent("study")
        let course = try Course.load()
        check(course.stages.count == 8, "eight course modules")
        check(course.stages.flatMap(\.sections).count == 51, "all sections")
        check(course.stages.flatMap(\.quiz).count == 32, "all questions")
        check(Set(course.stages.flatMap(\.terms).map(\.term)).count == 74, "unique terms")
        check(
            course.stages.flatMap(\.resources).count == 44 && course.stages.flatMap(\.sources).count == 49,
            "resources")
        let state = Study(folder: dir)
        let rows = fixture()
        for lesson in course.stages {
            state.visit(lesson.id, section: 0)
            state.mark(lesson, index: 0, forward: true)
            check(
                state.data.read[lesson.id] == [0] && state.data.positions[lesson.id] == 1,
                "reading progress " + lesson.id)
            var answers = [Int: Int]()
            check(lesson.score(answers) == nil, "incomplete quiz " + lesson.id)
            for i in 0...3 { answers[i] = (lesson.quiz[i].answer + (i < 2 ? 0 : 1)) % 4 }
            state.answers[lesson.id] = answers
            state.grade(lesson)
            check(!state.data.completed.contains(lesson.id), "two answers do not pass " + lesson.id)
            answers[2] = lesson.quiz[2].answer
            state.answers[lesson.id] = answers
            state.grade(lesson)
            check(
                state.data.completed.contains(lesson.id) && state.data.scores[lesson.id] == 3,
                "pass " + lesson.id)
            let knob = Drill.setup(lesson.id)
            for x in [knob.range.lowerBound, knob.initial, knob.range.upperBound] {
                let answer = Drill.evaluate(lesson.id, x, rows, .full, 200)
                check(!answer.a.isEmpty && (answer.a + answer.b).allSatisfy(\.isFinite), "drill " + lesson.id)
            }
        }
        let reload = Study(folder: dir)
        check(reload.data.completed.count == 8 && reload.data.scores.count == 8, "persisted quizzes")
        check(Drill.kelly(10).a.last! > Drill.kelly(30).a.last!, "risk sizing")
        let raw = Data(
            """
            {"kb.progress.v1":{"done":{"risk":1234567890},"quiz":{"risk":4,"live":1}},
            "kb.notes.v1":[{"id":"1","title":"page","blocks":[{"rich":[{"text":"line"}],"children":[{"rich":[{"text":"nested"}]}]}]}],
            "kb.basket.v1":[{"title":"study","snippet":"excerpt"}],
            "kb.lab.code.v1":{"factor":"neverExecute()"},"kb.lab.draft.v1":{"factor":{"obs":"draft"}}}
            """.utf8)
        let input = try StudyImport.decode(raw, filename: "browser.json")
        reload.merge(input)
        reload.merge(input)
        check(
            reload.data.notes.count == 4 && reload.data.scores["risk"] == 4 && reload.data.scores["live"] == 3,
            "merge progress never downgrades")
        check(
            reload.data.notes[0].body == "line\nnested"
                && reload.data.notes.contains(where: { $0.body == "neverExecute()" }),
            "old page blocks and code")
        rejects("reject unknown login fields") {
            _ = try StudyImport.decode(Data("{\"kb.session\":\"private\"}".utf8), filename: "invalid.json")
        }
        let md = try StudyImport.decode(Data("# Note\n\nKeep this.".utf8), filename: "lesson.md")
        reload.merge(md)
        reload.merge(md)
        check(reload.data.notes.count == 5 && reload.currentNote?.title == "Note", "markdown dedup")
        let item = reload.data.notes[0]
        reload.update(item.id) { $0.body = "my edit" }
        reload.merge(md)
        check(reload.data.notes[0].body == "my edit", "reimport preserves edits")
        reload.basket = [item.id]
        check(
            reload.bundled.contains("my edit") && !reload.bundled.contains("neverExecute"), "explicit selection"
        )
        reload.archive(item)
        check(reload.basket.isEmpty && reload.data.notes[0].archived, "archive is reversible")
        let backup = try StudyImport.decode(try JSONEncoder().encode(reload.data), filename: "restore.json")
        let fresh = Study(folder: path.appendingPathComponent("restored"))
        fresh.merge(backup)
        fresh.merge(backup)
        check(fresh.data.notes.count == 5 && fresh.data.completed.count == 8, "backup restores everything once")
        let bad = Data("corrupted".utf8)
        try bad.write(to: fresh.file)
        let protected = Study(folder: fresh.folder)
        protected.add(StudyNote(title: "bad", body: "test"))
        let original = try Data(contentsOf: fresh.file)
        check(protected.locked && original == bad, "protect unreadable study data")
        let matrix = try WeeklySample.bundled.get()
        check(matrix.rows.count == 262 && matrix.rows[0].count == 470, "weekly price panel")
        let stats = try matrix.run(.init())
        check(
            stats.periods == 58 && stats.first == "2013-08-16" && stats.last == "2018-01-26",
            "weekly decision lag")
        check(
            abs(stats.mean - 0.021016950420843276) < 1e-10 && abs(stats.drawdown + 0.06356435710067576) < 1e-10,
            "independent IC and drawdown")
        let targets = [
            0.08314768114535731, 0.08807020518790964, 0.1354600328996447, 0.11850796191991164,
            0.1541858293488534,
        ]
        check(
            zip(stats.groups, targets).allSatisfy { abs($0 - $1) < 1e-10 },
            "portfolio rank buckets vs independent calculation")
        check(
            WeeklySample.ic([1, 1, 1], [1, 2, 3]) == nil && WeeklySample.ranks([5, 4, 4]) == [2, 0.5, 0.5],
            "ties and flat signals")
        rejects("skip window conflict") { _ = try matrix.run(.init(weeks: 4, skip: 4)) }
        let short = try matrix.run(.init(weeks: 4, skip: 0, holding: 1, groups: 10, cost: 0))
        check(
            short.first == matrix.dates[5] && short.groups.count == 10, "no same-close trade when skip is zero")

        let fmt = ISO8601DateFormatter()
        check(
            LabModel.lastComplete(fmt.date(from: "2026-12-28T23:29:00Z")!) == "2026-12-24",
            "Christmas, weekend and unfinished day")
        check(
            LabModel.lastComplete(fmt.date(from: "2026-12-28T23:30:00Z")!) == "2026-12-28",
            "New York close winter")
        check(
            LabModel.lastComplete(fmt.date(from: "2026-07-06T22:30:00Z")!) == "2026-07-06",
            "New York close summer")
        let lab = LabModel(root: path.appendingPathComponent("isolated"))
        await lab.load()
        let now = fmt.date(from: "2026-12-28T23:30:00Z")!
        check(!lab.shouldRefresh(now), "no unattended update by default")
        lab.scheduled = true
        check(lab.shouldRefresh(now), "opt-in with missed bar")
        lab.lastAttempt = now
        check(
            !lab.shouldRefresh(now.addingTimeInterval(100)) && lab.shouldRefresh(now.addingTimeInterval(1800)),
            "throttle failed updates")
        lab.paperError = "blocked"
        check(!lab.shouldRefresh(now.addingTimeInterval(4000)), "invalid ledger halts automatic polling")
        lab.accept(all(rows))
        let ledger = try Data(contentsOf: lab.ledger)
        state.capture(lab)
        let record = state.currentNote!.record!
        lab.width = 20
        lab.symbol = "GLD"
        try record.restore(lab)
        let after = try Data(contentsOf: lab.ledger)
        check(
            record.fingerprint == LabRecord.digest(rows) && lab.width == 200 && lab.symbol == "SPY"
                && ledger == after, "recreate study without disturbing paper")
        try await notion(path)
    }

    @MainActor static func notion(_ home: URL) async throws {
        let source = "daadad00-aa0a-4a00-8000-000000000012"
        let dest = "daadad00-aa0a-4a00-8000-000000000013"
        let slug = "https://www.notion.so/QuantMac-" + source.replacingOccurrences(of: "-", with: "") + "?pvs=4"
        check(try NotionService.pageID(slug) == source, "Notion slug and query")
        rejects("untrusted link") { _ = try NotionService.pageID("https://notion.so.invalid/" + source) }
        rejects("invalid page") { _ = try NotionService.pageID("https://notion.so/") }
        let t = String(repeating: "中🪴", count: 2000)
        let pieces = try NotionService.blocks(t)
        let content = pieces.compactMap {
            ($0["paragraph"] as? [String: Any])?["rich_text"] as? [[String: Any]]
        }
        .compactMap { ($0.first?["text"] as? [String: String])?["content"] }
        check(
            content.joined() == t && content.allSatisfy { $0.utf16.count <= 1750 }, "lossless Unicode batching")
        rejects("block cap") {
            _ = try NotionService.blocks(Array(repeating: "a", count: 101).joined(separator: "\n\n"))
        }
        var sent = [URLRequest]()
        let secret = "test-only"
        let client = NotionService(token: secret) { req in
            sent.append(req)
            let body: [String: Any]
            if req.httpMethod == "POST" {
                body = ["object": "page", "id": dest]
            } else if req.url!.path.hasSuffix("markdown") {
                body = ["markdown": "Example", "truncated": false, "unknown_block_ids": []]
            } else {
                body = [
                    "id": source, "object": "page",
                    "properties": ["title": ["type": "title", "title": [["plain_text": "Private"]]]],
                ]
            }
            return (200, try JSONSerialization.data(withJSONObject: body))
        }
        let page = try await client.inspect(slug)
        let n = try await client.read(page)
        check(n.body == "Example" && page.title == "Private", "Notion preview")
        let store = Study(folder: home.appendingPathComponent("notion"))
        let desk = NotionDesk()
        desk.page = page
        await desk.submit(store, parent: page, name: "test", body: n.markdown, service: client)
        check(desk.receipt?.id == dest && sent.count == 3, "child created on explicit send")
        check(
            sent.allSatisfy {
                $0.url?.host == "api.notion.com" && $0.url?.scheme == "https"
                    && $0.value(forHTTPHeaderField: "Notion-Version") == "2026-12-01"
            }, "fixed origin and version")
        let body = try JSONSerialization.jsonObject(with: sent[2].httpBody!) as! [String: Any]
        check(
            (body["parent"] as? [String: String])?["page_id"] == source && body["children"] != nil
                && sent[2].url?.path == "/v1/pages", "new child of verified page")
        let second = Study(folder: store.folder)
        await desk.submit(second, parent: page, name: "test", body: n.markdown, service: client)
        check(sent.count == 3 && desk.receipt?.id == dest, "no duplicate after restart")
        let disk = try String(contentsOf: store.file, encoding: .utf8)
        check(!disk.contains(secret) && !disk.contains("Example"), "token and draft not persisted")
        var attempts = 0
        let bad = NotionService(token: secret) { _ in
            attempts += 1
            throw URLError(.timedOut)
        }
        for _ in 0...1 {
            await desk.submit(second, parent: page, name: "timeout", body: n.markdown, service: bad)
        }
        check(attempts == 1 && desk.problem, "uncertain write stays blocked")
        let truncated = NotionService(token: secret) { _ in
            (200, Data("{\"truncated\":true,\"markdown\":\"partial\"}".utf8))
        }
        do {
            _ = try await truncated.read(page)
            fatalError("partial import")
        } catch { checks += 1 }
        for code in [302, 401, 403, 404, 429, 500] {
            let errorClient = NotionService(token: secret) { _ in (code, Data("private".utf8)) }
            do {
                _ = try await errorClient.inspect(slug)
                fatalError("unexpected status")
            } catch { check(!error.localizedDescription.contains("private"), "no remote error echo") }
        }
    }
}
