import Foundation

@main
struct HistoryTests {
  static func main() throws {
    typealias Entry = ScanRecord.Entry
    func check(_ ok: Bool, _ text: String) {
      precondition(ok, text)
      print("PASS history", text)
    }
    func scan(_ entries: [Entry], _ scope: String = "test") -> ScanRecord {
      ScanRecord(id: UUID(), date: Date(), scope: scope, seconds: 2, entries: entries)
    }
    let first = Entry(id: "a", name: "Printer", ip: "192.0.2.1", replied: true)
    let second = Entry(id: "b", name: "Disk", ip: "192.0.2.2", replied: true)
    let silent = Entry(id: "a", name: first.name, ip: first.ip, replied: false)
    let moved = Entry(id: "a", name: first.name, ip: "192.0.2.3", replied: true)
    let initial = scan([first])
    let recent = scan([silent])
    let pair = [recent, initial]
    check(ScanRecord.comparison([initial], args: [:])["available"] as? Bool == false, "MCP single snapshot")
    check((ScanRecord.comparison(pair, args: [:])["changes"] as? [[String:String]])?.count == 1, "MCP changed reply")
    check(ScanRecord.comparison(pair, args: ["older": recent.id.uuidString, "newer": initial.id.uuidString])["error"] != nil, "MCP reversed pair")
    check(ScanRecord.comparison([scan([first], "other"), initial], args: [:])["error"] != nil, "MCP different ranges")
    var archive = ScanArchive()
    check(archive.append(initial).isEmpty, "quiet baseline")
    check(archive.append(scan([silent])).isEmpty, "no notification on timeout")
    check(archive.append(scan([moved, second])).map(\.id) == ["b"], "new reply only, ignore DHCP and return")
    check(archive.append(scan([second], "other")).isEmpty, "separate scopes")
    check(scan([first]).changes(from: initial).isEmpty, "equal snapshots")
    check(scan([silent, second]).changes(from: initial).count == 2, "lost reply and added host")
    check(scan([moved]).changes(from: initial).first?.message.contains(first.ip) == true, "IP change")
    check(scan([]).changes(from: initial).count == 1, "missing from list")
    check(scan([], "other").changes(from: initial).isEmpty, "no cross-scope comparison")
    var device = Device(network: "en0", mac: "a", vendor: "", addresses: [first.ip])
    device.note = "secret"
    device.link = "private"
    let capture = ScanRecord.capture([device], answers: [first.ip, second.ip], ownIP: "192.0.2.9")
    check(capture.count == 2 && capture.allSatisfy(\.replied), "reply outside cache")
    check(ScanRecord.capture([device], answers: [], ownIP: first.ip).isEmpty, "exclude this Mac")
    let captured = scan(capture)
    _ = archive.append(captured)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let file = dir.appendingPathComponent("scans.json")
    defer { try? FileManager.default.removeItem(at: dir) }
    try archive.write(file)
    let data = try String(contentsOf: file, encoding: .utf8)
    check(!data.contains("secret") && !data.contains("private"), "no links or notes")
    let restored = try ScanArchive.read(file)
    check(restored.records.first?.id == captured.id, "restart persistence")
    let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
    check((attrs[.posixPermissions] as? Int) == 0o600, "private permissions")
    for _ in 0...ScanArchive.limit { _ = archive.append(scan([])) }
    check(archive.records.count == ScanArchive.limit, "retention")
    let mac = "00:11:22:33:44:55"
    var known = Device(network: "en0", mac: mac, vendor: "", addresses: [first.ip])
    known.mdns = "TV.local"
    known.model = "TV"
    let devices = ScanRecord.capture([known], answers: [first.ip], ownIP: "192.0.2.9")
    known.alias = "Private label"
    let labelled = ScanRecord.capture([known], answers: [], ownIP: "192.0.2.9")
    check(labelled.first?.name == "TV.local" && labelled.first?.origin == "mDNS", "preserve network identity under alias")
    known.alias = ""
    var db = ScanArchive()
    _ = db.append(scan(devices))
    try db.write(file)
    var old = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    old.removeValue(forKey: "profiles")
    try JSONSerialization.data(withJSONObject: old).write(to: file)
    db = try ScanArchive.read(file)
    check(db.profiles?["test"]?[mac]?.name == "TV.local", "profile migration")
    for _ in 0...ScanArchive.limit { _ = db.append(scan([])) }
    _ = db.append(scan([Entry(id: mac, name: "", ip: second.ip, replied: false)]))
    _ = db.append(scan([Entry(id: second.ip, name: "Bad", ip: second.ip, replied: true)]))
    try db.write(file)
    let reloaded = try ScanArchive.read(file)
    let profile = reloaded.profiles?["test"]?[mac]
    check(profile?.model == "TV" && profile?.name == "TV.local", "persistent profile beyond history limit")
    check(profile?.lastIP == second.ip && profile?.observations == 2 && profile?.replies == 1, "profile move and counts")
    check(reloaded.profiles?["test"]?.count == 1 && reloaded.profiles?["other"] == nil, "profile scope and MAC only")
    known.mdns = ""
    known.pastName = "TV.local"
    check(known.displayName.isEmpty && known.nameForTable.contains("TV.local"), "historic name kept separate")
    let sqlite = try HistoryDB(dir)
    let loaded = try sqlite.load()
    check(loaded.records.map(\.id) == db.records.map(\.id) && loaded.profiles?["test"]?[mac]?.observations == 2, "SQLite migration and order")
    let backup = dir.appendingPathComponent("scans.pre-sqlite.json")
    check(FileManager.default.fileExists(atPath: backup.path), "SQLite retained original")
    let point = MapPoint(x: 18.25, y: 56)
    try sqlite.move("test", mac, point)
    let saved = try HistoryDB(dir).layout("test")
    let other = try sqlite.layout("other")
    check(saved[mac] == point && other.isEmpty, "SQLite scoped positions")
    try sqlite.move("test", nil, nil)
    let reset = try sqlite.layout("test")
    check(reset.isEmpty, "SQLite reset positions")
    _ = db.append(scan([first]))
    check(db.bind(scope:"test", mac:mac, name:"O'Neil", members:[mac]), "SQLite binding input")
    try sqlite.save(db)
    let reopened = try HistoryDB(dir).load()
    check(reopened.records.count == ScanArchive.limit && reopened.records.first?.id == db.records.first?.id && reopened.binding(mac, in:"test")?.name == "O'Neil", "SQLite retention, reopen and binding")
    try sqlite.saveServiceLog("peer",json:"[]")
    let log = try HistoryDB(dir).serviceLog("peer")
    check(log == "[]","saved service checks")
    try sqlite.save(ScanArchive(), clearing: true)
    let emptyLog = try sqlite.serviceLog("peer")
    check(emptyLog == nil,"cleared service checks")
    let cleared = try HistoryDB(dir).load()
    check(cleared.records.isEmpty && cleared.profiles?.isEmpty == true && cleared.bindings?.isEmpty == true && !FileManager.default.fileExists(atPath:backup.path), "SQLite clear without reimport")
    try ScanArchive().write(file)
    check(!FileManager.default.fileExists(atPath: file.path), "clear")
  }
}
