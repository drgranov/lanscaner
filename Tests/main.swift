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
  check(peer.terminalURL(for: .remote, result: .open)?.absoluteString == "ssh://192.168.4.70:22", "Terminal uses selected IPv4 and port only")
  check(DeviceTarget.Service.allCases.filter { $0 != .remote }.allSatisfy {
    peer.terminalURL(for: $0, result: .open) == nil
  }, "Terminal only for SSH")
  check([nil, DeviceTarget.State.timeout, .unavailable, .refused].allSatisfy {
    peer.terminalURL(for: .remote, result: $0) == nil
  }, "no Terminal action without an open SSH port")
  check(peer.browserURL(for: .web, result: .open)?.absoluteString == "http://192.168.4.70:80/", "HTTP click targets selected IP and port")
  check(peer.browserURL(for: .secureWeb, result: .open)?.absoluteString == "https://192.168.4.70:443/", "HTTPS click preserves TLS")
  check(peer.browserURL(for: .printer, result: .open)?.absoluteString == "http://192.168.4.70:631/", "IPP web interface uses port 631")
  check(peer.browserURL(for: .files, result: .open) == nil && peer.browserURL(for: .remote, result: .open) == nil, "no browser for SMB or SSH")
  check(DeviceTarget.Service.allCases.allSatisfy { service in
    [nil, DeviceTarget.State.timeout, .unavailable, .refused].allSatisfy { peer.browserURL(for: service, result: $0) == nil }
  }, "only successful checks allow browser links")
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
let standardPTR = [3] + Array("nas".utf8) + [3] + Array("lan".utf8) + [0]
check(MulticastName.decode(standardPTR, multicast: false) == "nas.lan"
      && MulticastName.decode(standardPTR) == nil, "separate DNS and mDNS PTR")
check(Device.cleanLabel("192.0.2.7").isEmpty && Device.cleanLabel("bad\nname").isEmpty,
      "numeric address and multiline name rejected")
let nb = SMBName("NetBIOS name: Office\nDomain: HOUSE\nServer error: failed")
check(nb.name == "Office" && nb.group == "HOUSE", "NetBIOS and domain labels")
let response = "HTTP/1.1 200 OK\r\nST: upnp:rootdevice\r\nLocation: http://192.0.2.1:8000/device.xml\r\n\r\n"
check(SSDP.location(response, sender: "192.0.2.1")?.port == 8000, "SSDP sender verified")
check(SSDP.location(response, sender: "192.0.2.2") == nil, "ignore cross-device URL")
check(SSDP.location(response.replacingOccurrences(of: "//", with: "//test@"), sender: "192.0.2.1") == nil,
      "ignore SSDP userinfo")
let xml = "<root xmlns='urn:schemas-upnp-org:device-1-0'><device><friendlyName>Home &amp; Media</friendlyName><modelName>Player</modelName></device></root>"
let label = SSDP.label(Data(xml.utf8))
check(label?.name == "Home & Media" && label?.model == "Player", "root device label")
check(SSDP.label(Data(("<!DOCTYPE root>" + xml).utf8)) == nil, "SSDP ignores DTD")
let map = ["192.0.2.1": SSDP.Label(name: "Disk", model: "Box")]
var single = Inventory.withBonjour([rows[0]], names: [:], descriptions: map)[0]
single.alias = ""
check(single.displayName == "Disk" && single.identification.origin == "SSDP", "SSDP source")
check(Inventory.withBonjour([rows[0], duplicate], names: [:], descriptions: map)
      .allSatisfy { $0.ssdp.isEmpty }, "never attribute ambiguous SSDP responses")
