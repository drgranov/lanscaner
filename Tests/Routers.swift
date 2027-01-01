import Foundation

final class RouterMock: URLProtocol {
  override class func canInit(with request:URLRequest) -> Bool { true }
  override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
  override func startLoading() {
    let url = request.url!
    precondition(url.absoluteString == "https://192.168.4.1/ubus" && request.httpMethod == "POST")
    let input = request.httpBodyStream ?? InputStream(data: request.httpBody ?? Data())
    input.open()
    defer { input.close() }
    let requestData = try! JSONSerialization.jsonObject(with: input) as! [String:Any]
    let args = requestData["params"] as! [Any]
    let fields = args[3] as! [String:Any]
    let token = String(repeating:"a",count:32)
    let reply: [Any]
    if args[1] as? String == "session" {
      precondition(fields["timeout"] as? Int == 30 && args[2] as? String == "login")
      reply = fields["password"] as? String == "fixture" ? [0,["ubus_rpc_session":token]] : [6]
    } else {
      precondition(args[0] as? String == token && args[1] as? String == "file" && args[2] as? String == "read")
      precondition(fields["path"] as? String == "/tmp/dhcp.leases" && fields.count == 1)
      reply = [0,["data":"0 00:11:22:33:44:55 192.168.4.24 fixture *\n"]]
    }
    client?.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
    client?.urlProtocol(self,didLoad:try! JSONSerialization.data(withJSONObject:["result":reply]))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

@main struct RouterTests {
  @MainActor static func main() async throws {
    let suite = "test.lanscaner." + UUID().uuidString
    let prefs = UserDefaults(suiteName:suite)!
    defer { prefs.removePersistentDomain(forName:suite) }
    prefs.set("192.168.4.1",forKey:"openwrt.gateway")
    let store = RouterStore(defaults:prefs)
    let active = store.active!
    precondition(active.gateway == "192.168.4.1" && !active.usePassword)
    precondition(RouterStore(defaults:prefs).active == active)
    store.select(nil)
    precondition(RouterStore(defaults:prefs).active == nil)
    precondition(store.inactiveStatus == L("Отключено"))
    print("PASS router migration, restart and disconnect")
    var draft = RouterProfile(gateway:"example.test")
    precondition(!draft.valid)
    draft.gateway = "192.168.4.1"
    draft.username = "-x"
    precondition(!draft.valid)
    draft.username = "viewer"
    let saved = try store.save(draft,password:"")
    precondition(store.state.items.count == 2)
    try store.delete(saved.id)
    precondition(RouterStore(defaults:prefs).state.items == [active])
    print("PASS router validation and profile persistence")
    let lan = LocalNetwork(interface:"en0",address:LocalNetwork.value("192.168.4.76")!,mask:0xffff_ff00)
    let empty = try DHCPTable.fromLeases("",network:lan)
    precondition(empty.leases == 0)
    do {
      _ = try DHCPTable.fromLeases("<html>Login</html>",network:lan)
      fatalError("Invalid DHCP response accepted")
    } catch DHCPTable.ReadError.invalid {}
    print("PASS empty DHCP file and malformed response")
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [RouterMock.self]
    let table = try await RouterRPC.fetch(lan,draft.gateway,"viewer","fixture",configuration:config)
    precondition(table.leases == 1)
    do {
      _ = try await RouterRPC.fetch(lan,draft.gateway,"viewer","invalid",configuration:config)
      fatalError("Expected auth error")
    } catch RouterIssue.login {}
    try store.delete(active.id)
    precondition(store.inactiveStatus == L("Не настроено"))
    print("PASS disconnected and unconfigured are distinct")
    print("PASS router HTTPS mock, leases and rejected login")
    guard CommandLine.arguments.contains("--keychain") else { return }
    draft.usePassword = true
    let pass = UUID().uuidString
    let item = try store.save(draft,password:pass)
    defer { try? store.delete(item.id) }
    let read = try RouterSecrets.read(item.credential!)
    precondition(read == pass && !String(decoding: prefs.data(forKey:"router.profiles.v1")!,as:UTF8.self).contains(pass))
    draft.gateway = "192.168.4.2"
    do {
      _ = try store.save(draft,password:"")
      fatalError("Credential reused")
    } catch RouterIssue.login {}
    let rotated = try store.save(item,password:UUID().uuidString)
    precondition((try? RouterSecrets.read(item.credential!)) == nil)
    try store.delete(rotated.id)
    precondition((try? RouterSecrets.read(rotated.credential!)) == nil)
    print("PASS Keychain create, read, isolation, rotation and deletion")
  }
}
