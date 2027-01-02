import SwiftUI

struct NetworkMap: View {
  let devices: [Device]
  let scope: String
  let directory: URL
  let serviceRuns: [String:ServiceRun]
  @Binding var selection: String?
  @Binding var details: Bool
  @State private var saved = [String:MapPoint]()
  @State private var zoom = 1.0
  @State private var problem = ""
  @GestureState private var drag: (String, CGSize)?
  @State private var confirm = false

  private func color(_ d: Device) -> Color {
    if d.isThisMac { return Theme.accent }
    return d.pingRank == 2 ? Theme.success : d.pingRank == 1 ? Theme.warning : Theme.inactive
  }
  private func status(_ d: Device) -> String {
    if d.isThisMac { return L("Этот Mac") }
    return d.pingRank == 2 ? L("Есть ответ") : d.pingRank == 1 ? L("Нет ответа") : L("Без проверки")
  }
  private func icon(_ d: Device) -> String {
    if d.isThisMac { return "laptopcomputer" }
    let hint = [d.nameForTable,d.model,d.vendor,d.homeHint].joined(separator: " ").lowercased()
    for (terms, symbol) in [(["deco","router","openwrt"],"wifi.router"),(["iphone"],"iphone"),
      (["hikvision","camera","камера"],"video"),(["synology","nas "],"externaldrive"),
      (["tv","телевизор"],"tv"),(["station","колонка"],"hifispeaker"),
      (["dreame","vacuum"],"fan"),(["macbook"],"laptopcomputer"),(["-pc"],"desktopcomputer")] {
      if terms.contains(where: hint.contains) { return symbol }
    }
    return "network"
  }
  private func title(_ d: Device) -> String {
    if !d.nameForTable.isEmpty { return d.nameForTable }
    return d.vendor.isEmpty ? L("Без имени") : d.vendor == "Без MAC" ? L("Без MAC") : d.vendor
  }
  private func write(_ id: String?, _ point: MapPoint?) {
    do {
      try HistoryDB(directory).move(scope, id, point)
      if let id { saved[id] = point } else { saved.removeAll() }
      problem = ""
    } catch { problem = L("Не удалось сохранить раскладку") }
  }
  private func positions(_ width: Double, _ columns: Int) -> [String:CGPoint] {
    var result = [String:CGPoint]()
    let visible = devices.compactMap { saved[$0.id] }
    var index = 0
    for d in devices {
      var pt: CGPoint
      if let p = saved[d.id] { pt = CGPoint(x:p.x,y:p.y) }
      else {
        repeat {
          pt = CGPoint(x:width/2 + (Double(index % columns) - Double(columns-1)/2)*212,
                       y:132 + Double(index / columns)*110)
          index += 1
        } while visible.contains(where: { abs($0.x-pt.x)<196 && abs($0.y-pt.y)<78 })
      }
      result[d.id] = pt
    }
    return result
  }