let share = Inventory.withBonjour([rows[0]], names: [:], shares: ["192.0.2.1":"Library"])[0]
check(share.smbService == "Library", "SMB service linked by address")
let leaseRow = Device(network: "en0", mac: "02:11:AA:BB:CC:DD", vendor: "", addresses: ["192.168.4.9"])
let leaseLine = "200 02:11:aa:bb:cc:dd 192.168.4.9 HomeKit *"
let staticRow = """
__STATIC__
dhcp.@host[13]=host
dhcp.@host[13].name='Door'
dhcp.@host[13].mac='02:11:AA:BB:CC:DD'
dhcp.@host[13].ip='192.168.4.9'
__END__
"""
func mapped(_ text: String, _ row: Device = leaseRow) -> String? {
  DHCPTable(text, network: lan, now: 100).match(row, now: 100)?.name
}
check(mapped(leaseLine) == "HomeKit", "DHCP active lease")
check(mapped(leaseLine.replacingOccurrences(of: "200 ", with: "100 ")) == nil, "DHCP expired lease")
check(mapped(leaseLine.replacingOccurrences(of: "HomeKit", with: "*")) == nil, "DHCP missing name")
check(mapped(staticRow) == "Door", "DHCP static reservation")
check(mapped(leaseLine + "\n" + staticRow) == "Door", "DHCP reservation priority")
check(mapped(staticRow.replacingOccurrences(of: ".4.9", with: ".4.8")) == nil, "DHCP wrong IP")
check(mapped(leaseLine.replacingOccurrences(of: "cc:dd", with: "cc:ee")) == nil, "DHCP wrong MAC")
var otherNIC = leaseRow
otherNIC.network = "en1"
check(mapped(staticRow, otherNIC) == nil, "DHCP wrong interface")
check(mapped(leaseLine + "\n" + leaseLine.replacingOccurrences(of: "HomeKit", with: "Old")) == nil, "DHCP conflict")
var annotated = leaseRow
annotated.dhcp = "Door"
annotated.dhcpSource = "DHCP"
annotated.alias = "Mine"
check(annotated.displayName == "Mine", "DHCP preserves alias")
let emptyLease = DHCPTable(leaseLine.replacingOccurrences(of: "HomeKit", with: "*"), network: lan, now: 100)
check(emptyLease.status(for: leaseRow, now: 100) == "leasedWithoutName", "DHCP unnamed lease")
check(emptyLease.status(for: leaseRow, now: 200) == "noMatch", "DHCP stale evidence")
check(emptyLease.status(for: otherNIC, now: 100) == "unavailable", "DHCP excludes other interface")
let oldRecord = ScanRecord(id: UUID(), date: Date(), scope: "test", seconds: 1,
  entries: [.init(id: leaseRow.mac, name: "Old name", ip: "192.168.4.12", replied: true)])
let indexed = IdentityHistory([oldRecord], scope: "test")
let clues = indexed.fields(for: leaseRow, dhcp: nil)
check(clues["macKind"] as? String == "local", "locally assigned MAC")
check((clues["history"] as? [String: Any])?["previousName"] as? String == "Old name"
  && leaseRow.displayName.isEmpty, "historical name stays a hint")
check(IdentityHistory([oldRecord], scope: "other").fields(for: leaseRow, dhcp: nil)["history"] == nil,
      "no cross-network history")
var replacement = leaseRow
replacement.mac = "00:11:22:33:44:55"
check(indexed.fields(for: replacement, dhcp: nil)["history"] == nil, "no IP-only history")
replacement.note = "do not expose"
replacement.link = "https://private.invalid"
let encodedClues = try JSONSerialization.data(withJSONObject: indexed.fields(for: replacement, dhcp: nil))
check(!String(decoding: encodedClues, as: UTF8.self).contains("private.invalid")
  && !String(decoding: encodedClues, as: UTF8.self).contains("do not expose"), "identity privacy")
