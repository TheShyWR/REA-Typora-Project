import Foundation
import CryptoKit
import Darwin

private func mappedPath(_ path: String, from: String, to: String, directory: Bool) -> String {
    if path == from { return to }
    if directory && path.hasPrefix(from + "/") { return to + path.dropFirst(from.count) }
    return path
}

// Foundation standardizes the aliases used by macOS for temporary and system paths.
private func systemPath(_ path: String) -> String {
    for name in ["/tmp", "/var", "/etc"] {
        let alias = "/private" + name
        if path == alias || path.hasPrefix(alias + "/") { return String(path.dropFirst("/private".count)) }
    }
    return path
}

/// WK supplies the actual decoded traversal as well as the purely lexical destination.
/// A relative path through a symlink followed by ".." need not have the lexical meaning.
struct MoveReferencePathCheck: Hashable {
    let oldTarget: String
    let newTarget: String
    let oldTraversal: String
    let newTraversal: String
    let changed: Bool

    init(_ value: [String:Any]) throws {
        guard let old = value["oldTarget"] as? String, let new = value["newTarget"] as? String,
              let before = value["oldTraversal"] as? String, let after = value["newTraversal"] as? String,
              let spelling = value["source"] as? String, let rewritten = value["rewritten"] as? String,
              [old,new,before,after].allSatisfy({ $0.hasPrefix("/") && !$0.utf8.contains(0) }) else {
            throw ImageAssets.failure("引用路径规划结果不完整。")
        }
        oldTarget = old; newTarget = new; oldTraversal = before; newTraversal = after
        changed = !spelling.utf8.elementsEqual(rewritten.utf8)
    }
    static func validate(_ paths: [[String:Any]], oldDoc: URL, newDoc: URL, source: URL, target: URL, directory: Bool) throws {
        var inspector = Inspector(source:source,target:target,directory:directory)
        for value in paths { try inspector.check(try Self(value), oldDoc:oldDoc, newDoc:newDoc) }
    }

    // Never resolve an arbitrary Markdown URL through the filesystem. Inspect one
    // component at a time, projecting link text only inside the selected root.
    func checkAttachment(root:URL, source:URL, target:URL, document:String, live:Bool = false) throws {
        let prefix = root.path + "/"
        func matches(_ path:String) -> Bool {
            path.caseInsensitiveCompare(source.path) == .orderedSame ||
                path.caseInsensitiveCompare(target.path) == .orderedSame
        }
        let detail = document + "\n" + oldTraversal
        if live && matches(oldTarget) {
            throw ImageAssets.failure("其他窗口引用了原附件或目标路径，请先处理并关闭相关文稿或副本：" + detail)
        }
        let unsafe = ImageAssets.failure("附件引用涉及别名或无法安全核对的路径，请先检查文稿和地址：" + detail)
        // An out-of-scope link may spell a path back into this workspace.
        // Reject that ambiguity using names alone, without probing the outside path.
        func checkExit(_ spelling:String) throws {
            var components = [Substring]()
            for part in spelling.split(separator:"/") where part != "." {
                if part == ".." { _ = components.popLast() }
                else { components.append(part) }
            }
            let projected = "/" + components.joined(separator:"/")
            if projected.lowercased().hasPrefix(prefix.lowercased()) { throw unsafe }
        }
        func inspect(_ traversal:String, expected:String) throws {
            guard traversal.hasPrefix(prefix) else {
                if changed { throw unsafe }
                return
            }
            var pending = Array(traversal.dropFirst(prefix.count).split(separator:"/").reversed())
            var parts = [Substring](), hops = 0
            while let part = pending.popLast() {
                if part == "." { continue }
                if part == ".." {
                    guard parts.popLast() != nil else {
                        if changed || matches(expected) { throw unsafe }
                        if hops > 0 { try checkExit(prefix + "../" + pending.reversed().joined(separator:"/")) }
                        return
                    }
                    continue
                }
                let parent = prefix + parts.joined(separator:"/")
                let fd = open(parent,O_EVTONLY | O_DIRECTORY | O_NOFOLLOW_ANY)
                if fd < 0 {
                    guard errno == ENOENT else { throw unsafe }
                    parts.append(part); continue
                }
                defer { close(fd) }
                var info = stat()
                if fstatat(fd,String(part),&info,AT_SYMLINK_NOFOLLOW) != 0 {
                    guard errno == ENOENT else { throw unsafe }
                } else if info.st_mode & S_IFMT == S_IFLNK {
                    guard !changed, hops < 32 else { throw unsafe }
                    hops += 1
                    var buffer = [UInt8](repeating:0,count:Int(PATH_MAX))
                    let count = readlinkat(fd,String(part),&buffer,buffer.count)
                    guard count > 0, count < buffer.count,
                          var link = String(bytes:buffer.prefix(count),encoding:.utf8) else { throw unsafe }
                    if link.hasPrefix("/") {
                        link = systemPath(link)
                        if link == root.path { link += "/" }
                        guard link.hasPrefix(prefix) else {
                            try checkExit(link + "/" + pending.reversed().joined(separator:"/"))
                            return
                        }
                        parts.removeAll()
                        link.removeFirst(prefix.count)
                    }
                    pending.append(contentsOf:link.split(separator:"/").reversed())
                    continue
                }
                parts.append(part)
            }
            let actual = prefix + parts.joined(separator:"/")
            if hops > 0 {
                if matches(actual) || matches(expected) { throw unsafe }
            } else if actual != expected || (!changed && actual.caseInsensitiveCompare(source.path) == .orderedSame) {
                throw unsafe
            }
        }
        try inspect(oldTraversal,expected:oldTarget)
        if changed { try inspect(newTraversal,expected:newTarget) }
    }

