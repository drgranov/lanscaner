import SwiftUI

struct RouterWindow: View {
  @ObservedObject var store: RouterStore
  @State private var draft = RouterProfile(gateway:"")
  @State private var password = ""
  @State private var busy = false
  @State private var confirm = false
  @State private var notice = ""
  @State private var failure = false
  @State private var verified: RouterProfile?
  private var stored: RouterProfile? { store.state.items.first { $0.id == draft.id } }
  private var changed: Bool { stored != draft || !password.isEmpty }
  private var active: Bool { store.active?.id == draft.id }
  private func load(_ profile: RouterProfile?) {
    if let profile { draft = profile }
    else {
      let lan = LocalNetwork.current().first(where: \.eligible)
      draft = RouterProfile(gateway:lan.map { NetworkDetails($0).gateway } ?? "")
    }
    password = ""
    verified = nil
    notice = ""
    failure = false
  }
  private func report(_ error: Error) {
    notice = L(error.localizedDescription)
    failure = true
  }
  private func save() {
    do {
      let result = try store.save(draft,password:password)
      load(result)
      notice = L("Профиль сохранён")
    } catch { report(error) }
  }
  private func test() {
    let profile = draft
    busy = true
    verified = nil
    failure = false
    notice = L("Проверка")
    Task {
      defer { busy = false }
      do {
        let table = try await Task.detached(priority:.userInitiated) {
          guard let network = LocalNetwork.current().first(where: {
            $0.eligible && $0.contains(profile.gateway) && NetworkDetails($0).gateway == profile.gateway
          }) else { throw RouterIssue.gateway }
          let value = try await profile.read(on: network)
          guard LocalNetwork.current().contains(network), NetworkDetails(network).gateway == profile.gateway
          else { throw RouterIssue.gateway }
          return value
        }.value
        guard draft == profile else { return }
        verified = profile
        notice = L("Подключено") + " · " + (profile.usePassword ? L("Аренд · {0}", table.leases) :
          L("Аренд · {0}    Привязок · {1}",table.leases,table.reservations))
          + " · " + Date.now.formatted(date:.omitted,time:.standard)
      } catch { report(error) }
    }
  }
  var body: some View {
    HStack(spacing:0) {
      VStack(alignment:.leading,spacing:12) {
        Text(L("Профили")).font(.headline).padding(.horizontal,12)
        ScrollView {
          VStack(spacing:4) {
            ForEach(store.state.items) { item in
              Button { load(item) } label: {
                HStack {
                  Image(systemName:"wifi.router").foregroundStyle(Theme.accent)
                  VStack(alignment:.leading,spacing:3) {
                    Text(item.name).fontWeight(.medium).lineLimit(1)
                    Text(item.gateway).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                  }
                  Spacer()
                  if item.id == store.active?.id { Image(systemName:"checkmark.circle.fill").foregroundStyle(Theme.success) }
                }.padding(10).contentShape(Rectangle())
                  .background(item.id == draft.id ? Theme.accent.opacity(0.14) : .clear,in:RoundedRectangle(cornerRadius:9))
              }.buttonStyle(.plain)
            }
          }
        }
        Divider()
        Button(L("Новый профиль"),systemImage:"plus") { load(nil) }.glassControls().padding(.leading,8)
      }.padding(12).frame(width:219).background(ToolbarSurface())
      Divider()
      VStack(alignment:.leading,spacing:16) {
        HStack {
          Label(L("Роутеры"),systemImage:"wifi.router").font(.title2.bold())
          Spacer()
          if active { Text(L("Активный профиль")).foregroundStyle(Theme.success) }
        }
        Grid(alignment:.leading,horizontalSpacing:14,verticalSpacing:12) {
          GridRow {
            Text(L("Имя"))
            TextField(L("Имя профиля"),text:$draft.name)
          }
          GridRow {
            Text(L("Производитель"))
            Picker("",selection:$draft.vendor) {
              ForEach(RouterProfile.Vendor.allCases,id:\.self) { v in Text(v.rawValue).tag(v) }
            }.labelsHidden()
          }
          GridRow {
            Text(L("Шлюз"))
            TextField("IPv4",text:$draft.gateway).monospacedDigit()
          }
          GridRow {
            Text(L("Логин"))
            TextField("root",text:$draft.username)
          }
          GridRow {
            Text(L("Вход"))
            Picker("",selection:$draft.usePassword) {
              Text(L("Ключ SSH")).tag(false)
              Text(draft.vendor == .openwrt ? "HTTPS · Keychain" : "Keychain").tag(true)
            }.labelsHidden().pickerStyle(.segmented).disabled(draft.vendor != .openwrt)
          }
          if draft.usePassword {
            GridRow {
              Text(L("Пароль"))
              SecureField(stored?.sameLogin(draft) == true && draft.credential != nil ?
                L("Сохранён в Keychain") : L("Введите пароль"),text:$password)
            }
          }
        }.textFieldStyle(.roundedBorder)
        Text(draft.vendor != .openwrt ? L("Адаптер пока не подключён. Данные не запрашиваются.") :
          draft.usePassword ? L("Нужны доверенный сертификат HTTPS и доступ ubus к арендам DHCP. Без статических привязок.") :
            L("Только чтение DHCP через SSH") + " · openwrt_dot_ed25519")
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        if !active && draft.vendor == .openwrt {
          Text(L("Сохраните профиль, проверьте связь и активируйте его.")).font(.caption).foregroundStyle(.secondary)
        }
        Spacer(minLength:0)
        if !notice.isEmpty {
          HStack {
            if busy { ProgressView().controlSize(.small) }
            Text(notice).foregroundStyle(failure ? Theme.failure : Theme.success).font(.callout).textSelection(.enabled)
          }
        }
        Divider()
        HStack {
          Button(role:.destructive) { confirm = true } label: { Image(systemName:"trash") }
            .disabled(stored == nil).help(L("Удалить"))
          Spacer()
          if active {
            Button(L("Отключить")) { store.select(nil) }
          } else {
            Button(L("Активировать")) { store.select(draft.id) }.disabled(verified != draft || changed)
          }
          Button(L("Проверить связь")) { test() }
            .accessibilityIdentifier("routerTest").disabled(changed || draft.vendor != .openwrt)
          Button(L("Сохранить")) { save() }.glassAction()
            .disabled(!changed || !draft.valid)
        }.glassControls().controlSize(.small)
      }.padding(23).frame(width:505).background(Theme.panel)
    }.frame(height:470).disabled(busy || store.damaged)
    .onAppear { load(store.active ?? store.state.items.first) }
    .onDisappear { password = "" }
    .onChange(of:draft.vendor) { old,new in
      guard stored != draft else { return }
      if draft.name == old.rawValue { draft.name = new.rawValue }
      draft.usePassword = new != .openwrt
    }
    .onChange(of:draft) { old,new in
      if !new.sameLogin(old) { password = "" }
      if new != stored { notice = ""; verified = nil }
    }
    .onChange(of:password) { if !password.isEmpty { notice = ""; verified = nil } }
    .alert(L("Удалить профиль и пароль из Keychain?"),isPresented:$confirm) {
      Button(L("Отмена"),role:.cancel) {}
      Button(L("Удалить"),role:.destructive) {
        do { try store.delete(draft.id); load(store.active ?? store.state.items.first) }
        catch { report(error) }
      }
    }
    .overlay { if store.damaged { Text(L("Не удалось прочитать профили")).padding().background(.regularMaterial) } }
  }
}
