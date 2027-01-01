import SwiftUI

@MainActor
final class VendorStore: ObservableObject {
  @Published private(set) var saved = [VendorRegistry: VendorRegistry.Snapshot]()
  @Published private(set) var failures = [VendorRegistry: String]()
  @Published private(set) var pending = Set<VendorRegistry>()
  @Published private(set) var percent = [VendorRegistry: Int]()
  private var index = Inventory.vendors
  private var bundled = [VendorRegistry: [String: String]]()

  init() {
    for source in VendorRegistry.allCases {
      if source != .large,
         let url = Bundle.main.url(forResource: source.rawValue, withExtension: "json"),
         let data = try? Data(contentsOf: url),
         let entries = try? JSONDecoder().decode([String: String].self, from: data) {
        bundled[source] = entries
        index.merge(entries) { _, new in new }
      }
      if let snapshot = source.load() { apply(snapshot, for: source) }
    }
  }

  private func apply(_ snapshot: VendorRegistry.Snapshot, for source: VendorRegistry) {
    if let old = saved[source]?.entries ?? bundled[source] {
      for prefix in old.keys { index.removeValue(forKey: prefix) }
    }
    if source == .large { index = index.filter { $0.key.count != 6 } }
    index.merge(snapshot.entries) { _, new in new }
    saved[source] = snapshot
  }

  func vendor(_ mac: String) -> String {
    Inventory.manufacturer(mac, vendors: index)
  }

  func count(_ source: VendorRegistry) -> Int {
    saved[source]?.entries.count ?? (source == .large ? Inventory.vendors.count : bundled[source]?.count ?? 0)
  }

  var databaseStatus: [String: Any] {
    let sources = VendorRegistry.allCases.map { source -> [String: Any] in
      let state = pending.contains(source) ? "downloading" : failures[source] != nil ? "failed"
        : saved[source] != nil ? "updated" : "bundled"
      var row: [String: Any] = ["registry": source.rawValue, "entries": count(source), "state": state]
      if let date = saved[source]?.date { row["lastSuccess"] = date.ISO8601Format() }
      if pending.contains(source) { row["percent"] = percent[source] ?? 0 }
      return row
    }
    return ["prefixCount": index.count, "registries": sources, "updating": !pending.isEmpty]
  }

  func refresh(_ sources: [VendorRegistry] = VendorRegistry.allCases) {
    guard pending.isEmpty else { return }
    pending = Set(sources)
    for source in sources {
      failures[source] = nil
      percent[source] = 0
      let previous = count(source)
      Task {
        do { apply(try await source.refresh(previousCount: previous) { value in await MainActor.run { self.percent[source] = value } }, for: source) }
        catch { failures[source] = error.localizedDescription }
        pending.remove(source)
      }
    }
  }
}

struct VendorPanel: View {
  @ObservedObject var store: VendorStore
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label(L("База устройств"), systemImage: "externaldrive").font(.title2.bold())
      Text(L("Справочники производителей IEEE хранятся на этом Mac. В интернет отправляются только запросы файлов без адресов ваших устройств."))
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      ForEach(VendorRegistry.allCases) { source in
        Divider()
        HStack(spacing: 14) {
          Group {
            if store.pending.contains(source) {
              ProgressView().controlSize(.small)
            } else if store.failures[source] != nil {
              Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
            } else if store.saved[source] != nil {
              Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
              Image(systemName: "circle.dashed").foregroundStyle(.secondary)
            }
          }.font(.title2).frame(width: 24)
          VStack(alignment: .leading, spacing: 4) {
            Text("IEEE " + source.rawValue).bold()
            Text(source.path).font(.caption).foregroundStyle(.secondary)
          }.frame(width: 112, alignment: .leading)
          VStack(alignment: .leading, spacing: 3) {
            if store.pending.contains(source) { Text(L("Загрузка и проверка · ") + String(store.percent[source] ?? 0) + "%") }
            else if let error = store.failures[source] { Text(localizedStatus(error)).foregroundStyle(.red) }
            else if store.saved[source] != nil { Text(L("Обновлено")) }
            else { Text(store.count(source) > 0 ? L("Встроенная копия") : L("Ещё не загружено")) }
            if let saved = store.saved[source] {
              Text(L("Локальная копия · ") + saved.date.formatted(date: .abbreviated, time: .shortened))
                .font(.caption).foregroundStyle(.secondary)
            }
          }.fixedSize(horizontal: false, vertical: true)
          Spacer()
          Text(store.count(source).formatted()).monospacedDigit()
        }.frame(minHeight: 42)
      }
      Divider()
      HStack {
        Button(L("Закрыть")) { dismiss() }.glassControls().keyboardShortcut(.cancelAction)
        Spacer()
        if !store.pending.isEmpty {
          Text(L("Загрузка продолжится после закрытия")).font(.caption)
        } else {
          if !store.failures.isEmpty {
            Button(L("Повторить ошибки")) { store.refresh(Array(store.failures.keys)) }.glassControls()
          }
          Button(L("Обновить все")) { store.refresh() }.glassAction().keyboardShortcut(.defaultAction)
        }
      }
    }.padding(22).frame(width: 590)
  }
}
