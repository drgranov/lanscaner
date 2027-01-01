import Foundation

enum AppLanguage: String, CaseIterable, Sendable {
  case ru, en, de, fr
  var title: String {
    switch self {
    case .ru: "Русский"
    case .en: "English"
    case .de: "Deutsch"
    case .fr: "Français"
    }
  }
  static let preference = "ui.language"
  static var current: Self {
    Self(rawValue: UserDefaults.standard.string(forKey: preference) ?? "") ?? .ru
  }
  static let phrases: [String:[String:String]] = {
    guard let file = Bundle.main.url(forResource: "Languages", withExtension: "json"),
          let data = try? Data(contentsOf: file),
          let catalog = try? JSONDecoder().decode([String:[String:String]].self, from: data)
    else { return [:] }
    return catalog
  }()
}

// Only pass UI labels here. Device names, database keys and MCP values stay unchanged.
func L(_ key: String, _ arguments: Any...) -> String {
  var text = AppLanguage.phrases[key]?[AppLanguage.current.rawValue] ?? key
  for (index, value) in arguments.enumerated() {
    text = text.replacingOccurrences(of: "{\(index)}", with: String(describing:value))
  }
  return text
}

func translatedLabels(_ text: String) -> String {
  if AppLanguage.current == .ru { return text }
  return text.components(separatedBy: " · ").map { piece in
    piece.components(separatedBy: ", ").map { L($0) }.joined(separator: ", ")
  }.joined(separator: " · ")
}

func localizedStatus(_ text: String) -> String {
  guard AppLanguage.current != .ru else { return text }
  if AppLanguage.phrases[text] != nil { return L(text) }
  var value = text
  for key in ["Проверено адресов: ", "Ответили на ping: ", "Кэш macOS и Bonjour", "Ошибка · ", "Обновлено · ", "Ошибка HTTP", " из ", " с"] {
    if key == " с" {
      if value.hasSuffix(key) { value = String(value.dropLast(key.count)) + L(key) }
    } else { value = value.replacingOccurrences(of: key, with: L(key)) }
  }
  return value
}

func localizedSummary(_ text: String) -> String {
  var result = text
  for key in ["Записей","с IPv4","с IPv6","с локальным MAC","проверено ping","ответили"] {
    result = result.replacingOccurrences(of:key + ":",with:L(key) + ":")
  }
  return result
}
