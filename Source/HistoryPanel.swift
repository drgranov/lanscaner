import SwiftUI
import UserNotifications

@MainActor
final class HistoryStore: ObservableObject {
  @Published private(set) var archive = ScanArchive()
  @Published var notice = ""
  @Published var problem = ""
  @Published var notificationInfo = ""
  @Published var alerts = UserDefaults.standard.bool(forKey: "history.alerts")
  private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("lanscaner/History/scans.json")
  private var unreadable = false
  private let queue = DispatchQueue(label: "local.lanscaner.history", qos: .utility)

  init() {
    do { archive = try ScanArchive.read(file) }
    catch {
      unreadable = true
      problem = "Не удалось прочитать историю. Файл сохранён без изменений."
    }
  }

  func record(_ record: ScanRecord) {
    guard !unreadable else { return }
    let added = archive.append(record)
    save()
    guard !added.isEmpty else { return }
    notice = "Новые ответы · " + added.prefix(3).map { $0.name.isEmpty ? $0.ip : $0.name }
      .joined(separator: ", ") + (added.count > 3 ? " и ещё \(added.count - 3)" : "")
    if alerts {
      let content = UNMutableNotificationContent()
      content.title = "Новые устройства в сети"
      content.body = "Впервые ответили на ping · \(added.count). Подробности в истории lanscaner."
      content.sound = .default
      let request = UNNotificationRequest(identifier: record.id.uuidString, content: content, trigger: nil)
      Task {
        do { try await UNUserNotificationCenter.current().add(request) }
        catch { notificationInfo = error.localizedDescription }
      }
    }
  }
  func setAlerts(_ enabled: Bool) async {
    var granted = false
    notificationInfo = ""
    if enabled {
      do {
        granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        if !granted { notificationInfo = "Разрешите уведомления lanscaner в системных настройках macOS." }
      } catch { notificationInfo = error.localizedDescription }
    }
    alerts = granted
    UserDefaults.standard.set(granted, forKey: "history.alerts")
  }
  func bind(scope: String, mac: String, name: String, members: Set<String>) -> Bool {
    guard !unreadable, archive.bind(scope: scope, mac: mac, name: name, members: members) else { return false }
    save()
    return true
  }
  func unbind(scope: String, mac: String) {
    guard !unreadable else { return }
    archive.unbind(scope: scope, mac: mac)
    save()
  }
  func clear() {
    archive = ScanArchive()
    unreadable = false
    notice = ""
    save()
  }
  private func save() {
    queue.async { [archive, file] in
      do {
        try archive.write(file)
        Task { @MainActor in self.problem = "" }
      } catch {
        Task { @MainActor in self.problem = "История не сохранена · " + error.localizedDescription }
      }
    }
  }
}

struct HistoryPanel: View {
  @ObservedObject var history: HistoryStore
  @Binding var interval: Int
  let eligible: Bool
  @Environment(\.dismiss) private var dismiss
  @State private var selected: UUID?
  @State private var comparison: UUID?
  @State private var mode = 0
  @State private var search = ""
  @State private var confirm = false
  @State private var requesting = false

