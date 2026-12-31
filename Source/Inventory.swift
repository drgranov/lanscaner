import Foundation
import Network

struct Device: Identifiable {
  var network: String
  var mac: String
  var vendor: String
  var addresses = [String]()
  var names = [String]()
  var linkedName = ""
  var linkedCount = 0
  var appleServices = [String]()
  var pastName = ""
  var pastModel = ""
  var nameForTable: String { displayName.isEmpty && !pastName.isEmpty ? "◷ " + pastName : displayName }
  var homeName = ""
  var alias = ""
  var note = ""
  var dhcp = ""
  var dhcpSource = ""
  var dns = ""
  var mdns = ""
  var smb = SMBName("")
  var smbService = ""
  var ssdp = ""
  var bonjourHost = ""
  var netbios = ""
  var source = ""
  var model = ""
  var modelSource = ""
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
  static func cleanLabel(_ value: String) -> String {
    let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
      .trimmingCharacters(in: CharacterSet(charactersIn: "."))
    guard !name.isEmpty, name.utf8.count <= 255,
      name.rangeOfCharacter(from: .controlCharacters) == nil,
      !["unknown", "localhost", "(null)", "none", "localhost.local"].contains(name.lowercased()),
      IPv4Address(name) == nil, IPv6Address(name) == nil else { return "" }
    return name
  }
  var identification: (value: String, origin: String) {
    let label = alias.trimmingCharacters(in: .whitespacesAndNewlines)
    if !label.isEmpty { return (label, "Вручную") }
    if !linkedName.isEmpty { return (linkedName, "Привязка MAC") }
    if !mdns.isEmpty { return (mdns, isThisMac ? "Этот Mac" : "mDNS") }
    if !dns.isEmpty { return (dns, "DNS") }
    if !netbios.isEmpty { return (netbios, "NetBIOS") }
    if !smbService.isEmpty { return (smbService, "SMB · Bonjour") }
    if !ssdp.isEmpty { return (ssdp, "SSDP") }
    if let name = names.first { return (name, "Bonjour") }
    if !dhcp.isEmpty { return (dhcp, dhcpSource) }
    if !smb.name.isEmpty { return (smb.name, source.contains("SMB") ? "Справочник LanScan" : "SMB") }
    return ("", "")
  }
  var displayName: String { identification.value }
  var id: String { network + "/" + (mac.isEmpty ? addresses.joined(separator: ",") : mac) }
  var title: String { displayName.isEmpty ? (vendor.isEmpty ? mac : vendor) : displayName }
  var v4: String { addresses.first { $0.contains(".") && !$0.contains(":") } ?? "" }
  var v6: String { addresses.first { $0.contains(":") } ?? "" }
  var fields: [String] {
    [
      network, mac, vendor, alias, note, addresses.joined(separator: " "),
      names.joined(separator: " "), dns, localMAC ? "Локальный MAC" : "",
      confirmed?.ISO8601Format() ?? "", mdns, smb.name, smb.group, model, ports, link, source, ssdp, netbios, smbService, identification.origin, dhcp, dhcpSource,
    ]
  }
  func matches(_ query: String) -> Bool {
    DeviceQuery(query).matches(self)
  }
}

struct DeviceQuery {
  private var terms: [(text: String, excluded: Bool)] = []
  init(_ query: String) {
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
    terms = parts.map { part in
      let excluded = part.hasPrefix("-") && part.count > 1
      return (excluded ? String(part.dropFirst()) : part, excluded)
    }
  }
  func matches(_ device: Device) -> Bool {
    guard !terms.isEmpty else { return true }
    let fields = device.fields + [device.homeName, device.homeHint, device.pastName, device.pastModel, device.appleHint, device.confidenceTitle, device.linkedName]
    return terms.allSatisfy { term in
      fields.contains { $0.localizedCaseInsensitiveContains(term.text) } != term.excluded
    }
  }
}

enum Inventory {
  static func owners(_ devices: [Device]) -> [String: Int] {
    Dictionary(devices.flatMap(\.addresses).map { ($0, 1) }, uniquingKeysWith: +)
  }

  static func respondingIDs(_ local: [Device], answers: Set<String>) -> Set<String> {
    let counts = owners(local)
    return Set(local.filter { row in
      row.addresses.contains { counts[$0] == 1 && answers.contains($0) }
    }.map(\.id))
  }

