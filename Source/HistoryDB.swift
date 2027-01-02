import Foundation
import SQLite3

struct MapPoint: Codable, Equatable, Sendable {
  let x: Double
  let y: Double
}

// Each operation owns its connection. Writers are serialized by HistoryStore.
final class HistoryDB {
  private let db: OpaquePointer
  private let legacy: URL
  private let backup: URL
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()
  private func error() -> NSError {
    NSError(domain: "HistoryDB", code: Int(sqlite3_errcode(db)),
            userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
  }
  init(_ directory: URL) throws {
    legacy = directory.appendingPathComponent("scans.json")
    backup = directory.appendingPathComponent("scans.pre-sqlite.json")
    let fm = FileManager.default
    try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard let base = realpath(directory.path, nil) else { throw CocoaError(.fileReadNoSuchFile) }
    defer { free(base) }
    let path = String(cString: base) + "/history.sqlite3"
    encoder.outputFormatting = .sortedKeys
    var handle: OpaquePointer?
    guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK,
          let handle else {
      sqlite3_close(handle)
      throw CocoaError(.fileWriteUnknown)
    }
    db = handle
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    sqlite3_busy_timeout(db, 2000)
    try run("PRAGMA foreign_keys=ON")
    try run("PRAGMA secure_delete=ON")
    let version = try run("PRAGMA user_version").first?.first
    if version == "0" {
      let old = try ScanArchive.read(legacy)
      try transaction {
        try run("CREATE TABLE scans (seq INTEGER PRIMARY KEY, id TEXT UNIQUE NOT NULL, scope TEXT, stamp TEXT, seconds TEXT)")
        try run("CREATE TABLE observations (scan TEXT REFERENCES scans(id) ON DELETE CASCADE, ordinal INTEGER, device TEXT, ip TEXT, replied INTEGER, payload TEXT, PRIMARY KEY(scan,ordinal))")
        try run("CREATE INDEX by_device ON observations(device,scan)")
        try run("CREATE TABLE profiles (scope TEXT, mac TEXT, payload TEXT, PRIMARY KEY(scope,mac))")
        try run("CREATE TABLE bindings (scope TEXT, id TEXT, payload TEXT, PRIMARY KEY(scope,id))")
        try run("CREATE TABLE positions (scope TEXT, device TEXT, x REAL, y REAL, PRIMARY KEY(scope,device))")
        try sync(old)
        try run("PRAGMA user_version=1")
      }
    } else if version != "1" { throw CocoaError(.fileReadUnsupportedScheme) }
    try run("CREATE TABLE IF NOT EXISTS service_log (target TEXT PRIMARY KEY, payload TEXT NOT NULL)")
    if fm.fileExists(atPath: legacy.path) && !fm.fileExists(atPath: backup.path) {
      try fm.moveItem(at: legacy, to: backup)
    }
  }
  deinit { sqlite3_close(db) }

  @discardableResult
  private func run(_ sql: String, _ values: [String] = []) throws -> [[String]] {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw error() }
    defer { sqlite3_finalize(statement) }
    for (i, value) in values.enumerated() {
      guard sqlite3_bind_text(statement, Int32(i+1), value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK else { throw error() }
    }
    var rows = [[String]]()
    while true {
      switch sqlite3_step(statement) {
      case SQLITE_DONE: return rows
      case SQLITE_ROW:
        rows.append(try (0..<sqlite3_column_count(statement)).map { column in
          guard let text = sqlite3_column_text(statement, column) else { throw CocoaError(.fileReadCorruptFile) }
          return String(cString: text)
        })
      default: throw error()
      }
    }
  }
  private func transaction(_ body: () throws -> Void) throws {
    try run("BEGIN IMMEDIATE")
    do { try body(); try run("COMMIT") }
    catch { _ = try? run("ROLLBACK"); throw error }
  }
  private func json(_ value: some Encodable) throws -> String {
    String(decoding: try encoder.encode(value), as: UTF8.self)
  }
  private func sync(_ archive: ScanArchive) throws {
    let stored = Set(try run("SELECT id FROM scans").map { $0[0] })
    let keep = Set(archive.records.map { $0.id.uuidString })
    for id in stored.subtracting(keep) { try run("DELETE FROM scans WHERE id=?", [id]) }
    for scan in archive.records.reversed() where !stored.contains(scan.id.uuidString) {
      let id = scan.id.uuidString
      try run("INSERT INTO scans(id,scope,stamp,seconds) VALUES(?,?,?,?)",
              [id,scan.scope,String(scan.date.timeIntervalSinceReferenceDate),String(scan.seconds)])
      for (i, entry) in scan.entries.enumerated() {
        try run("INSERT INTO observations VALUES(?,?,?,?,?,?)",
                [id,String(i),entry.id,entry.ip,entry.replied ? "1" : "0",try json(entry)])
      }
    }
    try run("DELETE FROM bindings")
    for (scope, groups) in archive.bindings ?? [:] {
      for group in groups {
        try run("INSERT INTO bindings VALUES(?,?,?)",[scope,group.id.uuidString,try json(group)])
      }
    }
    if archive.records.isEmpty { try run("DELETE FROM profiles") }
    for (scope, values) in archive.profiles ?? [:] {
      for (mac, profile) in values {
        try run("INSERT INTO profiles VALUES(?,?,?) ON CONFLICT(scope,mac) DO UPDATE SET payload=excluded.payload WHERE payload<>excluded.payload",
                [scope,mac,try json(profile)])
      }
    }
  }
  func save(_ archive: ScanArchive, clearing: Bool = false) throws {
    try transaction {
      try sync(archive)
      if clearing {
        try run("DELETE FROM service_log")
        try run("DELETE FROM positions")
        for file in [backup, legacy] where FileManager.default.fileExists(atPath: file.path) {
          try FileManager.default.removeItem(at: file)
        }
      }
    }
  }
  func load() throws -> ScanArchive {
    var records = [ScanRecord]()
    for r in try run("SELECT id,scope,stamp,seconds FROM scans ORDER BY seq DESC") {
      guard let id = UUID(uuidString: r[0]), let stamp = Double(r[2]), let seconds = Double(r[3])
      else { throw CocoaError(.fileReadCorruptFile) }
      let entries = try run("SELECT payload FROM observations WHERE scan=? ORDER BY ordinal",[r[0]]).map {
        try decoder.decode(ScanRecord.Entry.self, from: Data($0[0].utf8))
      }
      records.append(ScanRecord(id: id, date: Date(timeIntervalSinceReferenceDate: stamp), scope: r[1], seconds: seconds, entries: entries))
    }
    var profiles = [String:[String:ScanArchive.Profile]]()
    for r in try run("SELECT scope,mac,payload FROM profiles") {
      profiles[r[0],default: [:]][r[1]] = try decoder.decode(ScanArchive.Profile.self, from: Data(r[2].utf8))
    }
    var bindings = [String:[ScanArchive.Binding]]()
    for r in try run("SELECT scope,payload FROM bindings ORDER BY rowid") {
      bindings[r[0],default: []].append(try decoder.decode(ScanArchive.Binding.self, from: Data(r[1].utf8)))
    }
    return ScanArchive(records: records, bindings: bindings, profiles: profiles)
  }
  func serviceLog(_ target: String) throws -> String? {
    try run("SELECT payload FROM service_log WHERE target=?", [target]).first?.first
  }
  func saveServiceLog(_ target: String, json: String) throws {
    try run("INSERT OR REPLACE INTO service_log(target,payload) VALUES(?,?)", [target,json])
  }
  func layout(_ scope: String) throws -> [String:MapPoint] {
    var points = [String:MapPoint]()
    for row in try run("SELECT device,x,y FROM positions WHERE scope=?",[scope]) {
      if let x = Double(row[1]), let y = Double(row[2]), x.isFinite, y.isFinite {
        points[row[0]] = MapPoint(x:x,y:y)
      }
    }
    return points
  }
  func move(_ scope: String, _ device: String?, _ point: MapPoint?) throws {
    if let device, let point {
      try run("INSERT OR REPLACE INTO positions VALUES(?,?,?,?)",[scope,device,String(point.x),String(point.y)])
    } else { try run("DELETE FROM positions WHERE scope=?",[scope]) }
  }
}