    struct Inspector {
        let source: URL, target: URL, directory: Bool
        private var cache: [String:(redirected: Bool, alias: Bool)] = [:]
        private let sourceID: stat?
        init(source:URL,target:URL,directory:Bool) {
            self.source = source; self.target = target; self.directory = directory
            var info = stat(); sourceID = lstat(source.path,&info) == 0 ? info : nil
        }
        private mutating func inspect(_ path: String) -> (redirected: Bool, alias: Bool) {
            if let found = cache[path] { return found }
            let url = URL(fileURLWithPath:path)
            let real = url.resolvingSymlinksInPath().standardizedFileURL.path
            var info = stat()
            // Canonicalization alone cannot detect alternate names on case-insensitive volumes.
            let sameObject = sourceID.map { id in stat(path,&info) == 0 && info.st_dev == id.st_dev && info.st_ino == id.st_ino } ?? false
            let underSource = real == source.path || (directory && real.hasPrefix(source.path + "/"))
            let value = (real != path, (sameObject && path != source.path) || (real != path && underSource))
            cache[path] = value; return value
        }
        private mutating func walk(_ spelling: String, projected: Bool) -> (path: String, redirected: Bool, alias: Bool) {
            var components = [Substring](), redirected = false, alias = false
            for part in spelling.split(separator:"/") {
                switch part {
                case ".": continue
                case "..": if !components.isEmpty { components.removeLast() }
                default: components.append(part)
                }
                let lexical = "/" + components.joined(separator:"/")
                let physical = projected ? mappedPath(systemPath(lexical), from:target.path, to:source.path, directory:directory) : systemPath(lexical)
                let flags = inspect(physical)
                redirected = redirected || flags.redirected
                alias = alias || flags.alias
            }
            return (systemPath("/" + components.joined(separator:"/")), redirected, alias)
        }
        mutating func check(_ path: MoveReferencePathCheck, oldDoc:URL,newDoc:URL) throws {
            let old = walk(path.oldTraversal,projected:false)
            guard old.path == path.oldTarget else { throw ImageAssets.failure("引用目标与路径拼写不一致：" + oldDoc.path) }
            let related = path.changed || oldDoc.path != newDoc.path || old.alias ||
                mappedPath(old.path,from:source.path,to:target.path,directory:directory) != old.path
            if !related { return }
            let new = walk(path.newTraversal,projected:true)
            guard new.path == path.newTarget, !old.redirected, !new.redirected, !old.alias, !new.alias else {
                throw ImageAssets.failure("引用涉及符号链接、别名或不确定的路径，无法安全修复：" + oldDoc.path + "\n" + path.oldTraversal)
            }
        }
    }
}