  static func withBonjour(
    _ devices: [Device], names: [String: Set<String>], models: [String: String] = [:],
    ports: [String: Set<Int>] = [:], hosts: [String: String] = [:],
    shares: [String: String] = [:], appleServices: [String: Set<String>] = [:],
    descriptions: [String: SSDP.Label] = [:], scope: (Device) -> Device? = { $0 }
  ) -> [Device] {
    // Count before filtering so a hidden interface cannot make an ambiguous IP appear unique.
    let counts = owners(devices)
    var candidates = devices
    for ip in names.keys.sorted() where counts[ip] == nil {
      candidates.append(Device(network: "Bonjour", mac: "", vendor: "Без MAC", addresses: [ip]))
    }
    return candidates.compactMap { item in
      guard var row = scope(item) else { return nil }
      let unique = row.addresses.filter { counts[$0, default: 0] <= 1 }
      row.appleServices = Set(unique.flatMap { appleServices[$0] ?? [] }).sorted()
      row.bonjourHost = unique.compactMap { hosts[$0] }.first ?? ""
      row.smbService = unique.compactMap { shares[$0] }.first ?? ""
      if let info = unique.compactMap({ descriptions[$0] }).first {
        row.ssdp = info.name
        row.model = info.model
        if !info.model.isEmpty { row.modelSource = "SSDP" }
      }
      row.names = Set(unique.flatMap { names[$0] ?? [] }).sorted()
      if let model = unique.compactMap({ models[$0] }).first { row.model = model; row.modelSource = "Bonjour" }
      row.ports = Set(unique.flatMap { ports[$0] ?? [] }).sorted().map(String.init)
        .joined(separator: ", ")
      return row
    }
  }

  static let vendors: [String: String] = {
    guard let url = Bundle.main.url(forResource: "vendors", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let map = try? JSONDecoder().decode([String: String].self, from: data)
    else { return [:] }
    return map
  }()
  static func manufacturer(_ mac: String, vendors: [String: String]) -> String {
    let key = mac.replacingOccurrences(of: ":", with: "").uppercased()
    guard key.count == 12, let first = UInt8(key.prefix(2), radix: 16), first & 3 == 0 else { return "" }
    for length in [9, 7, 6] {
      if let name = vendors[String(key.prefix(length))] { return name }
    }
    return ""
  }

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
      let vendor = manufacturer(mac, vendors: vendors)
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
      "\u{feff}Interface,MAC,Vendor,Alias,Note,Addresses,Bonjour,DNS,MACType,LastConfirmed,mDNS,SMB,Workgroup,Model,AdvertisedTCP,URL,Reference,SSDP,NetBIOS,SMBService,NameSource,DHCP,DHCPSource\r\n"
      + rows.map { $0.fields.map(quote).joined(separator: ",") }.joined(separator: "\r\n")
  }
}

extension Device {
  var homeHint: String {
    guard !isThisMac else { return "" }
    for (source, value) in [("Модель", model), ("SSDP", ssdp), ("DNS", dns),
                             ("mDNS", mdns), ("DHCP", dhcp)] + names.map({ ("Bonjour", $0) }) {
      let label = value.lowercased().replacingOccurrences(of: "_", with: "-")
      for (prefix, kind) in [("dreame-vacuum", "Робот-пылесос Dreame"),
        ("roborock-vacuum", "Робот-пылесос Roborock"), ("yandex.station", "Яндекс Станция"),
        ("yandex-station", "Яндекс Станция"), ("smart tv", "Телевизор"),
        ("domofon", "Домофон"), ("shelly", "Shelly"), ("yeelink.light", "Освещение Yeelight"),
        ("philips hue", "Philips Hue"), ("homeassistant", "Home Assistant")] {
        if label.hasPrefix(prefix) { return kind + " · " + source }
      }
    }
    return ""
  }
}

extension Device {
  var appleHint: String {
    guard !isThisMac else { return "" }
    var labels = [mdns] + names
    if modelSource == "Bonjour" { labels.append(model) }
    for label in labels {
      let lower = label.lowercased()
      for family in ["iPhone", "iPad", "MacBook", "HomePod", "AppleTV", "Apple Watch"] {
        let prefix = family.lowercased()
        if lower.hasPrefix(prefix), lower.dropFirst(prefix.count).first?.isLetter != true {
          return family + " · Bonjour/mDNS"
        }
      }
    }
    return appleServices.isEmpty ? "" : "Совместимые службы · " + appleServices.joined(separator: ", ")
  }

  var confidence: String {
    if isThisMac || !alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !linkedName.isEmpty {
      return "confirmed"
    }
    if !displayName.isEmpty || !model.isEmpty || !appleHint.isEmpty || !homeName.isEmpty
      || !pastName.isEmpty || !pastModel.isEmpty { return "probable" }
    return "unknown"
  }
  var confidenceTitle: String {
    switch confidence {
    case "confirmed": "Подтверждено"
    case "probable": "Предположительно"
    default: "Неизвестно"
    }
  }
}
