import Foundation

struct DHCPTable: Sendable {
  struct Entry: Sendable {
    let name: String
    let source: String
    let expires: Int64
  }
  let network: LocalNetwork
  private var leaseExpiry = [String: Int64]()
  private var reserved = Set<String>()
  private var mappings = [String: Entry]()
  private(set) var leases = 0
  private(set) var reservations = 0

  private static func key(_ mac: String, _ ip: String) -> String? {
    let parts = mac.split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 6, parts.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isHexDigit) }),
          mac != "00:00:00:00:00:00", let byte = UInt8(parts[0], radix: 16), byte & 1 == 0,
          let address = LocalNetwork.value(ip), LocalNetwork.ip(address) == ip else { return nil }
    return mac.uppercased() + "/" + ip
  }

  init(_ text: String, network: LocalNetwork, now: Int64 = Int64(Date().timeIntervalSince1970)) {
    self.network = network
    var fields = [String: [String: String]]()
    var isStatic = false
    var addressed = Set<String>()
    var ambiguous = Set<String>()
    for line in text.split(whereSeparator: \.isNewline) {
      if line == "__STATIC__" { isStatic = true; continue }
      if isStatic {
        let pair = line.split(separator: "=", maxSplits: 1)
        guard pair.count == 2, pair[0].hasPrefix("dhcp.") else { continue }
        let value = String(pair[1]).trimmingCharacters(in: CharacterSet(charactersIn: "'"))
        if value == "host", pair[0].split(separator: ".").count == 2 {
          fields[String(pair[0])] = [:]
        } else if let dot = pair[0].lastIndex(of: ".") {
          let section = String(pair[0][..<dot])
          let option = String(pair[0][pair[0].index(after: dot)...])
          fields[section]?[option] = value
        }
        continue
      }
      let parts = line.split(whereSeparator: \.isWhitespace)
      guard parts.count >= 4, let expiry = Int64(parts[0]), expiry == 0 || expiry > now,
            let key = Self.key(String(parts[1]), String(parts[2])) else { continue }
      leases += 1
      leaseExpiry[key] = expiry
      let name = Self.clean(String(parts[3]))
      if !name.isEmpty {
        if let old = mappings[key], old.name != name { ambiguous.insert(key) }
        mappings[key] = Entry(name: name, source: "DHCP · OpenWrt", expires: expiry)
      }
    }
    for item in fields.values {
      guard let ip = item["ip"], let mac = item["mac"], let key = Self.key(mac, ip) else { continue }
      reservations += 1
      reserved.insert(key)
      let name = Self.clean(item["name"] ?? "")
      guard !name.isEmpty else { continue }
      if !addressed.insert(key).inserted && mappings[key]?.name != name { ambiguous.insert(key) }
      mappings[key] = Entry(name: name, source: "DHCP · привязка OpenWrt", expires: 0)
    }
    for key in ambiguous { mappings[key] = nil }
  }

  private static func clean(_ raw: String) -> String {
    guard raw != "*", raw != "-", !raw.contains("'") else { return "" }
    return Device.cleanLabel(raw)
  }

  func status(for row: Device, now: Int64 = Int64(Date().timeIntervalSince1970)) -> String {
    guard network.interface == row.network, !row.mac.isEmpty else { return "unavailable" }
    let keys = row.addresses.filter(network.contains).compactMap { Self.key(row.mac, $0) }
    guard !keys.isEmpty else { return "unavailable" }
    let named = match(row, now: now) != nil
    if keys.contains(where: reserved.contains) { return named ? "reserved" : "reservedWithoutName" }
    if keys.contains(where: { key in
      guard let expiry = leaseExpiry[key] else { return false }
      return expiry == 0 || expiry > now
    }) { return named ? "leased" : "leasedWithoutName" }
    return "noMatch"
  }

  func match(_ row: Device, now: Int64 = Int64(Date().timeIntervalSince1970)) -> Entry? {
    guard row.network == network.interface else { return nil }
    let matches = row.addresses.compactMap { ip -> Entry? in
      guard network.contains(ip), let key = Self.key(row.mac, ip), let item = mappings[key],
            item.expires == 0 || item.expires > now else { return nil }
      return item
    }
    guard Set(matches.map(\.name)).count == 1 else { return nil }
    return matches.first
  }

  enum ReadError: String, LocalizedError {
    case profile = "Нет локального SSH-профиля OpenWrt"
    case unavailable = "Нет доступа к DHCP. Проверьте сеть и ключи SSH."
    case invalid = "Неполный ответ OpenWrt"
    var errorDescription: String? { rawValue }
  }

  // An empty lease file is valid. A login page or an error string is not a lease file.
  static func fromLeases(_ leases: String, network: LocalNetwork, reservations: String = "") throws -> Self {
    let lines = leases.split(whereSeparator: \.isNewline)
    guard leases.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || lines.contains(where: { line in
      let fields = line.split(whereSeparator: \.isWhitespace)
      return fields.count >= 4 && Int64(fields[0]) != nil && LocalNetwork.value(String(fields[2])) != nil
    }) else { throw ReadError.invalid }
    guard !lines.contains("__STATIC__") else { throw ReadError.invalid }
    return Self(leases + "\n__STATIC__\n" + reservations, network:network)
  }

  static func read(network: LocalNetwork, gateway: String, username: String = "root") throws -> Self {
    guard network.eligible, network.contains(gateway), let number = LocalNetwork.value(gateway),
          LocalNetwork.ip(number) == gateway, LocalNetwork.current().contains(network)
    else { throw ReadError.unavailable }
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
    let key = dir.appendingPathComponent("openwrt_dot_ed25519").path
    let hosts = dir.appendingPathComponent("openwrt_dot_known_hosts").path
    guard [key, hosts].allSatisfy(FileManager.default.isReadableFile) else { throw ReadError.profile }
    let ssh = Process()
    ssh.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
    let command = #"cat /tmp/dhcp.leases && echo __STATIC__ && uci -q show dhcp | grep -E "^dhcp\.[^.]+(=host|\.(mac|ip|name)=)" ; echo __END__"#
    ssh.arguments = ["-F", "/dev/null", "-T", "-n", "-i", key, "-o", "UserKnownHostsFile=" + hosts,
      "-o", "GlobalKnownHostsFile=/dev/null", "-o", "StrictHostKeyChecking=yes",
      "-o", "IdentitiesOnly=yes", "-o", "IdentityAgent=none", "-o", "BatchMode=yes",
      "-o", "ConnectTimeout=4", "-o", "UpdateHostKeys=no", "-o", "ClearAllForwardings=yes",
      username + "@" + gateway, command]
    let pipe = Pipe()
    ssh.standardOutput = pipe
    ssh.standardError = FileHandle.nullDevice
    ssh.standardInput = FileHandle.nullDevice
    try ssh.run()
    DispatchQueue.global().asyncAfter(deadline: .now() + 7) { if ssh.isRunning { ssh.terminate() } }
    let reader = pipe.fileHandleForReading
    defer { try? reader.close(); if ssh.isRunning { ssh.terminate() } }
    var data = Data()
    while let chunk = try reader.read(upToCount: 16384), !chunk.isEmpty {
      guard data.count + chunk.count <= 524288 else { throw ReadError.invalid }
      data.append(chunk)
    }
    ssh.waitUntilExit()
    guard ssh.terminationStatus == 0 else { throw ReadError.unavailable }
    let text = String(decoding: data, as: UTF8.self)
    let sections = text.components(separatedBy: "__STATIC__\n")
    guard sections.count == 2, text.hasSuffix("__END__\n") else { throw ReadError.invalid }
    return try fromLeases(sections[0], network: network, reservations: sections[1])
  }
}
