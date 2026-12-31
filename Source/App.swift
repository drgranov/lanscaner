import SwiftUI
import UniformTypeIdentifiers

@main
struct LanscanerApp: App {
  @AppStorage("localMCP") private var localMCP = false
  init() {
    if CommandLine.arguments.contains("--enable-mcp") {
      UserDefaults.standard.set(true, forKey: "localMCP")
    }
  }
  var body: some Scene {
    Window("lanscaner", id: "main") { Dashboard() }
      .defaultSize(width: 1120, height: 650)
      .commands {
        CommandMenu("MCP") {
          Toggle("Локальный доступ для Codex", isOn: $localMCP)
        }
      }
  }
}

@MainActor private final class LookupBatch {
  var addresses = [String: String]()
  var started = ContinuousClock.now
}

struct Dashboard: View {
  @AppStorage("localMCP") private var localMCP = false
  @State private var showConnector = false
  @AppStorage("mcp.devices") private var shareDevices = true
  @AppStorage("mcp.panels") private var allowPanels = true
  @AppStorage("mcp.inventory") private var allowInventory = false
  @State private var operation = "none"
  @State private var outcome = "idle"
  @StateObject private var bridge = MCPBridge()
  @State private var lastRefresh: Date?
  func updateBridge() {
    if localMCP { bridge.start { mcpReply($0) } }
    else { bridge.stop() }
  }
  @StateObject private var registry = VendorStore()
  @State private var showRegistry = false
  @StateObject private var bonjour = Bonjour()
  @State private var devices = [Device]()
  @State private var selection: String?
  @State private var portTarget: DeviceTarget?
  @State private var advertised = ""
  @State private var wakeNetwork: LocalNetwork?
  @State private var wakeMAC = ""
  @State private var wakeLabel = ""
  func openWake(_ lan: LocalNetwork, _ row: Device?) {
    wakeMAC = row?.mac ?? ""
    wakeLabel = row?.displayName ?? ""
    wakeNetwork = lan
  }
  func openPorts(_ target: DeviceTarget, _ row: Device) {
    advertised = row.ports
    portTarget = target
  }
  @State private var network = "auto"
  @State private var interfaces = LocalNetwork.current()
  @State private var monitor = false
  @StateObject private var history = HistoryStore()
  @State private var showHistory = false
  @State private var interval = 0
  @State private var monitoredNetwork: LocalNetwork?
  @AppStorage("quickPing") private var quickPing = true
  @AppStorage("parallelism") private var parallelism = 16
  @State private var confirmed = [String: Date]()
  @State private var latest = Set<String>()
  @AppStorage("openwrt.gateway") private var router = ""
  @State private var dhcp: DHCPTable?
  @State private var dhcpStatus = "Нет данных"
  @State private var descriptions = [String: SSDP.Label]()
  @State private var resolved = [String: String]()
  @State private var multicast = [String: String]()
  @State private var windows = [String: SMBName]()
  @State private var generation = UUID()
  @State private var job: Task<Void, Never>?
  @State private var showDetail = false
  @State private var configured: LocalNetwork?
  @State private var range: LocalSpan?
  @State private var config = false
  @State private var privateOnly = false
  @State private var linking: Device?
  @State private var editing = false
  @State private var checked = Set<String>()
  @AppStorage("useReference") private var useReference = true
  @State private var expanded = true
  var scopeLabel: String {
    if let active, let range, range.fits(active) { return active.interface + "  ·  " + range.label }
    return active?.label ?? "Просмотр кэша и Bonjour"
  }
  var moreColumns: [Column] { expanded ? Column.full : [] }
  @FocusState private var finding: Bool
  var active: LocalNetwork? {
    if network == "auto" { return interfaces.first }
    if let configured, configured.interface == network, interfaces.contains(configured) {
      return configured
    }
    return interfaces.first { $0.interface == network }
  }
  var scoped: [Device] {
    let target = active
    return Inventory.withBonjour(
      devices, names: bonjour.names, models: bonjour.models, ports: bonjour.ports,
      hosts: bonjour.hosts, shares: bonjour.shares, appleServices: bonjour.appleServices, descriptions: descriptions
    ) { device in
      if let range { return target?.scoped(device, range: range) }
      if network == "auto", let target { return target.scoped(device) }
      return network == "auto" || network.isEmpty || device.network == network ? device : nil
    }
  }
  @State private var search = ""
  @State private var status = ""
  @State private var loading = false
  @AppStorage("smartHome.catalog") private var catalogData = Data()
  @State private var catalog = [String: String]()
  @State private var showHome = false
  @State private var importMessage = ""
  @State private var showAI = false
  @State private var sessionKey = ""
  @State private var report = Summary([])
  @AppStorage("table.order.v3") private var layout: TableColumnCustomization<Device> = .init()
  @State private var sort = [
    KeyPathComparator(\Device.v4, comparator: String.StandardComparator.localizedStandard)
  ]
  @AppStorage("aliases") private var aliases = Data()
  @State private var edits = [String: [String: String]]()
  func rows(_ scoped: [Device], includeAll: Bool = false) -> [Device] {
    let query = DeviceQuery(includeAll ? "" : search)
    let owners = Inventory.owners(devices)
    return scoped.filter { includeAll || !privateOnly || $0.localMAC }.map { item in
      var d = item
      if !d.mac.isEmpty { d.vendor = registry.vendor(d.mac) }
      d.alias = edits[d.id]?["alias"] ?? ""
      d.link = edits[d.id]?["link"] ?? ""
      d.note = edits[d.id]?["note"] ?? ""
      d.confirmed = confirmed[d.id]
      d.isThisMac = interfaces.contains {
        $0.interface == d.network && d.addresses.contains(LocalNetwork.ip($0.address))
      }
      let unique = owners[d.v4] == 1
      d.dns = unique ? resolved[d.id] ?? "" : ""
      d.mdns = unique ? multicast[d.id] ?? d.bonjourHost : d.bonjourHost
      if d.dns.lowercased().hasSuffix(".local") {
        if d.mdns.isEmpty { d.mdns = d.dns }
        d.dns = ""
      }
      d.smb = unique ? windows[d.id] ?? SMBName("") : SMBName("")
      d.netbios = d.smb.name
      if d.smb.name.isEmpty { d.smb.name = d.smbService }
      if d.isThisMac {
        d.mdns = Host.current().localizedName ?? ""
        d.model = LocalNetwork.model
        d.dns = ""
      }
      d.pingRank = d.isThisMac || latest.contains(d.id) ? 2 : checked.contains(d.id) ? 1 : 0
      if let match = dhcp?.match(d) {
        d.dhcp = match.name
        d.dhcpSource = match.source
      }
      if !d.isThisMac, let key = HomeCatalog.key(d.mac) { d.homeName = catalog[key] ?? "" }
      if !d.isThisMac, let group = history.archive.binding(d.mac, in: scopeLabel) {
        d.linkedName = group.name
        d.linkedCount = group.macs.count
      }
      if d.isThisMac { d.appleServices = [] }
      if let p = history.archive.profiles?[scopeLabel]?[d.mac], !d.isThisMac {
        d.pastName = p.name
        d.pastModel = p.model
      }
      if useReference { ReferenceLabel.all[d.mac]?.fill(&d) }
      return d
    }.filter(query.matches).sorted(
      using: sort)
  }
  var body: some View {
    let scopedRows = scoped
    let list = rows(scopedRows)
    let sources = bonjour.names.isEmpty && network != "Bonjour" ? [] : ["Bonjour"]
    let selected = list.first(where: { $0.id == selection })
    let peer = selected.flatMap { DeviceTarget($0, networks: interfaces) }
    let wakeLAN = peer?.lan ?? active.flatMap { $0.eligible ? $0 : nil }
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        Image(systemName: "network").font(.largeTitle).foregroundStyle(Theme.accent)
        VStack(alignment: .leading) {
          Text("Устройства сети").font(.title2.bold())
          Menu {
            Button("Все устройства") { privateOnly = false }
            Button("Приватные MAC · " + String(scopedRows.filter(\.localMAC).count)) { privateOnly = true }
          } label: {
            Text((privateOnly ? "Приватные MAC · " : "В списке ") + String(list.count) + " из " + String(scopedRows.count))
          }.menuStyle(.borderlessButton).fixedSize().help("Фильтр по локально назначенному MAC")
        }
        Spacer()
        Picker(
          "Интерфейс",
          selection: Binding(
            get: { network },
            set: {
              interval = 0
              dhcp = nil
              dhcpStatus = "Обновите список"
              network = $0
              range = nil
              configured = nil
            })
        ) {
          Text("Локальная сеть").tag("auto")
          Text("Все интерфейсы").tag("")
          ForEach(
            Set(sources + devices.map { $0.network } + interfaces.map { $0.interface }).sorted(), id: \.self
          ) { Text($0).tag($0) }
        }.labelsHidden().frame(width: 165).disabled(loading)
        TextField("Поиск по всем полям", text: $search).textFieldStyle(.roundedBorder).frame(
          width: 200
        ).focused($finding)
        Button {
          report = Summary(list)
          showAI = true
        } label: {
          Label("OpenAI API", systemImage: "sparkles")
        }.keyboardShortcut("i", modifiers: [.command, .shift])
          .help("Проверить ключ или отправить сводку в OpenAI")
        if loading {
          Button("Остановить") { interval = 0; job?.cancel() }
        } else {
          Button("Обновить") { refresh() }.keyboardShortcut("r")
          Button("Сканировать") { refresh(scan: true) }.buttonStyle(.borderedProminent)
            .disabled(active?.eligible != true).help(
              "Разовая проверка текущей частной сети до 254 адресов")
        }
      }.padding()
      HStack {
        Button {
          interfaces = LocalNetwork.current()
          config = !interfaces.isEmpty
        } label: {
          Label("Диапазон", systemImage: "gearshape")
        }.disabled(loading || interfaces.isEmpty).keyboardShortcut(",")
        Text(scopeLabel).monospacedDigit().lineLimit(1).help(scopeLabel)
        Button("Имя", systemImage: "pencil") { editing = true }.disabled(
          !list.contains { $0.id == selection && !$0.mac.isEmpty })
        Button("Очистить", systemImage: "trash") {
          generation = UUID()
          operation = "none"
          outcome = "idle"
          lastRefresh = nil
          devices = []
          confirmed = [:]
          dhcp = nil
          dhcpStatus = "Нет данных"
          descriptions = [:]
          resolved = [:]
          multicast = [:]
          windows = [:]
          latest = []
          checked = []
          bonjour.reset()
          selection = nil
          monitor = false
          interval = 0
          status = "Результаты очищены"
        }.disabled(loading).keyboardShortcut("k")
        Menu {
          Text("OpenWrt · DHCP")
          if !router.isEmpty {
            Text(router)
            Text(dhcpStatus)
            if let dhcp {
              Text("Аренд · \(dhcp.leases)    Привязок · \(dhcp.reservations)")
              Text("Имена в текущем списке · \(list.filter { !$0.dhcp.isEmpty }.count)")
            }
            Button("Обновить список и DHCP") { refresh() }.disabled(loading)
            Button("Отключить OpenWrt") { router = ""; dhcp = nil }.disabled(loading)
          } else {
            Button("Подключить текущий шлюз по SSH") {
              guard let active else { return }
              let gateway = NetworkDetails(active).gateway
              guard active.contains(gateway) else { status = "Нет локального шлюза"; return }
              router = gateway
              refresh()
            }.disabled(loading || active?.eligible != true)
          }
        } label: {
          Label("DHCP", systemImage: router.isEmpty ? "wifi.router" : dhcp == nil ? "wifi.router" : "checkmark.circle")
        }.fixedSize().help(router.isEmpty ? "Подключить OpenWrt" : dhcpStatus)
        Button {
          showRegistry = true
          registry.refresh()
        } label: {
          ViewThatFits(in: .horizontal) {
            Label("Обновить базу устройств", systemImage: "arrow.down.circle").fixedSize()
            Label("Базы", systemImage: "arrow.down.circle").fixedSize()
            Image(systemName: "arrow.down.circle")
          }
        }.help("Обновить базу устройств").accessibilityLabel("Обновить базу устройств")
        Button { showHome = true } label: {
          Label("Умный дом", systemImage: "house")
        }.labelStyle(.iconOnly).help("Умный дом")
        Menu("Столбцы") {
          Button(expanded ? "Только основные" : "Все столбцы") { expanded.toggle() }
          Button("Восстановить столбцы") {
            layout = .init()
            expanded = true
          }
          Divider()
          Text("Щелчок — сортировка")
          Text("Перетаскивание — порядок")
        }.fixedSize()
        Spacer()
        Button(interval == 0 ? "История" : "История · \(interval) мин", systemImage: "clock.arrow.circlepath") {
          showHistory = true
        }.fixedSize().help("История, сравнение и мониторинг доступности")
        Toggle("Авто · 30 с", isOn: $monitor).toggleStyle(.switch).controlSize(.small)
          .disabled(interval > 0).help("Обновлять кэш и Bonjour без повторной проверки ping")
        Button {
          showDetail.toggle()
        } label: {
          Image(systemName: "sidebar.right")
        }.keyboardShortcut("d").help("Карточка устройства")
        Button("Поиск") { finding = true }.keyboardShortcut("f").hidden().frame(width: 0)
      }.font(.callout).foregroundStyle(.secondary).padding(.horizontal).padding(.bottom, 10)
      Divider()
      if !history.notice.isEmpty || !history.problem.isEmpty {
        HStack {
          Label(history.problem.isEmpty ? history.notice : history.problem, systemImage: "bell.fill")
            .lineLimit(1).foregroundStyle(Theme.accent)
          Spacer()
          Button("История сети") { showHistory = true }
          if history.problem.isEmpty {
            Button { history.notice = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
          }
        }.padding(.horizontal).padding(.vertical, 7)
      }
      HStack(spacing: 0) {
        Table(list, selection: $selection, sortOrder: $sort, columnCustomization: $layout) {
          TableColumn("IPv4", value: \.v4) { d in
            AddressCell(value: d.v4.isEmpty ? d.v6 : d.v4, kind: d.v4.isEmpty ? "IPv6" : "IPv4")
          }.width(min: 150, ideal: 160).customizationID("ipv4")
          TableColumn("Имя", value: \.nameForTable) { d in
            HStack(spacing: 5) {
              ConfidenceBadge(device: d)
              Text(d.nameForTable.isEmpty ? "—" : d.nameForTable).fontWeight(.medium)
              .help(d.displayName.isEmpty ? (d.pastName.isEmpty ? "Имя не определено" : "Из истории · " + d.pastName) : d.identification.origin + " · " + d.displayName)
            }
          }.width(min: 150, ideal: 185).customizationID("name")
          TableColumn("MAC", value: \.mac) { d in
            HStack(spacing: 4) {
              if d.localMAC {
                Image(systemName: "lock.fill").foregroundStyle(Theme.accent)
                  .help("Локально назначенный MAC. Возможен частный адрес Wi-Fi.").accessibilityLabel("Локальный MAC")
              }
              AddressCell(value: d.mac, kind: "MAC")
            }
          }.width(min: 192, ideal: 210).customizationID("mac")
          TableColumn("Производитель", value: \.vendor).width(min: 190, ideal: 230).customizationID(
            "vendor")
          TableColumn("Ping", value: \.pingRank) { d in
            let ok = d.isThisMac || latest.contains(d.id)
            let ping =
              ok
              ? (d.isThisMac ? "Этот Mac" : "Ответил")
              : checked.contains(d.id) ? "Нет ответа" : "Не проверялся"
            Circle().fill(ok ? Theme.success : checked.contains(d.id) ? Theme.warning : Theme.inactive)
              .frame(width: 10, height: 10).frame(maxWidth: .infinity).accessibilityLabel(ping)
              .help(ping)
          }.width(58).customizationID("ping")
          TableColumnForEach(moreColumns) { column in
            TableColumn(column.id, value: column.path) { d in
              if column.path == \Device.v6 {
                AddressCell(value: d.v6, kind: "IPv6")
              } else {
                Text(d[keyPath: column.path]).lineLimit(1).help(
                  column.id == "TCP-порты" ? "Объявлены через Bonjour" : d[keyPath: column.path])
              }
            }.width(min: column.width, ideal: column.width + 20).customizationID(
              "extra." + column.id)
          }
        }.alternatingRowBackgrounds().tableStyle(.bordered).font(
          .system(.callout, design: .monospaced)
        )
        .contextMenu(forSelectionType: String.self) { ids in
          if let id = ids.first, let row = list.first(where: { $0.id == id }) {
            if !row.isThisMac && !row.mac.isEmpty {
              Button("Привязка и история MAC…") { linking = row }
            }
            if let target = DeviceTarget(row, networks: interfaces) {
              Button("Wake-on-LAN") { openWake(target.lan, row) }
              Button("Проверить TCP-порты") { openPorts(target, row) }
              Divider()
            }
            Button("Изменить имя") {
              selection = id
              editing = true
            }.disabled(row.mac.isEmpty)
            Button("Скопировать адрес") {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(row.addresses.joined(separator: " "), forType: .string)
            }
          }
        } primaryAction: { ids in
          selection = ids.first
          showDetail = true
        }
        .overlay {
          if list.isEmpty {
            ContentUnavailableView(
              loading ? "Обновление…" : "Нет записей", systemImage: "network",
              description: Text(
                devices.isEmpty && bonjour.names.isEmpty
                  ? "Таблицы соседей пусты или недоступны." : "Измените фильтр поиска."))
          }
        }
        if showDetail {
          Divider()
          ScrollView {
            if let device = list.first(where: { $0.id == selection }) {
              detail(device)
            } else {
              ContentUnavailableView(
                "Выберите устройство", systemImage: "desktopcomputer",
                description: Text("Адреса, имена Bonjour и заметки"))
            }
          }.frame(width: 270).background(Theme.panel)
        }
      }
      Divider()
      HStack {
        if loading { ProgressView().controlSize(.small) }
        Text(status).lineLimit(2)
        Button { showConnector = true } label: {
          MCPBadge(bridge: bridge, enabled: localMCP)
        }
        .fixedSize().help("Состояние и настройки локального коннектора")
        .accessibilityLabel("Настройки MCP")
        .sheet(isPresented: $showConnector) {
          MCPSettings(bridge: bridge, enabled: $localMCP, devices: $shareDevices,
            panels: $allowPanels, inventory: $allowInventory, restart: updateBridge)
        }
        if bonjour.failed { Text("Bonjour недоступен").foregroundStyle(Theme.warning) }
        Spacer()
        if !ReferenceLabel.all.isEmpty {
          Toggle("Справочник LanScan", isOn: $useReference).help(
            "Дополнять пустые поля модели и SMB по MAC из локального снимка LanScan")
        }
        Button("Wake-on-LAN", systemImage: "power") {
          if let wakeLAN { openWake(wakeLAN, peer == nil ? nil : selected) }
        }.disabled(wakeLAN == nil).help("Разбудить по MAC в текущей сети")
        Button("Порты", systemImage: "cable.connector") {
          if let peer, let selected { openPorts(peer, selected) }
        }.disabled(peer == nil).help("Выберите другое устройство в локальной сети для проверки TCP")
        Button("Экспорт CSV") { export(list) }.disabled(list.isEmpty)

      }.padding(12)
    }.background(Theme.chrome).frame(minWidth: 1070, minHeight: 490)
      .sheet(isPresented: $showHistory) {
        HistoryPanel(history: history, interval: $interval, eligible: active?.eligible == true)
      }
      .onChange(of: interval) {
        monitoredNetwork = interval > 0 ? active : nil
        if interval > 0 {
          monitor = false
          if !loading { refresh(scan: true, requireCurrentNetwork: true) }
        }
      }
      .task(id: interval) {
        let minutes = interval
        guard minutes > 0 else { return }
        while !Task.isCancelled {
          do { try await Task.sleep(for: .seconds(minutes * 60)) } catch { return }
          guard interval == minutes else { return }
          guard let pinned = monitoredNetwork, pinned == active, LocalNetwork.current().contains(pinned) else {
            interval = 0
            status = "Мониторинг остановлен · сеть изменилась"
            return
          }
          if !loading && !config { refresh(scan: true, requireCurrentNetwork: true) }
        }
      }
      .task(id: monitor) {
        while monitor && !Task.isCancelled {
          do { try await Task.sleep(for: .seconds(30)) } catch { return }
          if !loading { refresh() }
        }
      }
      .onChange(of: localMCP) { updateBridge() }
      .onDisappear {
        interval = 0
        bridge.stop()
        generation = UUID()
        job?.cancel()
        sessionKey = ""
      }
      .sheet(isPresented: $config) {
        if !interfaces.isEmpty {
          RangePanel(options: interfaces, selected: active, range: range) { lan, span, scan in
            interval = 0
            network = lan.interface
            if dhcp?.network != lan { dhcp = nil; dhcpStatus = "Обновите список" }
            configured = lan
            range = span
            search = ""
            selection = nil
            if scan { refresh(scan: true) } else { status = "Показаны записи выбранного диапазона" }
          }
        }
      }
      .sheet(item: $linking) { row in
        PrivateMACPanel(history: history, device: row, scope: scopeLabel, devices: rows(scoped, includeAll: true))
      }
      .sheet(isPresented: $editing) {
        if let id = selection {
          VStack(alignment: .leading, spacing: 16) {
            Text("Имя устройства").font(.headline)
            TextField("Имя", text: binding(id, "alias"))
            Button("Готово") { editing = false }.keyboardShortcut(.defaultAction)
          }.padding(24).frame(width: 360).background(Theme.panel)
        }
      }
      .sheet(item: $wakeNetwork) { lan in WakePanel(lan: lan, label: wakeLabel, mac: wakeMAC) }
      .sheet(item: $portTarget) { target in PortsPanel(target: target, announced: advertised) }
      .sheet(isPresented: $showRegistry) { VendorPanel(store: registry) }
      .sheet(isPresented: $showHome) { homePanel(rows(scoped, includeAll: true)) }
      .sheet(isPresented: $showAI) { AssistantPanel(report: report, key: $sessionKey) }
      .onAppear {
        updateBridge()
        catalog = (try? JSONDecoder().decode([String: String].self, from: catalogData)) ?? [:]
        edits = (try? JSONDecoder().decode([String: [String: String]].self, from: aliases)) ?? [:]
        refresh()
      }
  }
  func binding(_ id: String, _ key: String) -> Binding<String> {
    Binding(
      get: { edits[id]?[key] ?? "" },
      set: { value in
        edits[id, default: [:]][key] = value
        if let data = try? JSONEncoder().encode(edits) { aliases = data }
      })
  }
  private func importHome() {
    let panel = NSOpenPanel()
    panel.title = "Выберите JSON или core.device_registry"
    panel.showsHiddenFiles = true
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
      guard info.isRegularFile == true, let size = info.fileSize, size <= 8_388_608 else {
        importMessage = "Выберите файл размером до 8 МБ."
        return
      }
      let result = try HomeCatalog(data: Data(contentsOf: url))
      catalogData = try JSONEncoder().encode(result.entries)
      catalog = result.entries
      importMessage = "Справочник обновлён"
    } catch {
      importMessage = "Нет однозначных пар MAC и имени или файл недоступен. Справочник сохранён без изменений."
    }
  }

  private func homePanel(_ devices: [Device]) -> some View {
    let matches = devices.filter { !$0.homeName.isEmpty }
    let hints = devices.filter { $0.homeName.isEmpty && !$0.homeHint.isEmpty }
    return VStack(alignment: .leading, spacing: 14) {
      Label("Умный дом", systemImage: "house").font(.title2.bold())
      Text("В справочнике · \(catalog.count)    Совпало по MAC · \(matches.count)    Подсказки · \(hints.count)")
      List(matches + hints) { d in
        HStack {
          Text(d.v4).monospaced().frame(width: 140, alignment: .leading)
          VStack(alignment: .leading) {
            Text(d.homeName.isEmpty ? d.homeHint : d.homeName + " · MAC")
            Text(d.mac + "  " + d.displayName).font(.caption).foregroundStyle(.secondary)
          }
          Spacer()
          Button("Показать") { privateOnly = false; search = d.mac.isEmpty ? d.v4 : d.mac; selection = d.id; showHome = false }
        }
      }.textSelection(.enabled)
      Text("Импорт заменяет справочник. Выберите core.device_registry из Home Assistant или JSON с полями mac и name. Совпавшие имена доступны через MCP при разрешённом чтении. Подсказки по модели и сетевым именам требуют проверки.").font(.caption).foregroundStyle(.secondary)
      if !importMessage.isEmpty { Text(importMessage).font(.caption) }
      HStack {
        Button("Импортировать…") { importHome() }
        Button("Очистить справочник") { catalog = [:]; catalogData = Data(); importMessage = "" }.disabled(catalog.isEmpty)
        Spacer()
        Button("Готово") { showHome = false }.keyboardShortcut(.defaultAction)
      }
    }.padding(22).frame(width: 650, height: 430)
  }

  func detail(_ d: Device) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      Image(systemName: "externaldrive.connected.to.line.below").font(.largeTitle).foregroundStyle(
        Theme.accent)
      if !d.homeName.isEmpty { Text("Умный дом · MAC · " + d.homeName) }
      if !d.homeHint.isEmpty { Text("Подсказка · " + d.homeHint) }
      Text(d.title).font(.title3.bold())
      HStack { ConfidenceBadge(device: d); Text(d.confidenceTitle) }
      if !d.appleHint.isEmpty { Text("Подсказка · " + d.appleHint).font(.caption) }
      if !d.mac.isEmpty && !d.isThisMac {
        if d.linkedCount > 0 { Text(d.linkedName + " · MAC: " + String(d.linkedCount)) }
        Button("Привязка и история MAC…") { linking = d }
      }
      if let p = history.archive.profiles?[scopeLabel]?[d.mac] {
        VStack(alignment: .leading) {
          Text("В истории с " + p.first.formatted(date: .abbreviated, time: .omitted))
          Text("Наблюдений · \(p.observations)    Ответов · \(p.replies)")
          if !p.name.isEmpty { Text("Последнее имя · " + p.name + " " + p.origin) }
          if !p.model.isEmpty { Text("Последняя модель · " + p.model) }
        }.font(.caption).foregroundStyle(.secondary)
      }
      if !d.identification.origin.isEmpty { Text("Источник имени · " + d.identification.origin).foregroundStyle(.secondary).font(.caption) }
      if !d.dhcp.isEmpty { Text(d.dhcpSource + " · " + d.dhcp) }
      if !d.ssdp.isEmpty { Text("SSDP · " + d.ssdp) }
      if !d.netbios.isEmpty { Text("NetBIOS · " + d.netbios) }
      if !d.smbService.isEmpty { Text("SMB · Bonjour · " + d.smbService) }
      if !d.source.isEmpty { Text(d.source).foregroundStyle(.secondary).font(.caption) }
      if !d.ports.isEmpty { Text("TCP через Bonjour · " + d.ports) }
      if !d.vendor.isEmpty { Text(d.vendor).foregroundStyle(.secondary) }
      if d.localMAC { Text("Локально назначенный MAC").font(.caption) }
      if d.displayName.isEmpty {
        if let dhcp {
          switch dhcp.status(for: d) {
          case "leasedWithoutName": Text("DHCP · аренда без имени")
          case "reservedWithoutName": Text("DHCP · привязка без имени")
          case "noMatch": Text("DHCP · нет совпадения MAC и IP")
          default: EmptyView()
          }
        }
        if d.localMAC {
          Text("Сверьте MAC с адресом Wi-Fi в настройках устройства для этой сети.")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      if !d.model.isEmpty { Text("Модель · " + d.model) }
      if !d.mdns.isEmpty { Text("mDNS · " + d.mdns) }
      if d.netbios.isEmpty && d.smbService.isEmpty && !d.smb.name.isEmpty { Text("SMB · " + d.smb.name) }
      if !d.smb.group.isEmpty { Text("Группа · " + d.smb.group) }
      if !d.dns.isEmpty { Text(d.isThisMac ? "Этот Mac" : "DNS · " + d.dns) }
      if let seen = d.confirmed {
        Text("Ответ на ping · " + seen.formatted(date: .abbreviated, time: .standard)).font(
          .caption)
      }
      if let target = DeviceTarget(d, networks: interfaces) {
        HStack {
          Button("Wake-on-LAN") { openWake(target.lan, d) }
          Button("Порты") { openPorts(target, d) }
        }
      }
      if !d.v4.isEmpty {
        Button("Открыть SMB в Finder") {
          if let url = URL(string: "smb://" + d.v4) { NSWorkspace.shared.open(url) }
        }
      }
      Divider()
      ForEach(([d.mac] + d.addresses).filter { !$0.isEmpty }, id: \.self) { address in
        HStack {
          Text(address).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
          Spacer()
          Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(address, forType: .string)
          } label: {
            Image(systemName: "doc.on.doc")
          }.help("Скопировать адрес")
        }
      }
      if !d.names.isEmpty { Text("Bonjour · " + d.names.joined(separator: ", ")) }
      Divider()
      if !d.mac.isEmpty {
        TextField("Своё имя", text: binding(d.id, "alias"))
        TextField("Ссылка HTTP или HTTPS", text: binding(d.id, "link"))
        if let url = d.webURL { Link("Открыть ссылку", destination: url) }
        TextField("Заметка", text: binding(d.id, "note"), axis: .vertical).lineLimit(3...7)
      } else {
        Text("У адреса Bonjour нет MAC. Сохранение имени отключено.").font(.caption)
      }
      Text("Запись в кэше не подтверждает, что устройство сейчас в сети.").font(.caption)
        .foregroundStyle(.secondary)
    }.textFieldStyle(.roundedBorder).padding().id(d.id)
  }
  // Start lookups alongside discovery. Apply results only to the same device and address.
  func resolveNames(_ snapshot: [Device], on target: LocalNetwork, scan: Bool,
                    token: UUID, skipping: [String: String]) -> [String: String] {
    var scheduled = [String: String]()
    let local = snapshot.compactMap { target.scoped($0, range: range) }
    for d in local.prefix(64) where !d.v4.isEmpty && d.v4 != LocalNetwork.ip(target.address) {
      guard skipping[d.id] != d.v4 else { continue }
      scheduled[d.id] = d.v4
      let id = d.id
      let ip = d.v4
      func valid() -> Bool {
        generation == token && devices.contains { $0.id == id && target.scoped($0, range: range)?.v4 == ip }
      }
      Task {
        let name = await MulticastName.resolve(ip, on: target)
        if valid() && !name.isEmpty { multicast[id] = name }
      }
      if scan && target.eligible {
        Task {
          let name = await SMBName.lookup(ip, on: target)
          if valid() { windows[id] = name }
        }
      }
      Task {
        let name = await Task.detached(priority: .utility) { LocalNetwork.hostname(ip) }.value
        if valid(), let name {
          let value = Device.cleanLabel(name)
          if !value.isEmpty { resolved[id] = value }
        }
      }
      Task {
        let name = await MulticastName.resolve(ip, on: target, multicast: false)
        if valid(), !name.isEmpty { resolved[id] = name }
      }
    }
    return scheduled
  }
  func refresh(scan: Bool = false, requireCurrentNetwork: Bool = false) {
    guard !loading else { return }
    let previous = active
    interfaces = LocalNetwork.current()
    let target = active
    if (requireCurrentNetwork && previous != target) || (interval > 0 && monitoredNetwork != target) {
      interval = 0
      status = "Сеть сменилась. Проверьте выбранный интерфейс."
      return
    }
    if let range, target.map({ range.fits($0) }) != true {
      status = "Сеть сменилась. Выберите диапазон заново."
      return
    }
    if scan && target?.eligible != true {
      status = "Выберите подключённую частную сеть до 254 адресов"
      return
    }
    let start = ContinuousClock.now
    let token = UUID()
    generation = token
    latest = []
    checked = []
    resolved = [:]
    descriptions = [:]
    windows = [:]
    multicast = [:]
    operation = scan ? "scan_network" : "refresh_devices"
    outcome = "running"
    loading = true
    status = scan ? "Проверка локальной сети…" : "Обновление кэша и поиск Bonjour…"
    dhcp = nil
    var routerTask: Task<DHCPTable, Error>?
    let gateway = router
    if !gateway.isEmpty, let target, target.eligible, NetworkDetails(target).gateway == gateway {
      dhcpStatus = "Чтение таблицы аренд…"
      routerTask = Task.detached(priority: .utility) {
        try DHCPTable.read(network: target, gateway: gateway)
      }
    } else { dhcpStatus = "Выбран другой шлюз или интерфейс" }
    bonjour.start()
    job = Task {
      defer {
        loading = false
        bonjour.stop()
      }
      do {
        let initial = try await Task.detached { try Inventory.snapshot() }.value
        try Task.checkCancellation()
        devices = initial
        let discovery = Task { () -> [String: SSDP.Label] in
          guard let target, target.eligible else { return [:] }
          let known = Set(initial.compactMap { target.scoped($0, range: range) }.flatMap(\.addresses))
          return await SSDP.discover(on: target, known: known)
        }
        defer { discovery.cancel() }
        let batch = LookupBatch()
        batch.addresses = target.map { resolveNames(initial, on: $0, scan: scan, token: token, skipping: [:]) } ?? [:]
        var answers = Set<String>()
        if scan, let target {
          answers = try await target.check(range: range, limit: parallelism, fast: quickPing) { done, total, replies in
            guard generation == token, !Task.isCancelled else { return }
            status = "Проверено адресов: " + String(done) + " из " + String(total)
            if done % 60 == 0, done < total,
               let partial = try? await Task.detached(priority: .utility, operation: { try Inventory.snapshot() }).value,
               generation == token, !Task.isCancelled, LocalNetwork.current().contains(target) {
              devices = partial
              let added = resolveNames(partial, on: target, scan: true, token: token, skipping: batch.addresses)
              if !added.isEmpty {
                batch.addresses.merge(added) { _, new in new }
                batch.started = .now
              }
            }
            let local = devices.compactMap { target.scoped($0, range: range) }
            latest = Inventory.respondingIDs(local, answers: replies)
          }
        } else {
          try await Task.sleep(for: .seconds(5))
        }
        try Task.checkCancellation()
        let updated = try await Task.detached { try Inventory.snapshot() }.value
        try Task.checkCancellation()
        devices = updated
        if let routerTask, let target {
          let value = await routerTask.result
          try Task.checkCancellation()
          if generation == token && router == gateway && LocalNetwork.current().contains(target)
              && NetworkDetails(target).gateway == gateway {
            switch value {
            case .success(let table):
              dhcp = table
              dhcpStatus = "Обновлено · " + Date.now.formatted(date: .omitted, time: .standard)
            case .failure(let problem): dhcpStatus = problem.localizedDescription
            }
          } else { dhcpStatus = "Сеть изменилась" }
        }
        let descriptionsByIP = await discovery.value
        try Task.checkCancellation()
        if let target, LocalNetwork.current().contains(target) {
          let initialIDs = Set(initial.flatMap { row in row.addresses.map { row.id + "|" + $0 } })
          descriptions = descriptionsByIP.filter { ip, _ in
            updated.contains { $0.network == target.interface && $0.addresses.contains(ip)
              && initialIDs.contains($0.id + "|" + ip) }
          }
        }
        if let target {
          let local = devices.compactMap { target.scoped($0, range: range) }
          latest = Inventory.respondingIDs(local, answers: answers)
          if scan { checked = Set(local.map(\.id)) }
          for id in latest { confirmed[id] = Date() }
          for d in local where batch.addresses[d.id] != nil && batch.addresses[d.id] != d.v4 {
            resolved[d.id] = nil
            multicast[d.id] = nil
            windows[d.id] = nil
          }
          let late = resolveNames(updated, on: target, scan: scan, token: token, skipping: batch.addresses)
          let waitStart = late.isEmpty ? batch.started : ContinuousClock.now
          let deadline = waitStart.advanced(by: .seconds(scan ? 4.2 : 3.1))
          if (!batch.addresses.isEmpty || !late.isEmpty) && deadline > .now {
            status = "Определение имён…"
            try await Task.sleep(until: deadline, clock: .continuous)
          }
        }
        try Task.checkCancellation()
        if scan, let target {
          guard LocalNetwork.current().contains(target) else { throw URLError(.networkConnectionLost) }
          let local = scoped.compactMap { target.scoped($0, range: range) }
          let entries = ScanRecord.capture(rows(local, includeAll: true), answers: answers,
                                           ownIP: LocalNetwork.ip(target.address))
          let duration = start.duration(to: .now).components
          history.record(ScanRecord(id: token, date: Date(), scope: scopeLabel,
            seconds: Double(duration.seconds) + Double(duration.attoseconds) / 1e18, entries: entries))
        }
        if range == nil && !network.isEmpty && network != "auto"
          && !devices.contains(where: { $0.network == network }) && network != "Bonjour" && active == nil
        {
          network = "auto"
        }
        outcome = "completed"
        lastRefresh = Date()
        status =
          (scan ? "Ответили на ping: " + String(answers.count) : "Кэш macOS и Bonjour") + " · "
          + Date.now.formatted(date: .omitted, time: .standard) + " · "
          + String(start.duration(to: .now).components.seconds) + " с"
      } catch is CancellationError {
        generation = UUID()
        if routerTask != nil && dhcp == nil { dhcpStatus = "Обновление прервано" }
        outcome = "cancelled"
        status = "Остановлено"
      } catch {
        if routerTask != nil && dhcp == nil { dhcpStatus = "Обновление не выполнено" }
        outcome = "failed"
        status = "Ошибка · " + error.localizedDescription
      }
    }
  }
  func export(_ list: [Device]) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "lanscaner.csv"
    if panel.runModal() == .OK, let url = panel.url {
      do { try Inventory.csv(list).write(to: url, atomically: true, encoding: .utf8) } catch {
        status = error.localizedDescription
      }
    }
  }
}

