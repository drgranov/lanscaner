import Foundation
import TabularData

enum VendorRegistry: String, CaseIterable, Identifiable, Sendable {
  case large = "MA-L", medium = "MA-M", small = "MA-S", legacy = "IAB"
  var id: String { rawValue }
  var path: String {
    switch self {
    case .large: "oui/oui.csv"
    case .medium: "oui28/mam.csv"
    case .small: "oui36/oui36.csv"
    case .legacy: "iab/iab.csv"
    }
  }
  var url: URL { URL(string: "https://standards-oui.ieee.org/" + path)! }
  var digits: Int { self == .large ? 6 : self == .medium ? 7 : 9 }
  var minimum: Int { self == .large ? 35_000 : self == .legacy ? 4_000 : 3_000 }
  static let directory = URL.applicationSupportDirectory
    .appending(path: "lanscaner/Registries", directoryHint: .isDirectory)

  struct Snapshot: Codable, Sendable {
    let date: Date
    let entries: [String: String]
  }

  enum Failure: LocalizedError {
    case invalid, incomplete, http(Int)
    var errorDescription: String? {
      switch self {
      case .invalid: "Неверный формат реестра"
      case .incomplete: "Неполная база данных"
      case .http(let code): "Ошибка HTTP \(code)"
      }
    }
  }

  func parse(_ data: Data) throws -> [String: String] {
    let columns = ["Registry", "Assignment", "Organization Name", "Organization Address"]
    guard data.count <= 24_000_000, data.starts(with: columns.joined(separator: ",").utf8),
      let frame = try? DataFrame(csvData: data, types: Dictionary(uniqueKeysWithValues:
        columns.map { ($0, CSVType.string) })), frame.columns.map(\.name) == columns
    else { throw Failure.invalid }
    var entries = [String: String]()
    for row in frame.rows {
      guard row[0] as? String == rawValue, let key = row[1] as? String,
            key.utf8.count == digits, key.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }),
            let value = row[2] as? String else { throw Failure.invalid }
      let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty, name.utf8.count <= 1024 else { throw Failure.invalid }
      entries[key] = name
    }
    return entries
  }

  func load(in folder: URL = directory) -> Snapshot? {
    guard let data = try? Data(contentsOf: folder.appending(path: rawValue + ".json")),
      let saved = try? JSONDecoder().decode(Snapshot.self, from: data), saved.entries.count >= minimum
    else { return nil }
    return saved
  }

  func install(_ data: Data, in folder: URL = directory, previousCount: Int) throws -> Snapshot {
    let entries = try parse(data)
    guard entries.count >= max(minimum, previousCount * 99 / 100) else { throw Failure.incomplete }
    let saved = Snapshot(date: Date(), entries: entries)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try JSONEncoder().encode(saved).write(to: folder.appending(path: rawValue + ".json"), options: .atomic)
    return saved
  }

  struct Chunk: Sendable {
    let range: Range<Int>
    let total: Int
    let tag: String
    func accepts(_ reply: HTTPURLResponse, size: Int) -> Bool {
      reply.statusCode == 206 && size == range.count &&
        reply.value(forHTTPHeaderField: "ETag") == tag &&
        reply.value(forHTTPHeaderField: "Content-Range") ==
          "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(total)"
    }
  }

  private func request(_ session: URLSession, method: String = "GET", chunk: Chunk? = nil) async throws -> (Data, HTTPURLResponse) {
    var req = URLRequest(url: url)
    req.httpMethod = method
    req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    if let chunk {
      req.setValue("bytes=\(chunk.range.lowerBound)-\(chunk.range.upperBound - 1)", forHTTPHeaderField: "Range")
      req.setValue(chunk.tag, forHTTPHeaderField: "If-Range")
    }
    for attempt in 0...3 {
      do {
        let (bytes, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, http.url == url else { throw Failure.invalid }
        if let chunk {
          guard chunk.accepts(http, size: bytes.count) else { throw Failure.incomplete }
        } else if http.statusCode != 200 { throw Failure.http(http.statusCode) }
        return (bytes, http)
      } catch {
        try Task.checkCancellation()
        if attempt == 3 { throw error }
        try await Task.sleep(for: .seconds(1 << attempt))
      }
    }
    throw Failure.incomplete
  }

  func refresh(previousCount: Int, progress: @escaping @Sendable (Int) async -> Void) async throws -> Snapshot {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 65
    config.timeoutIntervalForResource = 300
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let (_, header) = try await request(session, method: "HEAD")
    guard let tag = header.value(forHTTPHeaderField: "ETag"), tag.hasPrefix("\""),
      let length = header.value(forHTTPHeaderField: "Content-Length"), let total = Int(length),
      (1...24_000_000).contains(total) else {
      let (data, _) = try await request(session)
      return try install(data, previousCount: previousCount)
    }
    let folder = Self.directory.appending(path: rawValue + ".partial", directoryHint: .isDirectory)
    let version = folder.appending(path: "version")
    let stamp = Data((tag + "/" + length).utf8)
    let fm = FileManager.default
    if (try? Data(contentsOf: version)) != stamp {
      if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
      try stamp.write(to: version, options: .atomic)
    }
    let chunks = stride(from: 0, to: total, by: 131072).map {
      Chunk(range: $0..<min($0 + 131072, total), total: total, tag: tag)
    }
    var result = Data(count: total)
    try await withThrowingTaskGroup(of: (Range<Int>, Data).self) { group in
      var received = 0
      var next = chunks.makeIterator()
      func schedule() {
        guard let chunk = next.next() else { return }
        group.addTask {
          let file = folder.appending(path: String(chunk.range.lowerBound))
          if let bytes = try? Data(contentsOf: file), bytes.count == chunk.range.count {
            return (chunk.range, bytes)
          }
          let (bytes, _) = try await request(session, chunk: chunk)
          try bytes.write(to: file, options: .atomic)
          return (chunk.range, bytes)
        }
      }
      for _ in 0..<(self == .large ? 4 : 2) { schedule() }
      while let (range, bytes) = try await group.next() {
        result.replaceSubrange(range, with: bytes)
        received += bytes.count
        await progress(received * 100 / total)
        schedule()
      }
    }
    defer { try? fm.removeItem(at: folder) }
    return try install(result, previousCount: previousCount)
  }
}
