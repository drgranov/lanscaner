import Foundation

@main
struct BridgeTest {
  @MainActor static func main() async throws {
    let bridge = MCPBridge()
    precondition(!bridge.ready && bridge.failure == nil)
    for round in 1...2 {
      bridge.start { data in
        MainActor.assertIsolated()
        return data
      }
      precondition(bridge.ready && bridge.failure == nil)
      await bridge.check()
      precondition(bridge.checkedAt != nil && !bridge.checking && bridge.calls == round - 1)
      try await Task.detached {
        let message = Data(#"{"name":"status","arguments":{}}"#.utf8)
        let fd = try LocalChannel.socket(listening: false)
        defer { close(fd) }
        try LocalChannel.send(message, to: fd)
        let reply = try LocalChannel.receive(fd, limit: 1024)
        precondition(message == reply)
      }.value
      precondition(bridge.calls == round && bridge.lastCall?.name == "status" && bridge.lastCall?.success == true)
      bridge.stop()
      precondition(!bridge.ready && bridge.checkedAt == nil)
      precondition(!FileManager.default.fileExists(atPath: LocalChannel.path))
      print("PASS MCP local socket round", round)
    }
  }
}
