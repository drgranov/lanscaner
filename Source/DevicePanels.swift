import SwiftUI

struct WakePanel: View {
  @Environment(\.dismiss) private var dismiss
  let lan: LocalNetwork
  let label: String
  @State var mac: String
  @AppStorage("wake.saved") private var saved = Data()
  @State private var message = ""
  @State private var success = false
  var key: String { lan.interface + " · " + LocalNetwork.ip(lan.first) }
  var entries: [String: [String]] {
    (try? JSONDecoder().decode([String: [String]].self, from: saved)) ?? [:]
  }
  var known: [String] { entries[key] ?? [] }
  var trimmed: String {
    mac.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "-", with: ":")
      .uppercased()
  }
  var valid: Bool { (try? DeviceTarget.magicPacket(trimmed)) != nil }
  func store(_ values: [String]) {
    var next = entries
    next[key] = values
    if let data = try? JSONEncoder().encode(next) { saved = data }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Label("Wake-on-LAN", systemImage: "power").font(.title2.bold())
      Text(lan.label).monospacedDigit().foregroundStyle(.secondary)
      if !label.isEmpty { Text(L("Выбрано в таблице · ") + label).lineLimit(1) }
      HStack {
        TextField("MAC · 00:11:22:33:44:55", text: $mac).font(.body.monospaced()).textFieldStyle(
          .roundedBorder
        )
        .onChange(of: mac) {
          message = ""
          success = false
        }
        Menu(L("Избранное")) {
          ForEach(known, id: \.self) { item in Button(item) { mac = item } }
          Divider()
          if known.contains(trimmed) {
            Button(L("Убрать из избранного")) { store(known.filter { $0 != trimmed }) }
          } else {
            Button(L("Запомнить MAC на этом Mac")) { store(known + [trimmed]) }.disabled(!valid)
          }
        }.fixedSize()
      }
      if !valid && !mac.isEmpty { Text(L("Проверьте MAC-адрес устройства.")).foregroundStyle(Theme.warning) }
      Text(
        L("На устройство с этим MAC будет отправлен один пакет пробуждения через UDP 9 в локальной сети. На принимающем устройстве должна быть включена поддержка Wake-on-LAN.")
      ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if !message.isEmpty { Text(L(message)).foregroundStyle(success ? Theme.success : Theme.warning) }
      HStack {
        Button(L("Закрыть")) { dismiss() }.glassControls().keyboardShortcut(.cancelAction)
        Spacer()
        Button(L("Отправить пакет")) {
          do {
            try DeviceTarget.wake(mac: trimmed, on: lan)
            success = true
            message = L("Пакет отправлен. Пробуждение пока не подтверждено.")
          } catch {
            success = false
            message = L(error.localizedDescription)
          }
        }.glassAction().disabled(!valid || success)
      }
    }.padding(24).frame(width: 490).background(Theme.panel)
  }
}

struct PortsPanel: View {
  @Environment(\.dismiss) var dismiss
  let target: DeviceTarget
  let announced: String
  let scope: String
  @ObservedObject var health: ServiceHealth
  @ObservedObject var history: HistoryStore
  @State private var profile = ServiceProfile.quick
  @State private var records = [ServiceRun]()
  @State private var error = ""
  @State private var showLog = false
  var key: String { ServiceHealth.key(scope,target) }
  var results: [DeviceTarget.Service: DeviceTarget.State] {
    var rows = [DeviceTarget.Service: DeviceTarget.State]()
    for sample in records.first?.samples ?? [] {
      if let service = DeviceTarget.Service(rawValue:sample.port) { rows[service] = sample.state }
    }
    return rows
  }
  private func openBrowser(_ service: DeviceTarget.Service) {
    guard let url = target.browserURL(for: service, result: results[service]) else { return }
    do {
      try DeviceTarget.validate(target.lan)
      error = NSWorkspace.shared.open(url) ? "" : L("Не удалось открыть браузер.")
    } catch { self.error = L(error.localizedDescription) }
  }

