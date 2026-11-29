import Foundation

final class WritingPreferences {
    static let initial: [String:Any] = ["theme":"light","fontFamily":"system","fontSize":16,"lineHeight":1.9,"contentWidth":900,"typewriter":false,"themeCSS":"","paper":"system","pdfHeader":false,"pdfFooter":false]
    private let defaults: UserDefaults
    private let key = "writingPreferences"
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    func load() -> [String:Any] {
        guard let old = defaults.dictionary(forKey:key) else { return Self.initial }
        let saved = Self.initial.merging(old) { _, new in new }
        guard Self.valid(saved) else { return Self.initial }
        return saved
    }
    func save(_ value: [String:Any]) throws -> [String:Any] {
        guard Self.valid(value) else {
            throw NSError(domain:"WritingPreferences",code:1,userInfo:[NSLocalizedDescriptionKey:"无效的写作设置，未保存。"])
        }
        defaults.set(value,forKey:key)
        return value
    }
    private static func valid(_ value: [String:Any]) -> Bool {
        guard Set(value.keys) == Set(initial.keys),
              let theme = value["theme"] as? String, ["light","dark","system"].contains(theme),
              let font = value["fontFamily"] as? String, !font.isEmpty, font.utf8.count <= 160, font.rangeOfCharacter(from:.controlCharacters) == nil,
              let size = value["fontSize"] as? Int, [14,16,18,20,22].contains(size),
              let height = value["lineHeight"] as? Double, [1.6,1.9,2.2].contains(height),
              let width = value["contentWidth"] as? Int, [700,900,1100].contains(width),
              let css = value["themeCSS"] as? String, css.utf8.count <= 4096,
              let paper = value["paper"] as? String, ["system","A4","Letter"].contains(paper),
              value["pdfHeader"] is Bool, value["pdfFooter"] is Bool, value["typewriter"] is Bool else { return false }
        return true
    }
}
