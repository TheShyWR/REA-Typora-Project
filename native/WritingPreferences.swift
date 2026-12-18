import Foundation

final class WritingPreferences {
    static let initial: [String:Any] = [
        "theme":"light","lightPalette":"sage","darkPalette":"pine","darkThemeCSS":"",
        "highlight":false,"superscript":false,"subscript":false,
        "fontFamily":"system","sourceFont":"mono","zoom":100,"focus":false,"fontSize":16,"lineHeight":1.9,"contentWidth":900,"typewriter":false,"themeCSS":"","paper":"system","pdfHeader":false,"pdfFooter":false]
    private let defaults: UserDefaults
    private let key = "writingPreferences"
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    func load() -> [String:Any] {
        guard let old = defaults.dictionary(forKey:key) else { return Self.initial }
        var saved = Self.initial.merging(old) { _, new in new }
        if old["lightPalette"] == nil, let css = old["themeCSS"] as? String, !css.isEmpty {
            let mode = old["theme"] as? String
            if mode != "dark" { saved["lightPalette"] = "custom" }
            if mode != "light" { saved["darkPalette"] = "custom"; saved["darkThemeCSS"] = css }
        }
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
    func update(_ patch: [String:Any]) throws -> [String:Any] {
        try save(load().merging(patch) { _, new in new })
    }
    static func readTheme(_ url: URL) throws -> String {
        let info = try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey])
        guard url.pathExtension.lowercased() == "css", info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, (1...4096).contains(size),
              let data = try? Data(contentsOf:url), data.count == size,
              let css = String(data:data,encoding:.utf8) else {
            throw NSError(domain:"WritingPreferences",code:2,userInfo:[NSLocalizedDescriptionKey:"请选择不超过 4 KiB 的非空 UTF-8 CSS 文件。"])
        }
        return css
    }
    private static func valid(_ value: [String:Any]) -> Bool {
        guard Set(value.keys) == Set(initial.keys),
              let theme = value["theme"] as? String, ["light","dark","system"].contains(theme),
              let light = value["lightPalette"] as? String, ["sage","wheat","mist","custom"].contains(light),
              let dark = value["darkPalette"] as? String, ["pine","ocean","graphite","custom"].contains(dark),
              let zoom = value["zoom"] as? Int, [50,67,80,90,100,110,125,150,175,200].contains(zoom),
              let darkCSS = value["darkThemeCSS"] as? String, darkCSS.utf8.count <= 4096,
              value["focus"] is Bool, value["highlight"] is Bool, value["superscript"] is Bool, value["subscript"] is Bool,
              let size = value["fontSize"] as? Int, [14,16,18,20,22].contains(size),
              let height = value["lineHeight"] as? Double, [1.6,1.9,2.2].contains(height),
              let width = value["contentWidth"] as? Int, [700,900,1100].contains(width),
              let css = value["themeCSS"] as? String, css.utf8.count <= 4096,
              let paper = value["paper"] as? String, ["system","A4","Letter"].contains(paper),
              value["pdfHeader"] is Bool, value["pdfFooter"] is Bool, value["typewriter"] is Bool else { return false }
        for key in ["fontFamily","sourceFont"] {
            guard let font = value[key] as? String, !font.isEmpty, font.utf8.count <= 160,
                  font.rangeOfCharacter(from:.controlCharacters) == nil else { return false }
        }
        return true
    }
}
