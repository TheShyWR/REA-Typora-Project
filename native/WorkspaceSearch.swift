import Foundation
import CryptoKit

/// Search saved UTF-8 source on a background queue, without changing the workspace tree.
enum WorkspaceSearch {
    static let maxMatchingLines = 200
    static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
    }
    static func fingerprint(_ text: String) -> String {
        SHA256.hash(data:Data(normalized(text).utf8)).map { String(format:"%02x",$0) }.joined()
    }
    static func search(root: URL, query: String, caseSensitive: Bool, wholeWord: Bool = false, regex: Bool = false) throws -> [String:Any] {
        let pattern = try WorkspacePattern(query,caseSensitive:caseSensitive,wholeWord:wholeWord,regex:regex)
        let folder = root.resolvingSymlinksInPath().standardizedFileURL
        let prefix = folder.path == "/" ? "/" : folder.path + "/"
        var rows = [[String:Any]]()
        let stats = try scan(root:root) { url,_,text,deadline in
            var hash: String?
            return try pattern.enumerate(text,deadline:deadline,firstPerLine:true) { line,match,number,_,offset in
                if hash == nil { hash = fingerprint(text) }
                let ns = line, range = match.range, end = NSMaxRange(range)
                let preview = (range.location > 30 ? "…" : "") + ns.substring(to:range.location).suffix(30)
                    + ns.substring(with:range).prefix(100) + (range.length > 100 ? "…" : "")
                    + ns.substring(from:end).prefix(70) + (ns.length-end > 70 ? "…" : "")
                rows.append(["path":url.path,"relative":String(url.path.dropFirst(prefix.count)),"line":number,"from":offset+range.location,"to":offset+end,"preview":String(preview),"fingerprint":hash!])
                return rows.count < maxMatchingLines
            }
        }
        rows.sort { a,b in
            let left = a["relative"] as! String, right = b["relative"] as! String
            return left == right ? (a["line"] as! Int) < (b["line"] as! Int) : left.localizedStandardCompare(right) == .orderedAscending
        }
        return ["root":folder.path,"rows":rows,"scanned":stats.scanned,"skipped":stats.skipped,"limit":stats.limit]
    }

    static func scan(root: URL, visit:(URL,Data,String,TimeInterval) throws -> Bool) throws -> (scanned:Int,skipped:Int,limit:String) {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.isPackageKey,.fileSizeKey]
        let info = try root.resourceValues(forKeys:keys)
        guard info.isDirectory == true, info.isSymbolicLink != true else {
            throw NSError(domain:"WorkspaceSearch",code:2,userInfo:[NSLocalizedDescriptionKey:"工作空间目录已移动或无法读取。"])
        }
        let root = root.resolvingSymlinksInPath().standardizedFileURL
        var skipped = 0, scanned = 0, visited = 0, limit = ""
        guard let items = fm.enumerator(at:root,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{ _,_ in skipped += 1; return true }) else {
            throw NSError(domain:"WorkspaceSearch",code:3,userInfo:[NSLocalizedDescriptionKey:"无法读取工作空间。"])
        }
        let prefix = root.path == "/" ? "/" : root.path + "/"
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        for case let url as URL in items {
            visited += 1
            if visited > 10000 || ProcessInfo.processInfo.systemUptime > deadline { limit = "达到扫描范围或时间上限，请缩小工作空间后重试"; break }
            guard let item = try? url.resourceValues(forKeys:keys) else { skipped += 1; continue }
            // The enumerator already skips package contents and never descends into links.
            // Calling skipDescendants on a link can skip the next real directory on macOS.
            if item.isSymbolicLink == true || item.isPackage == true { continue }
            guard item.isRegularFile == true, ["md","markdown","txt"].contains(url.pathExtension.lowercased()) else { continue }
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL
            guard resolved.path.hasPrefix(prefix) else { skipped += 1; continue }
            if scanned >= 1000 { limit = "达到 1000 个文档上限，请缩小工作空间后重试"; break }
            // Bounded reads also protect against a file growing after its size was inspected.
            guard let size = item.fileSize, size <= 2 * 1024 * 1024 else { skipped += 1; continue }
            let data: Data
            do {
                let handle = try FileHandle(forReadingFrom:url)
                defer { try? handle.close() }
                data = try handle.read(upToCount:2 * 1024 * 1024 + 1) ?? Data()
            } catch { skipped += 1; continue }
            guard data.count <= 2 * 1024 * 1024, let decoded = try? DocumentStore.decode(data), !decoded.contains("\0") else { skipped += 1; continue }
            scanned += 1
            if try !visit(resolved,data,decoded,deadline) { limit = "已达到 200 个匹配行上限，请细化查询"; break }
        }
        return (scanned,skipped,limit)
    }
}

struct WorkspacePattern {
    let expression: NSRegularExpression

    init(_ query: String, caseSensitive: Bool, wholeWord: Bool, regex: Bool) throws {
        guard !query.isEmpty, (regex ? query.utf16.count : query.count) <= 256, !query.contains("\n"), !query.contains("\r"), !query.contains("\r\n") else {
            throw ImageAssets.failure("请输入 1–256 个字符的单行查询；正则按 UTF-16 单元计数。")
        }
        var source = regex ? query : NSRegularExpression.escapedPattern(for:query)
        if wholeWord { source = "(?<![\\p{L}\\p{N}_])(?:" + source + ")(?![\\p{L}\\p{N}_])" }
        do { expression = try NSRegularExpression(pattern:source,options:caseSensitive ? [] : [.caseInsensitive]) }
        catch { throw ImageAssets.failure("无效的正则表达式：" + error.localizedDescription) }
    }

    /// Source offsets preserve CR/LF bytes; display offsets refer to the normalized textarea.
    func enumerate(_ text: String, deadline: TimeInterval, firstPerLine: Bool,
                   visit: @escaping (NSString,NSTextCheckingResult,Int,Int,Int) throws -> Bool) throws -> Bool {
        var start = text.startIndex, number = 1, sourceOffset = 0, displayOffset = 0
        while true {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw ImageAssets.failure("匹配超时，请缩小范围或简化表达式。") }
            let end = text[start...].firstIndex { $0 == "\r" || $0 == "\n" || $0 == "\r\n" } ?? text.endIndex
            let line = String(text[start..<end]), ns = line as NSString
            let length = ns.length
            var failure: Error?, proceed = true
            expression.enumerateMatches(in:line,options:[.reportProgress,.reportCompletion],range:NSRange(location:0,length:length)) { match,flags,stop in
                if flags.contains(.internalError) { failure = ImageAssets.failure("正则引擎未能完成匹配，请简化表达式。") }
                else if ProcessInfo.processInfo.systemUptime >= deadline { failure = ImageAssets.failure("匹配超时，请缩小范围或简化表达式。") }
                else if let match {
                    do { proceed = try visit(ns,match,number,sourceOffset,displayOffset) } catch { failure = error }
                }
                if failure != nil || !proceed || (match != nil && firstPerLine) { stop.pointee = true }
            }
            if let failure { throw failure }
            if !proceed { return false }
            if end == text.endIndex { return true }
            start = text.index(after:end)
            sourceOffset += length + text[end..<start].utf16.count
            displayOffset += length + 1; number += 1
        }
    }
}
