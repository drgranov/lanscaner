import SwiftUI

@MainActor
final class MCPBridge: ObservableObject {
  private var listener: DispatchSourceRead?
  @Published private(set) var ready = false
  @Published private(set) var failure: String?
  @Published private(set) var lastCall: (name: String, time: Date, success: Bool)?
  @Published private(set) var calls = 0
  @Published private(set) var checking = false
  @Published private(set) var checkedAt: Date?
  nonisolated private static let probe = Data("lanscaner.health".utf8)

  func check() async {
    guard ready, !checking else { return }
    let token = generation
    checking = true
    let success = await Task.detached {
      do {
        let fd = try LocalChannel.socket(listening: false)
        defer { close(fd) }
        try LocalChannel.send(Self.probe, to: fd)
        return try LocalChannel.receive(fd, limit: 64) == Self.probe
      } catch { return false }
    }.value
    guard token == generation else { return }
    checking = false
    if success { checkedAt = Date() }
    else {
      stop()
      failure = "Локальный канал не ответил. Перезапустите коннектор."
    }
  }

  private func dispatch(_ data: Data, handle: (Data) -> Data) -> Data {
    if data == Self.probe { return Self.probe }
    let reply = handle(data)
    let input = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    let output = try? JSONSerialization.jsonObject(with: reply) as? [String: Any]
    let tool = input?["name"] as? String ?? ""
    let label = ["status", "database_status", "list_devices", "list_unidentified", "list_private_devices", "open_panel", "launch_app", "refresh_devices", "scan_network"].contains(tool) || InventoryCommand(rawValue: tool) != nil ? tool : "Неизвестный запрос"
    calls += 1
    lastCall = (label, Date(), output != nil && output?["error"] == nil)
    return reply
  }

  func stop() {
    if listener != nil { unlink(LocalChannel.path) }
    listener?.cancel()
    listener = nil
    generation = UUID()
    ready = false
    failure = nil
    checking = false
    checkedAt = nil
  }

  func start(handle: @escaping @Sendable @MainActor (Data) -> Data) {
    stop()
    do {
      let fd = try LocalChannel.socket(listening: true)
      let queue = DispatchQueue(label: "local.lanscaner.bridge")
      let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
      source.setCancelHandler { @Sendable in close(fd) }
      let token = UUID()
      generation = token
      source.setEventHandler { @Sendable [weak self] in
        let peer = accept(fd, nil, nil)
        guard peer >= 0 else { return }
        defer { close(peer) }
        do {
          try LocalChannel.verify(peer)
          guard fcntl(peer, F_SETFL, 0) == 0 else { return }
          try LocalChannel.configure(peer)
          let request = try LocalChannel.receive(peer, limit: 8192)
          guard !request.isEmpty else { return }
          let reply = DispatchQueue.main.sync {
            guard let self, self.generation == token, self.listener != nil else { return Data() }
            return self.dispatch(request, handle: handle)
          }
          try LocalChannel.send(reply, to: peer)
        } catch { return }
      }
      listener = source
      source.resume()
      ready = true
    } catch { failure = error.localizedDescription }
  }
  private var generation = UUID()
}

