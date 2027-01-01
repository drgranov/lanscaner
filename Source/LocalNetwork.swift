import Foundation
import Synchronization

final class PingDeadline: Sendable {
  private let expired = Mutex(false)
  func expire() { expired.withLock { $0 = true } }
  func received(exit: Bool, status: Int32) -> Bool {
    exit && status == 0 && expired.withLock { !$0 }
  }
}
import IOKit
import Network

struct LocalNetwork: Equatable, Sendable, Identifiable {
  var id: String { label }
  let interface: String
  let address: UInt32
  let mask: UInt32

  static func value(_ ip: String) -> UInt32? {
    IPv4Address(ip)?.rawValue.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
  }
  static func ip(_ n: UInt32) -> String {
    [24, 16, 8, 0].map { String((n >> $0) & 255) }.joined(separator: ".")
  }
  var first: UInt32 { (address & mask) &+ 1 }
  var last: UInt32 { (address | ~mask) &- 1 }
  var label: String { interface + "  ·  " + Self.ip(first) + " – " + Self.ip(last) }
  func contains(_ ip: String) -> Bool {
    guard let n = Self.value(ip) else { return false }
    return n >= first && n <= last
  }
  var eligible: Bool {
    let home = address >> 24 == 10 || address >> 20 == 0xAC1 || address >> 16 == 0xC0A8
    return home && interface.hasPrefix("en") && mask >= 0xffff_ff00 && mask <= 0xffff_fffc
      && first <= address && address <= last
  }
  static func current() -> [Self] {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0, let start = head else { return [] }
    defer { freeifaddrs(start) }
    func number(_ p: UnsafeMutablePointer<sockaddr>) -> UInt32 {
      p.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
        UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
      }
    }
    var result = [Self]()
    for ptr in sequence(first: start, next: { $0.pointee.ifa_next }) {
      let a = ptr.pointee
      guard let ip = a.ifa_addr, let mask = a.ifa_netmask, ip.pointee.sa_family == AF_INET,
        a.ifa_flags & UInt32(IFF_UP | IFF_BROADCAST) == UInt32(IFF_UP | IFF_BROADCAST),
        a.ifa_flags & UInt32(IFF_POINTOPOINT | IFF_LOOPBACK) == 0
      else { continue }
      let nic = String(cString: a.ifa_name)
      guard nic.hasPrefix("en") || nic.hasPrefix("bridge") else { continue }
      let net = Self(interface: nic, address: number(ip), mask: number(mask))
      if net.mask > 0 && net.mask <= 0xffff_fffc { result.append(net) }
    }
    return result.sorted { $0.interface < $1.interface }
  }
  func includes(_ d: Device) -> Bool {
    scoped(d) != nil
  }
  func scoped(_ device: Device, range: LocalSpan? = nil) -> Device? {
    guard device.network == interface || device.network == "Bonjour",
      range?.fits(self) ?? true else { return nil }
    var row = device
    row.addresses = device.addresses.filter { ip in
      ip.contains(":") || (range?.contains(ip) ?? contains(ip))
    }
    return row.v4.isEmpty ? nil : row
  }
  func pingArguments(for ip: String, fast: Bool) -> [String] {
    ["-n", "-q", "-b", interface, "-m", "1", "-c", "1",
     "-W", fast ? "350" : "1000", "-t", "1", ip]
  }

  // One echo per address on the directly connected home link. No routed targets.
  func check(range: LocalSpan?, limit: Int, fast: Bool, progress: @escaping @MainActor @Sendable (Int, Int, Set<String>) async -> Void)
    async throws
    -> Set<String>
  {
    guard eligible, Self.current().contains(self) else { throw URLError(.networkConnectionLost) }
    if let range, !range.fits(self) { throw URLError(.badURL) }
    let first = range?.lower ?? self.first
    let last = range?.upper ?? self.last
    // Refill free slots while keeping system ping processes bounded.
    return try await withThrowingTaskGroup(of: String?.self) { group in
      let total = Int(last - first) + 1
      var done = (first...last).contains(address) ? 1 : 0
      var remaining = (first...last).filter { $0 != address }.makeIterator()
      var replies = Set<String>()
      func schedule(_ n: UInt32) {
        group.addTask {
          try Task.checkCancellation()
          guard Self.current().contains(self) else { throw URLError(.networkConnectionLost) }
          let ip = Self.ip(n)
          let p = Process()
          p.executableURL = URL(fileURLWithPath: "/sbin/ping")
          p.arguments = pingArguments(for: ip, fast: fast)
          p.standardOutput = FileHandle.nullDevice
          p.standardError = FileHandle.nullDevice
          let deadline = PingDeadline()
          return try await withCheckedThrowingContinuation { continuation in
            p.terminationHandler = { process in
              continuation.resume(returning: deadline.received(exit: process.terminationReason == .exit, status: process.terminationStatus) ? ip : nil)
            }
            do {
              try p.run()
              // Allow the 350 ms response window plus process startup and scheduling.
              if fast {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(650)) {
                  if p.isRunning { deadline.expire(); p.terminate() }
                }
              }
            } catch { continuation.resume(throwing: error) }
          }
        }

      }
      for _ in 0..<min(16, max(1, limit)) {
        guard let n = remaining.next() else { break }
        schedule(n)
      }
      while let response = try await group.next() {
        try Task.checkCancellation()
        if let ip = response { replies.insert(ip) }
        if let n = remaining.next() { schedule(n) }
        done += 1
        if done % 6 == 0 || done == total { await progress(done, total, replies) }
      }
      return replies
    }
  }
  static func hostname(_ ip: String) -> String? {
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return nil }
    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    let rc = withUnsafePointer(to: &addr) { p in
      p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        getnameinfo(
          $0, socklen_t(MemoryLayout<sockaddr_in>.size), &host, socklen_t(host.count), nil, 0,
          NI_NAMEREQD)
      }
    }
    return rc == 0
      ? String(decoding: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: ".")) : nil
  }
}

struct LocalSpan: Codable, Hashable, Sendable {
  let interface: String
  let lower, upper: UInt32
  init?(_ net: LocalNetwork, _ from: String, _ to: String) {
    guard let a = LocalNetwork.value(from), let b = LocalNetwork.value(to), a <= b,
      net.contains(from), net.contains(to)
    else { return nil }
    lower = a
    upper = b
    interface = net.interface
  }
  func fits(_ net: LocalNetwork) -> Bool {
    interface == net.interface && lower <= upper && lower >= net.first && upper <= net.last
  }
  func contains(_ ip: String) -> Bool {
    guard let n = LocalNetwork.value(ip) else { return false }
    return lower <= n && n <= upper
  }
  var count: Int { Int(upper) - Int(lower) + 1 }
  var label: String { LocalNetwork.ip(lower) + " – " + LocalNetwork.ip(upper) }
}

extension LocalNetwork {
  static let model: String = {
    if let name = marketingName(), !name.isEmpty { return name }
    var buffer = [CChar](repeating: 0, count: 256)
    var length = buffer.count
    guard sysctlbyname("hw.model", &buffer, &length, nil, 0) == 0 else { return "Mac" }
    return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
  }()
}
func marketingName() -> String? {
  let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
  guard entry != 0 else { return nil }
  defer { IOObjectRelease(entry) }
  guard
    let data = IORegistryEntryCreateCFProperty(
      entry, "product-name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data
  else { return nil }
  return String(data: data.prefix(while: { $0 != 0 }), encoding: .utf8)
}
