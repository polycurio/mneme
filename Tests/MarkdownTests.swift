import AppKit

/// The shape of a reply copied from VS Code's chat panel: theme colours, bold labels with Chromium's spacer spans,
/// a table, a numbered list with a nested list, inline code, a link and a code block.
private let chatReply = """
<meta charset='utf-8'><p style="white-space: pre-wrap; color: rgb(248, 248, 242); background-color: rgb(33, 34, 44);">Done.</p>\
<p style="white-space: pre-wrap; color: rgb(248, 248, 242);"><strong>What changed (run 51e6):</strong></p>\
<table style="color: rgb(248, 248, 242);"><thead><tr><th style="padding: 2px;">Request</th><th>Now</th></tr></thead>\
<tbody><tr><td>"Fill it"</td><td>checks 12,154 rows</td></tr><tr><td>a | b</td><td>(no card)</td></tr></tbody></table>\
<ol style="padding-inline-start: 2em;"><li><strong>Fixed:</strong><span> </span>the <code>mapping</code> finding.<ul><li>inner</li></ul></li>\
<li>See <a href="https://example.com/a">the doc</a> and <a href="https://example.com/b">https://example.com/b</a>.</li></ol>\
<pre><code>let a = 1\n  b *c*</code></pre>
"""

private let chatReplyMarkdown = """
Done.

**What changed (run 51e6):**

| Request | Now |
| --- | --- |
| "Fill it" | checks 12,154 rows |
| a \\| b | (no card) |

1. **Fixed:** the `mapping` finding.
   - inner
2. See [the doc](https://example.com/a) and https://example.com/b.

```
let a = 1
  b *c*
```
"""

private let editorCode = """
<meta charset="utf-8"><div style="color: #d4d4d4;background-color: #1e1e1e;font-family: Menlo, monospace;white-space: pre;"><div><span style="color: #569cd6;font-weight: bold;">if</span> (a &lt; b) {</div><div>    <span style="color: #dcdcaa;">run</span>();</div><div>}</div></div>
"""

private struct Board {
    let pb = NSPasteboard(name: NSPasteboard.Name("mneme-md-test-\(UUID().uuidString)"))
    let defaults = UserDefaults(suiteName: "mneme-md-\(UUID().uuidString)")!
    let formatter: PasteFormatter

    init() {
        Pref.register(defaults)
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("mneme-md-log-\(UUID().uuidString).jsonl")
        formatter = PasteFormatter(pasteboard: pb, defaults: defaults, logURL: log)
    }

    @discardableResult
    func copy(_ reps: [Representation], from source: String) -> Int {
        pb.clearContents()
        let item = NSPasteboardItem()
        for r in reps { item.setData(r.data, forType: NSPasteboard.PasteboardType(r.type)) }
        pb.writeObjects([item])
        formatter.copied(reps, source: SourceApp(bundleID: source, name: source), changeCount: pb.changeCount)
        formatter.settle()
        return pb.changeCount
    }

    func press(into bundle: String) {
        formatter.setFront(bundle: bundle, name: bundle, pid: 0)
        formatter.commandV()
    }

    func string(_ t: String) -> String? { pb.string(forType: NSPasteboard.PasteboardType(t)) }
}

private func copyOf(_ html: String, plain: String, extra: String? = nil) -> [Representation] {
    var reps = [Representation(type: PasteType.html, data: Data(html.utf8)), Representation(type: PasteType.plain, data: Data(plain.utf8))]
    if let extra { reps.append(Representation(type: extra, data: Data("{}".utf8))) }
    return reps
}

