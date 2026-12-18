import AppKit

private struct TraceRig {
    let pb = NSPasteboard(name: NSPasteboard.Name("mneme-trace-\(UUID().uuidString)"))
    let defaults = UserDefaults(suiteName: "mneme-trace-\(UUID().uuidString)")!
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("mneme-trace-\(UUID().uuidString).jsonl")
    let formatter: PasteFormatter

    init() {
        Pref.register(defaults)
        formatter = PasteFormatter(pasteboard: pb, defaults: defaults, logURL: log)
    }

    func copy(_ reps: [Representation], from source: String, item: String) {
        pb.clearContents()
        let it = NSPasteboardItem()
        for r in reps { it.setData(r.data, forType: NSPasteboard.PasteboardType(r.type)) }
        pb.writeObjects([it])
        formatter.copied(reps, source: SourceApp(bundleID: source, name: source), changeCount: pb.changeCount, item: item)
        formatter.settle()
    }

    func press(into bundle: String) {
        formatter.setFront(bundle: bundle, name: bundle, pid: 0)
        formatter.commandV()
        formatter.settle()
    }

    var entries: [PasteLogEntry] {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").compactMap { try? d.decode(PasteLogEntry.self, from: Data($0.utf8)) }
    }
}

private func text(_ s: String, html: String? = nil) -> [Representation] {
    (html.map { [Representation(type: PasteType.html, data: Data($0.utf8))] } ?? []) + [Representation(type: PasteType.plain, data: Data(s.utf8))]
}

private func line(_ time: Date, item: String) -> String {
    let e = PasteLogEntry(time: time, place: PastePlace(sourceBundle: "a", targetBundle: "b"), version: .plain, reason: "rule", via: "cmd-v",
                          markdown: false, item: item, output: [PasteType.plain: "x"])
    let enc = JSONEncoder()
    enc.dateEncodingStrategy = .iso8601
    return String(data: try! enc.encode(e), encoding: .utf8)!
}

private func copyItem(hash: String) -> Item {
    let at = Date(timeIntervalSince1970: 1_800_000_000)
    return Item(id: UUID(), kind: .richText, title: nil, text: "Plan", preview: "Plan", hash: hash, byteSize: 4, charCount: 4,
                source: SourceApp(bundleID: "com.microsoft.VSCode", name: "Code"), fileURLs: [], linkTitle: nil, linkImage: nil, ocrText: nil,
                thumb: nil, width: nil, height: nil, createdAt: at, updatedAt: at, lastUsedAt: at, inHistory: true, deletedAt: nil)
}

