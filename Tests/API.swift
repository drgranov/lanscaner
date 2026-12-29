import Foundation

// URLProtocol keeps all test requests on this Mac.
final class MockOpenAI: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let url = request.url!
    precondition(url.host == "api.openai.com" && url.scheme == "https")
    let rejected = request.value(forHTTPHeaderField: "Authorization") != "Bearer test-only"
    let json: String
    if request.httpMethod == "GET" {
      precondition(url.path == "/v1/models/gpt-4.1-mini" && request.httpBody == nil)
      json = #"{"id":"gpt-4.1-mini"}"#
    } else {
      precondition(request.httpMethod == "POST" && url.path == "/v1/responses")
      json = #"{"output":[{"content":[{"type":"output_text","text":"Ответ получен"}]}]}"#
    }
    let response = HTTPURLResponse(
      url: url, statusCode: rejected ? 401 : 200, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(json.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}
@main struct APITests {
  static func main() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockOpenAI.self]
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    try await Summary.verify(key: "test-only", session: session)
    print("PASS API model check")
    do {
      try await Summary.verify(key: "invalid", session: session)
      fatalError("401 expected")
    } catch {
      precondition(
        (error as NSError).code == 401 && !error.localizedDescription.contains("invalid"))
    }
    print("PASS API 401")
    var device = Device(
      network: "en0", mac: "AA:FF:00:00:00:01", vendor: "Example", addresses: ["192.0.2.17"],
      note: "PRIVATE")
    device.pingRank = 2
    let report = Summary([device])
    let question = "Что означает локальный MAC?"
    let body = String(
      decoding: try report.request(key: "test-only", question: question).httpBody!, as: UTF8.self)
    precondition(body.contains(question) && report.answered == 1 && report.tested == 1)
    precondition(!["AA:FF", "192.0.2", "PRIVATE", "test-only"].contains(where: body.contains))
    print("PASS API summary privacy")
    let result = try await report.send(key: "test-only", question: question, session: session)
    precondition(result == "Ответ получен")
    print("PASS API mock generation")
  }
}
