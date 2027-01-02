import Darwin
import Foundation

enum DeviceError: LocalizedError {
  case disconnected, invalidMAC, invalidHost
  var errorDescription: String? {
    switch self {
    case .disconnected: return "Сеть сменилась. Обновите список и заново выберите устройство."
    case .invalidMAC: return "Нужен индивидуальный MAC из шести пар шестнадцатеричных цифр."
    case .invalidHost: return "Выберите IPv4-устройство в подключённой частной сети."
    }
  }
}

struct DeviceTarget: Identifiable, Sendable {
  let lan: LocalNetwork
  let ip: String
  let mac: String
  let name: String
  var id: String { lan.interface + "/" + ip + "/" + mac }
  init?(_ row: Device, networks: [LocalNetwork]) {
    guard
      let lan = networks.first(where: {
        $0.eligible && $0.interface == row.network && $0.contains(row.v4)
      }),
      !row.isThisMac, row.v4 != LocalNetwork.ip(lan.address)
    else { return nil }
    self.lan = lan
    ip = row.v4
    mac = row.mac
    name = row.displayName.isEmpty ? row.v4 : row.displayName
  }
  static func validate(_ lan: LocalNetwork) throws {
    guard LocalNetwork.current().contains(lan), lan.eligible else { throw DeviceError.disconnected }
  }
  private static func localSocket(_ kind: Int32, on lan: LocalNetwork) throws -> Int32 {
    try validate(lan)
    let fd = socket(AF_INET, kind, 0)
    guard fd >= 0 else { throw POSIXError(.ENETDOWN) }
    var index = if_nametoindex(lan.interface)
    var on: Int32 = 1
    guard index > 0, setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, 4) == 0,
      setsockopt(fd, SOL_SOCKET, SO_DONTROUTE, &on, 4) == 0
    else {
      close(fd)
      throw DeviceError.disconnected
    }
    return fd
  }
  static func magicPacket(_ text: String) throws -> [UInt8] {
    let parts = text.replacingOccurrences(of: "-", with: ":").split(
      separator: ":", omittingEmptySubsequences: false)
    let bytes = parts.compactMap { UInt8($0, radix: 16) }
    guard bytes.count == 6, parts.count == 6,
      parts.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isHexDigit) }),
      bytes[0] & 1 == 0, bytes.contains(where: { $0 != 0 })
    else { throw DeviceError.invalidMAC }
    return Array(repeating: UInt8(255), count: 6)
      + Array(repeating: bytes, count: 16).flatMap { $0 }
  }
  private static func destination(_ address: UInt32, _ port: UInt16) -> sockaddr_in {
    var a = sockaddr_in()
    a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    a.sin_family = sa_family_t(AF_INET)
    a.sin_port = port.bigEndian
    a.sin_addr.s_addr = address.bigEndian
    return a
  }
  static func wake(mac: String, on lan: LocalNetwork) throws {
    let data = try Self.magicPacket(mac)
    let fd = try localSocket(SOCK_DGRAM, on: lan)
    defer { close(fd) }
    var on: Int32 = 1
    guard setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, 4) == 0 else { throw POSIXError(.EACCES) }
    var dest = destination(lan.address | ~lan.mask, 9)
    let sent = withUnsafePointer(to: &dest) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { addr in
        data.withUnsafeBytes {
          sendto(fd, $0.baseAddress, data.count, 0, addr, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
      }
    }
    guard sent == data.count else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
  }

  enum Service: UInt16, CaseIterable, Identifiable {
    case web = 80
    case secureWeb = 443
    case files = 445
    case printer = 631
    case remote = 22
    case altWeb = 8080, altTLS = 8443
    var id: UInt16 { rawValue }
    var name: String {
      switch self {
      case .altWeb: return "HTTP"
      case .altTLS: return "HTTPS"
      case .web: return "HTTP"
      case .secureWeb: return "HTTPS"
      case .files: return "Общие папки · SMB"
      case .printer: return "Печать · IPP"
      case .remote: return "Удалённый вход · SSH"
      }
    }
  }
  enum State: String, Codable, Sendable {
    case open = "Доступен"
    case refused = "Отказ"
    case timeout = "Нет ответа"
    case unavailable = "Недоступен"
    static func classify(_ code: Int32) -> State {
      switch code {
      case 0: return .open
      case ECONNREFUSED: return .refused
      case ETIMEDOUT: return .timeout
      default: return .unavailable
      }
    }
  }
  func terminalURL(for service: Service, result: State?) -> URL? {
    guard service == .remote else { return nil }
    return serviceURL(for: service, result: result, scheme: "ssh")
  }

  func browserURL(for service: Service, result: State?) -> URL? {
    switch service {
    case .web, .altWeb, .printer: return serviceURL(for: service, result: result, scheme: "http")
    case .secureWeb, .altTLS: return serviceURL(for: service, result: result, scheme: "https")
    case .files, .remote: return nil
    }
  }

  private func serviceURL(for service: Service, result: State?, scheme: String) -> URL? {
    guard result == .open, let address = LocalNetwork.value(ip), address != lan.address,
          lan.contains(ip), LocalNetwork.ip(address) == ip else { return nil }
    var url = URLComponents()
    url.scheme = scheme
    url.host = ip
    url.port = Int(service.rawValue)
    if service != .remote { url.path = "/" }
    return url.url
  }

  func finderURL(for service: Service, result: State?) -> URL? {
    guard service == .files, result == .open, lan.contains(ip) else { return nil }
    return URL(string: "smb://" + ip)
  }

  // A single TCP handshake to a standard service. Never send application data.
  func check(_ service: Service) throws -> State {
    guard let address = LocalNetwork.value(ip), lan.contains(ip), address != lan.address else {
      throw DeviceError.invalidHost
    }
    let fd = try Self.localSocket(SOCK_STREAM, on: lan)
    defer { close(fd) }
    guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw POSIXError(.EIO) }
    var dest = Self.destination(address, service.rawValue)
    let rc = withUnsafePointer(to: &dest) { p in
      p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    if rc == 0 { return .open }
    let error = errno
    guard error == EINPROGRESS else { return .classify(error) }
    var event = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
    let ready = poll(&event, 1, 1000)
    if ready == 0 { return .timeout }
    var code: Int32 = 0
    var size = socklen_t(MemoryLayout<Int32>.size)
    guard ready > 0, getsockopt(fd, SOL_SOCKET, SO_ERROR, &code, &size) == 0 else {
      return .unavailable
    }
    return .classify(code)
  }
}

