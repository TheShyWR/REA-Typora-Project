import Foundation

struct WorkspaceReplacement {
    struct Entry { let url: URL; let before: Data; let after: String; let count: Int }
    let entries: [Entry]
    var count: Int { entries.reduce(0) { $0 + $1.count } }
    init(root: URL, query: String, replacement: String, caseSensitive: Bool) throws {
        guard replacement.utf8.count <= 4096 else { throw ImageAssets.failure("替换文本不能超过 4 KB。") }
        let result = try WorkspaceSearch.search(root:root,query:query,caseSensitive:caseSensitive)
        guard (result["limit"] as? String) == "", (result["skipped"] as? Int) == 0 else { throw ImageAssets.failure("搜索有跳过或截断，请缩小工作空间后再替换，避免遗漏。") }
        let paths = Set((result["rows"] as! [[String:Any]]).map { $0["path"] as! String })
        var entries = [Entry](), totalBytes = 0, totalMatches = 0
        let expression = try NSRegularExpression(pattern:NSRegularExpression.escapedPattern(for:query),options:caseSensitive ? [] : [.caseInsensitive])
        for path in paths.sorted() {
            let url = URL(fileURLWithPath:path)
            let handle = try FileHandle(forReadingFrom:url)
            let bytes: Data
            do { bytes = try handle.read(upToCount:2 * 1024 * 1024 + 1) ?? Data(); try handle.close() }
            catch { try? handle.close(); throw error }
            totalBytes += bytes.count
            guard bytes.count <= 2 * 1024 * 1024, totalBytes <= 20 * 1024 * 1024 else { throw ImageAssets.failure("替换预览超过 20 MB 总量或单文件 2 MB，请缩小工作空间。") }
            let text = try DocumentStore.decode(bytes)
            var matches = [NSTextCheckingResult]()
            expression.enumerateMatches(in:text,range:NSRange(location:0,length:(text as NSString).length)) { match,_,stop in
                if let match { matches.append(match); totalMatches += 1 }
                if totalMatches > 10000 { stop.pointee = true }
            }
            guard totalMatches <= 10000 else { throw ImageAssets.failure("替换超过 10000 处，请细化查询。") }
            let projected = (text as NSString).length + matches.reduce(0) { $0 + (replacement as NSString).length - $1.range.length }
            guard projected <= 2 * 1024 * 1024 else { throw ImageAssets.failure("替换后的单文件内容过大，请缩小替换范围。") }
            let changed = NSMutableString(string:text)
            for match in matches.reversed() { changed.replaceCharacters(in:match.range,with:replacement) }
            guard changed.lengthOfBytes(using:String.Encoding.utf8.rawValue) <= 2 * 1024 * 1024 else { throw ImageAssets.failure("替换后的文件超过 2 MB。") }
            if changed as String != text { entries.append(Entry(url:url,before:bytes,after:changed as String,count:matches.count)) }
        }
        self.entries = entries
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