struct WorkspaceMoveReferences {
    struct Document {
        let old: URL, new: URL, bytes: Data, text: String
        let identity: WorkspaceBatchJournal.Identity
        var argument: [String:String] { ["oldDocPath":old.path,"newDocPath":new.path,"text":text] }
    }
    private struct Checks {
        let old: URL, new: URL, paths: [MoveReferencePathCheck]
    }
    let root: URL, source: URL, target: URL, directory: Bool
    private let attachment: Bool
    let count: Int
    let warnings: [String]
    var targetAlreadyReferenced: Bool { checks.contains { doc in doc.paths.contains { $0.oldTarget.caseInsensitiveCompare(target.path) == .orderedSame } } }
    var changedPaths: [String] { plan.entries.map { $0.url.path } }
    var preview: [String] {
        plan.entries.map { $0.url.path + "（\($0.count) 处）\n" + $0.example }
    }
    private let plan: WorkspaceReplacement
    private struct Snapshot: Equatable {
        let identity: WorkspaceBatchJournal.Identity
        let digest: SHA256.Digest
        init(_ doc: Document) {
            identity = doc.identity
            digest = SHA256.hash(data:doc.bytes)
        }
    }
    private let fingerprints: [String:Snapshot]
    private let checks: [Checks]
    private let oldChanged: [URL]
    private let outputBytes: [String:Data]

    private static func isRename(_ source: URL, _ target: URL, _ directory: Bool) -> Bool {
        !directory && source.deletingLastPathComponent().path == target.deletingLastPathComponent().path
    }

    static func documents(root:URL, source:URL, target:URL, directory:Bool, attachment:Bool = false) throws -> [Document] {
        let prefix = root.path == "/" ? "/" : root.path + "/"
        if directory && (!source.path.hasPrefix(prefix) || !target.path.hasPrefix(prefix) ||
            target.path == source.path || target.path.hasPrefix(source.path + "/")) {
            throw ImageAssets.failure("目标目录必须在工作空间内，不能与源目录相同或位于源目录之内。")
        }
        let rename = isRename(source,target,directory)
        var documents = [Document](), bytesRead = 0
        let stats = try WorkspaceSearch.scan(root:root) { url,bytes,text,_ in
            // Moves handle outgoing links separately. A same-folder rename includes self-links in the batch.
            if !directory && !rename && url.path == source.path { return true }
            bytesRead += bytes.count
            guard bytesRead <= 20 * 1024 * 1024 else { throw ImageAssets.failure("工作空间引用扫描超过 20 MiB，请缩小工作空间后重试。") }
            let newPath = mappedPath(url.path,from:source.path,to:target.path,directory:directory)
            var info = stat()
            guard lstat(url.path,&info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
                throw ImageAssets.failure("扫描期间文档已变化：" + url.path)
            }
            documents.append(Document(old:url,new:URL(fileURLWithPath:newPath),bytes:bytes,text:text,identity:.init(info)))
            return true
        }
        guard stats.skipped == 0 && stats.limit.isEmpty else {
            throw ImageAssets.failure("引用扫描有跳过或截断，请缩小工作空间后重试。\n" + stats.limit + " 跳过 \(stats.skipped) 项。")
        }
        if rename && !attachment && !documents.contains(where:{ $0.old.path == source.path }) {
            throw ImageAssets.failure("扫描未包含当前文档，无法核对改名引用。")
        }
        return documents.sorted { $0.old.path < $1.old.path }
    }

