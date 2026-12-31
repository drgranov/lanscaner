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
