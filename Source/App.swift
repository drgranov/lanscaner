import SwiftUI
import UniformTypeIdentifiers

@main
struct LanscanerApp: App {
  @StateObject private var routers = RouterStore()
  @AppStorage(AppLanguage.preference) private var language = AppLanguage.ru
  @AppStorage("localMCP") private var localMCP = false
  init() {
    if CommandLine.arguments.contains("--enable-mcp") {
      UserDefaults.standard.set(true, forKey: "localMCP")
    }
  }
  var body: some Scene {
    Window("lanscaner", id: "main") { Dashboard(routers:routers) }
      .defaultSize(width: 1120, height: 650)
      .commands {
        CommandMenu("MCP") {
          Toggle(L("Локальный доступ для Codex"), isOn: $localMCP).id(language)
        }
      }
    Window(L("Управление роутерами"), id:"routers") {
      RouterWindow(store:routers).environment(\.locale,Locale(identifier:language.rawValue)).id(language)
    }.windowResizability(.contentSize).defaultLaunchBehavior(.suppressed)
  }
}

@MainActor private final class LookupBatch {
  var addresses = [String: String]()
  var started = ContinuousClock.now
}

struct Dashboard: View {
  @AppStorage(AppLanguage.preference) private var language = AppLanguage.ru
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
  @StateObject private var health = ServiceHealth()
  @State private var showMap = false
  @State private var showHistory = false
  @State private var remoteMonitor = false
  @State private var restoreAuto = false
  @State private var interval = 0
  @State private var monitoredNetwork: LocalNetwork?
  @AppStorage("quickPing") private var quickPing = true
  @AppStorage("parallelism") private var parallelism = 16
  @State private var confirmed = [String: Date]()
  @State private var latest = Set<String>()
  @ObservedObject var routers: RouterStore
  @Environment(\.openWindow) private var openWindow
  private var router: String { routers.active?.gateway ?? "" }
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
      VStack(spacing: 0) {
      HStack(spacing: 10) {
        Image(systemName: "network").font(.largeTitle).foregroundStyle(Theme.accent)
        VStack(alignment: .leading) {
          Text(L("Устройства сети")).font(.title2.bold())
          Menu {
            Button(L("Все устройства")) { privateOnly = false }
            Button(L("Приватные MAC · ") + String(scopedRows.filter(\.localMAC).count)) { privateOnly = true }
          } label: {
            Text((privateOnly ? L("Приватные MAC · ") : L("В списке ")) + String(list.count) + L(" из ") + String(scopedRows.count))
          }.menuStyle(.borderlessButton).fixedSize().help(L("Фильтр по локально назначенному MAC"))
        }
        Spacer()
        Menu {
          ForEach(AppLanguage.allCases, id: \.self) { option in
            Button {
              language = option
            } label: {
              if language == option { Label(option.title, systemImage: "checkmark") }
              else { Text(option.title) }
            }
          }
        } label: {
          Label(language.rawValue.uppercased(), systemImage: "globe")
        }.fixedSize().help(L("Язык")).accessibilityLabel(L("Язык")).accessibilityIdentifier("languageMenu")
        Picker(
          L("Интерфейс"),
          selection: Binding(
            get: { network },
            set: {
              // Rebuilding localized picker labels can reselect the same interface.
              guard network != $0 else { return }
              interval = 0
              dhcp = nil
              dhcpStatus = "Обновите список"
              network = $0
              range = nil
              configured = nil
            })
        ) {
          Text(L("Локальная сеть")).tag("auto")
          Text(L("Все интерфейсы")).tag("")
          ForEach(
            Set(sources + devices.map { $0.network } + interfaces.map { $0.interface }).sorted(), id: \.self
          ) { Text($0).tag($0) }
        }.labelsHidden().frame(width: 165).disabled(loading)
        TextField(L("Поиск по всем полям"), text: $search).textFieldStyle(.roundedBorder).frame(
          minWidth: 100, idealWidth: 180, maxWidth: 220
        ).focused($finding)
        Button {
          report = Summary(list)
          showAI = true
        } label: {
          Label("OpenAI API", systemImage: "sparkles")
        }.keyboardShortcut("i", modifiers: [.command, .shift])
          .help(L("Проверить ключ или отправить сводку в OpenAI"))
        if loading {
          Button(L("Остановить"), systemImage:"stop.fill") { interval = 0; job?.cancel() }.buttonStyle(.glassProminent).tint(.red)
        } else {
          Button(L("Обновить"), systemImage: "arrow.clockwise") { refresh() }.keyboardShortcut("r")
          Button(L("Сканировать"), systemImage: "wave.3.right.circle.fill") { refresh(scan: true) }.glassAction()
            .disabled(active?.eligible != true).help(
              L("Разовая проверка текущей частной сети до 254 адресов"))
        }
      }.glassControls().padding(.horizontal,16).padding(.vertical,13)
      HStack(spacing: 6) {
        Picker(L("Вид сети"), selection: $showMap) {
          Text(L("Таблица")).tag(false)
          Text(L("Карта")).tag(true)
        }.pickerStyle(.segmented).labelsHidden().fixedSize().help(L("Таблица или карта · ⌘2"))
        Button(L("Переключить вид")) { showMap.toggle() }
          .keyboardShortcut("2").hidden().frame(width: 0)
        Button {
          interfaces = LocalNetwork.current()
          config = !interfaces.isEmpty
        } label: {
          Label(L("Диапазон"), systemImage: "gearshape")
        }.disabled(loading || interfaces.isEmpty).keyboardShortcut(",")
        Text(L(scopeLabel)).monospacedDigit().lineLimit(1).help(L(scopeLabel))
        Button(L("Имя"), systemImage: "pencil") { editing = true }.disabled(
          !list.contains { $0.id == selection && !$0.mac.isEmpty })
        Button(L("Очистить"), systemImage: "trash") {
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
        routerMenu(list)
        Button {
          showRegistry = true
          registry.refresh()
        } label: {
          ViewThatFits(in: .horizontal) {
            Label(L("Обновить базу устройств"), systemImage: "arrow.down.circle").fixedSize()
            Label(L("Базы"), systemImage: "arrow.down.circle").fixedSize()
            Image(systemName: "arrow.down.circle")
          }
        }.help(L("Обновить базу устройств")).accessibilityLabel(L("Обновить базу устройств"))
        Button { showHome = true } label: {
          Label(L("Умный дом"), systemImage: "house")
        }.labelStyle(.iconOnly).help(L("Умный дом"))
        Menu {
          Button(expanded ? L("Только основные") : L("Все столбцы")) { expanded.toggle() }
          Button(L("Восстановить столбцы")) {
            layout = .init()
            expanded = true
          }
          Divider()
          Text(L("Щелчок — сортировка"))
          Text(L("Перетаскивание — порядок"))
        } label: {
          Label(L("Столбцы"), systemImage: "rectangle.split.3x1")
        }.labelStyle(.iconOnly).fixedSize().disabled(showMap).help(L("Столбцы"))
        Spacer()
        Button(interval == 0 ? L("История") : L("История · {0} мин", interval), systemImage: "clock.arrow.circlepath") {
          showHistory = true
        }.fixedSize().help(L("История, сравнение и мониторинг доступности"))
        Toggle(L("Авто · 30 с"), isOn: $monitor).toggleStyle(.switch).controlSize(.small)
          .disabled(interval > 0).help(L("Обновлять кэш и Bonjour без повторной проверки ping"))
        Button {
          showDetail.toggle()
        } label: {
          Image(systemName: "sidebar.right")
        }.keyboardShortcut("d").help(L("Карточка устройства"))
        Button(L("Поиск")) { finding = true }.keyboardShortcut("f").hidden().frame(width: 0)
      }.glassControls().controlSize(.small).font(.callout).padding(.horizontal,16).padding(.bottom,12)
      }.background(ToolbarSurface())
      Divider()
      if !history.notice.isEmpty || !history.problem.isEmpty {
        HStack {
          Label(history.problem.isEmpty ? history.notice : history.problem, systemImage: "bell.fill")
            .lineLimit(1).foregroundStyle(Theme.accent)
          Spacer()
          Button(L("История сети")) { showHistory = true }
          if history.problem.isEmpty {
            Button { history.notice = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
          }
        }.padding(.horizontal).padding(.vertical, 7)
      }
      HStack(spacing: 0) {
        if showMap {
          NetworkMap(devices: list, scope: scopeLabel, directory: history.directory, serviceRuns: health.latest,
                     selection: $selection, details: $showDetail).id(scopeLabel + "/" + String(history.layoutRevision) + language.rawValue)
        } else {
        Table(list, selection: $selection, sortOrder: $sort, columnCustomization: $layout) {
          TableColumn("IPv4", value: \.v4) { d in
            AddressCell(value: d.v4.isEmpty ? d.v6 : d.v4, kind: d.v4.isEmpty ? "IPv6" : "IPv4")
          }.width(min: 150, ideal: 160).customizationID("ipv4")
          TableColumn(L("Имя"), value: \.nameForTable) { d in
            HStack(spacing: 5) {
              ConfidenceBadge(device: d)
              Text(d.nameForTable.isEmpty ? "—" : d.nameForTable).fontWeight(.medium)
              .help(d.displayName.isEmpty ? (d.pastName.isEmpty ? L("Имя не определено") : L("Из истории · ") + d.pastName) : translatedLabels(d.identification.origin) + " · " + d.displayName)
            }
          }.width(min: 150, ideal: 185).customizationID("name")
          TableColumn("MAC", value: \.mac) { d in
            HStack(spacing: 4) {
              if d.localMAC {
                Image(systemName: "lock.fill").foregroundStyle(Theme.accent)
                  .help(L("Локально назначенный MAC. Возможен частный адрес Wi-Fi.")).accessibilityLabel(L("Локальный MAC"))
              }
              AddressCell(value: d.mac, kind: "MAC")
            }
          }.width(min: 192, ideal: 210).customizationID("mac")
          TableColumn(L("Производитель"), value: \.vendor) { d in
            Text(d.vendor == "Без MAC" ? L("Без MAC") : d.vendor).lineLimit(1)
          }.width(min: 190, ideal: 230).customizationID(
            "vendor")
          TableColumn("Ping", value: \.pingRank) { d in
            let ok = d.isThisMac || latest.contains(d.id)
            let ping =
              ok
              ? (d.isThisMac ? L("Этот Mac") : L("Ответил"))
              : checked.contains(d.id) ? L("Нет ответа") : L("Не проверялся")
            Circle().fill(ok ? Theme.success : checked.contains(d.id) ? Theme.warning : Theme.inactive)
              .frame(width: 10, height: 10).frame(maxWidth: .infinity).accessibilityLabel(ping)
              .help(ping)
          }.width(58).customizationID("ping")
          TableColumnForEach(moreColumns) { column in
            TableColumn(L(column.id), value: column.path) { d in
              if column.path == \Device.v6 {
                AddressCell(value: d.v6, kind: "IPv6")
              } else {
                Text(column.path == \Device.source ? translatedLabels(d.source) : d[keyPath: column.path]).lineLimit(1).help(
                  column.path == \Device.ports ? L("Объявлены через Bonjour") : d[keyPath: column.path])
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
              Button(L("Привязка и история MAC…")) { linking = row }
            }
            if let target = DeviceTarget(row, networks: interfaces) {
              Button("Wake-on-LAN") { openWake(target.lan, row) }
              Button(L("Проверить TCP-порты")) { openPorts(target, row) }
              Divider()
            }
            Button(L("Изменить имя")) {
              selection = id
              editing = true
            }.disabled(row.mac.isEmpty)
            Button(L("Скопировать адрес")) {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(row.addresses.joined(separator: " "), forType: .string)
            }
          }
        } primaryAction: { ids in
          selection = ids.first
          showDetail = true
        }
        .id(language)
        .overlay {
          if list.isEmpty {
            ContentUnavailableView(
              loading ? L("Обновление…") : L("Нет записей"), systemImage: "network",
              description: Text(
                devices.isEmpty && bonjour.names.isEmpty
                  ? L("Таблицы соседей пусты или недоступны.") : L("Измените фильтр поиска.")))
          }
        }
        }
        if showDetail {
          Divider()
          ScrollView {
            if let device = list.first(where: { $0.id == selection }) {
              detail(device)
            } else {
              ContentUnavailableView(
                L("Выберите устройство"), systemImage: "desktopcomputer",
                description: Text(L("Адреса, имена Bonjour и заметки")))
            }
          }.frame(width: 270).background(Theme.panel)
        }
      }
      Divider()
      HStack {
        if loading { ProgressView().controlSize(.small) }
        if let watch = health.watch {
          Button { health.watch = nil } label: {
            Label("TCP · " + watch.profile.title + " · " + String(watch.minutes) + " min",systemImage:"stop.circle")
          }.help(L("Остановить мониторинг"))
        }
        Text(localizedStatus(status)).lineLimit(2)
        Button { showConnector = true } label: {
          MCPBadge(bridge: bridge, enabled: localMCP).id(language)
        }
        .fixedSize().help(L("Состояние и настройки локального коннектора"))
        .accessibilityLabel(L("Настройки MCP"))
        .sheet(isPresented: $showConnector) {
          MCPSettings(bridge: bridge, enabled: $localMCP, devices: $shareDevices,
            panels: $allowPanels, inventory: $allowInventory, restart: updateBridge)
        }
        if bonjour.failed { Text(L("Bonjour недоступен")).foregroundStyle(Theme.warning) }
        Spacer()
        if !ReferenceLabel.all.isEmpty {
          Toggle(L("Справочник LanScan"), isOn: $useReference).help(
            L("Дополнять пустые поля модели и SMB по MAC из локального снимка LanScan"))
        }
        Button("Wake-on-LAN", systemImage: "power") {
          if let wakeLAN { openWake(wakeLAN, peer == nil ? nil : selected) }
        }.disabled(wakeLAN == nil).help(L("Разбудить по MAC в текущей сети"))
        Button(L("Порты"), systemImage: "cable.connector") {
          if let peer, let selected { openPorts(peer, selected) }
        }.disabled(peer == nil).help(L("Выберите другое устройство в локальной сети для проверки TCP"))
        Button(L("Экспорт CSV"), systemImage:"square.and.arrow.up") { export(list) }.disabled(list.isEmpty)

      }.glassControls().padding(12).background(ToolbarSurface())
    }.background(Theme.chrome).frame(minWidth: 1070, minHeight: 490)
      .environment(\.locale, Locale(identifier: language.rawValue))
      .sheet(isPresented: $showHistory) {
        HistoryPanel(history: history, interval: $interval, eligible: active?.eligible == true)
      }
      .onChange(of: routers.active) {
        dhcp = nil
        dhcpStatus = router.isEmpty ? "Нет данных" : "Обновите список"
        if !loading && !router.isEmpty { refresh() }
      }
      .onChange(of: allowInventory) { if !allowInventory && remoteMonitor { interval = 0 } }
      .onChange(of: interval) {
        if interval == 0 && remoteMonitor {
          if restoreAuto { monitor = true }
          remoteMonitor = false
          restoreAuto = false
        }
        monitoredNetwork = interval > 0 ? active : nil
        if interval > 0 {
          monitor = false
          if !loading { refresh(scan: true, requireCurrentNetwork: true) }
        }
      }
      .onChange(of:scopeLabel) { health.reset() }
      .onChange(of:history.layoutRevision) { health.reset() }
      .task(id:health.watch) {
        guard let pinned = health.watch else { return }
        while !Task.isCancelled {
          do { try await Task.sleep(for:.seconds(60 * pinned.minutes)) } catch { return }
          guard health.watch == pinned else { return }
          if loading || health.busy != nil { continue }
          guard let target = scoped.compactMap({DeviceTarget($0,networks:interfaces)}).first(where:{ServiceHealth.key(scopeLabel,$0) == pinned.key}),
                (try? DeviceTarget.validate(target.lan)) != nil else {
            health.watch = nil
            status = "Мониторинг остановлен · сеть изменилась"
            return
          }
          let samePeer = await Task.detached {
            guard let cache = try? Inventory.read("arp") else { return false }
            return Inventory.parse(cache,vendors:[:]).contains {
              $0.network == target.lan.interface && $0.addresses.contains(target.ip) && $0.mac == target.mac
            }
          }.value
          guard health.watch == pinned, !Task.isCancelled else { return }
          guard samePeer else {
            health.watch = nil
            status = "Мониторинг остановлен · сеть изменилась"
            return
          }
          health.start(target,scope:scopeLabel,profile:pinned.profile,history:history)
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
      .onChange(of: localMCP) { if !localMCP && remoteMonitor { interval = 0 }; updateBridge() }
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
            Text(L("Имя устройства")).font(.headline)
            TextField(L("Имя"), text: binding(id, "alias"))
            Button(L("Готово")) { editing = false }.glassAction().keyboardShortcut(.defaultAction)
          }.padding(24).frame(width: 360).background(Theme.panel)
        }
      }
      .sheet(item: $wakeNetwork) { lan in WakePanel(lan: lan, label: wakeLabel, mac: wakeMAC) }
      .sheet(item: $portTarget) { target in PortsPanel(target: target, announced: advertised,scope: scopeLabel,health: health,history: history) }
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
  private func routerMenu(_ list: [Device]) -> some View {
    let state = router.isEmpty ? routers.inactiveStatus : dhcp == nil ? L("Настроено") : L("Подключено")
    return Menu {
      Button(L("Управление роутерами") + "…") { openWindow(id:"routers") }
      Divider()
      Text("OpenWrt · " + state)
      if let profile = routers.active {
        Text(profile.name + " · " + profile.gateway)
        Text(localizedStatus(dhcpStatus))
        if let dhcp {
          Text(profile.usePassword ? L("Аренд · {0}",dhcp.leases) : L("Аренд · {0}    Привязок · {1}",dhcp.leases,dhcp.reservations))
          Text(L("Имена в текущем списке · {0}", list.filter { !$0.dhcp.isEmpty }.count))
        }
        Button(L("Обновить список и DHCP")) { refresh() }.disabled(loading)
        Button(L("Отключить OpenWrt")) { routers.select(nil) }.disabled(loading)
      }
      Divider()
      plannedRouter("Keenetic", L("Список клиентов и имена устройств"))
      plannedRouter("ASUS", L("Клиенты и привязка к узлам AiMesh"))
      plannedRouter("TP-Link · Deco", L("Клиенты и узлы Deco на совместимых моделях"))
    } label: {
      Label(L("Роутеры"), systemImage: dhcp == nil ? "wifi.router" : "checkmark.circle")
    }.fixedSize().accessibilityIdentifier("routerMenu").help("OpenWrt · " + state + (router.isEmpty ? "" : " · " + localizedStatus(dhcpStatus)))
  }

  private func plannedRouter(_ brand: String, _ description: String) -> some View {
    Menu(brand + " · " + L("В планах")) {
      Text(description)
      Text(L("Адаптер пока не подключён. Данные не запрашиваются."))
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
    panel.title = L("Выберите JSON или core.device_registry")
    panel.showsHiddenFiles = true
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
      guard info.isRegularFile == true, let size = info.fileSize, size <= 8_388_608 else {
        importMessage = L("Выберите файл размером до 8 МБ.")
        return
      }
      let result = try HomeCatalog(data: Data(contentsOf: url))
      catalogData = try JSONEncoder().encode(result.entries)
      catalog = result.entries
      importMessage = L("Справочник обновлён")
    } catch {
      importMessage = L("Нет однозначных пар MAC и имени или файл недоступен. Справочник сохранён без изменений.")
    }
  }

  private func homePanel(_ devices: [Device]) -> some View {
    let matches = devices.filter { !$0.homeName.isEmpty }
    let hints = devices.filter { $0.homeName.isEmpty && !$0.homeHint.isEmpty }
    return VStack(alignment: .leading, spacing: 14) {
      Label(L("Умный дом"), systemImage: "house").font(.title2.bold())
      Text(L("В справочнике · {0}    Совпало по MAC · {1}    Подсказки · {2}", catalog.count, matches.count, hints.count))
      List(matches + hints) { d in
        HStack {
          Text(d.v4).monospaced().frame(width: 140, alignment: .leading)
          VStack(alignment: .leading) {
            Text(d.homeName.isEmpty ? translatedLabels(d.homeHint) : d.homeName + " · MAC")
            Text(d.mac + "  " + d.displayName).font(.caption).foregroundStyle(.secondary)
          }
          Spacer()
          Button(L("Показать")) { privateOnly = false; search = d.mac.isEmpty ? d.v4 : d.mac; selection = d.id; showHome = false }
        }
      }.textSelection(.enabled)
      Text(L("Импорт заменяет справочник. Выберите core.device_registry из Home Assistant или JSON с полями mac и name. Совпавшие имена доступны через MCP при разрешённом чтении. Подсказки по модели и сетевым именам требуют проверки.")).font(.caption).foregroundStyle(.secondary)
      if !importMessage.isEmpty { Text(importMessage).font(.caption) }
      HStack {
        Button(L("Импортировать…")) { importHome() }
        Button(L("Очистить справочник")) { catalog = [:]; catalogData = Data(); importMessage = "" }.disabled(catalog.isEmpty)
        Spacer()
        Button(L("Готово")) { showHome = false }.glassAction().keyboardShortcut(.defaultAction)
      }
    }.padding(22).frame(width: 650, height: 430)
  }

  func detail(_ d: Device) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      Image(systemName: "externaldrive.connected.to.line.below").font(.largeTitle).foregroundStyle(
        Theme.accent)
      if !d.homeName.isEmpty { Text(L("Умный дом · MAC · ") + d.homeName) }
      if !d.homeHint.isEmpty { Text(L("Подсказка · ") + translatedLabels(d.homeHint)) }
      Text(d.displayName.isEmpty && d.vendor == "Без MAC" ? L("Без MAC") : d.title).font(.title3.bold())
      HStack { ConfidenceBadge(device: d).id(language); Text(translatedLabels(d.confidenceTitle)) }
      if !d.appleHint.isEmpty { Text(L("Подсказка · ") + translatedLabels(d.appleHint)).font(.caption) }
      if !d.mac.isEmpty && !d.isThisMac {
        if d.linkedCount > 0 { Text(d.linkedName + " · MAC: " + String(d.linkedCount)) }
        Button(L("Привязка и история MAC…")) { linking = d }
      }
      if let p = history.archive.profiles?[scopeLabel]?[d.mac] {
        VStack(alignment: .leading) {
          Text(L("В истории с ") + p.first.formatted(date: .abbreviated, time: .omitted))
          Text(L("Наблюдений · {0}    Ответов · {1}", p.observations, p.replies))
          if !p.name.isEmpty { Text(L("Последнее имя · ") + p.name + " " + translatedLabels(p.origin)) }
          if !p.model.isEmpty { Text(L("Последняя модель · ") + p.model) }
        }.font(.caption).foregroundStyle(.secondary)
      }
      if !d.identification.origin.isEmpty { Text(L("Источник имени · ") + translatedLabels(d.identification.origin)).foregroundStyle(.secondary).font(.caption) }
      if !d.dhcp.isEmpty { Text(d.dhcpSource + " · " + d.dhcp) }
      if !d.ssdp.isEmpty { Text("SSDP · " + d.ssdp) }
      if !d.netbios.isEmpty { Text("NetBIOS · " + d.netbios) }
      if !d.smbService.isEmpty { Text("SMB · Bonjour · " + d.smbService) }
      if !d.source.isEmpty { Text(translatedLabels(d.source)).foregroundStyle(.secondary).font(.caption) }
      if !d.ports.isEmpty { Text(L("TCP через Bonjour · ") + d.ports) }
      if !d.vendor.isEmpty { Text(d.vendor == "Без MAC" ? L("Без MAC") : d.vendor).foregroundStyle(.secondary) }
      if d.localMAC { Text(L("Локально назначенный MAC")).font(.caption) }
      if d.displayName.isEmpty {
        if let dhcp {
          switch dhcp.status(for: d) {
          case "leasedWithoutName": Text(L("DHCP · аренда без имени"))
          case "reservedWithoutName": Text(L("DHCP · привязка без имени"))
          case "noMatch": Text(L("DHCP · нет совпадения MAC и IP"))
          default: EmptyView()
          }
        }
        if d.localMAC {
          Text(L("Сверьте MAC с адресом Wi-Fi в настройках устройства для этой сети."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      if !d.model.isEmpty { Text(L("Модель · ") + d.model) }
      if !d.mdns.isEmpty { Text("mDNS · " + d.mdns) }
      if d.netbios.isEmpty && d.smbService.isEmpty && !d.smb.name.isEmpty { Text("SMB · " + d.smb.name) }
      if !d.smb.group.isEmpty { Text(L("Группа · ") + d.smb.group) }
      if !d.dns.isEmpty { Text(d.isThisMac ? L("Этот Mac") : "DNS · " + d.dns) }
      if let seen = d.confirmed {
        Text(L("Ответ на ping · ") + seen.formatted(date: .abbreviated, time: .standard)).font(
          .caption)
      }
      if let target = DeviceTarget(d, networks: interfaces) {
        HStack {
          Button("Wake-on-LAN") { openWake(target.lan, d) }
          Button(L("Порты")) { openPorts(target, d) }
        }
      }
      if !d.v4.isEmpty {
        Button(L("Открыть SMB в Finder")) {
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
          }.help(L("Скопировать адрес"))
        }
      }
      if !d.names.isEmpty { Text("Bonjour · " + d.names.joined(separator: ", ")) }
      Divider()
      if !d.mac.isEmpty {
        TextField(L("Своё имя"), text: binding(d.id, "alias"))
        TextField(L("Ссылка HTTP или HTTPS"), text: binding(d.id, "link"))
        if let url = d.webURL { Link(L("Открыть ссылку"), destination: url) }
        TextField(L("Заметка"), text: binding(d.id, "note"), axis: .vertical).lineLimit(3...7)
      } else {
        Text(L("У адреса Bonjour нет MAC. Сохранение имени отключено.")).font(.caption)
      }
      Text(L("Запись в кэше не подтверждает, что устройство сейчас в сети.")).font(.caption)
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
    let currentProfile = routers.active
    let gateway = router
    if let currentProfile, let target, target.eligible, NetworkDetails(target).gateway == gateway {
      dhcpStatus = "Чтение таблицы аренд…"
      routerTask = Task.detached(priority: .utility) {
        try await currentProfile.read(on:target)
      }
    } else { dhcpStatus = currentProfile == nil ? "Нет данных" : "Выбран другой шлюз или интерфейс" }
    bonjour.start()
    job = Task {
      defer {
        loading = false
        bonjour.stop()
        // An activation in the separate router window can arrive during a refresh.
        if generation == token && routers.active != currentProfile && routers.active != nil {
          refresh()
        }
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
          if generation == token && routers.active == currentProfile && router == gateway && LocalNetwork.current().contains(target)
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
          result = L("Модель доступна. Проверка не расходует токены генерации.")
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
        Text(checked ? L("Доступ подтверждён") : token.isEmpty ? L("Нужен ключ API") : L("Ключ не проверен"))
        Spacer()
        Link(L("Получить ключ"), destination: URL(string: "https://platform.openai.com/api-keys")!)
      }
      HStack {
        SecureField(L("Ключ OpenAI API"), text: $key).textFieldStyle(.roundedBorder)
          .onChange(of: key) {
            checked = false
            result = ""
          }
        Button(L("Забыть")) { key = "" }.disabled(token.isEmpty)
        Button(L("Проверить ключ")) { run(check: true) }.disabled(token.isEmpty)
      }.disabled(busy)
      Text(
        L("Ключ хранится в памяти до закрытия окна приложения. Проверка запрашивает сведения о модели без отправки сводки.")
      ).font(.callout).foregroundStyle(.secondary)
      Divider()
      Text(L("Сводка видимых строк")).font(.headline)
      Text(localizedSummary(report.text)).monospacedDigit().textSelection(.enabled)
      TextField(L("Ваш вопрос о сводке (необязательно)"), text: $question, axis: .vertical)
        .lineLimit(2...4).textFieldStyle(.roundedBorder).disabled(busy)
      Text(
        L("В OpenAI уйдут эти счётчики, просьба их объяснить и текст вопроса. Приложение не добавляет IP, MAC, имена или заметки. Оплата по тарифу API.")
      ).font(.callout).foregroundStyle(.secondary)
      if !result.isEmpty {
        ScrollView {
          Text(result).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxHeight: 165)
      }
      HStack {
        Button(L("Закрыть")) { dismiss() }.glassControls().keyboardShortcut(.cancelAction)
        Spacer()
        if busy {
          ProgressView().controlSize(.small)
          Button(L("Отменить")) { operation?.cancel() }
        }
        Button(L("Отправить сводку")) { run(check: false) }.disabled(
          token.isEmpty || busy || report.total == 0
        ).glassAction()
      }
    }.glassControls().padding(24).frame(width: 570).background(Theme.panel).onDisappear { operation?.cancel() }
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
        }.buttonStyle(.borderless).accessibilityLabel(L("Копировать ") + kind).help(
          copied ? L("Скопировано") : L("Копировать ") + kind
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
  private func inventoryReply(_ command: InventoryCommand, _ args: [String: Any], list: [Device]) -> [String: Any] {
    guard command.accepts(args) else { return ["error": "Недопустимые параметры"] }
    if command != .device_history && command != .compare_scans && !allowInventory {
      return ["error": "Включите «Обновление и сканирование» в настройках MCP"]
    }
    if command != .monitor_network && command != .update_database && !shareDevices {
      return ["error": "Просмотр устройств отключён в MCP"]
    }
    switch command {
    case .monitor_network:
      guard let minutes = args["minutes"] as? Int else { return ["error": "Недопустимый интервал"] }
      if minutes > 0 && interval != minutes {
        guard !loading, !showHistory, !showConnector, !showRegistry, !showHome, linking == nil,
          !config, !editing, !showAI, portTarget == nil, wakeNetwork == nil,
          let target = active, target.eligible, LocalNetwork.current().contains(target)
        else { return ["error": "Дождитесь окончания операции, закройте диалоги и выберите локальную сеть"] }
        if interval == 0 { restoreAuto = monitor }
        remoteMonitor = true
      }
      interval = minutes
      return ["monitorMinutes": minutes]
    case .update_database:
      registry.refresh()
      return registry.databaseStatus
    case .export_csv:
      do {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent("lanscaner/Exports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let file = folder.appendingPathComponent("lanscaner-" + UUID().uuidString + ".csv")
        let safe = list.map { row in
          var copy = row
          copy.note = ""
          copy.link = ""
          return copy
        }
        try Data(Inventory.csv(safe).utf8).write(to: file, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return ["path": file.path, "rows": list.count]
      } catch { return ["error": "Не удалось сохранить CSV"] }
    case .compare_scans:
      guard search.isEmpty, !privateOnly else { return ["error": "Снимите фильтры для сравнения"] }
      return ScanRecord.comparison(history.archive.records.filter { $0.scope == scopeLabel }, args: args)
    case .device_history, .set_device_name:
      guard let id = args["id"] as? String, let row = list.first(where: { $0.id == id }), !row.mac.isEmpty
      else { return ["error": "Выберите видимую строку с MAC"] }
      if command == .set_device_name {
        guard !editing, !loading, let name = args["name"] as? String, Device.cleanLabel(name) == name
        else { return ["error": "Проверьте имя и дождитесь окончания редактирования или обновления"] }
        binding(id, "alias").wrappedValue = name
        return ["id": id, "previousAlias": row.alias, "alias": name]
      }
      guard !row.isThisMac else { return ["error": "Этот Mac не включается в историю сканирования"] }
      var observations = [[String: Any]]()
      for scan in history.archive.records where scan.scope == scopeLabel {
        guard let item = scan.entries.first(where: { $0.id == row.mac }) else { continue }
        observations.append(["scanId": scan.id.uuidString, "date": scan.date.ISO8601Format(),
          "ip": item.ip, "replied": item.replied, "name": item.name, "model": item.model ?? "",
          "nameSource": item.origin ?? ""])
      }
      return ["id": id, "observations": observations]
    }
  }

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
    if tool == "check_services" || tool == "service_history" {
      guard shareDevices,let id = args["id"] as? String,let row = list.first(where:{$0.id == id}),
            let target = DeviceTarget(row,networks:interfaces) else {return result(["error":"Choose a visible local device"])}
      let key = ServiceHealth.key(scopeLabel,target)
      if tool == "check_services" {
        guard allowInventory, !loading, health.busy == nil, args.count == 2,
          let name = args["profile"] as? String, let profile = ServiceProfile(rawValue:name),
          (try? DeviceTarget.validate(target.lan)) != nil else {return result(["error":"Check inventory permission, profile and activity"])}
        health.start(target,scope:scopeLabel,profile:profile,history:history)
        return result(["running":true,"profile":name])
      }
      guard args.count == 1,let log = try? health.log(key,history) else {return result(["error":"History unavailable"])}
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      guard let data = try? encoder.encode(log),let runs = try? JSONSerialization.jsonObject(with:data) else {return result(["error":"History unavailable"])}
      return result(["runs":runs,"running":health.busy == key,"monitorMinutes":health.watch?.key == key ? health.watch?.minutes ?? 0 : 0])
    }
    if let command = InventoryCommand(rawValue: tool) {
      return result(inventoryReply(command, args, list: list))
    }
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
      summary["monitorMinutes"] = interval
      summary["autoRefresh"] = monitor
      summary["devicesAllowed"] = shareDevices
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
