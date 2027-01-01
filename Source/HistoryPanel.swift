import SwiftUI
import UserNotifications

@MainActor
final class HistoryStore: ObservableObject {
  @Published private(set) var archive = ScanArchive()
  @Published private(set) var layoutRevision = 0
  @Published var notice = ""
  @Published var problem = ""
  @Published var notificationInfo = ""
  @Published var alerts = UserDefaults.standard.bool(forKey: "history.alerts")
  let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("lanscaner/History")
  private(set) var unreadable = false
  private let queue = DispatchQueue(label: "local.lanscaner.history", qos: .utility)

  init() {
    do { archive = try HistoryDB(directory).load() }
    catch {
      unreadable = true
      problem = L("Не удалось прочитать историю. Файл сохранён без изменений.")
    }
  }

  func record(_ record: ScanRecord) {
    guard !unreadable else { return }
    let added = archive.append(record)
    save()
    guard !added.isEmpty else { return }
    notice = L("Новые ответы · ") + added.prefix(3).map { $0.name.isEmpty ? $0.ip : $0.name }
      .joined(separator: ", ") + (added.count > 3 ? L(" и ещё {0}", added.count - 3) : "")
    if alerts {
      let content = UNMutableNotificationContent()
      content.title = L("Новые устройства в сети")
      content.body = L("Впервые ответили на ping · {0}. Подробности в истории lanscaner.", added.count)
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
        if !granted { notificationInfo = L("Разрешите уведомления lanscaner в системных настройках macOS.") }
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
    guard !unreadable else { return }
    archive = ScanArchive()
    notice = ""
    save(clearing: true)
  }
  private func save(clearing: Bool = false) {
    queue.async { [archive, directory] in
      do {
        try HistoryDB(directory).save(archive, clearing: clearing)
        Task { @MainActor in
          self.problem = ""
          if clearing { self.layoutRevision += 1 }
        }
      } catch {
        Task { @MainActor in self.problem = L("История не сохранена · ") + error.localizedDescription }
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
    x.date.formatted(date: .abbreviated, time: .standard) + L(" · {0} ответов", x.replies)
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
      Text(L(message)).multilineTextAlignment(.trailing)
    }.padding(.vertical, 3).textSelection(.enabled)
  }

  var body: some View {
    let records = history.archive.records
    let current = records.first { $0.id == selected } ?? records.first
    let earlier = records.drop { $0.id != current?.id }.dropFirst().filter { $0.scope == current?.scope }
    let old = earlier.first { $0.id == comparison } ?? earlier.first
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label(L("История сети"), systemImage: "clock.arrow.circlepath").font(.title2.bold())
        Spacer()
        Button(L("Готово")) { dismiss() }.glassAction().keyboardShortcut(.defaultAction)
      }
      HStack {
        Picker(L("Мониторинг"), selection: $interval) {
          Text(L("Выкл")).tag(0)
          ForEach([1, 5, 15], id: \.self) { Text(L("Каждые {0} мин", $0)).tag($0) }
        }.frame(width: 248).disabled(!eligible && interval == 0)
        Spacer()
        Toggle(L("Уведомления macOS"), isOn: Binding(get: { history.alerts }, set: { enabled in
          requesting = true
          Task { await history.setAlerts(enabled); requesting = false }
        })).toggleStyle(.switch).disabled(requesting)
      }
      Text(L("Пока приложение открыто, мониторинг повторяет проверку выбранной сети. Первый снимок задаёт точку отсчёта. Уведомления приходят при первом ответе в сохранённой истории диапазона."))
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if !history.notificationInfo.isEmpty { Text(history.notificationInfo).foregroundStyle(Theme.warning) }
      if !history.problem.isEmpty { Text(history.problem).foregroundStyle(Theme.failure) }
      Divider()
      if let current {
        Picker(L("Снимок"), selection: Binding(get: { current.id }, set: { selected = $0; comparison = nil })) {
          ForEach(records) { x in Text(label(x) + " · " + x.scope).tag(x.id) }
        }
        HStack {
          Picker("", selection: $mode) {
            Text(L("Устройства")).tag(0)
            Text(L("Сравнение")).tag(1)
            Text(L("Доступность")).tag(2)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 375)
          TextField(L("Имя, IP или MAC"), text: $search).textFieldStyle(.roundedBorder)
        }
        if mode == 1 {
          if let old {
            let changes = current.changes(from: old).filter { matches($0.item) }
            Picker(L("Сравнить с"), selection: Binding(get: { old.id }, set: { comparison = $0 })) {
              ForEach(earlier) { x in Text(label(x)).tag(x.id) }
            }
            List(changes) { change in line(change.item, translatedLabels(change.message)) }
              .overlay { if changes.isEmpty { Text(search.isEmpty ? L("Изменений нет") : L("Нет совпадений")) } }
          } else {
            ContentUnavailableView(L("Нет более раннего снимка"), systemImage: "rectangle.on.rectangle",
              description: Text(L("Нужны две завершённые проверки одного диапазона.")))
          }
        } else if mode == 2 {
          let snapshots = [current] + Array(earlier)
          let groups = Dictionary(grouping: snapshots.flatMap { scan in
            scan.entries.map { (entry: $0, date: scan.date) }
          }, by: { $0.entry.id })
          Text(L("Ответы / проверки диапазона · до выбранного снимка включительно")).font(.caption)
          List(groups.keys.sorted(), id: \.self) { key in
            if let events = groups[key], let last = events.first, let first = events.last,
               events.contains(where: { matches($0.entry) }) {
              let replies = events.filter { $0.entry.replied }
              VStack(alignment: .leading) {
                line(last.entry, "\(replies.count) / \(snapshots.count)")
                Text(L("Первая запись · ") + first.date.formatted() + L("    Последний ответ · ")
                  + (replies.first?.date.formatted() ?? L("нет"))).font(.caption).foregroundStyle(.secondary)
              }
            }
          }
        } else {
          Text(L("{0} записей · {1} ответов · {2} с · без этого Mac", current.entries.count, current.replies, current.seconds.formatted(.number.precision(.fractionLength(1)))))
          List(current.entries.filter(matches)) { item in
            line(item, item.replied ? L("Ответил") : L("Нет ответа"))
          }
        }
      } else {
        ContentUnavailableView(L("История пока пуста"), systemImage: "clock",
          description: Text(L("Нажмите «Сканировать». Обновление кэша не записывается.")))
      }
      HStack {
        Text(L("Последние 100 проверок на этом Mac")).foregroundStyle(.secondary)
        Spacer()
        Button(L("Удалить историю…"), role: .destructive) { confirm = true }
          .disabled(history.unreadable)
      }
    }.padding(22).frame(width: 720, height: 580).background(Theme.panel)
      .alert(L("Удалить историю, резервную копию, раскладку карты, привязки MAC и профили?"), isPresented: $confirm) {
        Button(L("Отмена"), role: .cancel) {}
        Button(L("Удалить"), role: .destructive) { history.clear() }
      }
  }
}
