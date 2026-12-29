import Foundation
import Network

struct Device: Identifiable {
  var network: String
  var mac: String
  var vendor: String
  var addresses = [String]()
  var names = [String]()
  var alias = ""
  var note = ""
  var dns = ""
  var mdns = ""
  var smb = SMBName("")
  var source = ""
  var model = ""
  var ports = ""
  var link = ""
  var seenLabel: String { confirmed?.formatted(date: .omitted, time: .standard) ?? "" }
  var webURL: URL? {
    guard let url = URL(string: link), let scheme = url.scheme?.lowercased(),
      ["http", "https"].contains(scheme), url.host != nil, url.user == nil, url.password == nil
    else { return nil }
    return url
  }
  var pingRank = 0
  var confirmed: Date?
  var isThisMac = false
  var localMAC: Bool { (UInt8(mac.prefix(2), radix: 16) ?? 0) & 2 != 0 }
  var displayName: String {
    [alias, mdns, dns, smb.name, names.first ?? ""].first(where: { !$0.isEmpty }) ?? ""
  }
  var id: String { network + "/" + (mac.isEmpty ? addresses.joined(separator: ",") : mac) }
  var title: String { displayName.isEmpty ? (vendor.isEmpty ? mac : vendor) : displayName }
  var v4: String { addresses.first { $0.contains(".") } ?? "" }
  var v6: String { addresses.first { $0.contains(":") } ?? "" }
  var fields: [String] {
    [
      network, mac, vendor, alias, note, addresses.joined(separator: " "),
      names.joined(separator: " "), dns, localMAC ? "Локальный MAC" : "",
      confirmed?.ISO8601Format() ?? "", mdns, smb.name, smb.group, model, ports, link, source,
    ]
  }
  func matches(_ query: String) -> Bool {
    var parts = [String]()
    var token = ""
    var quoted = false
    for ch in query {
      if ch == "\"" {
        quoted.toggle()
      } else if ch.isWhitespace && !quoted {
        if !token.isEmpty {
          parts.append(token)
          token = ""
        }
      } else {
        token.append(ch)
      }
    }
    if !token.isEmpty { parts.append(token) }
    let values = fields
    return parts.allSatisfy { part in
      let neg = part.hasPrefix("-") && part.count > 1
      let term = neg ? String(part.dropFirst()) : part
      let found = values.contains { $0.localizedCaseInsensitiveContains(term) }
      return neg ? !found : found
    }
  }
}

enum Inventory {
  static func withBonjour(_ devices: [Device], names: [String: Set<String>]) -> [Device] {
    let counts = Dictionary(devices.flatMap(\.addresses).map { ($0, 1) }, uniquingKeysWith: +)
    var result = devices.map { item in
      var row = item
      row.names = Set(row.addresses.filter { counts[$0] == 1 }.flatMap { names[$0] ?? [] }).sorted()
      return row
    }
    // Without a MAC we cannot safely attach a lasting alias or merge different addresses.
    for ip in names.keys.sorted() where counts[ip] == nil {
      result.append(
        Device(
          network: "Bonjour", mac: "", vendor: "Без MAC", addresses: [ip],
          names: (names[ip] ?? []).sorted()))
    }
    return result
  }

  static let vendors: [String: String] = {
    guard let url = Bundle.main.url(forResource: "vendors", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let map = try? JSONDecoder().decode([String: String].self, from: data)
    else { return [:] }
    return map
  }()
  static func parse(_ input: String, vendors: [String: String]) -> [Device] {
    var rows = [String: Device]()
    for line in input.split(whereSeparator: { $0.isNewline }) {
      let words = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
      guard words.count >= 3 else { continue }
      let v4 = words[2] == "at"
      if v4 && words.count < 6 { continue }
      let ip =
        v4
        ? words[1].trimmingCharacters(in: CharacterSet(charactersIn: "()"))
        : words[0].components(separatedBy: "%")[0]
      guard v4 ? IPv4Address(ip) != nil : IPv6Address(ip) != nil else { continue }
      let network = words[v4 ? 5 : 2]
      let octets = words[v4 ? 3 : 1].split(separator: ":", omittingEmptySubsequences: false)
      guard octets.count == 6,
        octets.allSatisfy({ (1...2).contains($0.count) && $0.allSatisfy(\.isHexDigit) })
      else { continue }
      let bytes = octets.compactMap { UInt8($0, radix: 16) }
      guard bytes.count == 6, bytes[0] & 1 == 0, bytes.contains(where: { $0 != 0 }) else {
        continue
      }
      let parts = bytes.map { String(format: "%02X", $0) }
      let mac = parts.joined(separator: ":")
      let vendor =
        bytes[0] & 2 != 0 ? "" : vendors[parts.prefix(3).joined()] ?? ""
      var row = Device(network: network, mac: mac, vendor: vendor)
      row = rows[row.id] ?? row
      if !row.addresses.contains(ip) { row.addresses.append(ip) }
      rows[row.id] = row
    }
    return rows.values.sorted { $0.id < $1.id }
  }
  static func read(_ name: String) throws -> String {
    let task = Process()
    let pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/" + name)
    task.arguments = ["-an"]
    task.standardOutput = pipe
    try task.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw CocoaError(.fileReadNoPermission) }
    return String(decoding: data, as: UTF8.self)
  }
  static func snapshot() throws -> [Device] {
    try parse(read("arp") + "\n" + read("ndp"), vendors: vendors)
  }
  static func csv(_ rows: [Device]) -> String {
    func quote(_ value: String) -> String {
      let danger =
        value.trimmingCharacters(in: .whitespacesAndNewlines).first.map { "=+-@".contains($0) }
        ?? false
      return "\"" + (danger ? "'" : "") + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    return
      "\u{feff}Interface,MAC,Vendor,Alias,Note,Addresses,Bonjour,DNS,MACType,LastConfirmed,mDNS,SMB,Workgroup,Model,AdvertisedTCP,URL,Reference\r\n"
      + rows.map { $0.fields.map(quote).joined(separator: ",") }.joined(separator: "\r\n")
  }
}
