import SwiftUI

struct PrivateMACPanel: View {
  @ObservedObject var history: HistoryStore
  let device: Device
  let scope: String
  let devices: [Device]
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var members = Set<String>()
  @State private var message = ""
  @State private var removing = false

  private var original: ScanArchive.Binding? { history.archive.binding(device.mac, in: scope) }
  private var profiles: [String: ScanArchive.Profile] { history.archive.profiles?[scope] ?? [:] }
  private var candidates: [String] {
    let current = devices.filter { !$0.isThisMac && !$0.mac.isEmpty }.map(\.mac)
    let bound = history.archive.bindings?[scope]?.flatMap(\.macs) ?? []
    let own = Set(devices.filter(\.isThisMac).map(\.mac))
    let all = Set(current + bound + [device.mac]).union(profiles.keys).subtracting(own)
    return all.sorted { a, b in
      if a == device.mac || b == device.mac { return a == device.mac && a != b }
      let x = profiles[a]?.last ?? .distantPast, y = profiles[b]?.last ?? .distantPast
      return x == y ? a < b : x > y
    }
  }
  private func row(_ mac: String) -> some View {
    let profile = profiles[mac]
    let live = devices.first { $0.mac == mac }
    let group = history.archive.binding(mac, in: scope)
    let label = live?.displayName ?? group?.name ?? profile?.name ?? ""
    return Toggle(isOn: Binding(get: { members.contains(mac) }, set: { on in
      if on {
        members.insert(mac)
        if let group, group.id != original?.id {
          members.formUnion(group.macs)
          if name.isEmpty { name = group.name }
        }
      } else if let group, group.id != original?.id { members.subtract(group.macs) }
      else { members.remove(mac) }
    })) {
      HStack {
        VStack(alignment: .leading) {
          Text(mac).monospaced()
          Text(label.isEmpty ? L("Без имени") : label).lineLimit(1)
        }
        Spacer()
        VStack(alignment: .trailing) {
          Text(live?.v4 ?? profile?.lastIP ?? "")
          if let p = profile {
            Text(p.first.formatted(date: .abbreviated, time: .shortened) + " – " + p.last.formatted(date: .abbreviated, time: .shortened))
          }
        }.foregroundStyle(.secondary).font(.caption)
      }
    }.toggleStyle(.checkbox).disabled(mac == device.mac)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label(L("Привязка и история MAC"), systemImage: "link").font(.title2.bold())
      Text(L(scope)).foregroundStyle(.secondary)
      TextField(L("Общее имя устройства"), text: $name)
      Text(L("Отметьте только адреса одного устройства. Справа указаны первое и последнее наблюдения. Отдельная метка «Имя» имеет приоритет над общим именем."))
        .font(.callout).fixedSize(horizontal: false, vertical: true)
      List(candidates, id: \.self) { mac in row(mac) }
      if !message.isEmpty { Text(L(message)).foregroundStyle(.red) }
      HStack {
        if original != nil {
          Button(L("Разъединить группу…"), role: .destructive) { removing = true }
        }
        Spacer()
        Button(L("Отмена")) { dismiss() }.glassControls().keyboardShortcut(.cancelAction)
        Button(L("Сохранить · ") + String(members.count)) {
          let anchor = original == nil ? members.first { history.archive.binding($0, in: scope) != nil } : nil
          if history.bind(scope: scope, mac: anchor ?? device.mac, name: name, members: members) {
            dismiss()
          } else { message = L("Не удалось сохранить. Проверьте имя и снимите отметки с адресов других групп.") }
        }.glassAction().keyboardShortcut(.defaultAction).disabled(Device.cleanLabel(name).isEmpty)
      }
    }.padding(22).frame(width: 590, height: 500)
      .onAppear {
        name = original?.name ?? device.displayName
        members = original?.macs ?? [device.mac]
      }
      .alert(L("Убрать общее имя и связь адресов? Наблюдения сохранятся."), isPresented: $removing) {
        Button(L("Отмена"), role: .cancel) {}
        Button(L("Разъединить"), role: .destructive) {
          history.unbind(scope: scope, mac: device.mac)
          dismiss()
        }
      }
  }
}

struct ConfidenceBadge: View {
  let device: Device
  var body: some View {
    let level = device.confidence
    Image(systemName: level == "confirmed" ? "checkmark.seal.fill" : level == "probable" ? "questionmark.circle" : "minus.circle")
      .foregroundStyle(level == "confirmed" ? Theme.success : level == "probable" ? Theme.warning : Theme.inactive)
      .help(L(device.confidenceTitle)).accessibilityLabel(L(device.confidenceTitle))
  }
}
