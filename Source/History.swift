import Foundation

struct ScanRecord: Identifiable, Codable, Sendable {
  struct Entry: Identifiable, Codable, Sendable {
    let id: String
    let name: String
    let ip: String
    let replied: Bool
    var model: String? = nil
    var origin: String? = nil
    var title: String { name.isEmpty ? id : name }
  }
  let id: UUID
  let date: Date
  let scope: String
  let seconds: Double
  let entries: [Entry]
  var replies: Int { entries.filter(\.replied).count }

  static func capture(_ devices: [Device], answers: Set<String>, ownIP: String) -> [Entry] {
    var seen = Set<String>()
    var result = [Entry]()
    let owners = Dictionary(devices.flatMap(\.addresses).map { ($0, 1) }, uniquingKeysWith: +)
    for row in devices where !row.isThisMac && !row.addresses.contains(ownIP) && !row.v4.isEmpty {
      let response = row.addresses.first { answers.contains($0) && owners[$0] == 1 }
      let key = row.mac.isEmpty ? row.v4 : row.mac
      guard seen.insert(key).inserted else { continue }
      var observed = row
      observed.alias = ""
      let identity = observed.identification
      result.append(Entry(id: key, name: String(identity.value.prefix(120)),
                          ip: response ?? row.v4, replied: response != nil,
                          model: row.source.contains("модель") ? nil : String(row.model.prefix(120)),
                          origin: identity.origin))
    }
    // Retain replies with no unique MAC as addresses, without guessing a device identity.
    let recorded = Set(result.filter(\.replied).map(\.ip))
    for ip in answers.subtracting(recorded).sorted() where ip != ownIP && seen.insert(ip).inserted {
      result.append(Entry(id: ip, name: "", ip: ip, replied: true))
    }
    return result.sorted { $0.ip.localizedStandardCompare($1.ip) == .orderedAscending }
  }

  struct Change: Identifiable {
    let item: Entry
    let message: String
    var id: String { item.id }
  }
  func changes(from older: Self) -> [Change] {
    guard older.scope == scope else { return [] }
    let before = Dictionary(older.entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let now = Set(entries.map(\.id))
    var changes = [Change]()
    for item in entries {
      var notes = [String]()
      if let old = before[item.id] {
        if old.replied != item.replied { notes.append(item.replied ? "Снова отвечает" : "Нет ответа") }
        if old.ip != item.ip { notes.append("IP " + old.ip + " → " + item.ip) }
        if !old.name.isEmpty && !item.name.isEmpty && old.name != item.name {
          notes.append("Прежнее имя · " + old.name)
        }
      } else { notes.append(item.replied ? "Появилось" : "Добавлено без ответа") }
      if !notes.isEmpty { changes.append(Change(item: item, message: notes.joined(separator: " · "))) }
    }
    for old in older.entries where !now.contains(old.id) {
      changes.append(Change(item: old, message: "Нет в списке"))
    }
    return changes
  }
}

struct ScanArchive: Codable, Sendable {
  private(set) var records = [ScanRecord]()
  static let limit = 100

  struct Profile: Codable, Sendable {
    var first: Date
    var last: Date
    var observations = 0
    var replies = 0
    var name = ""
    var origin = ""
    var namedAt: Date?
    var model = ""
    var lastIP = ""
  }
  private(set) var profiles: [String: [String: Profile]]? = [:]

  private mutating func remember(_ record: ScanRecord) {
    for entry in record.entries where entry.id.contains(":") {
      var p = profiles?[record.scope]?[entry.id] ?? Profile(first: record.date, last: record.date)
      p.observations += 1
      if entry.replied { p.replies += 1 }
      p.last = record.date
      p.lastIP = entry.ip
      if !entry.name.isEmpty && entry.origin != "Вручную" {
        p.name = entry.name
        p.origin = entry.origin ?? ""
        p.namedAt = record.date
      }
      if let model = entry.model, !model.isEmpty { p.model = model }
      profiles?[record.scope, default: [:]][entry.id] = p
    }
  }

  mutating func append(_ record: ScanRecord) -> [ScanRecord.Entry] {
    let prior = records.filter { $0.scope == record.scope }
    let known = Set(prior.flatMap { $0.entries.filter(\.replied).map(\.id) })
    remember(record)
    records.insert(record, at: 0)
    if records.count > Self.limit { records.removeLast(records.count - Self.limit) }
    return prior.isEmpty ? [] : record.entries.filter { $0.replied && !known.contains($0.id) }
  }

  static func read(_ file: URL) throws -> Self {
    guard FileManager.default.fileExists(atPath: file.path) else { return Self() }
    var archive = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
    if archive.profiles == nil {
      archive.profiles = [:]
      for record in archive.records.reversed() { archive.remember(record) }
    }
    return archive
  }
  func write(_ file: URL) throws {
    let fm = FileManager.default
    if records.isEmpty {
      if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
      return
    }
    let dir = file.deletingLastPathComponent()
    try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let data = try JSONEncoder().encode(self)
    try data.write(to: file, options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }
}
