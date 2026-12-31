import SwiftUI

@main
struct ThemeTests {
  static func luminance(_ color: Color, _ appearance: NSAppearance) -> Double {
    var y = 0.0
    appearance.performAsCurrentDrawingAppearance {
      let rgb = NSColor(color).usingColorSpace(.sRGB)!
      func linear(_ v: CGFloat) -> Double {
        v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
      }
      y = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
        + 0.0722 * linear(rgb.blueComponent)
    }
    return y
  }

  static func main() {
    let foregrounds = [Theme.success, Theme.warning, Theme.failure, Theme.accent, Theme.inactive]
    for name in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua,
                 .accessibilityHighContrastDarkAqua] {
      let appearance = NSAppearance(named: name)!
      let dark = name == .darkAqua || name == .accessibilityHighContrastDarkAqua
      for surface in [Theme.chrome, Theme.panel] {
        let background = luminance(surface, appearance)
        precondition(dark ? background < 0.1 : background > 0.8)
        for color in foregrounds {
          let y = luminance(color, appearance)
          let ratio = (max(y, background) + 0.05) / (min(y, background) + 0.05)
          precondition(ratio >= 4.5, "Insufficient contrast in \(name): \(ratio)")
        }
      }
      print("PASS theme", name.rawValue)
    }
  }
}
