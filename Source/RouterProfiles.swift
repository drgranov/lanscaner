import Foundation
import Security
import Combine

enum RouterIssue: String, LocalizedError {
  case gateway = "Нужен текущий шлюз локальной сети"
  case login = "Проверьте логин и пароль"
  case rpc = "Проверьте HTTPS, сертификат и доступ к ubus"
  case leases = "Нет доступа к файлу аренды DHCP"
  case keychain = "Нет доступа к паролю в Связке ключей"
  case profile = "Проверьте имя и адрес профиля"
  case unsupported = "В планах"
  var errorDescription: String? { L(rawValue) }
}

enum RouterSecrets {
  private static func query(_ id: UUID) -> [String:Any] {
    [kSecClass as String:kSecClassGenericPassword,
     kSecAttrService as String:"local.ilya.lanscaner.router",
     kSecAttrAccount as String:id.uuidString]
  }
  static func save(_ password: String, id: UUID) throws {
    guard !password.isEmpty else { throw RouterIssue.login }
    var item = query(id)
    item[kSecValueData as String] = Data(password.utf8)
    item[kSecAttrLabel as String] = "lanscaner · Router"
    guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw RouterIssue.keychain }
  }
  static func read(_ id: UUID) throws -> String {
    var item = query(id)
    item[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
          let bytes = result as? Data, let value = String(data: bytes, encoding: .utf8), !value.isEmpty
    else { throw RouterIssue.keychain }
    return value
  }
  static func remove(_ id: UUID) throws {
    let code = SecItemDelete(query(id) as CFDictionary)
    guard code == errSecSuccess || code == errSecItemNotFound else { throw RouterIssue.keychain }
  }
}

struct RouterProfile: Identifiable, Equatable, Codable, Sendable {
  enum Vendor: String, CaseIterable, Codable {
    case openwrt = "OpenWrt", keenetic = "Keenetic", asus = "ASUS", tplink = "TP-Link"
  }
  var id = UUID()
  var name = "OpenWrt"
  var vendor = Vendor.openwrt
  var gateway: String
  var username = "root"
  var usePassword = false
  var credential: UUID?
  var valid: Bool {
    guard let ip = LocalNetwork.value(gateway), LocalNetwork.ip(ip) == gateway,
          ip >> 24 == 10 || ip >> 20 == 0xac1 || ip >> 16 == 0xc0a8 else { return false }
    return !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.count <= 80
      && !username.isEmpty && username.count <= 64
      && username.range(of:"^[A-Za-z0-9_][A-Za-z0-9_.-]*$",options:.regularExpression) != nil
  }
  func sameLogin(_ other: Self) -> Bool {
    id == other.id && username == other.username && gateway == other.gateway
      && vendor == other.vendor && usePassword == other.usePassword
  }
  func read(on network: LocalNetwork) async throws -> DHCPTable {
    guard vendor == .openwrt else { throw RouterIssue.unsupported }
    guard valid, network.eligible, network.contains(gateway), LocalNetwork.current().contains(network),
          NetworkDetails(network).gateway == gateway else { throw RouterIssue.gateway }
    if usePassword {
      guard let credential else { throw RouterIssue.login }
      return try await RouterRPC.fetch(network, gateway, username, RouterSecrets.read(credential))
    }
    return try DHCPTable.read(network: network, gateway: gateway, username: username)
  }
}

