import Foundation

let sample = """
  ? (192.0.2.1) at 0:1:2:a:b:c on en0 ifscope [ethernet]
  ? (192.0.2.2) at (incomplete) on en0 ifscope [ethernet]
  ? (192.0.2.255) at ff:ff:ff:ff:ff:ff on en0
  ? (224.0.0.1) at 1:0:5e:0:0:1 on en0
  ? (192.0.2.3) at 2:1:2:a:b:c on en0
  ? (192.0.2.4) at 0:1:2:a:b:c on en1
  fe80::1%en0 00:01:02:0a:0b:0c en0 2s R
  fe80::1%en0 00:01:02:0a:0b:0c en0 2s R
  """
var count = 0
@MainActor func check(_ ok: Bool, _ name: String) {
  if !ok { fatalError(name) }
  count += 1
  print("PASS", name)
}
var rows = Inventory.parse(sample, vendors: ["000102": "Example"])
check(rows.count == 3, "interface separation and invalid records")
check(rows[0].addresses == ["192.0.2.1", "fe80::1"], "merge and deduplicate")
check(rows[0].mac == "00:01:02:0A:0B:0C", "normalize")
check(rows[0].vendor == "Example", "OUI")
check(rows[1].localMAC && rows[1].vendor.isEmpty, "local MAC")
check(Inventory.parse("", vendors: [:]).isEmpty, "empty")
rows[0].alias = "Сервер"
rows[0].note = " =1,\"test\""
check(rows[0].matches("серВ") && !rows[1].matches("серВ"), "search")
check(Inventory.csv(rows).contains("\"' =1,\"\"test\"\"\""), "CSV")
let summary = Summary(rows)
check(summary.total == 3 && summary.v4 == 3 && summary.v6 == 1 && summary.local == 1, "counts")
let req = try summary.request(key: "FAKE_TOKEN")
let body = String(decoding: req.httpBody!, as: UTF8.self)
check(
  !["192.0.", "fe80", "Сервер", "Example", "FAKE_TOKEN", "test", "00:01"].contains(
    where: body.contains), "privacy")
