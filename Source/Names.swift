import Foundation
import dnssd

struct SMBName {
  var name = ""
  var group = ""
  init(_ output: String) {
    for line in output.split(whereSeparator: { $0.isNewline }) {
      let parts = line.split(separator: ":", maxSplits: 1)
      guard parts.count == 2 else { continue }
      let value = parts[1].trimmingCharacters(in: .whitespaces)
      let key = parts[0].lowercased()
      if key.contains("workgroup") {
        group = value
      } else if key.contains("server") || key.contains("system name") {
        name = value
      }
    }
  }
  static func lookup(_ ip: String, on lan: LocalNetwork) async -> Self {
    guard lan.eligible, lan.contains(ip), LocalNetwork.current().contains(lan),
      LocalNetwork.ip(lan.address) != ip
    else { return Self("") }
    let task = Process()
    let pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/smbutil")
    task.arguments = ["status", ip]
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    return await withCheckedContinuation { continuation in
      task.terminationHandler = { p in
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        continuation.resume(
          returning: Self(p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : ""))
      }
      do { try task.run() } catch {
        continuation.resume(returning: Self(""))
        return
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + 4) {
        if task.isRunning { task.terminate() }
      }
    }
  }
}

final class MulticastName {
  var value = ""
  static func decode(_ data: [UInt8]) -> String? {
    var labels = [String]()
    var i = 0
    while i < data.count {
      let size = Int(data[i])
      i += 1
      if size == 0 {
        guard labels.last?.lowercased() == "local", labels.count > 1 else { return nil }
        return labels.joined(separator: ".")
      }
      guard size <= 63, i + size <= data.count,
        let s = String(bytes: data[i..<i + size], encoding: .utf8)
      else { return nil }
      labels.append(s)
      i += size
    }
    return nil
  }
  @MainActor static func resolve(_ ip: String, on lan: LocalNetwork) async -> String {
    let idx = if_nametoindex(lan.interface)
    guard idx > 0, lan.contains(ip) else { return "" }
    var ref: DNSServiceRef?
    let query = ip.split(separator: ".").reversed().joined(separator: ".") + ".in-addr.arpa."
    let box = MulticastName()
    let rc = DNSServiceQueryRecord(
      &ref, UInt32(kDNSServiceFlagsForceMulticast), idx, query, UInt16(kDNSServiceType_PTR),
      UInt16(kDNSServiceClass_IN),
      { _, flags, _, err, _, _, _, len, bytes, _, ptr in
        guard err == 0, flags & UInt32(kDNSServiceFlagsAdd) != 0, let bytes, let ptr,
          let name = MulticastName.decode(
            Array(UnsafeRawBufferPointer(start: bytes, count: Int(len))))
        else { return }
        Unmanaged<MulticastName>.fromOpaque(ptr).takeUnretainedValue().value = name
      }, Unmanaged.passUnretained(box).toOpaque())
    guard rc == 0, let ref else { return "" }
    defer {
      DNSServiceRefDeallocate(ref)
      withExtendedLifetime(box) {}
    }
    guard DNSServiceSetDispatchQueue(ref, .main) == 0 else { return "" }
    try? await Task.sleep(for: .seconds(3))
    return box.value
  }
}

// A one-time local lookup table, separate from live discovery. Never creates rows.
struct ReferenceLabel: Decodable {
  let model: String
  let smb: String
  let group: String
  static let all: [String: Self] = {
    guard
      let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("lanscaner/LanScan-reference.json"),
      let data = try? Data(contentsOf: url),
      let labels = try? JSONDecoder().decode([String: Self].self, from: data)
    else { return [:] }
    return labels
  }()
  func fill(_ row: inout Device) {
    var used = [String]()
    if !model.isEmpty && row.model.isEmpty {
      row.model = model
      used.append("модель")
    }
    if row.smb.name.isEmpty && !smb.isEmpty {
      row.smb.name = smb
      used.append("SMB")
    }
    if row.smb.name == smb && !group.isEmpty && row.smb.group.isEmpty {
      row.smb.group = group
      used.append("домен")
    }
    if !used.isEmpty { row.source = "Справочник LanScan · " + used.joined(separator: ", ") }
  }
}
