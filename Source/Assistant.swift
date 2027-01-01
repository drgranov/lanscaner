import Foundation

struct Summary {
  static let model = "gpt-4.1-mini"
  let total, v4, v6, local, tested, answered: Int
  init(_ devices: [Device]) {
    total = devices.count
    tested = devices.filter { !$0.isThisMac && $0.pingRank > 0 }.count
    answered = devices.filter { !$0.isThisMac && $0.pingRank == 2 }.count
    v4 = devices.filter { !$0.v4.isEmpty }.count
    v6 = devices.filter { !$0.v6.isEmpty }.count
    local = devices.filter { $0.localMAC }.count
  }
  var text: String {
    "Записей: \(total) • с IPv4: \(v4) • с IPv6: \(v6) • с локальным MAC: \(local) • проверено ping: \(tested) • ответили: \(answered)"
  }
  static func modelRequest(key: String) -> URLRequest {
    var req = URLRequest(
      url: URL(string: "https://api.openai.com/v1/models/" + model)!, timeoutInterval: 15)
    req.httpMethod = "GET"
    req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
    return req
  }
  func request(key: String, question: String = "") throws -> URLRequest {
    var req = URLRequest(
      url: URL(string: "https://api.openai.com/v1/responses")!, timeoutInterval: 35)
    req.httpMethod = "POST"
    req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONSerialization.data(withJSONObject: [
      "model": Self.model, "store": false,
      "input":
        "Кратко объясни по-русски сводку таблиц соседей macOS и объявлений Bonjour (без MAC адреса учитываются отдельно). Объясни ограничения кэша, пересечение IPv4 и IPv6 и смысл локального MAC. Не делай выводов о безопасности или доступности. "
          .replacingOccurrences(of: "по-русски", with: "на языке " + AppLanguage.current.title)
        + localizedSummary(text) + "\n" + question,
    ])
    return req
  }
  static func answer(_ data: Data) throws -> String {
    struct Response: Decodable {
      struct Item: Decodable {
        struct Content: Decodable { let text: String? }
        let content: [Content]?
      }
      let output: [Item]
    }
    let output = try JSONDecoder().decode(Response.self, from: data).output
    let result = output.flatMap { $0.content ?? [] }.compactMap { $0.text }.joined(separator: "\n")
    guard !result.isEmpty else { throw URLError(.cannotParseResponse) }
    return result
  }
  static func perform(_ request: URLRequest, session: URLSession) async throws -> Data {
    let (data, response) = try await session.data(for: request)
    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard code == 200 else {
      let reason: String
      switch code {
      case 401: reason = "Ключ не принят. Проверьте его или создайте новый."
      case 403, 404: reason = "Нет доступа к модели или операции. Проверьте права проекта."
      case 429: reason = "Достигнут лимит запросов или исчерпан баланс API."
      default: reason = "Не удалось выполнить запрос."
      }
      throw NSError(
        domain: "OpenAI", code: code,
        userInfo: [NSLocalizedDescriptionKey: "OpenAI HTTP \(code). " + L(reason)])
    }
    return data
  }
  static func verify(key: String, session: URLSession) async throws {
    struct Model: Decodable { let id: String }
    let data = try await perform(modelRequest(key: key), session: session)
    guard try JSONDecoder().decode(Model.self, from: data).id == model else {
      throw URLError(.cannotParseResponse)
    }
  }
  func send(key: String, question: String = "", session: URLSession) async throws -> String {
    let data = try await Self.perform(request(key: key, question: question), session: session)
    return try Self.answer(data)
  }
}