  private func openService(_ service: DeviceTarget.Service) {
    let ssh = service == .remote
    guard let url = target.terminalURL(for: service, result: results[service])
      ?? target.finderURL(for: service, result: results[service]) else { return }
    let bundle = ssh ? "com.apple.Terminal" : "com.apple.finder"
    do {
      try DeviceTarget.validate(target.lan)
      guard
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
      else {
        error = ssh ? L("Не удалось найти Терминал.") : L("Не удалось найти Finder.")
        return
      }
      error = ""
      NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) {
        _, failure in
        if let failure {
          DispatchQueue.main.async {
            error = (ssh ? L("Не удалось открыть Терминал. ") : L("Не удалось открыть Finder. ")) + failure.localizedDescription
          }
        }
      }
    } catch { self.error = L(error.localizedDescription) }
  }

  func reload() {
    do { records = try health.log(key,history) }
    catch { self.error = error.localizedDescription }
  }
  func export() {
    let save = NSSavePanel()
    save.nameFieldStringValue = "services-" + target.ip + ".csv"
    if save.runModal() == .OK, let url = save.url {
      do { try ServiceRun.csv(records).write(to:url,atomically:true,encoding:.utf8) }
      catch { self.error = error.localizedDescription }
    }
  }
  var watching: Bool { health.watch?.key == key }
  var body: some View {
    VStack(alignment:.leading,spacing:12) {
      Label(L("Проверка TCP-портов"),systemImage:"cable.connector").font(.title2.bold())
      Text(target.name + "   ·   " + target.ip + "   ·   " + target.lan.interface).lineLimit(1)
      HStack {
        Picker("",selection:$profile) {
          ForEach(ServiceProfile.allCases,id:\.self) { p in Text(p.title).tag(p) }
        }.labelsHidden().frame(width:160).disabled(health.busy != nil || watching)
        Button(L("История")) { showLog.toggle() }.glassControls()
        Button(L("Экспорт CSV")) { export() }.disabled(records.isEmpty)
        Spacer()
        if let date = records.first?.date { Text(date,style:.time).foregroundStyle(.secondary) }
      }
      Divider()
      if showLog {
        ScrollView {
          LazyVStack(alignment:.leading,spacing:8) {
            if records.isEmpty { Text(L("Нет записей")) }
            ForEach(records) { run in
              Text(run.date.formatted() + " · " + (ServiceProfile(rawValue:run.profile)?.title ?? run.profile)).bold()
              ForEach(run.samples,id:\.port) { row in
                HStack {
                  Text(String(row.port)).frame(width:48,alignment:.leading)
                  if row.changed, let old = row.previous { Text(L(old.rawValue)+" →").foregroundStyle(.secondary) }
                  Text(L(row.state.rawValue))
                  Spacer()
                  Text(String(format:"%.1f ms",row.ms))
                }
              }
              Divider()
            }
          }
        }.frame(height:255)
      } else {
        ForEach(profile.services) { service in
          HStack {
            Text(String(service.rawValue)).frame(width:48,alignment:.leading)
            Text(L(service.name)).lineLimit(1)
            Spacer()
            if let row = records.first?.samples.first(where:{ $0.port == service.rawValue }) {
              Text(String(format:"%.1f ms",row.ms)).monospacedDigit().foregroundStyle(.secondary)
              if row.changed, let old = row.previous { Text(L(old.rawValue)+" →").font(.caption) }
              if row.state == .open {
                Button {
                  if service == .remote || service == .files { openService(service) } else { openBrowser(service) }
                } label: {
                  Label(L("Доступен"),systemImage:service == .remote ? "terminal" : service == .files ? "folder" : "arrow.up.right.square")
                    .foregroundStyle(Theme.success)
                }.buttonStyle(.plain)
              } else { Text(L(row.state.rawValue)).foregroundStyle(row.lost ? Theme.warning : .secondary) }
            } else { Text("—") }
          }.frame(height:23)
        }
      }
      Divider()
      HStack {
        Menu(L("Мониторинг") + " · " + (watching ? String(health.watch?.minutes ?? 0)+" min" : L("Выкл"))) {
          Button(L("Выкл")) { health.watch = nil }
          ForEach([1,5,15],id:\.self) { n in
            Button(L("Каждые {0} мин",n)) {
              health.watch = .init(key:key,profile:profile,minutes:n)
              health.start(target,scope:scope,profile:profile,history:history)
            }
          }
        }.disabled(target.mac.isEmpty || health.busy != nil || (health.watch != nil && !watching))
        Toggle(L("Уведомления macOS"), isOn:Binding(get:{history.alerts},set:{ value in Task {await history.setAlerts(value)} }))
      }
      if let pinned = health.watch {
        HStack {
          Text(pinned.key + " · " + pinned.profile.title).font(.caption).lineLimit(1)
          Spacer()
          Button(L("Остановить")) { health.watch = nil }
        }
      }
      if !announced.isEmpty { Text("Bonjour · "+announced).font(.caption) }
      Text(L("Проверяется только TCP-соединение с выбранным устройством. Отсутствие ответа за секунду не означает, что порт закрыт.")).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
      if !error.isEmpty || !health.problem.isEmpty { Text(error.isEmpty ? health.problem : error).foregroundStyle(Theme.warning) }
      HStack {
        Button(L("Закрыть")) { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        if health.busy == key {
          ProgressView().controlSize(.small)
          Button(L("Остановить")) { health.cancel() }
        } else {
          Button(L("Проверить порты")) {
            showLog = false
            error = ""
            health.start(target,scope:scope,profile:profile,history:history)
          }.glassAction().disabled(health.busy != nil)
        }
      }
    }.padding(22).frame(width:620).background(Theme.panel)
      .onAppear { reload(); if let w = health.watch, watching { profile = w.profile } }
      .onChange(of:health.latest[key]?.id) { reload() }
  }
}