let markdownTests: [TestCase] = [
    test("should write a chat reply's bold, table, numbered and nested lists, code, links and code block as Markdown") {
        expectEqual(markdownText(fromHTML: chatReply), chatReplyMarkdown)
    },
    test("should return nil for a code editor's copy and for prose with nothing only Markdown carries") {
        expect(markdownText(fromHTML: editorCode) == nil, markdownText(fromHTML: editorCode) ?? "")
        expect(markdownText(fromHTML: "<p style=\"color:red\">Just a line.</p><p>Another.</p>") == nil)
    },
    test("should move spaces inside bold outside its markers and drop empty bold") {
        expectEqual(markdownText(fromHTML: "<p>a<strong> b </strong>c<strong> </strong>d</p>"), "a **b** c d")
    },
    test("should turn styled bold and italic into Markdown like cleaning does") {
        expectEqual(markdownText(fromHTML: "<p><span style=\"font-weight:700\">Bold</span> and <span style=\"font-style:italic\">it</span></p>"),
                    "**Bold** and *it*")
    },
    test("should write headings with hashes and leave unsafe links as their text") {
        expectEqual(markdownText(fromHTML: "<h2>Plan</h2><p><a href=\"javascript:x()\">run</a></p>"), "## Plan\n\nrun")
    },
    test("should keep a table row on one line when its cells hold paragraphs, in Markdown and in plain text") {
        let html = "<table><tr><td><p>one</p><p>two</p></td><td>three</td></tr></table>"
        expectEqual(markdownText(fromHTML: html), "| one two | three |\n| --- | --- |")
        expectEqual(plainText(fromHTML: html, bullets: .dashes), "one two\tthree")
    },
    test("should give a code editor or terminal Markdown, but the plain text shortcut no markers") {
        let v = pasteVersions(copyOf(chatReply, plain: "Done."), sourceBundle: "com.microsoft.VSCode")!
        let md = v.representations(.markdown, target: .code)
        expectEqual(md.map(\.type), [PasteType.plain])
        expectEqual(String(data: md[0].data, encoding: .utf8), chatReplyMarkdown)
        let plain = String(data: v.representations(.plain, target: .code)[0].data, encoding: .utf8)!
        expect(!plain.contains("**") && !plain.contains("| ---"), plain)
    },
    test("should paste a code editor's own copy as copied when Markdown would add nothing") {
        let reps = copyOf(editorCode, plain: "if (a < b) {\n    run();\n}", extra: "org.chromium.source-url")
        let v = pasteVersions(reps, sourceBundle: "com.microsoft.VSCode")!
        expectEqual(v.representations(.markdown, target: .code).map(\.type), reps.map(\.type))
    },
    test("should paste a chat panel copy back into VS Code as Markdown and leave an editor copy untouched there") {
        let b = Board()
        b.copy(copyOf(chatReply, plain: "Done."), from: "com.microsoft.VSCode")
        b.press(into: "com.microsoft.VSCode")
        expectEqual(b.string(PasteType.plain), chatReplyMarkdown)
        let count = b.copy(copyOf(editorCode, plain: "if (a < b) {\n    run();\n}", extra: "org.chromium.source-url"), from: "com.microsoft.VSCode")
        b.press(into: "com.microsoft.VSCode")
        expectEqual(b.pb.changeCount, count, "the editor's copy, private types included, is not rewritten")
    },
]

/// What VS Code's chat panel puts on the clipboard for a copied command shown as inline code.
private let copiedCommand = "<meta charset='utf-8'><span style=\"color: rgb(230, 219, 116); font-family: Menlo, monospace; background-color: rgb(40, 41, 54);\">open ~/work/noema/build/NoemaSpike.app</span>"

