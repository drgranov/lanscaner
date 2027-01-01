import SwiftUI

// Resolve at drawing time so open windows and sheets follow macOS appearance changes.
enum Theme {
  static let chrome = adaptive(0xEFF4F6, 0x1C2428)
  static let panel = adaptive(0xF8FBFC, 0x222C31)
  static let accent = adaptive(0x006B73, 0x5DDCD7)
  static let success = adaptive(0x12683E, 0x65E29F)
  static let warning = adaptive(0x8B4900, 0xFFC16F)
  static let failure = adaptive(0xAA2638, 0xFF919B)
  static let inactive = adaptive(0x606D74, 0xB0BDC3)

  private static func adaptive(_ light: Int, _ dark: Int) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
      let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
      return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
        green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    })
  }
}

// Give the native glass a little colour to refract without tinting table rows.
struct ToolbarSurface: View {
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    ZStack {
      Theme.chrome
      if !opaque && contrast != .increased {
        LinearGradient(colors: [.teal.opacity(0.12), .clear, .blue.opacity(0.08), .teal.opacity(0.16)],
                       startPoint: .leading, endPoint: .trailing)
        RadialGradient(colors: [.cyan.opacity(scheme == .dark ? 0.16 : 0.13), .clear],
                       center: UnitPoint(x: 0.83, y: 0), startRadius: 0, endRadius: 190)
      }
    }.allowsHitTesting(false)
  }
}

extension View {
  func glassControls() -> some View {
    buttonStyle(.glass).buttonBorderShape(.capsule)
  }
  func glassAction() -> some View {
    buttonStyle(.glassProminent).buttonBorderShape(.capsule)
      .tint(Color(red: 0.0, green: 0.44, blue: 0.49))
  }
}