check(req.value(forHTTPHeaderField: "Authorization") == "Bearer FAKE_TOKEN", "header")
let answer = try Summary.answer(
  Data(#"{"output":[{"type":"reasoning"},{"content":[{"type":"output_text","text":"OK"}]}]}"#.utf8))
check(answer == "OK", "response")
check((try? Summary.answer(Data("{}".utf8))) == nil, "invalid JSON response")
let live = try Inventory.snapshot()
print("Local snapshot count", live.count)
check(
  Inventory.parse("? (192.0.2.1) at 0:1:2:3:4:5:zz on en0", vendors: [:]).isEmpty, "malformed MAC")
let discovery = Inventory.withBonjour(
  rows, names: ["192.0.2.1": ["Printer"], "192.0.2.20": ["TV"]])
check(discovery.count == 4 && discovery[0].names == ["Printer"], "Bonjour matching")
check(discovery.last?.mac == "" && discovery.last?.title == "TV", "Bonjour without MAC")
var duplicate = rows[0]
duplicate.network = "en9"
check(
  Inventory.withBonjour([rows[0], duplicate], names: ["192.0.2.1": ["Printer"]]).allSatisfy {
    $0.names.isEmpty
  }, "ambiguous address")
let lan = LocalNetwork(
  interface: "en0", address: LocalNetwork.value("192.168.4.76")!, mask: 0xffff_ff00)
check(
  lan.eligible && lan.contains("192.168.4.12") && !lan.contains("192.168.5.12"), "current subnet")
check(
  !lan.contains("192.168.4.0") && !lan.contains("192.168.4.255"), "exclude network and broadcast")
check(
  !LocalNetwork(interface: "utun1", address: lan.address, mask: lan.mask).eligible, "exclude VPN")
check(
  !LocalNetwork(interface: "en0", address: lan.address, mask: 0xffff_0000).eligible,
  "exclude large subnet")
check(
  !LocalNetwork(interface: "en0", address: LocalNetwork.value("1.1.1.1")!, mask: lan.mask).eligible,
  "exclude public addresses")
let peer = Device(network: "awdl0", mac: "", vendor: "", addresses: ["fe80::1"])
check(
  !lan.includes(peer)
    && lan.includes(Device(network: "en0", mac: "", vendor: "", addresses: ["192.168.4.4"])),
  "local view")
check(
  !lan.includes(Device(network: "en1", mac: "", vendor: "", addresses: ["192.168.4.4"])),
  "same IP different interface")
check(
  MulticastName.decode([3] + Array("Mac".utf8) + [5] + Array("local".utf8) + [0]) == "Mac.local",
  "mDNS local PTR")
check(
  MulticastName.decode([63, 1, 2]) == nil && MulticastName.decode([192, 0]) == nil, "invalid PTR")
let smb = SMBName("Workgroup: HOME\nServer: DISK")
check(smb.name == "DISK" && smb.group == "HOME", "SMB names")
var demo = rows[0]
demo.mdns = "name"
demo.smb = smb
check(demo.displayName == "Сервер" && demo.matches("HOME"), "alias precedence and group search")
let sub = LocalSpan(lan, "192.168.4.64", "192.168.4.76")!
check(
  sub.count == 13 && sub.contains("192.168.4.64") && sub.contains("192.168.4.76")
    && !sub.contains("192.168.4.77"), "inclusive range")
check(
  LocalSpan(lan, "192.168.4.76", "192.168.4.64") == nil
    && LocalSpan(lan, "192.168.4.1", "192.168.5.1") == nil, "invalid bounds")
check(LocalSpan(lan, "192.168.4.64", "192.168.4.64")?.count == 1, "single address")
let restored = try JSONDecoder().decode(LocalSpan.self, from: JSONEncoder().encode(sub))
check(restored == sub && restored.fits(lan), "range persistence")
demo.note = "office printer"
check(
  demo.matches("\"office printer\" -garage") && !demo.matches("office -printer"),
  "search exclusions")
demo.link = "file:///tmp"
check(demo.webURL == nil, "block local file URL")
demo.link = "https://example.com"
check(demo.webURL != nil, "web URL")
var item = rows[0]
let hint = ReferenceLabel(model: "Demo", smb: "Example", group: "LAB")
hint.fill(&item)
check(
  item.model == "Demo" && item.smb.group == "LAB" && !item.source.isEmpty, "reference attribution")
item.model = "new"
item.smb.name = "current"
hint.fill(&item)
check(item.model == "new" && item.smb.name == "current", "live values win")
check(
  Inventory.csv([item]).components(separatedBy: "\r\n")[0].split(separator: ",").count
    == item.fields.count, "CSV header")
let wol = try DeviceTarget.magicPacket("00-11-22-33-44-55")
check(wol.count == 102 && wol.prefix(6).allSatisfy { $0 == 255 }, "Wake-on-LAN header")
check(
  Array(wol.dropFirst(6))
    == Array(repeating: [UInt8(0), 17, 34, 51, 68, 85], count: 16).flatMap { $0 },
  "Wake-on-LAN repeated MAC")
check(
  [
    "", "00:00:00:00:00:00", "FF:FF:FF:FF:FF:FF", "01:11:22:33:44:55", "00:11:22:33:44:gg",
    "00:11:22:33:44",
  ].allSatisfy { (try? DeviceTarget.magicPacket($0)) == nil }, "reject malformed or group MAC")
let targetRow = Device(
  network: lan.interface, mac: "00:11:22:33:44:55", vendor: "Example", addresses: ["192.168.4.70"])
check(DeviceTarget(targetRow, networks: [lan]) != nil, "selected local device")
var outside = targetRow
outside.addresses = ["192.168.5.70"]
check(DeviceTarget(outside, networks: [lan]) == nil, "ignore other network")
outside.addresses = [LocalNetwork.ip(lan.address)]
check(DeviceTarget(outside, networks: [lan]) == nil, "exclude this Mac")
check(
  DeviceTarget.State.classify(0) == .open && DeviceTarget.State.classify(ECONNREFUSED) == .refused,
  "TCP reachability")
check(
  DeviceTarget.State.classify(ETIMEDOUT) == .timeout
    && DeviceTarget.State.classify(ENETUNREACH) == .unavailable,
  "distinguish timeout and routing failure")
if let peer = DeviceTarget(targetRow, networks: [lan]) {
  check(
    peer.finderURL(for: .files, result: .open)?.absoluteString == "smb://192.168.4.70",
    "SMB Finder URL for selected host")
  check(
    [nil, DeviceTarget.State.timeout, .unavailable, .refused].allSatisfy {
      peer.finderURL(for: .files, result: $0) == nil
    }, "no Finder shortcut without confirmed TCP 445")
  check(
    DeviceTarget.Service.allCases.filter { $0 != .files }.allSatisfy {
      peer.finderURL(for: $0, result: .open) == nil
    }, "ignore non-SMB services")
}
let multi = Device(network: lan.interface, mac: "00:01:02:03:04:05", vendor: "",
  addresses: ["192.168.4.2", "fe80::1", "192.168.4.70"])
let narrowed = lan.scoped(multi, range: sub)
check(narrowed?.addresses == ["fe80::1", "192.168.4.70"] && narrowed?.id == multi.id,
  "secondary IPv4 and stable device selection")
check(narrowed.flatMap { DeviceTarget($0, networks: [lan]) }?.ip == "192.168.4.70",
  "actions use in-range IP")
check(lan.scoped(multi, range: LocalSpan(lan, "192.168.4.8", "192.168.4.9")) == nil,
  "IPv6 alone cannot match an IPv4 subrange")
let enriched = Inventory.withBonjour([multi], names: ["192.168.4.2": ["Other"], "192.168.4.70": ["Disk"]],
  models: ["192.168.4.2": "Other", "192.168.4.70": "NAS"],
  ports: ["192.168.4.2": [80], "192.168.4.70": [445]]) { lan.scoped($0, range: sub) }
check(enriched.first?.names == ["Disk"] && enriched.first?.model == "NAS" && enriched.first?.ports == "445",
  "Bonjour metadata respects scope")
let ambiguous = Inventory.withBonjour([rows[0], duplicate], names: ["192.0.2.1": ["Disk"]],
  models: ["192.0.2.1": "NAS"], ports: ["192.0.2.1": [445]]) { $0.network == rows[0].network ? $0 : nil }
check(!ambiguous.isEmpty && ambiguous.allSatisfy { $0.names.isEmpty && $0.model.isEmpty && $0.ports.isEmpty },
  "ambiguous Bonjour metadata remains hidden after filtering")
check(DeviceQuery("  ").matches(multi) && DeviceQuery("192.168 -printer").matches(multi),
  "empty and negative queries")
print(count, "passed")
