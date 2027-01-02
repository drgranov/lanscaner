import SwiftUI

struct MCPBadge: View {
  @ObservedObject var bridge: MCPBridge
  let enabled: Bool

  var body: some View {
    let state = !enabled ? L("Выкл") : bridge.failure != nil ? L("Ошибка")
      : bridge.checking ? L("Проверка") : bridge.ready ? L("Готов") : L("Запуск")
    HStack(spacing: 6) {
      Circle().fill(!enabled ? Color.secondary : bridge.failure != nil ? Theme.failure
        : bridge.ready && !bridge.checking ? Theme.success : Theme.warning).frame(width: 8, height: 8)
      Text("MCP · " + state).fontWeight(.medium)
    }
  }
}

struct MCPSettings: View {
  @ObservedObject var bridge: MCPBridge
  @Binding var enabled: Bool
  @Binding var devices: Bool
  @Binding var panels: Bool
  @Binding var inventory: Bool
  let restart: () -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Label(L("Коннектор Codex"), systemImage: "cable.connector")
          .font(.title2.bold())
        Spacer()
        MCPBadge(bridge: bridge, enabled: enabled)
      }
      GroupBox {
        VStack(spacing: 10) {
          LabeledContent(L("Канал"), value: L("stdio · локальный Unix-сокет"))
          LabeledContent(L("Запросов с запуска"), value: String(bridge.calls))
          LabeledContent(L("Последний запрос")) {
            if let call = bridge.lastCall {
              Text(call.name).monospaced()
              Text(call.time.formatted(date: .abbreviated, time: .standard))
              Image(systemName: call.success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(call.success ? Theme.success : Theme.warning)
                .accessibilityLabel(call.success ? L("Выполнен") : L("Ошибка запроса"))
            } else { Text(L("Пока нет")).foregroundStyle(.secondary) }
          }
          Divider()
          HStack {
            Button(L("Проверить связь")) { Task { await bridge.check() } }
              .disabled(!bridge.ready || bridge.checking)
            Button(L("Перезапустить"), action: restart).disabled(!enabled || bridge.checking)
            Spacer()
            if bridge.checking { ProgressView().controlSize(.small) }
            else if let date = bridge.checkedAt {
              Text(L("Канал отвечает · ") + date.formatted(date: .omitted, time: .standard))
                .foregroundStyle(Theme.success)
            }
          }
          if let message = bridge.failure {
            Text(L(message)).foregroundStyle(Theme.failure).fixedSize(horizontal: false, vertical: true)
          }
        }.padding(9)
      }
      Text(L("Проверка обращается к локальному сокету. Запросы клиентов учитываются отдельно."))
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 12) {
        Toggle(isOn: $enabled) {
          Text(L("Локальный доступ MCP")).fontWeight(.semibold)
          Text(L("Сводка по таблице и время обновления")).font(.caption).foregroundStyle(.secondary)
        }
        Divider()
        Toggle(isOn: $inventory) {
          Text(L("Обновление и сканирование"))
          Text(L("Кэш, сканирование, проверка служб, мониторинг и базы IEEE")).font(.caption).foregroundStyle(.secondary)
        }.disabled(!enabled)
        Toggle(isOn: $devices) {
          Text(L("Просмотр и поиск устройств"))
          Text(L("Таблица и история. Вместе с обновлением — имена и CSV")).font(.caption).foregroundStyle(.secondary)
        }.disabled(!enabled)
        Toggle(isOn: Binding(get: { devices && panels }, set: { panels = $0 })) {
          Text(L("Открытие окон Wake-on-LAN и SMB"))
          Text(L("Отправка пакета и подключение требуют вашего нажатия")).font(.caption).foregroundStyle(.secondary)
        }.disabled(!enabled || !devices)
      }.toggleStyle(.switch).controlSize(.small)
      Divider()
      HStack {
        Text(L("Доступ действует для локальных процессов вашей учётной записи macOS."))
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer()
        Button(L("Готово")) { dismiss() }.glassAction().keyboardShortcut(.defaultAction)
      }
    }.glassControls().padding(22).frame(width: 510).background(Theme.panel)
  }
}