struct AssistantPanel: View {
  @Environment(\.dismiss) var dismiss
  let report: Summary
  @Binding var key: String
  @State private var question = ""
  @State private var result = ""
  @State private var checked = false
  @State private var operation: Task<Void, Never>?
  var busy: Bool { operation != nil }
  var token: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }
  func run(check: Bool) {
    guard !busy, !token.isEmpty else { return }
    let secret = token
    result = ""
    operation = Task {
      let session = URLSession(configuration: .ephemeral)
      defer {
        session.invalidateAndCancel()
        operation = nil
      }
      do {
        if check {
          try await Summary.verify(key: secret, session: session)
          checked = true
          result = "Модель доступна. Проверка не расходует токены генерации."
        } else {
          result = try await report.send(key: secret, question: question, session: session)
          checked = true
        }
      } catch {
        if (error as NSError).code == 401 { checked = false }
        if !Task.isCancelled { result = error.localizedDescription }
      }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("OpenAI API", systemImage: "sparkles").font(.title.bold())
        Spacer()
        Text(Summary.model).font(.body.monospaced()).foregroundStyle(.secondary)
      }
      HStack {
        Circle().fill(checked ? Theme.success : Color.secondary).frame(width: 8, height: 8)
        Text(checked ? "Доступ подтверждён" : token.isEmpty ? "Нужен ключ API" : "Ключ не проверен")
        Spacer()
        Link("Получить ключ", destination: URL(string: "https://platform.openai.com/api-keys")!)
      }
      HStack {
        SecureField("Ключ OpenAI API", text: $key).textFieldStyle(.roundedBorder)
          .onChange(of: key) {
            checked = false
            result = ""
          }
        Button("Забыть") { key = "" }.disabled(token.isEmpty)
        Button("Проверить ключ") { run(check: true) }.disabled(token.isEmpty)
      }.disabled(busy)
      Text(
        "Ключ хранится в памяти до закрытия окна приложения. Проверка запрашивает сведения о модели без отправки сводки."
      ).font(.callout).foregroundStyle(.secondary)
      Divider()
      Text("Сводка видимых строк").font(.headline)
      Text(report.text).monospacedDigit().textSelection(.enabled)
      TextField("Ваш вопрос о сводке (необязательно)", text: $question, axis: .vertical)
        .lineLimit(2...4).textFieldStyle(.roundedBorder).disabled(busy)
      Text(
        "В OpenAI уйдут эти счётчики, просьба их объяснить и текст вопроса. Приложение не добавляет IP, MAC, имена или заметки. Оплата по тарифу API."
      ).font(.callout).foregroundStyle(.secondary)
      if !result.isEmpty {
        ScrollView {
          Text(result).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxHeight: 165)
      }
      HStack {
        Button("Закрыть") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        if busy {
          ProgressView().controlSize(.small)
          Button("Отменить") { operation?.cancel() }
        }
        Button("Отправить сводку") { run(check: false) }.disabled(
          token.isEmpty || busy || report.total == 0
        ).buttonStyle(.borderedProminent)
      }
    }.padding(24).frame(width: 570).background(Theme.panel).onDisappear { operation?.cancel() }
  }
}