@MainActor final class RouterStore: ObservableObject {
  struct State: Codable {
    var items: [RouterProfile] = []
    var selected: UUID?
  }
  @Published private(set) var state = State()
  private let defaults: UserDefaults
  private let key = "router.profiles.v1"
  private(set) var damaged = false
  var active: RouterProfile? { state.items.first { $0.id == state.selected && $0.vendor == .openwrt } }
  var inactiveStatus: String {
    if damaged { return L("Не удалось прочитать профили") }
    return state.items.contains { $0.vendor == .openwrt } ? L("Отключено") : L("Не настроено")
  }
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    if let data = defaults.data(forKey:key) {
      do { state = try JSONDecoder().decode(State.self,from:data) }
      catch { damaged = true }
    } else if let gateway = defaults.string(forKey:"openwrt.gateway"), !gateway.isEmpty {
      let profile = RouterProfile(gateway:gateway)
      if profile.valid { commit(State(items:[profile],selected:profile.id)) }
    }
  }
  private func commit(_ change: State) {
    guard !damaged, let data = try? JSONEncoder().encode(change) else { return }
    defaults.set(data,forKey:key)
    state = change
  }
  func select(_ id: UUID?) {
    var change = state
    change.selected = id
    commit(change)
  }
  func save(_ value: RouterProfile, password: String) throws -> RouterProfile {
    guard !damaged, value.valid else { throw RouterIssue.profile }
    var change = state
    let old = change.items.first { $0.id == value.id }
    var updated = value
    updated.credential = nil
    if updated.usePassword {
      if password.isEmpty {
        guard let old, old.sameLogin(value), let credential = old.credential else { throw RouterIssue.login }
        updated.credential = credential
      } else {
        let id = UUID()
        try RouterSecrets.save(password,id:id)
        updated.credential = id
      }
    }
    if let credential = old?.credential, credential != updated.credential {
      do { try RouterSecrets.remove(credential) }
      catch {
        if let new = updated.credential { try? RouterSecrets.remove(new) }
        throw error
      }
    }
    if let i = change.items.firstIndex(where:{ $0.id == updated.id }) {
      change.items[i] = updated
      if change.selected == updated.id && (old?.sameLogin(updated) != true || !password.isEmpty) {
        change.selected = nil
      }
    } else { change.items.append(updated) }
    commit(change)
    return updated
  }
  func delete(_ id: UUID) throws {
    guard !damaged, let row = state.items.first(where: { $0.id == id }) else { throw RouterIssue.profile }
    if let credential = row.credential { try RouterSecrets.remove(credential) }
    var change = state
    change.items.removeAll { $0.id == id }
    if change.selected == id { change.selected = nil }
    commit(change)
  }
}

final class RouterRPC: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
    completionHandler(nil)
  }
  static func fetch(_ network: LocalNetwork, _ gateway: String, _ username: String, _ password: String,
                    configuration: URLSessionConfiguration = .ephemeral) async throws -> DHCPTable {
    guard network.contains(gateway), let url = URL(string:"https://" + gateway + "/ubus") else { throw RouterIssue.gateway }
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.timeoutIntervalForResource = 8
    let session = URLSession(configuration:configuration,delegate:RouterRPC(),delegateQueue:nil)
    defer { session.invalidateAndCancel() }
    func call(_ token:String, _ object:String, _ method:String, _ params:[String:String]) async throws -> [String:String] {
      var req = URLRequest(url:url)
      req.httpMethod = "POST"
      req.setValue("application/json",forHTTPHeaderField:"Content-Type")
      var fields: [String:Any] = params
      if method == "login" { fields["timeout"] = 30 }
      let args:[Any] = [token,object,method,fields]
      req.httpBody = try JSONSerialization.data(withJSONObject:["jsonrpc":"2.0","id":1,"method":"call","params":args] as [String:Any])
      let data: Data
      let response: URLResponse
      do { (data,response) = try await session.data(for:req) }
      catch { throw RouterIssue.rpc }
      guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 1048576,
            let obj = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
            let result = obj["result"] as? [Any] else { throw RouterIssue.rpc }
      guard let code = result.first as? NSNumber, CFGetTypeID(code) != CFBooleanGetTypeID(),
            let status = code as? Int else { throw RouterIssue.rpc }
      guard status == 0 else { throw object == "session" ? RouterIssue.login : RouterIssue.leases }
      guard result.count == 2, let body = result[1] as? [String:Any] else { throw RouterIssue.rpc }
      return body.compactMapValues { $0 as? String }
    }
    let login = try await call(String(repeating:"0",count:32),"session","login",["username":username,"password":password])
    guard let token = login["ubus_rpc_session"], token.count == 32, token.allSatisfy(\.isHexDigit) else { throw RouterIssue.login }
    let file = try await call(token,"file","read",["path":"/tmp/dhcp.leases"])
    guard let leases = file["data"], leases.utf8.count <= 524288 else { throw RouterIssue.leases }
    return try DHCPTable.fromLeases(leases, network:network)
  }
}