let pasteTraceTests: [TestCase] = [
    test("should keep text forms as text, cut long ones with their full size, and give other forms by size") {
        let long = String(repeating: "a", count: 40)
        let forms = readableForms([Representation(type: PasteType.plain, data: Data("hi".utf8)),
                                   Representation(type: PasteType.html, data: Data(long.utf8)),
                                   Representation(type: PasteType.png, data: Data(count: 7))], cap: 10)
        expectEqual(forms[PasteType.plain], "hi")
        expectEqual(forms[PasteType.html], String(repeating: "a", count: 10) + "\n<cut: 40 bytes in all>")
        expectEqual(forms[PasteType.png], "<7 bytes>")
    },
    test("should prune the log to recent pastes, the newest kept when there are too many, and drop unreadable lines") {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let old = line(now.addingTimeInterval(-15 * 86_400), item: "old")
        let recent = (0..<5).map { line(now.addingTimeInterval(Double($0)), item: "n\($0)") }
        let kept = prunedTrace(([old, "not json"] + recent).joined(separator: "\n"), now: now, keep: 3)
        expectEqual(kept.map(String.init), Array(recent.suffix(3)))
    },
    test("should find the last pastes of one copy, oldest first") {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let log = (0..<8).map { line(now.addingTimeInterval(Double($0)), item: $0 % 2 == 0 ? "mine" : "other") }.joined(separator: "\n")
        let found = tracedPastes(of: "mine", in: log, limit: 3)
        expectEqual(found.map(\.time), [2, 4, 6].map { now.addingTimeInterval(Double($0)) })
        expect(tracedPastes(of: "none", in: log).isEmpty)
    },
    test("should write a report as open, with the comment, the copy as copied and its pastes, named by its time") {
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        let paste = try! JSONDecoder.iso.decode(PasteLogEntry.self, from: Data(line(time, item: "h1").utf8))
        let report = PasteReport(time: time, comment: "indents stayed", mneme: "0.9", item: copyItem(hash: "h1"),
                                 reps: text("  one\n  two"), pastes: [paste])
        let json = String(data: try! report.json(), encoding: .utf8)!
        expect(json.contains("\"status\" : \"open\""), json)
        expect(json.contains("\"comment\" : \"indents stayed\""), json)
        expect(json.contains("\"public.utf8-plain-text\" : \"  one\\n  two\""), json)
        expect(json.contains("\"source\" : \"com.microsoft.VSCode\""), json)
        expectEqual(report.pastes.count, 1)
        expect(report.fileName.hasSuffix("-paste-report.json") && report.fileName.count == "2027-01-15-080000-paste-report.json".count, report.fileName)
    },
    test("should log which copy a ⌘V pasted and what it put on the clipboard") {
        let r = TraceRig()
        r.copy(text("Plan:\none", html: "<p>Plan:</p><ul><li>one</li></ul>"), from: "com.apple.Notes", item: "h-notes")
        r.press(into: "com.apple.Terminal")
        let e = r.entries.last
        expectEqual(e?.item, "h-notes")
        expectEqual(e?.version, .plain)
        expectEqual(e?.output?[PasteType.plain], "Plan:\n\none")
        expect(e?.output?[PasteType.html] == nil, "the terminal got no HTML")
    },
    test("should log a ⌘V of a copy with nothing to fix as pasted as copied, without repeating its text") {
        let r = TraceRig()
        r.copy(text("hello"), from: "com.apple.Notes", item: "h-plain")
        r.press(into: "com.apple.mail")
        let e = r.entries.last
        expectEqual(e?.reason, "as-copied")
        expectEqual(e?.item, "h-plain")
        expectEqual(e?.version, .original)
        expect(e?.output == nil)
    },
    test("should leave the text out of the log when a shortcut pastes a copy Mneme never saved, such as a password") {
        let r = TraceRig()
        r.pb.clearContents()
        r.pb.setString("hunter2", forType: .string)
        r.pb.setData(Data(), forType: NSPasteboard.PasteboardType(PasteType.concealed))
        expect(r.formatter.takeNow(.plain, targetBundle: "com.apple.mail", targetName: "Mail", pid: 0))
        r.press(into: "com.apple.Terminal")
        r.press(into: "com.apple.Notes")
        expectEqual(r.entries.first?.reason, "chosen", "the paste itself is still logged")
        expect(r.entries.allSatisfy { $0.item == nil && $0.output == nil }, "neither its hash nor its text")
        expect(!((try? String(contentsOf: r.log, encoding: .utf8)) ?? "").contains("hunter2"))
    },
    test("should drop pastes older than two weeks from the log at the first paste after launch") {
        let r = TraceRig()
        let old = line(Date().addingTimeInterval(-20 * 86_400), item: "old")
        try! Data((old + "\n").utf8).write(to: r.log)
        r.copy(text("Plan:\none", html: "<p>Plan:</p><ul><li>one</li></ul>"), from: "com.apple.Notes", item: "h-new")
        r.press(into: "com.apple.Terminal")
        expectEqual(r.entries.map(\.item), ["h-new"])
    },
    test("should save a report with the copy's pastes into the chosen folder") {
        let r = TraceRig()
        r.copy(text("Plan:\none", html: "<p>Plan:</p><ul><li>one</li></ul>"), from: "com.apple.Notes", item: "h-report")
        r.press(into: "com.apple.Terminal")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mneme-reports-\(UUID().uuidString)")
        let saved = Box<URL?>(nil)
        let done = DispatchSemaphore(value: 0)
        r.formatter.fileReport("came out wrong", item: copyItem(hash: "h-report"), reps: text("Plan:\none"), in: folder, mneme: "0.9") { url in
            saved.value = url
            done.signal()
        }
        while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        guard let url = saved.value, let data = try? Data(contentsOf: url) else { return expect(false, "no report written") }
        let report = try! JSONDecoder.iso.decode(PasteReport.self, from: data)
        expectEqual(report.comment, "came out wrong")
        expectEqual(report.pastes.map(\.item), ["h-report"])
        expectEqual(url.deletingLastPathComponent().standardizedFileURL, folder.standardizedFileURL)
    },
]

private final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ v: T) { value = v }
}

private extension JSONDecoder {
    static var iso: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