  private func label(_ x: ScanRecord) -> String {
    x.date.formatted(date: .abbreviated, time: .standard) + " · \(x.replies) ответов"
  }
  private func matches(_ entry: ScanRecord.Entry) -> Bool {
    search.isEmpty || [entry.name, entry.id, entry.ip].contains { $0.localizedCaseInsensitiveContains(search) }
  }
  private func line(_ item: ScanRecord.Entry, _ message: String) -> some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading) {
        Text(item.title).fontWeight(.medium)
        Text(item.ip + (item.id == item.ip ? "" : "  ·  " + item.id)).monospaced().foregroundStyle(.secondary)
      }
      Spacer()
      Text(message).multilineTextAlignment(.trailing)
    }.padding(.vertical, 3).textSelection(.enabled)
  }

  var body: some View {
    let records = history.archive.records
    let current = records.first { $0.id == selected } ?? records.first
    let earlier = records.drop { $0.id != current?.id }.dropFirst().filter { $0.scope == current?.scope }
    let old = earlier.first { $0.id == comparison } ?? earlier.first
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("История сети", systemImage: "clock.arrow.circlepath").font(.title2.bold())
        Spacer()
        Button("Готово") { dismiss() }.keyboardShortcut(.defaultAction)
      }
      HStack {
        Picker("Мониторинг", selection: $interval) {
          Text("Выкл").tag(0)
          ForEach([1, 5, 15], id: \.self) { Text("Каждые \($0) мин").tag($0) }
        }.frame(width: 248).disabled(!eligible && interval == 0)
        Spacer()
        Toggle("Уведомления macOS", isOn: Binding(get: { history.alerts }, set: { enabled in
          requesting = true
          Task { await history.setAlerts(enabled); requesting = false }
        })).toggleStyle(.switch).disabled(requesting)
      }
      Text("Пока приложение открыто, мониторинг повторяет проверку выбранной сети. Первый снимок задаёт точку отсчёта. Уведомления приходят при первом ответе в сохранённой истории диапазона.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if !history.notificationInfo.isEmpty { Text(history.notificationInfo).foregroundStyle(Theme.warning) }
      if !history.problem.isEmpty { Text(history.problem).foregroundStyle(Theme.failure) }
      Divider()
      if let current {
        Picker("Снимок", selection: Binding(get: { current.id }, set: { selected = $0; comparison = nil })) {
          ForEach(records) { x in Text(label(x) + " · " + x.scope).tag(x.id) }
        }
        HStack {
          Picker("", selection: $mode) {
            Text("Устройства").tag(0)
            Text("Сравнение").tag(1)
            Text("Доступность").tag(2)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 375)
          TextField("Имя, IP или MAC", text: $search).textFieldStyle(.roundedBorder)
        }
        if mode == 1 {
          if let old {
            let changes = current.changes(from: old).filter { matches($0.item) }
            Picker("Сравнить с", selection: Binding(get: { old.id }, set: { comparison = $0 })) {
              ForEach(earlier) { x in Text(label(x)).tag(x.id) }
            }
            List(changes) { change in line(change.item, change.message) }
              .overlay { if changes.isEmpty { Text(search.isEmpty ? "Изменений нет" : "Нет совпадений") } }
          } else {
            ContentUnavailableView("Нет более раннего снимка", systemImage: "rectangle.on.rectangle",
              description: Text("Нужны две завершённые проверки одного диапазона."))
          }
        } else if mode == 2 {
          let snapshots = [current] + Array(earlier)
          let groups = Dictionary(grouping: snapshots.flatMap { scan in
            scan.entries.map { (entry: $0, date: scan.date) }
          }, by: { $0.entry.id })
          Text("Ответы / проверки диапазона · до выбранного снимка включительно").font(.caption)
          List(groups.keys.sorted(), id: \.self) { key in
            if let events = groups[key], let last = events.first, let first = events.last,
               events.contains(where: { matches($0.entry) }) {
              let replies = events.filter { $0.entry.replied }
              VStack(alignment: .leading) {
                line(last.entry, "\(replies.count) / \(snapshots.count)")
                Text("Первая запись · " + first.date.formatted() + "    Последний ответ · "
                  + (replies.first?.date.formatted() ?? "нет")).font(.caption).foregroundStyle(.secondary)
              }
            }
          }
        } else {
          Text("\(current.entries.count) записей · \(current.replies) ответов · \(current.seconds, specifier: "%.1f") с · без этого Mac")
          List(current.entries.filter(matches)) { item in
            line(item, item.replied ? "Ответил" : "Нет ответа")
          }
        }
      } else {
        ContentUnavailableView("История пока пуста", systemImage: "clock",
          description: Text("Нажмите «Сканировать». Обновление кэша не записывается."))
      }
      HStack {
        Text("Последние 100 проверок на этом Mac").foregroundStyle(.secondary)
        Spacer()
        Button("Удалить историю…", role: .destructive) { confirm = true }
          .disabled(records.isEmpty && history.problem.isEmpty && (history.archive.bindings?.values.allSatisfy { $0.isEmpty } ?? true))
      }
    }.padding(22).frame(width: 720, height: 580).background(Theme.panel)
      .alert("Удалить историю, привязки MAC и сведения об устройствах?", isPresented: $confirm) {
        Button("Отмена", role: .cancel) {}
        Button("Удалить", role: .destructive) { history.clear() }
      }
  }
}
