import SwiftUI
import UniformTypeIdentifiers

@main
struct LanscanerApp: App {
  var body: some Scene {
    Window("lanscaner", id: "main") { Dashboard() }
      .defaultSize(width: 1120, height: 650)
  }
}

struct Dashboard: View {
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
  @AppStorage("parallelism") private var parallelism = 16
  @State private var confirmed = [String: Date]()
  @State private var latest = Set<String>()
  @State private var resolved = [String: String]()
  @State private var multicast = [String: String]()
  @State private var windows = [String: SMBName]()
  @State private var generation = UUID()
  @State private var job: Task<Void, Never>?
  @State private var showDetail = false
  @State private var configured: LocalNetwork?
  @State private var range: LocalSpan?
  @State private var config = false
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
      devices, names: bonjour.names, models: bonjour.models, ports: bonjour.ports
    ) { device in
      if let range { return target?.scoped(device, range: range) }
      if network == "auto", let target { return target.scoped(device) }
      return network == "auto" || network.isEmpty || device.network == network ? device : nil
    }
  }
  @State private var search = ""
  @State private var status = ""
  @State private var loading = false
  @State private var showAI = false
  @State private var sessionKey = ""
  @State private var report = Summary([])
  @AppStorage("table.order.v3") private var layout: TableColumnCustomization<Device> = .init()
  @State private var sort = [
    KeyPathComparator(\Device.v4, comparator: String.StandardComparator.localizedStandard)
  ]
  @AppStorage("aliases") private var aliases = Data()
  @State private var edits = [String: [String: String]]()
  func rows(_ scoped: [Device]) -> [Device] {
    let query = DeviceQuery(search)
    return scoped.map { item in
      var d = item
      d.alias = edits[d.id]?["alias"] ?? ""
      d.link = edits[d.id]?["link"] ?? ""
      d.note = edits[d.id]?["note"] ?? ""
      d.confirmed = confirmed[d.id]
      d.isThisMac = interfaces.contains {
        $0.interface == d.network && d.addresses.contains(LocalNetwork.ip($0.address))
      }
      d.dns = resolved[d.id] ?? ""
      d.mdns = multicast[d.id] ?? ""
      d.smb = windows[d.id] ?? SMBName("")
      if d.isThisMac {
        d.mdns = Host.current().localizedName ?? ""
        d.model = LocalNetwork.model
        d.dns = ""
      }
      d.pingRank = d.isThisMac || latest.contains(d.id) ? 2 : checked.contains(d.id) ? 1 : 0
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
        Image(systemName: "network").font(.largeTitle).foregroundStyle(.teal)
        VStack(alignment: .leading) {
          Text("Устройства сети").font(.title2.bold())
          Text("В списке \(list.count) из \(scopedRows.count)").foregroundStyle(.secondary)
        }
        Spacer()
        Picker(
          "Интерфейс",
          selection: Binding(
            get: { network },
            set: {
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
          Button("Остановить") { job?.cancel() }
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
        Text(scopeLabel).monospacedDigit()
        Button("Имя", systemImage: "pencil") { editing = true }.disabled(
          !list.contains { $0.id == selection && !$0.mac.isEmpty })
        Button("Очистить", systemImage: "trash") {
          generation = UUID()
          devices = []
          confirmed = [:]
          resolved = [:]
          multicast = [:]
          windows = [:]
          latest = []
          checked = []
          bonjour.reset()
          selection = nil
          monitor = false
          status = "Результаты очищены"
        }.disabled(loading).keyboardShortcut("k")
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
        Toggle("Авто · 30 с", isOn: $monitor).toggleStyle(.switch).controlSize(.small)
          .help("Обновлять кэш и Bonjour без повторной проверки ping")
        Button {
          showDetail.toggle()
        } label: {
          Image(systemName: "sidebar.right")
        }.keyboardShortcut("d").help("Карточка устройства")
        Button("Поиск") { finding = true }.keyboardShortcut("f").hidden().frame(width: 0)
      }.font(.callout).foregroundStyle(.secondary).padding(.horizontal).padding(.bottom, 10)
      Divider()
      HStack(spacing: 0) {
        Table(list, selection: $selection, sortOrder: $sort, columnCustomization: $layout) {
          TableColumn("IPv4", value: \.v4) { d in
            AddressCell(value: d.v4.isEmpty ? d.v6 : d.v4, kind: d.v4.isEmpty ? "IPv6" : "IPv4")
          }.width(min: 150, ideal: 160).customizationID("ipv4")
          TableColumn("Имя", value: \.displayName) { d in
            Text(d.displayName.isEmpty ? "—" : d.displayName).fontWeight(.medium)
          }.width(min: 145, ideal: 175).customizationID("name")
          TableColumn("MAC", value: \.mac) { d in
            AddressCell(value: d.mac, kind: "MAC")
          }.width(min: 172, ideal: 185).customizationID("mac")
          TableColumn("Производитель", value: \.vendor).width(min: 190, ideal: 230).customizationID(
            "vendor")
          TableColumn("Ping", value: \.pingRank) { d in
            let ok = d.isThisMac || latest.contains(d.id)
            let ping =
              ok
              ? (d.isThisMac ? "Этот Mac" : "Ответил")
              : checked.contains(d.id) ? "Нет ответа" : "Не проверялся"
            Circle().fill(ok ? Color.green : checked.contains(d.id) ? Color.yellow : Color.gray)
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
          }.frame(width: 270).background(.background.secondary)
        }
      }
      Divider()
      HStack {
        if loading { ProgressView().controlSize(.small) }
        Text(status).lineLimit(2)
        if bonjour.failed { Text("Bonjour недоступен").foregroundStyle(.orange) }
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
    }.background(Color(nsColor: .windowBackgroundColor)).frame(minWidth: 1070, minHeight: 490)
      .task(id: monitor) {
        while monitor && !Task.isCancelled {
          do { try await Task.sleep(for: .seconds(30)) } catch { return }
          if !loading { refresh() }
        }
      }
      .onDisappear {
        generation = UUID()
        job?.cancel()
        sessionKey = ""
      }
      .sheet(isPresented: $config) {
        if !interfaces.isEmpty {
          RangePanel(options: interfaces, selected: active, range: range) { lan, span, scan in
            network = lan.interface
            configured = lan
            range = span
            search = ""
            selection = nil
            if scan { refresh(scan: true) } else { status = "Показаны записи выбранного диапазона" }
          }
        }
      }
      .sheet(isPresented: $editing) {
        if let id = selection {
          VStack(alignment: .leading, spacing: 16) {
            Text("Имя устройства").font(.headline)
            TextField("Имя", text: binding(id, "alias"))
            Button("Готово") { editing = false }.keyboardShortcut(.defaultAction)
          }.padding(24).frame(width: 360)
        }
      }
      .sheet(item: $wakeNetwork) { lan in WakePanel(lan: lan, label: wakeLabel, mac: wakeMAC) }
      .sheet(item: $portTarget) { target in PortsPanel(target: target, announced: advertised) }
      .sheet(isPresented: $showAI) { AssistantPanel(report: report, key: $sessionKey) }
      .onAppear {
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
  func detail(_ d: Device) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      Image(systemName: "externaldrive.connected.to.line.below").font(.largeTitle).foregroundStyle(
        .teal)
      Text(d.title).font(.title3.bold())
      if !d.source.isEmpty { Text(d.source).foregroundStyle(.secondary).font(.caption) }
      if !d.ports.isEmpty { Text("TCP через Bonjour · " + d.ports) }
      if !d.vendor.isEmpty { Text(d.vendor).foregroundStyle(.secondary) }
      if d.localMAC { Text("Локально назначенный MAC").font(.caption) }
      if !d.model.isEmpty { Text("Модель · " + d.model) }
      if !d.mdns.isEmpty { Text("mDNS · " + d.mdns) }
      if !d.smb.name.isEmpty { Text("SMB · " + d.smb.name) }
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
  func refresh(scan: Bool = false) {
    guard !loading else { return }
    interfaces = LocalNetwork.current()
    let target = active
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
    windows = [:]
    multicast = [:]
    loading = true
    status = scan ? "Проверка локальной сети…" : "Обновление кэша и поиск Bonjour…"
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
        var answers = Set<String>()
        if scan, let target {
          answers = try await target.check(range: range, limit: parallelism) { done, total in
            await MainActor.run {
              status = "Проверено адресов: " + String(done) + " из " + String(total)
            }
          }
        } else {
          try await Task.sleep(for: .seconds(5))
        }
        try Task.checkCancellation()
        let updated = try await Task.detached { try Inventory.snapshot() }.value
        try Task.checkCancellation()
        devices = updated
        if let target {
          let local = devices.compactMap { target.scoped($0, range: range) }
          if scan { checked = Set(local.map(\.id)) }
          for d in local where d.addresses.contains(where: answers.contains) {
            latest.insert(d.id)
            confirmed[d.id] = Date()
          }
          for d in local.prefix(64) where !d.v4.isEmpty && d.v4 != LocalNetwork.ip(target.address) {
            Task {
              let mdns = await MulticastName.resolve(d.v4, on: target)
              if generation == token && !mdns.isEmpty { multicast[d.id] = mdns }
            }
            if scan && target.eligible {
              Task {
                let info = await SMBName.lookup(d.v4, on: target)
                if generation == token { windows[d.id] = info }
              }
            }
            Task {
              let name = await Task.detached(priority: .utility) { LocalNetwork.hostname(d.v4) }
                .value
              if token == generation, let name { resolved[d.id] = name }
            }
          }
        }
        if target != nil && !devices.isEmpty {
          status = "Определение имён…"
          try await Task.sleep(for: .seconds(scan ? 4.2 : 3.1))
        }
        if range == nil && !network.isEmpty && network != "auto"
          && !devices.contains(where: { $0.network == network }) && network != "Bonjour" && active == nil
        {
          network = "auto"
        }
        status =
          (scan ? "Ответили на ping: " + String(answers.count) : "Кэш macOS и Bonjour") + " · "
          + Date.now.formatted(date: .omitted, time: .standard) + " · "
          + String(start.duration(to: .now).components.seconds) + " с"
      } catch is CancellationError {
        generation = UUID()
        status = "Остановлено"
      } catch {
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
        Circle().fill(checked ? Color.green : Color.secondary).frame(width: 8, height: 8)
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
    }.padding(24).frame(width: 570).onDisappear { operation?.cancel() }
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
            .foregroundStyle(copied ? Color.green : Color.secondary).frame(width: 20, height: 20)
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