let homeData = Data(#"{"data":{"devices":[{"connections":[["mac","02:11:22:33:44:55"]],"name":"Device","name_by_user":"Кухня"},{"connections":[["zigbee","AA:11:22:33:44:55"]],"name":"Other"}]}}"#.utf8)
let home = try HomeCatalog(data: homeData)
check(home.entries == ["021122334455":"Кухня"], "home registry override and non MAC exclusion")
let homeList = try HomeCatalog(data: Data(#"[{"mac":"02-11-22-33-44-55","name":"TV"},{"mac":"021122334455","name":"Other"},{"mac":"AA:00:00:00:00:01","name":"Light"}]"#.utf8))
check(homeList.entries == ["aa0000000001":"Light"], "home conflicting names omitted")
check(HomeCatalog.key("ff:ff:ff:ff:ff:ff") == nil && HomeCatalog.key("192.168.1.1") == nil, "home invalid keys")
var appliance = Device(network: "en0", mac: "02:11:22:33:44:55", vendor: "Hikvision")
check(appliance.homeHint.isEmpty, "home no guess by vendor")
appliance.model = "Yandex.Station-123"
appliance.homeName = "Кухня"
check(appliance.homeHint.contains("Станция") && appliance.displayName.isEmpty, "home hint separate from name")
check(DeviceQuery("Кухня").matches(appliance), "home search")
let smart = indexed.fields(for: appliance, dhcp: nil)["smartHome"] as? [String:String]
check(smart?["catalogName"] == "Кухня", "home MCP")
let testVendors = ["000102": "Large", "000102A": "Medium", "000102ABC": "Small", "020102": "Wrong"]
check(Inventory.manufacturer("00:01:02:ab:cd:00", vendors: testVendors) == "Small", "registry 36 bits")
check(Inventory.manufacturer("00:01:02:ac:cd:00", vendors: testVendors) == "Medium", "registry 28 bits")
check(Inventory.manufacturer("00:01:02:bb:cd:00", vendors: testVendors) == "Large", "registry 24 bits")
check(Inventory.manufacturer("02:01:02:ab:cd:00", vendors: testVendors).isEmpty, "registry private MAC")
let header065 = "Registry,Assignment,Organization Name,Organization Address\r\n"
let csv065 = Data((header065 + "MA-M,000102A,\"A, B\",Somewhere\r\n").utf8)
let parsed065 = try VendorRegistry.medium.parse(csv065)
check(parsed065["000102A"] == "A, B", "registry CSV quotes and leading zero")
check((try? VendorRegistry.large.parse(csv065)) == nil, "registry wrong source")
check((try? VendorRegistry.large.parse(Data("<html>".utf8))) == nil, "registry HTML rejection")
let folder065 = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
defer { try? FileManager.default.removeItem(at: folder065) }
let fixture065 = header065 + (0..<3100).map { String(format: "MA-M,%07X,Brand,Location\r\n", $0) }.joined()
let snapshot065 = try VendorRegistry.medium.install(Data(fixture065.utf8), in: folder065, previousCount: 0)
check(VendorRegistry.medium.load(in: folder065)?.entries == snapshot065.entries, "registry persisted")
check((try? VendorRegistry.medium.install(csv065, in: folder065, previousCount: 3100)) == nil
  && VendorRegistry.medium.load(in: folder065)?.entries.count == 3100, "registry failed update preserves cache")
let part = VendorRegistry.Chunk(range: 10..<20, total: 30, tag: "rev1")
func reply066(_ tag: String, _ status: Int, _ content: String = "bytes 10-19/30") -> HTTPURLResponse {
  HTTPURLResponse(url: VendorRegistry.large.url, statusCode: status, httpVersion: nil,
    headerFields: ["ETag":tag, "Content-Range":content])!
}
check(part.accepts(reply066("rev1",206), size:10), "registry verified range")
check(!part.accepts(reply066("rev2",206), size:10), "registry stale revision")
check(!part.accepts(reply066("rev1",200), size:10), "registry unexpected full response")
check(!part.accepts(reply066("rev1",206), size:9), "registry truncated range")
check(!part.accepts(reply066("rev1",206,"bytes 20-29/30"), size:10), "registry wrong range")
for (fast, wait) in [(true, "350"), (false, "1000")] {
  let args = lan.pingArguments(for: "192.168.4.9", fast: fast)
  check(args.suffix(5) == ["-W", wait, "-t", "1", "192.168.4.9"], "ping response window " + wait + " ms")
}
let deadline066 = PingDeadline()
check(deadline066.received(exit: true, status: 0) && !deadline066.received(exit: false, status: 0), "only normal ping exit")
deadline066.expire()
check(!deadline066.received(exit: true, status: 0), "forced ping exit never counted")
var handset = Device(network: "en0", mac: "06:11:22:33:44:55", vendor: "", addresses: ["192.0.2.1"])
check(handset.localMAC && handset.confidence == "unknown" && handset.appleHint.isEmpty, "private address alone not an Apple hint")
handset.appleServices = ["AirPlay"]
check(handset.confidence == "probable" && !handset.appleHint.contains("iPhone"), "compatible service alone not iPhone")
handset.mdns = "iPhone-Test.local"
check(handset.appleHint.contains("iPhone") && handset.confidence == "probable", "mDNS hint")
handset.mdns = ""
handset.appleServices = []
handset.linkedName = "Phone"
handset.linkedCount = 2
let proof = indexed.fields(for: handset, dhcp: nil)
check(handset.displayName == "Phone" && handset.confidence == "confirmed" && proof["linkedMACCount"] as? Int == 2 && proof["confidence"] as? String == "confirmed", "MCP explicit binding")
handset.alias = "Override"
check(handset.displayName == "Override", "individual alias wins")
check(ScanRecord.capture([handset], answers: [], ownIP: "192.0.2.2").first?.name == "", "manual identity not observed as network evidence")
var book = ScanArchive()
let previousMAC = "02:11:22:33:44:55"
let otherMAC = "02:11:22:33:44:56"
check(book.bind(scope: "test", mac: handset.mac, name: "Phone", members: [handset.mac, previousMAC]), "manual MAC history")
check(book.binding(previousMAC, in: "test")?.id == book.binding(handset.mac, in: "test")?.id && book.binding(handset.mac, in: "other") == nil, "same scope only")
check(!book.bind(scope: "test", mac: otherMAC, name: "X", members: [previousMAC,otherMAC]), "reject conflicting bindings")
check(!book.bind(scope: "test", mac: "192.0.2.1", name: "X", members: ["192.0.2.1"]), "reject IP binding")
let historyFile = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "scans.json")
try book.write(historyFile)
var savedBook = try ScanArchive.read(historyFile)
check(savedBook.binding(handset.mac, in: "test")?.macs.count == 2, "binding persistence before first scan")
savedBook.unbind(scope: "test", mac: previousMAC)
check(savedBook.binding(handset.mac, in: "test") == nil, "unlink group")
try ScanArchive().write(historyFile)
let conflictIP = "192.0.2.21"
let uniqueIP = "192.0.2.22"
let ownerA = Device(network: "en0", mac: "02:00:00:00:00:11", vendor: "", addresses: [conflictIP, uniqueIP])
let ownerB = Device(network: "en1", mac: "02:00:00:00:00:22", vendor: "", addresses: [conflictIP])
let scopedOwners = Inventory.withBonjour([ownerA,ownerB], names: [:],
    appleServices: [conflictIP:["AirPlay"], uniqueIP:["RAOP"]]) { $0.network == "en0" ? $0 : nil }
check(scopedOwners.count == 1 && scopedOwners.first?.appleServices == ["RAOP"], "Apple services scoped after resolving address conflicts")
var secondOwner = ownerB
secondOwner.network = "en0"
check(Inventory.respondingIDs([ownerA,secondOwner], answers: [conflictIP]).isEmpty, "one ping cannot identify two devices")
check(Inventory.respondingIDs([ownerA,secondOwner], answers: [uniqueIP,conflictIP]) == [ownerA.id], "reply on a unique second address")
var blank = ownerA
blank.alias = "  "
check(blank.displayName.isEmpty && blank.confidence == "unknown", "blank alias is not an identity")
blank.mdns = "Tablet.local"
check(blank.displayName == blank.mdns && blank.confidence == "probable", "blank alias preserves observed name")
let signedMAC = "+2:11:22:33:44:55"
check(!book.bind(scope:"test", mac:signedMAC, name:"Fake", members:[signedMAC]), "signed MAC octet rejected")
check(ServiceProfile.quick.services.count == 5 && ServiceProfile.extended.services.count == 7, "profiles")
check(ServiceProfile.router.services == [.web,.secureWeb], "router web only")
var baseline = ServiceRun(id:UUID(),date:Date(),profile:"quick",address:"192.168.4.70",samples:[ServiceSample(port:445,state:.open,ms:1)])
var failedService = ServiceRun(id:UUID(),date:Date(),profile:"nas",address:"192.168.4.70",samples:[ServiceSample(port:445,state:.refused,ms:2)])
failedService.compare([baseline])
check(failedService.samples[0].lost,"loss after profile change")
var repeated = failedService
repeated.compare([failedService,baseline])
check(!repeated.samples[0].lost && !repeated.samples[0].changed,"no duplicate notification")
check(ServiceRun.csv([failedService]).contains("445,Отказ,2.0,Доступен"),"service CSV")
print(count, "passed")