struct AddressCell: View {
  let value: String
  let kind: String
  @State private var copied = false
  var body: some View {
    HStack(spacing: 4) {
      Text(value).lineLimit(1).truncationMode(.middle).font(.system(.callout, design: .monospaced))
        .help(value)
      Spacer(minLength: 0)
      if !value.isEmpty {
        Button {
          let board = NSPasteboard.general
          board.clearContents()
          copied = board.setString(value, forType: .string)
        } label: {
          Image(systemName: copied ? "checkmark" : "doc.on.doc")
            .foregroundStyle(copied ? Theme.success : Color.secondary).frame(width: 20, height: 20)
            .contentShape(Rectangle())
        }.buttonStyle(.borderless).accessibilityLabel("Копировать " + kind).help(
          copied ? "Скопировано" : "Копировать " + kind
        )
        .task(id: copied) {
          if copied {
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
          }
        }
      }
    }
  }
}

extension Dashboard {
  func mcpReply(_ data: Data) -> Data {
    func result(_ value: [String: Any]) -> Data {
      (try? JSONSerialization.data(withJSONObject: value)) ?? Data()
    }
    guard let input = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let tool = input["name"] as? String, let args = input["arguments"] as? [String: Any]
    else { return result(["error": "Invalid request"]) }
    guard localMCP else { return result(["error": "MCP отключён"]) }
    if tool == "database_status" {
      guard args.isEmpty else { return result(["error": "No arguments expected"]) }
      return result(registry.databaseStatus)
    }
    if tool == "refresh_devices" || tool == "scan_network" {
      guard args.isEmpty, allowInventory else {
        return result(["error": "Включите «Обновление и сканирование» в настройках MCP"])
      }
      guard !showHistory, !showConnector, !showRegistry, !showHome, linking == nil, !config, !editing, !showAI, portTarget == nil, wakeNetwork == nil else {
        return result(["error": "Закройте диалоговое окно lanscaner"])
      }
      if loading {
        guard operation == tool else { return result(["error": "Дождитесь завершения текущей операции"]) }
      } else {
        let scan = tool == "scan_network"
        refresh(scan: scan, requireCurrentNetwork: scan)
        guard loading else { return result(["error": status]) }
      }
    }
    if ["list_devices", "list_unidentified", "list_private_devices"].contains(tool) && !shareDevices {
      return result(["error": "Доступ к списку устройств отключён в настройках MCP"])
    }
    if tool == "open_panel" && (!shareDevices || !allowPanels || showConnector || showHistory || showRegistry || showHome || linking != nil) {
      return result(["error": "Проверьте разрешения MCP и закройте окно настроек"])
    }
    let list = rows(scoped)
    var summary: [String: Any] = ["visible": list.count, "updating": loading,
      "filtered": privateOnly || !search.isEmpty, "pingReplies": list.filter { !$0.isThisMac && $0.pingRank == 2 }.count,
      "lastRefresh": lastRefresh?.ISO8601Format() ?? "unknown"]
    if shareDevices { summary["privateMACs"] = list.filter(\.localMAC).count }
    summary["unnamed"] = list.filter { $0.displayName.isEmpty }.count
    summary["dhcpAvailable"] = dhcp != nil
    summary["serverVersion"] = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    switch tool {
    case "status", "launch_app", "refresh_devices", "scan_network":
      summary["operation"] = operation
      summary["outcome"] = outcome
      summary["inventoryAllowed"] = allowInventory
      summary["operationId"] = generation.uuidString
      return result(summary)
    case "list_devices", "list_unidentified", "list_private_devices":
      let term = (args["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let offset = args["offset"] as? Int ?? 0
      guard offset >= 0 else { return result(["error": "Invalid offset"]) }
      let evidence = IdentityHistory(history.archive.records, scope: scopeLabel)
      let matches = list.filter { d in
        if tool == "list_private_devices" && !d.localMAC { return false }
        if tool == "list_unidentified" && !d.displayName.isEmpty { return false }
        return term.isEmpty || ([d.displayName, d.vendor, d.model, d.mac, d.smb.name, d.mdns, d.dns, d.dhcp, d.pastName, d.pastModel, d.appleHint, d.linkedName] + d.addresses + d.names)
          .contains { $0.localizedCaseInsensitiveContains(term) }
      }
      let page = matches.dropFirst(offset).prefix(50)
      summary["matched"] = matches.count
      if matches.count > offset + page.count { summary["nextOffset"] = offset + page.count }
      summary["devices"] = page.map { d -> [String: Any] in
        var item: [String: Any] = ["id": d.id, "name": d.displayName, "nameSource": d.identification.origin, "addresses": d.addresses,
          "vendor": d.vendor, "model": d.model, "mac": d.mac, "interface": d.network,
          "state": d.isThisMac ? "thisMac" : d.pingRank == 2 ? "pingReply" : d.pingRank == 1 ? "noReply" : "unverified"]
        var identity = evidence.fields(for: d, dhcp: dhcp)
        if let p = history.archive.profiles?[scopeLabel]?[d.mac] {
          var profile: [String: Any] = ["firstSeen": p.first.ISO8601Format(), "lastSeen": p.last.ISO8601Format(),
            "observations": p.observations, "replies": p.replies, "lastIP": p.lastIP,
            "lastName": p.name, "nameSource": p.origin, "lastModel": p.model]
          if let date = p.namedAt { profile["namedAt"] = date.ISO8601Format() }
          identity["profile"] = profile
        }
        item["identity"] = identity
        if !d.dhcp.isEmpty { item["dhcpName"] = d.dhcp; item["dhcpSource"] = d.dhcpSource }
        if let date = d.confirmed { item["lastReply"] = date.ISO8601Format() }
        return item
      }
      return result(summary)
    case "open_panel":
      guard !loading, !config, !editing, !showAI, portTarget == nil, wakeNetwork == nil,
        let id = args["id"] as? String, let row = list.first(where: { $0.id == id }),
        let target = DeviceTarget(row, networks: interfaces),
        (try? DeviceTarget.validate(target.lan)) != nil
      else { return result(["error": "Close dialogs, wait for refresh and choose another local device."]) }
      switch args["panel"] as? String {
      case "wake": openWake(target.lan, row)
      case "smb": openPorts(target, row)
      default: return result(["error": "Unknown panel"])
      }
      NSApp.activate(ignoringOtherApps: true)
      return result(["opened": true, "requiresUserAction": true])
    default: return result(["error": "Unknown tool"])
    }
  }
}
