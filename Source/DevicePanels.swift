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
  @State private var results = [DeviceTarget.Service: DeviceTarget.State]()
  @State private var current: DeviceTarget.Service?
  @State private var error = ""
  @State private var task: Task<Void, Never>?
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

  func run() {
    results = [:]
    error = ""
    task = Task {
      defer {
        task = nil
        current = nil
      }
      do {
        for service in DeviceTarget.Service.allCases {
          try Task.checkCancellation()
          current = service
          let result = try await Task.detached { try target.check(service) }.value
          try Task.checkCancellation()
          results[service] = result
        }
      } catch is CancellationError { error = L("Проверка остановлена") } catch {
        self.error = L(error.localizedDescription)
      }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label(L("Проверка TCP-портов"), systemImage: "cable.connector").font(.title2.bold())
      Text(
        (target.name == target.ip
          ? [target.ip, target.lan.interface] : [target.name, target.ip, target.lan.interface])
          .joined(separator: "   ·   ")
      ).lineLimit(2)
        .textSelection(.enabled)
      Divider()
      ForEach(DeviceTarget.Service.allCases) { service in
        if let url = target.finderURL(for: service, result: results[service]) {
          Button {
            openService(service)
          } label: {
            HStack(spacing: 8) {
              Text(String(service.rawValue)).monospacedDigit().frame(width: 44, alignment: .leading)
              Text(L(service.name))
              Spacer()
              Text(L("Доступен")).foregroundStyle(Theme.success)
              Label(L("Открыть в Finder"), systemImage: "folder").foregroundStyle(Color.accentColor)
            }.frame(height: 26).contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel(L("Открыть общие папки SMB в Finder"))
            .help(L("Открыть ") + url.absoluteString + L(" в Finder"))
        } else {
          HStack {
            Text(String(service.rawValue)).monospacedDigit().frame(width: 44, alignment: .leading)
            Text(L(service.name))
            Spacer()
            if service == current {
              ProgressView().controlSize(.small)
            } else if let url = target.terminalURL(for: service, result: results[service])
                       ?? target.browserURL(for: service, result: results[service]) {
              let ssh = service == .remote
              let action = (ssh ? L("Подключиться в Терминале") : L("Открыть в браузере")) + " · " + url.absoluteString
              Button {
                if ssh { openService(service) } else { openBrowser(service) }
              } label: {
                HStack(spacing: 5) {
                  Text(L("Доступен")).underline()
                  Image(systemName: ssh ? "terminal" : "arrow.up.right.square")
                }.foregroundStyle(Theme.success).contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityLabel(action).help(action)
            } else if let state = results[service] {
              Text(L(state.rawValue)).foregroundStyle(state == .open ? Theme.success : Color.secondary)
            } else {
              Text("—").foregroundStyle(.secondary)
            }
          }.frame(height: 20)
        }
      }
      Divider()
      if !announced.isEmpty {
        Text(L("Объявлены через Bonjour · ") + announced).textSelection(.enabled)
      }
      Text(
        L("Проверяется только TCP-соединение с выбранным устройством. Отсутствие ответа за секунду не означает, что порт закрыт.")
      ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if !error.isEmpty { Text(localizedStatus(error)).foregroundStyle(Theme.warning) }
      HStack {
        Button(L("Закрыть")) { dismiss() }.glassControls().keyboardShortcut(.cancelAction)
        Spacer()
        if let task {
          Button(L("Остановить")) { task.cancel() }
        } else {
          Button(results.isEmpty ? L("Проверить порты") : L("Повторить")) { run() }.glassAction()
        }
      }
    }.padding(24).frame(width: 490).background(Theme.panel).onDisappear { task?.cancel() }
  }
}