let terminalPasteTests: [TestCase] = [
    test("should not wrap a copied command in backticks, but keep inline code beside other text") {
        expect(markdownText(fromHTML: copiedCommand) == nil, markdownText(fromHTML: copiedCommand) ?? "")
        expectEqual(markdownText(fromHTML: "<p>Run <code>ls -la</code> now</p>"), "Run `ls -la` now")
    },
    test("should give a terminal text with no bullets, numbers, Markdown or indents, and code shifted left as a whole") {
        let html = "<p><strong>Steps</strong></p><ol><li>Build <code>app</code><ul><li>inner</li></ul></li><li>Run</li></ol><pre><code>    if a:\n        go()</code></pre>"
        expectEqual(plainText(fromHTML: cleanHTML(html), bullets: .bare), "Steps\n\nBuild app\ninner\nRun\n\nif a:\n    go()")
    },
    test("should take off the indent all lines share and keep the rest") {
        expectEqual(dedented("  open ~/x"), "open ~/x")
        expectEqual(dedented("    a\n      b\n\n    c"), "a\n  b\n\nc")
        expectEqual(dedented("a\n  b"), "a\n  b")
        expectEqual(dedented(""), "")
    },
    test("should prepare a flush version of indented plain text for terminals and leave other plain text alone") {
        let reps = [Representation(type: PasteType.plain, data: Data("  cd ~/x\n  make".utf8))]
        let v = pasteVersions(reps, sourceBundle: "com.apple.Terminal")!
        expectEqual(String(data: v.representations(.plain, target: .terminal)[0].data, encoding: .utf8), "cd ~/x\nmake")
        expectEqual(v.representations(.clean, target: .rich).map(\.type), [PasteType.plain], "other apps get it as copied")
        expect(pasteVersions([Representation(type: PasteType.plain, data: Data("cd ~/x".utf8))], sourceBundle: "com.apple.Terminal") == nil)
    },
    test("should treat terminal apps and a code editor's built-in terminal as terminals, and its editor as a code editor") {
        let none = PasteLearning()
        func v(_ p: PastePlace) -> PasteVersion { PasteRules.version(for: p, learned: none) }
        expectEqual(v(PastePlace(sourceBundle: "a", targetBundle: "com.apple.Terminal")), .plain)
        expectEqual(v(PastePlace(sourceBundle: "a", targetBundle: "com.mitchellh.ghostty")), .plain)
        expectEqual(v(PastePlace(sourceBundle: "a", targetBundle: "com.microsoft.VSCode")), .markdown)
        let term = PastePlace(sourceBundle: "com.microsoft.VSCode", targetBundle: "com.microsoft.VSCode", inTerminal: true)
        expectEqual(term.target, .terminal)
        expectEqual(v(term), .plain, "a copy from VS Code into its own terminal is not sent back as copied")
        expect(term.learningKey.hasSuffix("|terminal"), "the terminal learns apart from the editor")
        expectEqual(v(PastePlace(sourceBundle: "com.apple.Terminal", targetBundle: "com.apple.Terminal")), .plain)
    },
    test("should paste a copied command into a terminal without backticks and leave it as copied in the editor") {
        let b = Board()
        let count = b.copy(copyOf(copiedCommand, plain: "open ~/work/noema/build/NoemaSpike.app"), from: "com.microsoft.VSCode")
        b.press(into: "com.microsoft.VSCode")
        expectEqual(b.pb.changeCount, count, "the editor gets it as copied")
        b.press(into: "com.apple.Terminal")
        expectEqual(b.string(PasteType.plain), "open ~/work/noema/build/NoemaSpike.app")
    },
    test("should paste a chat reply into a terminal as plain lines") {
        let b = Board()
        b.copy(copyOf(chatReply, plain: "Done."), from: "com.microsoft.VSCode")
        b.press(into: "com.googlecode.iterm2")
        let t = b.string(PasteType.plain) ?? ""
        expect(!t.contains("**") && !t.contains("`") && !t.contains("| ---") && !t.contains("1. "), t)
        expect(t.contains("\nFixed: the mapping finding.\ninner\n"), t)
    },
    test("should paste indented text copied in a terminal back into it flush") {
        let b = Board()
        b.copy([Representation(type: PasteType.plain, data: Data("  open ~/x\n  --fast".utf8))], from: "com.apple.Terminal")
        b.press(into: "com.apple.Terminal")
        expectEqual(b.string(PasteType.plain), "open ~/x\n--fast")
    },
]

/// What VS Code's chat panel puts on the clipboard for a table of apps with download links.
private let appsTable = "<meta charset='utf-8'><table style=\"color: rgb(248, 248, 242);\"><thead><tr><th>App</th><th>What it does</th><th>Download</th></tr></thead><tbody><tr><td>Mneme</td><td>Clipboard history</td><td><a href=\"https://x.dev/mneme.zip\" target=\"_blank\">https://x.dev/mneme.zip</a></td></tr><tr><td>Sema</td><td>Screenshots</td><td><a href=\"https://x.dev/sema.zip\">get it</a></td></tr></tbody></table>"

