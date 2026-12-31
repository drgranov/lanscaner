import Darwin
import Foundation

// Read only root-device labels from directly connected, known peers.
enum SSDP {
  struct Label: Sendable {
    let name: String
    let model: String
  }
  static func location(_ message: String, sender: String) -> URL? {
    let lines = message.components(separatedBy: "\r\n")
    guard lines.first?.hasPrefix("HTTP/1.1 200 ") == true else { return nil }
    var headers = [String: String]()
    for line in lines.dropFirst() {
      if line.isEmpty { break }
      guard let index = line.firstIndex(of: ":") else { continue }
      let key = line[..<index].lowercased()
      if key == "location" || key == "st" {
        guard headers[key] == nil else { return nil }
        headers[key] = String(line[line.index(after: index)...]).trimmingCharacters(in: .whitespaces)
      }
    }
    guard headers["st"]?.lowercased() == "upnp:rootdevice",
      let text = headers["location"], text.utf8.count < 1024,
      let url = URL(string: text), url.scheme?.lowercased() == "http",
      url.host == sender, url.user == nil, url.password == nil, url.fragment == nil,
      (1...65535).contains(url.port ?? 80) else { return nil }
    return url
  }

  static func label(_ data: Data) -> Label? {
    guard data.count <= 131072, let text = String(data: data, encoding: .utf8),
      !text.contains("<!DOCTYPE"), !text.contains("<!ENTITY"), !text.utf8.contains(0),
      let xml = try? XMLDocument(xmlString: text, options: [.nodeLoadExternalEntitiesNever]),
      let root = xml.rootElement(), root.localName == "root",
      let device = root.children?.first(where: { $0.localName == "device" }) else { return nil }
    func field(_ key: String) -> String {
      guard let raw = device.children?.first(where: { $0.localName == key })?.stringValue else { return "" }
      return Device.cleanLabel(raw)
    }
    let value = Label(name: field("friendlyName"), model: field("modelName"))
    return value.name.isEmpty && value.model.isEmpty ? nil : value
  }

  private final class LocalOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
      completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
      completionHandler(.cancelAuthenticationChallenge, nil)
    }
  }

  static func discover(on lan: LocalNetwork, known: Set<String>) async -> [String: Label] {
    guard lan.eligible, !known.isEmpty, LocalNetwork.current().contains(lan) else { return [:] }
    let urls = await Task.detached(priority: .utility) { announcements(lan, known) }.value
    guard !Task.isCancelled, !urls.isEmpty, LocalNetwork.current().contains(lan) else { return [:] }
    let config = URLSessionConfiguration.ephemeral
    config.urlCredentialStorage = nil
    config.httpCookieStorage = nil
    config.urlCache = nil
    config.connectionProxyDictionary = [:]
    config.timeoutIntervalForResource = 2
    let session = URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    return await withTaskGroup(of: (String, Label)?.self) { group in
      for (ip, url) in urls {
        group.addTask {
          do {
            let (bytes, response) = try await session.bytes(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.host == ip,
                  response.expectedContentLength <= 131072 else { return nil }
            var data = Data()
            for try await byte in bytes {
              guard data.count < 131072 else { return nil }
              data.append(byte)
            }
            guard let value = label(data) else { return nil }
            return (ip, value)
          } catch { return nil }
        }
      }
      var found = [String: Label]()
      for await pair in group { if let (ip, value) = pair { found[ip] = value } }
      return found
    }
  }

  private static func announcements(_ lan: LocalNetwork, _ known: Set<String>) -> [String: URL] {
    let fd = socket(AF_INET, SOCK_DGRAM, 0)
    guard fd >= 0 else { return [:] }
    defer { close(fd) }
    var source = in_addr(s_addr: lan.address.bigEndian)
    var ttl: UInt8 = 1
    guard setsockopt(fd, IPPROTO_IP, IP_MULTICAST_IF, &source, 4) == 0,
      setsockopt(fd, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, 1) == 0 else { return [:] }
    var dest = sockaddr_in()
    dest.sin_family = sa_family_t(AF_INET)
    dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    dest.sin_port = UInt16(1900).bigEndian
    dest.sin_addr.s_addr = inet_addr("239.255.255.250")
    let request = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\nST: upnp:rootdevice\r\n\r\n"
    let sent = withUnsafePointer(to: &dest) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        sendto(fd, request, request.utf8.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard sent > 0 else { return [:] }
    let end = ContinuousClock.now.advanced(by: .milliseconds(1500))
    var result = [String: URL]()
    var buffer = [UInt8](repeating: 0, count: 4096)
    var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    while ContinuousClock.now < end && result.count < 16 {
      guard poll(&event, 1, 100) > 0 else { continue }
      var peer = sockaddr_in()
      var size = socklen_t(MemoryLayout<sockaddr_in>.size)
      let n = withUnsafeMutablePointer(to: &peer) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
          recvfrom(fd, &buffer, 4096, MSG_DONTWAIT, $0, &size)
        }
      }
      guard n > 0, n < buffer.count else { continue }
      let ip = LocalNetwork.ip(UInt32(bigEndian: peer.sin_addr.s_addr))
      guard known.contains(ip), lan.contains(ip), ip != LocalNetwork.ip(lan.address), result[ip] == nil else { continue }
      result[ip] = location(String(decoding: buffer.prefix(n), as: UTF8.self), sender: ip)
    }
    return result
  }
}