    init(root:URL, source:URL, target:URL, directory:Bool, documents:[Document], results:[[String:Any]], attachment:Bool = false) throws {
        self.attachment = attachment
        self.root = root; self.source = source; self.target = target; self.directory = directory
        let rename = Self.isRename(source,target,directory)
        guard documents.count == results.count else { throw ImageAssets.failure("引用扫描结果数量不一致。") }
        var inspected = [Checks](), warnings = [String](), entries = [WorkspaceReplacement.Entry](), changed = [URL]()
        var output = [String:Data](), originals = [String:Snapshot](), total = 0, size = 0
        for (doc,result) in zip(documents,results) {
            guard let text = result["text"] as? String, let edits = result["count"] as? Int, edits >= 0,
                  let notes = result["warnings"] as? [String], let values = result["paths"] as? [[String:Any]] else {
                throw ImageAssets.failure("引用规划结果无效：" + doc.old.path)
            }
            originals[doc.old.path] = Snapshot(doc)
            let paths = try values.map(MoveReferencePathCheck.init)
            if rename || attachment {
                let changes = paths.filter(\.changed)
                let newline: (UInt8) -> Bool = { $0 == 10 || $0 == 13 }
                guard changes.count == edits, (edits == 0) == text.utf8.elementsEqual(doc.text.utf8),
                      edits == 0 || text.utf8.lazy.filter(newline).elementsEqual(doc.text.utf8.lazy.filter(newline)),
                      changes.allSatisfy({ $0.oldTarget == source.path && $0.newTarget == target.path }) else {
                    throw ImageAssets.failure("改名引用与预览不一致：" + doc.old.path)
                }
            }
            if attachment && edits > 0 {
                // Verify every unchanged byte independently of the rendered document.
                let original = doc.text as NSString
                var cursor = 0, rebuilt = ""
                for (path, value) in zip(paths,values) where path.changed {
                    guard let start = Int(value["start"] as? String ?? ""), let end = Int(value["end"] as? String ?? ""),
                          cursor <= start, start < end, end <= original.length, let replacement = value["value"] as? String else {
                        throw ImageAssets.failure("附件地址范围无效：" + doc.old.path)
                    }
                    rebuilt += original.substring(with:NSRange(location:cursor,length:start-cursor)) + replacement
                    cursor = end
                }
                rebuilt += original.substring(from:cursor)
                guard rebuilt.utf8.elementsEqual(text.utf8) else { throw ImageAssets.failure("引用之外的正文发生变化：" + doc.old.path) }
            }
            if !paths.isEmpty { inspected.append(Checks(old:doc.old,new:doc.new,paths:paths)) }
            warnings += notes.map { doc.old.path + "：" + $0 }
            guard !text.utf8.elementsEqual(doc.text.utf8) else { continue }
            // Session format stores at most 200 paths. Never silently truncate a repair.
            total += edits
            let bytes = try DocumentStore.saveBytes(text,baseline:doc.bytes)
            size += bytes.count
            guard edits > 0, entries.count < 200, total <= 10000, bytes.count <= 2*1024*1024, size <= 20*1024*1024 else {
                throw ImageAssets.failure("引用修复结果超出单批范围：" + doc.old.path)
            }
            let example = values.first { ($0["source"] as? String) != ($0["rewritten"] as? String) }
            let before = example?["source"] as? String ?? "", after = example?["rewritten"] as? String ?? ""
            let identity = rename || attachment ? doc.identity : nil
            entries.append(.init(url:doc.new,before:doc.bytes,after:text,count:edits,example:before + " → " + after,identity:identity))
            output[doc.new.path] = bytes; changed.append(doc.old)
        }
        self.plan = WorkspaceReplacement(referenceRoot:root, entries:entries)
        self.count = total; self.warnings = warnings; self.checks = inspected; self.oldChanged = changed
        self.fingerprints = originals; self.outputBytes = output
        try checkTraversals()
    }
    private func checkTraversals() throws {
        var inspector = MoveReferencePathCheck.Inspector(source:source,target:target,directory:directory)
        for doc in checks {
            for path in doc.paths {
                if attachment {
                    try path.checkAttachment(root:root,source:source,target:target,document:doc.old.path)
                } else {
                    try inspector.check(path,oldDoc:doc.old,newDoc:doc.new)
                }
            }
        }
    }
    func validateBeforeMove(recoveryDirectory:URL, checkTarget:(URL)throws->Void) throws {
        let journal = WorkspaceBatchJournal(recoveryDirectory:recoveryDirectory)
        if let pending = try journal.inspect(),
           !plan.entries.isEmpty || pending.files.contains(where:{ mappedPath($0.path,from:source.path,to:target.path,directory:directory) != $0.path }) {
            throw ImageAssets.failure("工作空间仍有待处理的批量恢复，请先核对恢复记录。")
        }
        let latest = try Self.documents(root:root,source:source,target:target,directory:directory,attachment:attachment)
        guard latest.count == fingerprints.count,
              latest.allSatisfy({ fingerprints[$0.old.path] == Snapshot($0) }) else {
            throw ImageAssets.failure("规划期间工作空间的文档清单、标识或内容发生变化，请重新预览。")
        }
        try checkTraversals()
        for old in oldChanged { try checkTarget(old) }
        for entry in plan.entries { try checkTarget(entry.url) }
    }
    func apply(recoveryDirectory:URL, verifyForward: (_ final:Bool) throws -> Void = { _ in },
               checkTarget:(URL)throws->Void) throws -> [String] {
        try WorkspaceBatchJournal(recoveryDirectory:recoveryDirectory).apply(plan,verifyForward:verifyForward,checkTarget:checkTarget)
    }
    func expectedBytes(at newURL:URL) -> Data? { outputBytes[newURL.path] }
}