  private func moved(_ point: CGPoint, by delta: CGSize) -> CGPoint {
    CGPoint(x:max(104,point.x + delta.width), y:max(118,point.y + delta.height))
  }
  private func displayed(_ id: String, _ point: CGPoint) -> CGPoint {
    guard let drag, drag.0 == id else { return point }
    return moved(point, by: drag.1)
  }
  private func card(_ d: Device, at pt: CGPoint) -> some View {
    let active = selection == d.id
    return HStack(spacing: 9) {
      Image(systemName: icon(d)).font(.system(size: 18, weight: .medium))
        .foregroundStyle(Theme.accent).frame(width: 32, height: 36)
        .background(Theme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
      VStack(alignment: .leading, spacing: 3) {
        Text(title(d)).font(.callout.bold())
        Text(d.v4.isEmpty ? d.v6 : d.v4).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
        HStack(spacing: 4) {
          Circle().fill(color(d)).frame(width: 6, height: 6)
          let key = scope + "|" + d.network + "/" + d.v4 + "/" + d.mac
          let ports = serviceRuns[key]?.samples.filter { $0.state == .open }.map { String($0.port) }.joined(separator:", ") ?? ""
          Text(ports.isEmpty ? status(d) : "TCP " + ports).font(.caption2).foregroundStyle(color(d))
            .help(status(d) + " · TCP " + ports)
        }
      }.lineLimit(1)
      Spacer(minLength: 0)
    }.padding(.horizontal, 10).frame(width: 194, height: 72)
      .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? Theme.accent : Theme.inactive.opacity(0.23), lineWidth: active ? 2 : 1))
      .shadow(color: .black.opacity(active ? 0.13 : 0.05), radius: 4, y: 2)
      .contentShape(Rectangle())
      .onTapGesture { selection = d.id; details = true }
      .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("map"))
        .updating($drag) { value,state,_ in state = (d.id,value.translation) }
        .onEnded { value in
          let drop = moved(pt, by:value.translation)
          write(d.id, MapPoint(x:drop.x,y:drop.y))
        })
      .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
      .accessibilityAction { selection = d.id; details = true }
      .help(title(d) + " · " + d.mac + L(" — нажмите для просмотра, перетащите для перемещения"))
      .position(displayed(d.id,pt)).zIndex(drag?.0 == d.id ? 2 : active ? 1 : 0)
  }

  private func graph(_ width: Double, _ columns: Int) -> some View {
    let points = positions(width,columns)
    let w = max(width,(points.values.map(\.x).max() ?? 0)+108)
    let h = (points.values.map(\.y).max() ?? 70)+65
    return ZStack(alignment: .topLeading) {
      Canvas { context,_ in
        for d in devices {
          guard let base = points[d.id] else { continue }
          let p = displayed(d.id,base)
          var line = Path()
          line.move(to: CGPoint(x:width/2,y:56))
          line.addLine(to: CGPoint(x:width/2,y:p.y-55))
          line.addLine(to: CGPoint(x:p.x,y:p.y-55))
          line.addLine(to: CGPoint(x:p.x,y:p.y-36))
          context.stroke(line,with:.color(Theme.inactive.opacity(0.26)),lineWidth:1)
        }
      }.allowsHitTesting(false)
      Label(L(scope),systemImage:"network").font(.callout.weight(.semibold)).lineLimit(1)
        .padding(.horizontal,18).frame(height:36)
        .background(Theme.accent.opacity(0.12),in:Capsule()).foregroundStyle(Theme.accent)
        .position(x:width/2,y:38)
      ForEach(devices) { d in
        if let pt = points[d.id] { card(d,at:pt) }
      }
    }.frame(width:w,height:h).coordinateSpace(name:"map")
      .scaleEffect(zoom,anchor:.topLeading).frame(width:w*zoom,height:h*zoom,alignment:.topLeading)
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(L("Карта сети")).font(.headline)
        Text("·  \(devices.count)").foregroundStyle(.secondary)
        Text(problem.isEmpty ? L("Логические связи  ·  Узлы можно перетаскивать") : problem)
          .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        Spacer()
        Button { zoom -= 0.1 } label: { Image(systemName:"minus") }.disabled(zoom <= 0.61).accessibilityLabel(L("Уменьшить масштаб")).help(L("Уменьшить"))
        Button("\(Int((zoom*100).rounded()))%") { zoom = 1 }.monospacedDigit()
        Button { zoom += 0.1 } label: { Image(systemName:"plus") }.disabled(zoom >= 1.39).accessibilityLabel(L("Увеличить масштаб")).help(L("Увеличить"))
        Button(L("Авторасстановка")) { confirm = true }.disabled(saved.isEmpty)
      }.glassControls().controlSize(.small).padding(.horizontal,15).padding(.vertical,9)
      Divider()
      GeometryReader { proxy in
        ScrollView([.horizontal,.vertical]) {
          graph(872,4).frame(minWidth:proxy.size.width,alignment:.top)
        }
        if devices.isEmpty { ContentUnavailableView(L("Нет устройств"),systemImage:"network",description:Text(L("Измените фильтр или обновите список"))) }
      }
    }.background(Theme.chrome)
    .onAppear {
      do { saved = try HistoryDB(directory).layout(scope) }
      catch { problem = L("Не удалось загрузить раскладку") }
    }
    .alert(L("Сбросить расположение узлов этой сети?"),isPresented:$confirm) {
      Button(L("Отмена"),role:.cancel) {}
      Button(L("Сбросить"),role:.destructive) { write(nil,nil) }
    }
  }
}
