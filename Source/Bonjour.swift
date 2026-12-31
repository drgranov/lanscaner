import Foundation

final class Bonjour: NSObject, NetServiceBrowserDelegate, NetServiceDelegate, ObservableObject {
  @Published var appleServices = [String: Set<String>]()
  @Published var names = [String: Set<String>]()
  @Published var ports = [String: Set<Int>]()
  @Published var models = [String: String]()
  @Published var hosts = [String: String]()
  @Published var shares = [String: String]()
  @Published var failed = false
  private var browsers = [NetServiceBrowser]()
  private var services = [NetService]()
  func reset() {
    stop()
    appleServices = [:]
    names = [:]
    hosts = [:]
    shares = [:]
    models = [:]
    ports = [:]
    failed = false
  }
  func start() {
    reset()
    for kind in [
      "_smb._tcp.", "_ipp._tcp.", "_airplay._tcp.", "_workstation._tcp.", "_googlecast._tcp.",
      "_raop._tcp.", "_ipps._tcp.", "_hap._tcp.", "_companion-link._tcp.", "_http._tcp.",
      "_device-info._tcp.", "_printer._tcp.", "_scanner._tcp.", "_uscan._tcp.",
      "_homekit._tcp.", "_spotify-connect._tcp.", "_afpovertcp._tcp.", "_https._tcp.",
    ] {
      let browser = NetServiceBrowser()
      browsers.append(browser)
      browser.delegate = self
      browser.searchForServices(ofType: kind, inDomain: "local.")
    }
  }
  func stop() {
    for browser in browsers {
      browser.delegate = nil
      browser.stop()
    }
    for service in services {
      service.delegate = nil
      service.stop()
    }
    browsers.removeAll()
    services.removeAll()
  }
  func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
    failed = true
  }
  func netServiceBrowser(
    _ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool
  ) {
    services.append(service)
    service.delegate = self
    service.resolve(withTimeout: 4)
  }
  func netServiceDidResolveAddress(_ sender: NetService) {
    for data in sender.addresses ?? [] {
      var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      let status = data.withUnsafeBytes { raw -> Int32 in
        guard raw.count >= MemoryLayout<sockaddr>.size, let ptr = raw.baseAddress else { return -1 }
        return getnameinfo(
          ptr.assumingMemoryBound(to: sockaddr.self), socklen_t(data.count), &host,
          socklen_t(host.count), nil, 0, NI_NUMERICHOST)
      }
      if status == 0 {
        let ip = String(decoding: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self).components(separatedBy: "%")[0]
        if sender.type.contains("._tcp"), (1...65535).contains(sender.port) {
          ports[ip, default: []].insert(sender.port)
        }
        if let txt = sender.txtRecordData() {
          let info = NetService.dictionary(fromTXTRecord: txt)
          for key in ["model", "ty", "md", "am"] {
            if let bytes = info[key], let value = String(data: bytes, encoding: .utf8),
              !value.isEmpty
            {
              models[ip] = value
              break
            }
          }
        }
        let kind = sender.type.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if let label = ["_companion-link._tcp": "Companion Link", "_airplay._tcp": "AirPlay",
                        "_raop._tcp": "RAOP"][kind] {
          appleServices[ip, default: []].insert(label)
        }
        let service = Device.cleanLabel(sender.name)
        if !service.isEmpty {
          names[ip, default: []].insert(service)
          if sender.type.lowercased().hasPrefix("_smb._tcp") { shares[ip] = service }
        }
        let hostname = Device.cleanLabel(sender.hostName ?? "")
        if !hostname.isEmpty {
          names[ip, default: []].insert(hostname)
          if hostname.lowercased().hasSuffix(".local") { hosts[ip] = hostname }
        }
      }
    }
  }
}
