import Foundation

struct WorkspaceReplacement {
    struct Entry { let url: URL; let before: Data; let after: String; let count: Int; let example:String }
    let entries: [Entry]
    var count: Int { entries.reduce(0) { $0 + $1.count } }
    init(root: URL, query: String, replacement: String, caseSensitive: Bool, wholeWord: Bool = false, regex: Bool = false) throws {
        guard replacement.utf8.count <= 4096 else { throw ImageAssets.failure("替换文本不能超过 4 KB。") }
        let pattern = try WorkspacePattern(query,caseSensitive:caseSensitive,wholeWord:wholeWord,regex:regex)
        let template = try ReplacementTemplate(replacement,groups:regex ? pattern.expression.numberOfCaptureGroups : nil)
        var entries = [Entry](), totalBytes = 0, totalOutput = 0, totalMatches = 0, matchedLines = 0
        let stats = try WorkspaceSearch.scan(root:root) { url,bytes,text,deadline in
            let original = text as NSString
            var cursor = 0, lastLine = 0, changes = 0, output = "", example = ""
            var written = bytes.starts(with:[0xef,0xbb,0xbf]) ? 3 : 0
            func append(_ piece: String) throws {
                written += piece.utf8.count
                guard written <= 2 * 1024 * 1024 else { throw ImageAssets.failure("替换后的文件超过 2 MB。") }
                output += piece
            }
            let complete = try pattern.enumerate(text,deadline:deadline,firstPerLine:false) { ns,match,number,offset,_ in
                if lastLine != number {
                    if lastLine == 0 {
                        totalBytes += bytes.count
                        guard totalBytes <= 20 * 1024 * 1024 else { throw ImageAssets.failure("替换预览超过 20 MB。") }
                    }
                    lastLine = number; matchedLines += 1
                    if matchedLines >= WorkspaceSearch.maxMatchingLines { return false }
                }
                totalMatches += 1
                guard totalMatches <= 10000 else { throw ImageAssets.failure("替换超过 10000 处，请细化查询。") }
                let value = try template.expand(match,in:ns)
                let old = ns.substring(with:match.range)
                if !value.utf8.elementsEqual(old.utf8) {
                    if changes == 0 {
                        let before = old.isEmpty ? "（空）" : String(old.prefix(65))
                        let after = value.isEmpty ? "（空）" : String(value.prefix(65))
                        example = "第 " + String(number) + " 行：" + before + " → " + after
                    }
                    let from = offset + match.range.location
                    try append(original.substring(with:NSRange(location:cursor,length:from-cursor)))
                    try append(value); cursor = from + match.range.length; changes += 1
                }
                return true
            }
            if complete && changes > 0 {
                try append(original.substring(from:cursor))
                totalOutput += written
                guard totalOutput <= 20 * 1024 * 1024 else { throw ImageAssets.failure("替换结果总量超过 20 MB。") }
                entries.append(Entry(url:url,before:bytes,after:output,count:changes,example:example))
            }
            return complete
        }
        guard stats.limit.isEmpty, stats.skipped == 0 else { throw ImageAssets.failure("搜索有跳过或截断，请缩小工作空间后再替换，避免遗漏。") }
        self.entries = entries.sorted { $0.url.path < $1.url.path }
    }
    func apply(historyRoot: URL) throws -> [String] {
        // Revalidate the entire preview before the first write, then again at each commit.
        for entry in entries {
            guard entry.url.resolvingSymlinksInPath().standardizedFileURL.path == entry.url.path, (try? Data(contentsOf:entry.url)) == entry.before else { throw ImageAssets.failure("预览后文件已变化，未执行替换：" + entry.url.path) }
        }
        var completed = [String]()
        do {
            for entry in entries {
                guard entry.url.resolvingSymlinksInPath().standardizedFileURL.path == entry.url.path else { throw ImageAssets.failure("路径变成符号链接，未写入：" + entry.url.path) }
                let store = DocumentStore(recoveryDirectory:historyRoot)
                store.current = entry.url; store.baseline = entry.before
                _ = try store.save(entry.after,to:entry.url)
                completed.append(entry.url.path)
            }
        } catch {
            throw ImageAssets.failure("替换中止。已完成 \(completed.count)/\(entries.count) 个文件，旧版本已保存到文档历史。\n" + completed.joined(separator:"\n") + "\n失败原因：" + error.localizedDescription)
        }
        return completed
    }
}

private struct ReplacementTemplate {
    enum Part { case literal(String), group(Int) }
    let parts: [Part]

    init(_ value:String, groups:Int?) throws {
        guard let groups else { parts = [.literal(value)]; return }
        let chars = Array(value)
        var parsed = [Part](), literal = "", i = 0
        while i < chars.count {
            let char = chars[i]; i += 1
            guard char == "$" else { literal.append(char); continue }
            if i < chars.count, chars[i] == "$" { literal.append("$"); i += 1; continue }
            let start = i
            while i < chars.count, chars[i].isASCII, chars[i].isNumber { i += 1 }
            guard i > start, i-start <= 2, let n = Int(String(chars[start..<i])), n <= groups else {
                throw ImageAssets.failure("替换模板无效：使用 $0、已有的 $1–$99 捕获组或 $$ 表示美元符。")
            }
            if !literal.isEmpty { parsed.append(.literal(literal)); literal = "" }
            parsed.append(.group(n))
        }
        if !literal.isEmpty { parsed.append(.literal(literal)) }
        parts = parsed
    }

    func expand(_ match:NSTextCheckingResult,in text:NSString) throws -> String {
        var value = "", size = 0
        for part in parts {
            let piece:String
            switch part {
            case .literal(let s): piece = s
            case .group(let n):
                let range = match.range(at:n)
                if range.location == NSNotFound { continue }
                piece = text.substring(with:range)
            }
            size += piece.utf8.count
            guard size <= 2 * 1024 * 1024 else { throw ImageAssets.failure("捕获组展开超过 2 MB。") }
            value += piece
        }
        return value
    }
}