enum ServiceProfile: String, CaseIterable, Sendable {
  case quick, extended, router, nas, printer, server, camera
  var services: [DeviceTarget.Service] {
    switch self {
    case .quick: return [.web,.secureWeb,.files,.printer,.remote]
    case .extended: return DeviceTarget.Service.allCases
    case .router: return [.web,.secureWeb]
    case .nas: return [.files,.web,.secureWeb]
    case .printer: return [.printer,.web,.secureWeb]
    case .server: return [.remote,.web,.secureWeb,.files]
    case .camera: return [.web,.secureWeb,.altWeb,.altTLS]
    }
  }
}

struct ServiceSample: Codable, Sendable {
  let port: UInt16
  let state: DeviceTarget.State
  let ms: Double
  var previous: DeviceTarget.State?
  var lost: Bool { previous == .open && state != .open }
  var changed: Bool { previous != nil && previous != state }
}
struct ServiceRun: Identifiable, Codable, Sendable {
  let id: UUID
  let date: Date
  let profile: String
  let address: String
  var samples: [ServiceSample]
  mutating func compare(_ log: [Self]) {
    for index in samples.indices {
      let port = samples[index].port
      samples[index].previous = log.lazy.compactMap { $0.samples.first { $0.port == port } }.first?.state
    }
  }
  static func csv(_ log: [Self]) -> String {
    var lines = ["utc,ipv4,profile,port,state,ms,previous"]
    let format = ISO8601DateFormatter()
    for run in log {
      for row in run.samples {
        lines.append([format.string(from: run.date),run.address,run.profile,String(row.port),row.state.rawValue,
          String(format:"%.1f",locale:Locale(identifier:"en_US_POSIX"),row.ms),row.previous?.rawValue ?? ""].joined(separator:","))
      }
    }
    return lines.joined(separator:"\r\n")+"\r\n"
  }
}