let chatPasteTests: [TestCase] = [
    test("should write a table for WhatsApp as one block per row with a bold title and labelled cells") {
        expectEqual(plainText(fromHTML: cleanHTML(appsTable), bullets: .whatsapp),
                    "*Mneme*\nWhat it does: Clipboard history\nDownload: https://x.dev/mneme.zip\n\n*Sema*\nWhat it does: Screenshots\nDownload: get it (https://x.dev/sema.zip)")
    },
    test("should write the same blocks without WhatsApp's marks for other chats") {
        expectEqual(plainText(fromHTML: cleanHTML(appsTable), bullets: .chat),
                    "Mneme\nWhat it does: Clipboard history\nDownload: https://x.dev/mneme.zip\n\nSema\nWhat it does: Screenshots\nDownload: get it (https://x.dev/sema.zip)")
    },
    test("should leave out labels when a table has no heading row, and skip empty cells") {
        let html = "<table><tr><td>a</td><td>b</td><td></td></tr><tr><td>c</td><td>d</td><td>e</td></tr></table>"
        expectEqual(plainText(fromHTML: html, bullets: .chat), "a\nb\n\nc\nd\ne")
    },
    test("should keep a table that is only a heading row on one line") {
        expectEqual(plainText(fromHTML: "<table><tr><th>A</th><th>B</th></tr></table>", bullets: .chat), "A · B")
    },
    test("should use WhatsApp's bold, italic, strike, code and code block marks, and bold headings") {
        let html = "<h2>Plan</h2><p><strong>Bold</strong>, <em>it</em>, <s>old</s> and <code>ls</code></p><pre><code>a\n  b</code></pre>"
        expectEqual(plainText(fromHTML: html, bullets: .whatsapp), "*Plan*\n\n*Bold*, _it_, ~old~ and `ls`\n\n```\na\n  b\n```")
        expectEqual(plainText(fromHTML: html, bullets: .chat), "Plan\n\nBold, it, old and ls\n\na\n  b")
    },
    test("should spell out a link's address after its words, once") {
        expectEqual(plainText(fromHTML: "<p>See <a href=\"https://a.b/c\">the doc</a> and <a href=\"https://a.b/d\">a.b/d</a>.</p>", bullets: .chat),
                    "See the doc (https://a.b/c) and a.b/d.")
        expectEqual(plainText(fromHTML: "<p><a href=\"mailto:me@x.y\">me@x.y</a> <a href=\"javascript:x()\">run</a></p>", bullets: .chat), "me@x.y run")
    },
    test("should send WhatsApp, in the app or on the web, WhatsApp's form and Telegram or Messages the plain chat form") {
        expectEqual(PastePlace(sourceBundle: "a", targetBundle: "net.whatsapp.WhatsApp").target, .whatsapp)
        expectEqual(PastePlace(sourceBundle: "a", targetBundle: "app.zen-browser.zen", windowTitle: "(2) WhatsApp").target, .whatsapp)
        expectEqual(PastePlace(sourceBundle: "a", targetBundle: "ru.keepcoder.Telegram").target, .plainChat)
        expectEqual(PastePlace(sourceBundle: "a", targetBundle: "com.apple.MobileSMS").target, .plainChat)
        expectEqual(PasteTarget.whatsapp.version, .plain)
    },
    test("should paste a copied table into WhatsApp as blocks and into Messages without marks") {
        let b = Board()
        b.copy(copyOf(appsTable, plain: "App\tWhat it does\tDownload"), from: "com.microsoft.VSCode")
        b.press(into: "net.whatsapp.WhatsApp")
        expect(b.string(PasteType.plain)?.hasPrefix("*Mneme*\nWhat it does: Clipboard history\n") == true, b.string(PasteType.plain) ?? "")
        b.press(into: "com.apple.MobileSMS")
        expect(b.string(PasteType.plain)?.hasPrefix("Mneme\nWhat it does: Clipboard history\n") == true, b.string(PasteType.plain) ?? "")
    },
    test("should show a link's address without scheme, www or a trailing slash") {
        func address(_ s: String) -> String {
            let d = Date()
            return linkAddress(Item(id: UUID(), kind: .link, title: nil, text: s, preview: s, hash: "", byteSize: 0, charCount: 0, source: nil,
                                    fileURLs: [], linkTitle: nil, linkImage: nil, ocrText: nil, thumb: nil, width: nil, height: nil,
                                    createdAt: d, updatedAt: d, lastUsedAt: d, inHistory: true, deletedAt: nil))
        }
        expectEqual(address("https://www.github.com/polycurio/"), "github.com/polycurio")
        expectEqual(address("https://github.com/"), "github.com")
        expectEqual(address("http://localhost:8080/a?b=1"), "localhost:8080/a?b=1")
        expectEqual(address("not a url"), "not a url")
    },
]

