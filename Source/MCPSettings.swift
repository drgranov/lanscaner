import SwiftUI

struct MCPBadge: View {
  @ObservedObject var bridge: MCPBridge
  let enabled: Bool

  var body: some View {
    let state = !enabled ? "Выкл" : bridge.failure != nil ? "Ошибка"
      : bridge.checking ? "Проверка" : bridge.ready ? "Готов" : "Запуск"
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
        Label("Коннектор Codex", systemImage: "cable.connector")
          .font(.title2.bold())
        Spacer()
        MCPBadge(bridge: bridge, enabled: enabled)
      }
      GroupBox {
        VStack(spacing: 10) {
          LabeledContent("Канал", value: "stdio · локальный Unix-сокет")
          LabeledContent("Запросов с запуска", value: String(bridge.calls))
          LabeledContent("Последний запрос") {
            if let call = bridge.lastCall {
              Text(call.name).monospaced()
              Text(call.time.formatted(date: .abbreviated, time: .standard))
              Image(systemName: call.success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(call.success ? Theme.success : Theme.warning)
                .accessibilityLabel(call.success ? "Выполнен" : "Ошибка запроса")
            } else { Text("Пока нет").foregroundStyle(.secondary) }
          }
          Divider()
          HStack {
            Button("Проверить связь") { Task { await bridge.check() } }
              .disabled(!bridge.ready || bridge.checking)
            Button("Перезапустить", action: restart).disabled(!enabled || bridge.checking)
            Spacer()
            if bridge.checking { ProgressView().controlSize(.small) }
            else if let date = bridge.checkedAt {
              Text("Канал отвечает · " + date.formatted(date: .omitted, time: .standard))
                .foregroundStyle(Theme.success)
            }
          }
          if let message = bridge.failure {
            Text(message).foregroundStyle(Theme.failure).fixedSize(horizontal: false, vertical: true)
          }
        }.padding(9)
      }
      Text("Проверка обращается к локальному сокету. Запросы клиентов учитываются отдельно.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 12) {
        Toggle(isOn: $enabled) {
          Text("Локальный доступ MCP").fontWeight(.semibold)
          Text("Сводка по таблице и время обновления").font(.caption).foregroundStyle(.secondary)
        }
        Divider()
        Toggle(isOn: $inventory) {
          Text("Обновление и сканирование")
          Text("Кэш, Bonjour и выбранная частная сеть до 254 адресов").font(.caption).foregroundStyle(.secondary)
        }.disabled(!enabled)
        Toggle(isOn: $devices) {
          Text("Просмотр и поиск устройств")
          Text("Видимые строки, включая имена, IP и MAC").font(.caption).foregroundStyle(.secondary)
        }.disabled(!enabled)
        Toggle(isOn: Binding(get: { devices && panels }, set: { panels = $0 })) {
          Text("Открытие окон Wake-on-LAN и SMB")
          Text("Отправка пакета и подключение требуют вашего нажатия").font(.caption).foregroundStyle(.secondary)
        }.disabled(!enabled || !devices)
      }.toggleStyle(.switch).controlSize(.small)
      Divider()
      HStack {
        Text("Доступ действует для локальных процессов вашей учётной записи macOS.")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer()
        Button("Готово") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(22).frame(width: 510).background(Theme.panel)
  }
}
