import SwiftUI
import SystemConfiguration

struct NetworkDetails {
  var label = "—"
  var mac = "—"
  var gateway = "—"
  init(_ lan: LocalNetwork) {
    let ifs = SCNetworkInterfaceCopyAll() as! [SCNetworkInterface]
    if let item = ifs.first(where: { SCNetworkInterfaceGetBSDName($0) as String? == lan.interface })
    {
      label = SCNetworkInterfaceGetLocalizedDisplayName(item) as String? ?? lan.interface
      mac = SCNetworkInterfaceGetHardwareAddressString(item) as String? ?? "—"
    }
    if let store = SCDynamicStoreCreate(nil, "lanscaner" as CFString, nil, nil),
      let keys = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/[^/]+/IPv4" as CFString)
        as? [String]
    {
      for key in keys {
        if let info = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
          info["InterfaceName"] as? String == lan.interface, let router = info["Router"] as? String
        {
          gateway = router
          break
        }
      }
    }
  }
}

struct RangePanel: View {
  @AppStorage("quickPing") private var quickPing = true
  @AppStorage("parallelism") private var parallelism = 16
  @Environment(\.dismiss) var dismiss
  let options: [LocalNetwork]
  let apply: (LocalNetwork, LocalSpan, Bool) -> Void
  @State var chosen: Int
  @State var low: String
  @State var high: String
  @AppStorage("rangesV1") private var storage = Data()
  @State private var preset = ""
  @State private var message = ""
  init(
    options: [LocalNetwork], selected: LocalNetwork?, range: LocalSpan?,
    apply: @escaping (LocalNetwork, LocalSpan, Bool) -> Void
  ) {
    self.options = options
    self.apply = apply
    let index = options.firstIndex { $0 == selected } ?? 0
    _chosen = State(initialValue: index)
    _low = State(initialValue: LocalNetwork.ip(range?.lower ?? options[index].first))
    _high = State(initialValue: LocalNetwork.ip(range?.upper ?? options[index].last))
  }
  var lan: LocalNetwork { options[chosen] }
  var span: LocalSpan? { LocalSpan(lan, low, high) }
  var saved: [LocalSpan] { (try? JSONDecoder().decode([LocalSpan].self, from: storage)) ?? [] }
  func reset() {
    low = LocalNetwork.ip(lan.first)
    high = LocalNetwork.ip(lan.last)
    preset = ""
    message = ""
  }
  func commit(_ scan: Bool) {
    guard let span else { return }
    dismiss()
    apply(lan, span, scan)
  }
  var body: some View {
    let info = NetworkDetails(lan)
    VStack(spacing: 0) {
      HStack(alignment: .top, spacing: 26) {
        VStack(spacing: 14) {
          Text(L("Сетевой интерфейс")).font(.headline)
          Picker(L("Интерфейс"), selection: $chosen) {
            ForEach(options.indices, id: \.self) { i in
              Text(options[i].interface + "  ·  " + LocalNetwork.ip(options[i].address)).tag(i)
            }
          }.labelsHidden().onChange(of: chosen) { reset() }
          Grid(alignment: .leading, horizontalSpacing: 15, verticalSpacing: 11) {
            GridRow {
              Text(L("Имя"))
              Text(info.label)
            }
            GridRow {
              Text("MAC")
              Text(info.mac)
            }
            GridRow {
              Text("IPv4")
              Text(LocalNetwork.ip(lan.address))
            }
            GridRow {
              Text(L("Маска"))
              Text(LocalNetwork.ip(lan.mask))
            }
            GridRow {
              Text(L("Шлюз"))
              Text(info.gateway)
            }
          }.monospacedDigit().textSelection(.enabled)
        }.frame(width: 270)
        Divider()
        VStack(spacing: 14) {
          Text(L("Диапазон адресов")).font(.headline)
          HStack {
            Picker(L("Сохранённые"), selection: $preset) {
              Text(L("Выбрать диапазон")).tag("")
              ForEach(saved.filter { $0.fits(lan) }, id: \.self) { r in Text(r.label).tag(r.label) }
            }.labelsHidden().onChange(of: preset) {
              if let r = saved.first(where: { $0.fits(lan) && $0.label == preset }) {
                low = LocalNetwork.ip(r.lower)
                high = LocalNetwork.ip(r.upper)
                message = ""
              }
            }
            Button {
              storage =
                (try? JSONEncoder().encode(saved.filter { !($0.label == preset && $0.fits(lan)) }))
                ?? storage
              reset()
            } label: {
              Image(systemName: "trash")
            }.disabled(preset.isEmpty).help(L("Удалить сохранённый диапазон"))
          }
          Grid(horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
              Text(L("От"))
              TextField(L("Начало"), text: $low)
              Button(L("Сохранить")) {
                if let span {
                  storage =
                    (try? JSONEncoder().encode(saved.filter { $0 != span } + [span])) ?? storage
                  preset = span.label
                  message = L("Диапазон сохранён")
                }
              }.disabled(span == nil)
            }
            GridRow {
              Text(L("До"))
              TextField(L("Конец"), text: $high)
              Button(L("Сбросить")) { reset() }
            }
          }.textFieldStyle(.roundedBorder)
          Text(
            span == nil
              ? L("Проверьте границы и порядок адресов в этой подсети.")
              : !lan.eligible
                ? L("Для этого интерфейса доступен только просмотр.")
                : message.isEmpty ? L("Адресов в диапазоне: ") + String(span?.count ?? 0) : message
          )
          .foregroundStyle(span == nil ? Theme.warning : Color.secondary).font(.callout)
        }.frame(width: 315)
      }.frame(height: 200)
        .padding(26)
      Toggle(L("Быстрая проверка · до 650 мс на адрес"), isOn: $quickPing)
        .help(L("Отключите для устройств с медленным ответом. Стандартный предел — 1 секунда."))
      Picker(L("Одновременно проверять адресов"), selection: $parallelism) {
        ForEach([4, 8, 12, 16], id: \.self) { n in Text(String(n)).tag(n) }
      }.pickerStyle(.segmented).frame(width: 440).padding(.bottom, 18)
      HStack {
        Button(L("Закрыть")) { dismiss() }.glassControls().keyboardShortcut(.cancelAction)
        Button(L("Показать")) { commit(false) }.glassControls().disabled(span == nil)
        Button(L("Сканировать")) { commit(true) }.disabled(span == nil || !lan.eligible)
          .glassAction().keyboardShortcut(.defaultAction)
      }.padding(.bottom, 22)
    }.background(Theme.panel)
  }
}

struct Column: Identifiable {
  let id: String
  let path: KeyPath<Device, String>
  let width: CGFloat
  init(_ name: String, _ path: KeyPath<Device, String>, _ width: CGFloat = 145) {
    self.id = name
    self.path = path
    self.width = width
  }
  @MainActor static let full: [Self] = [
    Column("Идентификация", \.model, 185), Column("DNS", \.dns), Column("mDNS", \.mdns),
    Column("Имя SMB", \.smb.name), Column("Домен SMB", \.smb.group),
    Column("TCP-порты", \.ports, 120),
    Column("Комментарии", \.note, 170), Column("IPv6", \.v6, 205),
    Column("Ответ на ping", \.seenLabel, 115), Column("Сеть", \.network, 75),
    Column("URL", \.link, 160), Column("Источник подписи", \.source, 215),
  ]
}
