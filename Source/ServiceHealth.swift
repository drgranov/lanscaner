import SwiftUI
import UserNotifications

extension ServiceProfile {
  var title: String {
    switch self {
    case .quick: return L("Быстрый")
    case .extended: return L("Расширенный")
    case .router: return L("Роутер")
    case .nas: return "NAS"
    case .printer: return L("Принтер")
    case .server: return L("Сервер")
    case .camera: return L("IP-камера")
    }
  }
}

@MainActor
final class ServiceHealth: ObservableObject {
  struct Watch: Equatable {
    let key: String
    let profile: ServiceProfile
    let minutes: Int
  }
  @Published var watch: Watch?
  @Published var busy: String?
  @Published var problem = ""
  @Published private(set) var latest = [String:ServiceRun]()
  private var job: Task<Void,Never>?
  private var generation = UUID()
  static func key(_ scope: String, _ target: DeviceTarget) -> String { scope + "|" + target.id }
  func reset() {
    generation = UUID()
    job?.cancel()
    watch = nil
    latest = [:]
    busy = nil
    problem = ""
  }
  func log(_ key: String, _ history: HistoryStore) throws -> [ServiceRun] {
    guard let data = try HistoryDB(history.directory).serviceLog(key) else { return [] }
    return try JSONDecoder().decode([ServiceRun].self,from:Data(data.utf8))
  }
  func cancel() { job?.cancel() }
  func start(_ target: DeviceTarget, scope: String, profile: ServiceProfile, history: HistoryStore) {
    guard busy == nil else { return }
    let key = Self.key(scope,target)
    let epoch = generation
    problem = ""
    busy = key
    job = Task {
      defer { if generation == epoch { busy = nil; job = nil } }
      do {
        var samples = [ServiceSample]()
        for service in profile.services {
          try Task.checkCancellation()
          let sample = try await Task.detached {
            let start = DispatchTime.now().uptimeNanoseconds
            let state = try target.check(service)
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            return ServiceSample(port:service.rawValue,state:state,ms:ms)
          }.value
          samples.append(sample)
        }
        try Task.checkCancellation()
        try DeviceTarget.validate(target.lan)
        var records = try log(key,history)
        var run = ServiceRun(id:UUID(),date:Date(),profile:profile.rawValue,address:target.ip,samples:samples)
        run.compare(records)
        records.insert(run,at:0)
        let data = try JSONEncoder().encode(Array(records.prefix(100)))
        try HistoryDB(history.directory).saveServiceLog(key,json:String(decoding:data,as:UTF8.self))
        latest[key] = run
        guard let pinned = watch, pinned.key == key else { return }
        let ports = Set(pinned.profile.services.map(\.rawValue))
        let lost = run.samples.filter { $0.lost && ports.contains($0.port) }
        guard !lost.isEmpty else { return }
        history.notice = L("Служба недоступна") + " · " + target.ip + " · TCP " + lost.map{String($0.port)}.joined(separator:", ")
        if history.alerts {
          let content = UNMutableNotificationContent()
          content.title = "lanscaner"
          content.body = history.notice
          content.sound = .default
          try await UNUserNotificationCenter.current().add(.init(identifier:run.id.uuidString,content:content,trigger:nil))
        }
      } catch is CancellationError {} catch {
        if epoch == generation { problem = error.localizedDescription }
      }
    }
  }
}
