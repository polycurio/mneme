import Foundation

/// The paste log keeps what each paste put on the clipboard, so a paste that came out wrong can be seen and fixed
/// later: text forms up to `traceTextCap` each, other forms by size only. It keeps the last `traceKeep` pastes from
/// the last `traceDays` days.
public let traceTextCap = 16_384
public let traceKeep = 500
public let traceDays = 14.0

/// A report keeps the copy as copied, each text form up to this size.
public let reportTextCap = 262_144

private let textTypes: Set<String> = [PasteType.plain, PasteType.html, PasteType.rtf, "net.daringfireball.markdown"]

/// Clipboard forms by type: text as text (cut at `cap`), anything else as its size.
public func readableForms(_ reps: [Representation], cap: Int) -> [String: String] {
    var forms: [String: String] = [:]
    for r in reps where forms[r.type] == nil {
        guard textTypes.contains(r.type) else { forms[r.type] = "<\(r.data.count) bytes>"; continue }
        let text = String(decoding: r.data.prefix(cap), as: UTF8.self)
        forms[r.type] = r.data.count > cap ? text + "\n<cut: \(r.data.count) bytes in all>" : text
    }
    return forms
}

private let logDecoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    return d
}()

private func entry(_ line: Substring) -> PasteLogEntry? { try? logDecoder.decode(PasteLogEntry.self, from: Data(line.utf8)) }

/// The log's lines worth keeping: the last `keep` from the last `days` days, oldest first.
public func prunedTrace(_ log: String, now: Date, keep: Int = traceKeep, days: Double = traceDays) -> [Substring] {
    let since = now.addingTimeInterval(-days * 86_400)
    let recent = log.split(separator: "\n").filter { entry($0).map { $0.time >= since } ?? false }
    return Array(recent.suffix(keep))
}

/// The last `limit` pastes of one copy, by its content hash, oldest first.
public func tracedPastes(of item: String, in log: String, limit: Int = 5) -> [PasteLogEntry] {
    Array(log.split(separator: "\n").compactMap(entry).filter { $0.item == item }.suffix(limit))
}

/// "I pasted this there and it came out wrong": the user's words with the copy as copied and its last pastes, saved
/// as one JSON file for whoever fixes the rules.
public struct PasteReport: Codable, Equatable, Sendable {
    public struct Copy: Codable, Equatable, Sendable {
        public var hash: String
        public var kind: String
        public var title: String?
        public var source: String?
        public var sourceName: String?
        public var copiedAt: Date
        /// The copy as copied, by clipboard type.
        public var forms: [String: String]
    }

    /// "open" until the problem is fixed, then "fixed".
    public var status = "open"
    public var time: Date
    public var comment: String
    public var mneme: String
    public var copy: Copy
    public var pastes: [PasteLogEntry]

    public init(time: Date, comment: String, mneme: String, item: Item, reps: [Representation], pastes: [PasteLogEntry]) {
        self.time = time
        self.comment = comment
        self.mneme = mneme
        copy = Copy(hash: item.hash, kind: item.kind.rawValue, title: item.title, source: item.source?.bundleID,
                    sourceName: item.source?.name, copiedAt: item.createdAt, forms: readableForms(reps, cap: reportTextCap))
        self.pastes = pastes
    }

    /// "2026-12-11-143205-paste-report.json": sorts by time.
    public var fileName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return "\(f.string(from: time))-paste-report.json"
    }

    public func json() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }
}