let pasteTargetTests: [TestCase] = [
    test("should format for the app a ⌘V goes to even when the switch to it has not been heard of yet") {
        let b = Board()
        b.copy(copyOf(appsTable, plain: "App\tWhat it does\tDownload"), from: "com.microsoft.VSCode")
        b.formatter.setFront(bundle: "com.microsoft.VSCode", name: "Code", pid: 0)
        // Finder stands in for any running app that takes formatting: it gets clean HTML, where VS Code would get Markdown.
        let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first!
        b.formatter.commandV(into: finder.processIdentifier)
        let html = b.string(PasteType.html) ?? ""
        expect(html.hasPrefix("<table>") && !html.contains("style="), "the app the key went to, not the stale one: \(html.prefix(80))")
    },
    test("should keep the app it knew when the key's target is unknown or is Mneme itself") {
        let b = Board()
        b.copy(copyOf(appsTable, plain: "App\tWhat it does\tDownload"), from: "com.microsoft.VSCode")
        b.formatter.setFront(bundle: "net.whatsapp.WhatsApp", name: "WhatsApp", pid: 0)
        b.formatter.commandV(into: 0)
        expect(b.string(PasteType.plain)?.hasPrefix("*Mneme*") == true, b.string(PasteType.plain) ?? "")
        b.formatter.commandV(into: getpid())
        expect(b.string(PasteType.plain)?.hasPrefix("*Mneme*") == true, "its own process is not where a paste goes")
    },
]

private let pipeTable = """
| App | What it does | Link |
| --- | --- | --- |
| Mneme | Clipboard history: paste anything you copied before | https://updates.riddlelab.dev/mneme |
| Sema | Screenshots you can mark up and pin (needs macOS 15.2 or newer) | https://updates.riddlelab.dev/sema |
"""

let tableShapeTests: [TestCase] = [
    test("should take a first row of short text as the headings of a table that marks none") {
        let sheet = "<table><tr><td>Name</td><td>Qty</td><td>Price</td></tr><tr><td>Pen</td><td>3</td><td>10</td></tr></table>"
        expectEqual(plainText(fromHTML: sheet, bullets: .chat), "Pen\nQty: 3\nPrice: 10")
    },
    test("should not take a first row of numbers, long text, repeats or a lone row as headings") {
        expectEqual(plainText(fromHTML: "<table><tr><td>2024</td><td>2025</td></tr><tr><td>a</td><td>b</td></tr></table>", bullets: .chat), "2024\n2025\n\na\nb")
        expectEqual(plainText(fromHTML: "<table><tr><td>x</td><td>x</td></tr><tr><td>a</td><td>b</td></tr></table>", bullets: .chat), "x\nx\n\na\nb")
        expectEqual(plainText(fromHTML: "<table><tr><td>Pen</td><td>Ink</td></tr></table>", bullets: .chat), "Pen\nInk")
        let long = String(repeating: "word ", count: 8)
        expectEqual(plainText(fromHTML: "<table><tr><td>\(long)</td><td>b</td></tr><tr><td>c</td><td>d</td></tr></table>", bullets: .chat),
                    "\(long.trimmingCharacters(in: .whitespaces))\nb\n\nc\nd")
    },
    test("should label every column under a heading that spans several, and keep values in their columns") {
        let html = "<table><tr><th>City</th><th colspan=\"2\">Temp</th><th>Rain</th></tr><tr><td colspan=\"2\">Pune 21</td><td>30</td><td>yes</td></tr></table>"
        expectEqual(plainText(fromHTML: html, bullets: .chat), "Pune 21\nTemp: 30\nRain: yes")
    },
    test("should read a Markdown table typed with pipes, escaped pipes included") {
        expect(looksLikeMarkdown(pipeTable))
        expectEqual(pipeCells("| a \\| b | c |"), ["a | b", "c"])
        expect(isPipeSeparator("|:---|---:|") && !isPipeSeparator("| a | b |"))
        let html = markdownToHTML(pipeTable)
        expect(html.hasPrefix("<table><thead><tr><th>App</th><th>What it does</th><th>Link</th></tr></thead><tbody><tr><td>Mneme</td>"), html)
        expect(!looksLikeMarkdown("a | b\nc | d"), "pipes without the --- line are not a table")
    },
    test("should paste a typed Markdown table into WhatsApp as blocks, into mail as a table, and into an editor as typed") {
        let b = Board()
        b.copy([Representation(type: PasteType.plain, data: Data(pipeTable.utf8))], from: "com.microsoft.VSCode")
        b.press(into: "net.whatsapp.WhatsApp")
        expect(b.string(PasteType.plain)?.hasPrefix("*Mneme*\nWhat it does: Clipboard history: paste anything you copied before\nLink: https://updates.riddlelab.dev/mneme\n\n*Sema*") == true,
               b.string(PasteType.plain) ?? "")
        b.press(into: "com.apple.mail")
        expect(b.string(PasteType.html)?.contains("<table><thead>") == true, b.string(PasteType.html) ?? "")
        b.press(into: "dev.zed.Zed")
        expectEqual(b.string(PasteType.plain), pipeTable)
    },
]
