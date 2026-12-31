import Foundation

// Index only visible identities from the exact interface and range. IP alone is not an identity.
struct IdentityHistory {
  struct Evidence {
    var observations = 0
    var replies = 0
    var firstSeen: Date
    var lastReply: Date?
    var priorName: String?
    var namedAt: Date?
  }
  private var byMAC = [String: Evidence]()
  private(set) var scans = 0

  init(_ records: [ScanRecord], scope: String) {
    for scan in records where scan.scope == scope {
      scans += 1
      for entry in scan.entries where entry.id.contains(":") {
        var evidence = byMAC[entry.id] ?? Evidence(firstSeen: scan.date)
        evidence.observations += 1
        evidence.firstSeen = min(evidence.firstSeen, scan.date)
        if entry.replied {
          evidence.replies += 1
          evidence.lastReply = max(evidence.lastReply ?? scan.date, scan.date)
        }
        if !entry.name.isEmpty && scan.date > (evidence.namedAt ?? .distantPast) {
          evidence.priorName = entry.name
          evidence.namedAt = scan.date
        }
        byMAC[entry.id] = evidence
      }
    }
  }

  func fields(for row: Device, dhcp: DHCPTable?) -> [String: Any] {
    var fields: [String: Any] = [
      "macKind": row.mac.isEmpty ? "missing" : row.localMAC ? "local" : "global",
      "dhcpStatus": dhcp?.status(for: row) ?? "unavailable",
      "modelSource": row.model.isEmpty ? "" : row.isThisMac ? "macOS"
        : row.source.contains("модель") ? "LanScan" : row.modelSource
    ]
    fields["confidence"] = row.confidence
    fields["linkedMACCount"] = row.linkedCount
    if !row.linkedName.isEmpty { fields["bindingName"] = row.linkedName }
    if !row.appleHint.isEmpty { fields["appleHint"] = row.appleHint }
    if !row.appleServices.isEmpty { fields["appleServices"] = row.appleServices }
    let home = ["catalogName": row.homeName, "hint": row.homeHint].filter { !$0.value.isEmpty }
    if !home.isEmpty { fields["smartHome"] = home }
    let labels = ["dns": row.dns, "mdns": row.mdns, "netbios": row.netbios,
                  "smbService": row.smbService, "ssdp": row.ssdp, "dhcp": row.dhcp]
    fields["labels"] = labels.filter { !$0.value.isEmpty }
    if !row.names.isEmpty { fields["bonjour"] = Array(row.names.prefix(5)) }
    if let evidence = byMAC[row.mac] {
      var history: [String: Any] = ["scans": scans, "observations": evidence.observations,
        "replies": evidence.replies, "firstSeen": evidence.firstSeen.ISO8601Format()]
      if let date = evidence.lastReply { history["lastReply"] = date.ISO8601Format() }
      if row.displayName.isEmpty, let prior = evidence.priorName, let date = evidence.namedAt {
        history["previousName"] = prior
        history["namedAt"] = date.ISO8601Format()
      }
      fields["history"] = history
    }
    return fields
  }
}

struct HomeCatalog {
  let entries: [String: String]

  static func key(_ value: String) -> String? {
    let compact = value.lowercased().filter { $0 != ":" && $0 != "-" }
    guard compact.count == 12, compact.allSatisfy({ $0.isASCII && $0.isHexDigit }),
      compact != "000000000000", let first = UInt8(compact.prefix(2), radix: 16), first & 1 == 0
    else { return nil }
    return compact
  }

  init(data: Data) throws {
    let json = try JSONSerialization.jsonObject(with: data)
    let registry = (json as? [String: Any])?["data"] as? [String: Any]
    guard let rows = (registry?["devices"] ?? json) as? [[String: Any]] else {
      throw CocoaError(.fileReadCorruptFile)
    }
    var index = [String: Set<String>]()
    for row in rows where row["disabled_by"] == nil || row["disabled_by"] is NSNull {
      let name = ["name_by_user", "name"].compactMap { row[$0] as? String }
        .map(Device.cleanLabel).first { !$0.isEmpty }
      guard let name else { continue }
      var addresses = (row["connections"] as? [[String]] ?? []).compactMap {
        $0.count == 2 && $0[0] == "mac" ? $0[1] : nil
      }
      if let mac = row["mac"] as? String { addresses.append(mac) }
      for mac in addresses {
        if let key = Self.key(mac) { index[key, default: []].insert(name) }
      }
    }
    entries = index.compactMapValues { $0.count == 1 ? $0.first : nil }
    guard !entries.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
  }
}
