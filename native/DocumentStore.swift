import Foundation
import Darwin
import CryptoKit

struct DuplicateOrigin: Codable {
    let path: String?
    let hasBOM: Bool
    var importedFrom: String?
}

struct RecoveryDraft: Codable {
    let path: String?
    let baseline: Data?
    let text: String
    let ownerPID: Int32
    let updated: Date
    var duplicate: DuplicateOrigin?
}

/// Disk state is independent of the web editor; the baseline is exact saved bytes.
final class DocumentStore {
    private(set) var damagedDrafts: [URL] = []
    private(set) var historyWarning: String?
    var current: URL?
    var baseline: Data?
    private(set) var duplicate: DuplicateOrigin?
    var imageBase: URL? { current ?? duplicate?.path.map { URL(fileURLWithPath:$0) } }
    var displayName: String {
        if let current { return current.lastPathComponent }
        if let source = duplicate?.importedFrom {
            return URL(fileURLWithPath:source).deletingPathExtension().lastPathComponent + ".md"
        }
        guard duplicate != nil else { return "未命名.md" }
        return (imageBase?.deletingPathExtension().lastPathComponent ?? "未命名") + " 副本.md"
    }
    let recoveryDirectory: URL
    let recoveryFile: URL
    init(recoveryDirectory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("local.rea.markdown/Recovery")) {
        self.recoveryDirectory = recoveryDirectory
        recoveryFile = recoveryDirectory.appendingPathComponent(UUID().uuidString + ".json")
    }
    static func decode(_ data: Data) throws -> String {
        let bytes = data.starts(with: [0xef, 0xbb, 0xbf]) ? data.dropFirst(3) : data[...]
        guard let text = String(data: bytes, encoding: .utf8) else {
            throw NSError(domain: "DocumentStore", code: 1, userInfo: [NSLocalizedDescriptionKey: "文件不是有效 UTF-8，未打开或修改文件。"])
        }
        return text
    }
    var savedText: String { (try? baseline.map(Self.decode)) ?? "" }
    func open(_ url: URL) throws -> String {
        let bytes = try Data(contentsOf: url)
        let text = try Self.decode(bytes)
        try clearRecovery()
        current = url; baseline = bytes; duplicate = nil
        return text
    }
    func new() throws { try clearRecovery(); current = nil; baseline = nil; duplicate = nil }
    func startDuplicate(of source: DocumentStore, text: String) throws {
        duplicate = source.duplicate ?? DuplicateOrigin(path:source.current?.path,hasBOM:source.baseline?.starts(with:[0xef,0xbb,0xbf]) == true)
        try checkpoint(text)
    }
    func startImport(from source: URL, text: String) throws {
        duplicate = DuplicateOrigin(path:nil,hasBOM:false,importedFrom:source.path)
        try checkpoint(text)
    }
    func checkpoint(_ text: String) throws {
        try FileManager.default.createDirectory(at: recoveryDirectory, withIntermediateDirectories: true)
        let draft = RecoveryDraft(path: current?.path, baseline: baseline, text: text, ownerPID: getpid(), updated: Date(), duplicate:duplicate)
        try JSONEncoder().encode(draft).write(to: recoveryFile, options: .atomic)
    }
    func clearRecovery() throws {
        if FileManager.default.fileExists(atPath: recoveryFile.path) { try FileManager.default.removeItem(at: recoveryFile) }
    }
    func recoverable() throws -> [(URL, RecoveryDraft)] {
        damagedDrafts = []
        guard FileManager.default.fileExists(atPath: recoveryDirectory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: recoveryDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && $0 != recoveryFile }
            .compactMap { url in
                guard let draft = try? JSONDecoder().decode(RecoveryDraft.self, from: Data(contentsOf: url)) else {
                    damagedDrafts.append(url); return nil
                }
                guard draft.ownerPID != getpid(), kill(draft.ownerPID, 0) != 0, errno == ESRCH else { return nil }
                return (url, draft)
            }.sorted { $0.1.updated > $1.1.updated }
    }
    func restore(_ draft: RecoveryDraft, from url: URL) throws {
        // Commit a new copy before touching the previous session's draft.
        let copy = RecoveryDraft(path: draft.path, baseline: draft.baseline, text: draft.text, ownerPID: getpid(), updated: Date(), duplicate:draft.duplicate)
        try FileManager.default.createDirectory(at: recoveryDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(copy).write(to: recoveryFile, options: .atomic)
        current = draft.path.map { URL(fileURLWithPath: $0) }; baseline = draft.baseline; duplicate = draft.duplicate
        try? FileManager.default.removeItem(at: url)
    }
    func externalState() -> String {
        guard let current, let baseline else { return "unchanged" }
        guard FileManager.default.fileExists(atPath:current.path) else { return "missing" }
        guard let bytes = try? Data(contentsOf:current) else { return "unreadable" }
        return bytes == baseline ? "unchanged" : "modified"
    }
    func renameDestination(_ name: String) throws -> URL {
        guard let current, baseline != nil else { throw Self.fileError("请先保存文档。") }
        guard !name.isEmpty, name != ".", name != "..", !name.hasPrefix("."),
              !name.contains("/"), !name.contains("\\"), !name.contains(":"),
              name.rangeOfCharacter(from:.controlCharacters) == nil,
              name == name.trimmingCharacters(in:.whitespacesAndNewlines),
              ["md","markdown","txt"].contains((name as NSString).pathExtension.lowercased()) else {
            throw Self.fileError("请输入有效文件名，并保留 .md、.markdown 或 .txt 扩展名。")
        }
        guard externalState() == "unchanged" else { throw Self.fileError("原文件已在外部修改或删除，请先处理磁盘变化。") }
        if name == current.lastPathComponent { return current }
        let target = current.deletingLastPathComponent().standardizedFileURL.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath:target.path) else { throw Self.fileError("同名文件已存在，未覆盖；仅更改大小写时请先使用中间名称。") }
        return target
    }
    func rename(_ name: String) throws -> URL {
        historyWarning = nil
        let target = try renameDestination(name)
        guard let current, current != target else { return target }
        var info = stat()
        guard lstat(current.path,&info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw Self.fileError("原文档不是普通文件，未改名。")
        }
        // Alias normalization can change after the original directory entry disappears.
        let historySource = current.standardizedFileURL
        guard renameatx_np(AT_FDCWD,current.path,AT_FDCWD,target.path,UInt32(RENAME_EXCL)) == 0 else {
            throw Self.fileError("重命名失败，目标已存在或目录不可写，未覆盖：" + target.path)
        }
        self.current = target
        do { try copyHistory(from:historySource,to:target) }
        catch { historyWarning = "文件已重命名，但历史关联复制未完成；旧历史已保留：" + error.localizedDescription }
        return target
    }
    private static func fileError(_ message: String) -> NSError {
        NSError(domain:"DocumentStore",code:3,userInfo:[NSLocalizedDescriptionKey:message])
    }
    static func saveBytes(_ text: String, baseline: Data?) throws -> Data {
        var output = text
        if let baseline {
            let previous = try Self.decode(baseline)
            if previous.contains("\r\n"), !previous.replacingOccurrences(of: "\r\n", with: "").contains("\n") {
                output = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
            }
        }
        var bytes = Data()
        if baseline?.starts(with: [0xef, 0xbb, 0xbf]) == true { bytes.append(contentsOf: [0xef, 0xbb, 0xbf]) }
        bytes.append(Data(output.utf8))
        return bytes
    }
    static func sameFile(_ url: URL, _ other: URL) -> Bool {
        if url.standardizedFileURL == other.standardizedFileURL { return true }
        let a = url.resolvingSymlinksInPath().standardizedFileURL
        let b = other.resolvingSymlinksInPath().standardizedFileURL
        if a == b { return true }
        guard let first = try? a.resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier,
              let second = try? b.resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier else {
            return url.lastPathComponent == other.lastPathComponent &&
                url.deletingLastPathComponent().resolvingSymlinksInPath() == other.deletingLastPathComponent().resolvingSymlinksInPath()
        }
        return first.isEqual(second)
    }
    static func write(_ bytes: Data, to url: URL, exclusive: Bool) throws {
        if exclusive {
            let temporary = url.deletingLastPathComponent().appendingPathComponent(".rea-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at:temporary) }
            try bytes.write(to:temporary,options:.withoutOverwriting)
            guard renameatx_np(AT_FDCWD,temporary.path,AT_FDCWD,url.path,UInt32(RENAME_EXCL)) == 0 else { throw Self.fileError("目标已存在或无法创建，未覆盖目标。") }
        } else { try bytes.write(to: url, options: .atomic) }
    }
    @discardableResult
    func save(_ text: String, to url: URL, exclusive: Bool = false) throws -> String? {
        if let current, Self.sameFile(url,current) {
            guard let baseline, (try? Data(contentsOf: url)) == baseline else {
                throw NSError(domain: "DocumentStore", code: 2, userInfo: [NSLocalizedDescriptionKey: "文件已被其他程序修改或删除，请另存为以保留两个版本。"])
            }
        }
        // An unsaved duplicate has no disk baseline and can only create a new file.
        if duplicate != nil, let imageBase, Self.sameFile(url,imageBase) {
            throw Self.fileError("副本不能写回原文档路径，请选择新文件名。")
        }
        let exclusive = exclusive || duplicate != nil
        let bytes = try Self.saveBytes(text, baseline:duplicate?.hasBOM == true ? Data([0xef,0xbb,0xbf]) : baseline)
        if !exclusive && FileManager.default.fileExists(atPath:url.path) {
            let old = try Data(contentsOf:url)
            if old != bytes { try recordVersion(old,for:url) }
        }
        try Self.write(bytes,to:url,exclusive:exclusive)
        current = url; baseline = bytes; duplicate = nil
        // Once disk commit succeeds, cleanup failure must not roll back its image files.
        do { try clearRecovery(); return nil }
        catch { return "文档已保存，但旧恢复草稿清理失败：" + error.localizedDescription }
    }
}

struct DocumentVersion: Codable {
    let id: String
    let path: String
    let date: Date
    let bytes: Data
}

extension DocumentStore {
    var historyDirectory: URL { recoveryDirectory.deletingLastPathComponent().appendingPathComponent("History") }
    private func versionDirectory(_ url: URL) -> URL {
        let hash = SHA256.hash(data:Data(url.standardizedFileURL.path.utf8)).map { String(format:"%02x",$0) }.joined()
        return historyDirectory.appendingPathComponent(hash)
    }
    func versions(for url: URL) throws -> [DocumentVersion] {
        let directory = versionDirectory(url)
        guard FileManager.default.fileExists(atPath:directory.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.contentModificationDateKey])
            .filter { $0.pathExtension == "json" }.sorted {
                ((try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > ((try? $1.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
            }.prefix(100)
        return try files.map { try JSONDecoder().decode(DocumentVersion.self,from:Data(contentsOf:$0)) }
            .sorted { $0.date > $1.date }
    }
    func recordVersion(_ bytes: Data, for url: URL) throws {
        let directory = versionDirectory(url)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let version = DocumentVersion(id:UUID().uuidString,path:url.path,date:Date(),bytes:bytes)
        try JSONEncoder().encode(version).write(to:directory.appendingPathComponent(version.id + ".json"),options:.atomic)
    }
    func copyHistory(from old: URL, to target: URL) throws {
        let versions = try versions(for:old)
        guard !versions.isEmpty else { return }
        let directory = versionDirectory(target)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        for version in versions {
            let copy = DocumentVersion(id:version.id,path:target.path,date:version.date,bytes:version.bytes)
            let file = directory.appendingPathComponent(copy.id + ".json")
            if !FileManager.default.fileExists(atPath:file.path) { try JSONEncoder().encode(copy).write(to:file,options:.withoutOverwriting) }
        }
    }
    func versionText(_ id: String) throws -> String {
        guard let current, let version = try versions(for:current).first(where:{ $0.id == id }) else { throw Self.fileError("历史版本不存在。") }
        return try Self.decode(version.bytes)
    }
    struct MoveResult {
        let status: String
        let removedSource: Bool
    }
    func move(to target: URL, sources: [String]) throws -> String {
        try move(to:target,sources:sources,rewrittenText:savedText).status
    }
    func move(to target: URL, sources: [String], rewrittenText: String) throws -> MoveResult {
        guard let original = current, let originalBytes = baseline, externalState() == "unchanged" else { throw Self.fileError("请先保存并处理外部修改，再移动文档。") }
        guard original.standardizedFileURL != target.standardizedFileURL else { return MoveResult(status:"位置未改变",removedSource:false) }
        let info = try original.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileResourceIdentifierKey])
        guard info.isSymbolicLink != true, info.isRegularFile == true, let identity = info.fileResourceIdentifier else { throw Self.fileError("请选择普通文档进行移动。") }
        let newlines: (UInt8) -> Bool = { $0 == 10 || $0 == 13 }
        guard savedText.utf8.lazy.filter(newlines).elementsEqual(rewrittenText.utf8.lazy.filter(newlines)) else {
            throw Self.fileError("引用规划会改变原文换行，未移动。")
        }
        try recordVersion(originalBytes,for:original)
        let transfer = try ImageTransfer(from:original,to:target,sources:sources)
        let status = try transfer.save(rewrittenText,store:self,exclusive:true)
        // Target commit succeeded. From here on the editor belongs to its new path.
        // On a partial move, both versions and their paths remain available for reconciliation.
        func partial(_ reason: String) -> MoveResult {
            MoveResult(status:status + "；" + reason + "。目标：" + target.path + "，原路径：" + original.path + "。请核对两处文件及文档历史后再处理。",removedSource:false)
        }
        do { try copyHistory(from:original,to:target) }
        catch { return partial("历史关联复制失败，原文件和旧历史保留：" + error.localizedDescription) }
        guard externalState() == "unchanged" else { return partial("目标文件在移动期间变化，原文件保留") }
        let latest = try? URL(fileURLWithPath:original.path).resourceValues(forKeys:[.isSymbolicLinkKey,.fileResourceIdentifierKey])
        guard latest?.isSymbolicLink != true, let latestID = latest?.fileResourceIdentifier, identity.isEqual(latestID),
              (try? Data(contentsOf:original)) == originalBytes else { return partial("原文件在移动期间变化，已停止删除") }
        do { try FileManager.default.removeItem(at:original) }
        catch { return partial("原文件未能删除：" + error.localizedDescription) }
        return MoveResult(status:"文档已移动；" + status + "；原附件保留以免影响其他文档。",removedSource:true)
    }
}
