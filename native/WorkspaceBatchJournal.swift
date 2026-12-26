import Foundation
import Darwin
import CryptoKit

/// One pending workspace replacement per application data directory. Only Pending
/// is recoverable. Renaming it away is the commit point, before backup cleanup.
struct WorkspaceBatchJournal {
    enum Phase: String, Codable { case planned, armed, restored }
    struct Identity: Codable, Equatable {
        let device: Int32
        let inode: UInt64
        let created: Int
        let nanos: Int
        init(_ info: stat) {
            device = info.st_dev; inode = info.st_ino
            created = info.st_birthtimespec.tv_sec; nanos = info.st_birthtimespec.tv_nsec
        }
    }
    struct File: Codable {
        let path: String
        let before: String
        let after: String
        var phase: Phase
        var identity: Identity?
        var temporaryPath: String?
    }
    struct Record: Codable {
        let version: Int
        let id: UUID
        let root: String
        var files: [File]
    }
    private struct Envelope: Codable { let record: Record; let checksum: String }
    private let recoveryDirectory: URL
    private let directory: URL
    private let fm = FileManager.default
    var pending: URL { directory.appendingPathComponent("Pending") }
    private var staging: URL { directory.appendingPathComponent("Staging") }
    init(recoveryDirectory: URL) {
        self.recoveryDirectory = recoveryDirectory
        directory = recoveryDirectory.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent("WorkspaceBatches")
    }
    private func digest(_ data: Data) -> String { SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined() }
    private func backup(_ folder: URL, _ index: Int) -> URL { folder.appendingPathComponent("\(index).before") }
    private func locked<T>(_ body: () throws -> T) throws -> T {
        try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let fd = open(directory.appendingPathComponent("batch.lock").path,O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC,0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO) }
        defer { close(fd) }
        guard flock(fd,LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { throw ImageAssets.failure("另一批替换或恢复正在进行，请稍后重试。") }
            throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO)
        }
        return try body()
    }
    private func checksum(_ record: Record) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try digest(encoder.encode(record))
    }
    private func persist(_ record: Record, at folder: URL) throws {
        let envelope = try Envelope(record:record,checksum:checksum(record))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(envelope).write(to:folder.appendingPathComponent("journal.json"),options:.atomic)
    }
    private func read(_ url: URL, limit: Int = 2 * 1024 * 1024) throws -> Data {
        guard url.resolvingSymlinksInPath().standardizedFileURL.path == url.path else {
            throw ImageAssets.failure("路径已变化或包含符号链接")
        }
        let fd = open(url.path,O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd,&info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size <= limit else {
            throw ImageAssets.failure("文件类型或大小已变化")
        }
        let data = try handle.read(upToCount:limit + 1) ?? Data()
        guard data.count <= limit else { throw ImageAssets.failure("文件已超过范围") }
        return data
    }
    private func tempName(_ id: UUID, _ i: Int) -> String { ".rea-batch-" + id.uuidString + "-\(i).tmp" }
    private func replacementDirectory(for url: URL) throws -> URL {
        try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:url,create:true)
            .resolvingSymlinksInPath().standardizedFileURL
    }
    private func removeTemporary(_ record: Record, _ i: Int) throws {
        let file = record.files[i]
        guard let path = file.temporaryPath else { return }
        let temp = URL(fileURLWithPath:path)
        guard temp.lastPathComponent == tempName(record.id,i) else { throw ImageAssets.failure("临时路径无效") }
        if let staged = try identity(temp) {
            guard staged == file.identity else { throw ImageAssets.failure("临时文件已被替换，请核对：" + path) }
            try fm.removeItem(at:temp)
            _ = rmdir(temp.deletingLastPathComponent().path) // Only an empty system scratch directory.
        }
    }
    private func identity(_ url: URL) throws -> Identity? {
        guard url.resolvingSymlinksInPath().standardizedFileURL.path == url.path else { throw ImageAssets.failure("路径已改变：" + url.path) }
        var info = stat()
        if lstat(url.path,&info) != 0 {
            if errno == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO)
        }
        guard (info.st_mode & S_IFMT) == S_IFREG else { throw ImageAssets.failure("文件类型已变化：" + url.path) }
        return Identity(info)
    }
    private func publish(_ bytes: Data, to url: URL, via temp: URL, arm: (Identity) throws -> Void,
                         verifyTarget: () throws -> Void) throws {
        guard temp.resolvingSymlinksInPath().standardizedFileURL.path == temp.path else { throw ImageAssets.failure("临时路径已变化") }
        let fd = open(temp.path,O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd,&info) == 0 else { throw POSIXError(.EIO) }
        let device = info.st_dev, inode = info.st_ino
        defer {
            // The descriptor remains open, so this inode cannot be recycled.
            if let actual = try? identity(temp), actual.device == device && actual.inode == inode {
                try? fm.removeItem(at:temp)
            }
        }
        let source = open(url.path,O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard source >= 0 else { throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO) }
        defer { close(source) }
        guard fcopyfile(source,fd,nil,copyfile_flags_t(COPYFILE_METADATA)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO)
        }
        // Metadata copying can change the birth timestamp. Capture the identity
        // afterwards and journal it before writing or publishing the new bytes.
        guard fstat(fd,&info) == 0 else { throw POSIXError(.EIO) }
        let owned = Identity(info)
        try arm(owned)
        try handle.write(contentsOf:bytes)
        guard try identity(temp) == owned, try read(temp) == bytes else { throw ImageAssets.failure("临时文件校验失败") }
        try verifyTarget()
        guard rename(temp.path,url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO) }
    }
    private func load() throws -> Record {
        do {
            let envelope = try JSONDecoder().decode(Envelope.self,from:read(pending.appendingPathComponent("journal.json"),limit:4*1024*1024))
            guard try checksum(envelope.record) == envelope.checksum else { throw ImageAssets.failure("日志校验失败") }
            let record = envelope.record
            let prefix = record.root == "/" ? "/" : record.root + "/"
            guard record.version == 1, record.root.hasPrefix("/"), !record.files.isEmpty, record.files.count <= 200,
                  Set(record.files.map(\.path)).count == record.files.count,
                  record.files.allSatisfy({ file in
                      let url = URL(fileURLWithPath:file.path)
                      return file.path.hasPrefix(prefix) && !url.pathComponents.contains("..") && !url.pathComponents.contains(".") &&
                          ["md","markdown","txt"].contains(url.pathExtension.lowercased()) &&
                          file.before.count == 64 && file.after.count == 64
                  }) else { throw ImageAssets.failure("日志版本或路径无效") }
            return record
        } catch { throw ImageAssets.failure("不能读取批量恢复记录，原文备份已保留在 " + pending.path + "\n" + error.localizedDescription) }
    }
    func inspect() throws -> Record? {
        guard fm.fileExists(atPath:pending.path) else { return nil }
        return try locked { fm.fileExists(atPath:pending.path) ? try load() : nil }
    }
    private func finish() throws {
        try fm.moveItem(at:pending,to:staging)
        // An interrupted cleanup leaves only Staging, which cannot trigger rollback.
        try? fm.removeItem(at:staging)
    }
    private func verify(_ entry: WorkspaceReplacement.Entry) throws {
        if let expected = entry.identity, try identity(entry.url) != expected {
            throw ImageAssets.failure("预览后文件已被替换")
        }
        guard try read(entry.url) == entry.before else { throw ImageAssets.failure("预览后文件已变化") }
    }
    func apply(_ plan: WorkspaceReplacement, verifyForward: (_ final:Bool) throws -> Void = { _ in },
               checkTarget: (URL) throws -> Void) throws -> [String] {
        if plan.entries.isEmpty { return [] }
        return try locked {
            guard !fm.fileExists(atPath:pending.path) else {
                throw ImageAssets.failure("上一批替换仍有待处理文件，请使用“文件操作 → 恢复中断的批量替换…”：" + pending.path)
            }
            if fm.fileExists(atPath:staging.path) { try fm.removeItem(at:staging) }
            try fm.createDirectory(at:staging,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            var files = [File](), outputs = [Data](), outputSize = 0
            do {
                for (i, entry) in plan.entries.enumerated() {
                    try checkTarget(entry.url)
                    do { try verify(entry) }
                    catch { throw ImageAssets.failure(entry.url.path + "：" + error.localizedDescription) }
                    let output = try DocumentStore.saveBytes(entry.after,baseline:entry.before)
                    outputSize += output.count
                    guard output.count <= 2*1024*1024, outputSize <= 20*1024*1024 else { throw ImageAssets.failure("编码后的替换结果超出容量限制：" + entry.url.path) }
                    try entry.before.write(to:backup(staging,i),options:.atomic)
                    files.append(File(path:entry.url.path,before:digest(entry.before),after:digest(output),phase:.planned))
                    outputs.append(output)
                }
                let preflight = Record(version:1,id:UUID(),root:plan.root.path,files:files)
                try persist(preflight,at:staging)
                try fm.moveItem(at:staging,to:pending)
            } catch {
                try? fm.removeItem(at:staging)
                throw error
            }
            var record = try load()
            let store = DocumentStore(recoveryDirectory:recoveryDirectory)
            var completed = [String]()
            do {
                for (i, entry) in plan.entries.enumerated() {
                    try verify(entry)
                    try store.recordVersion(entry.before,for:entry.url)
                    let scratch = try replacementDirectory(for:entry.url)
                    defer { _ = rmdir(scratch.path) }
                    let temp = scratch.appendingPathComponent(tempName(record.id,i))
                    do {
                        try publish(outputs[i],to:entry.url,via:temp,arm:{ owned in
                            var armed = record
                            armed.files[i].phase = .armed
                            armed.files[i].identity = owned
                            armed.files[i].temporaryPath = temp.path
                            try persist(armed,at:pending)
                            record = armed
                        },verifyTarget:{
                            try checkTarget(entry.url)
                            try verify(entry)
                            try verifyForward(false)
                        })
                    } catch {
                        // rename is the last throwing operation in publish. A returned
                        // error means this entry never reached its document path.
                        if record.files[i].phase == .armed {
                            record.files[i].phase = .planned
                            try persist(record,at:pending)
                        }
                        throw error
                    }
                    completed.append(entry.url.path)
                }
                // Keep rollback available until the attachment has passed its final digest check.
                try verifyForward(true)
                try finish()
                return completed
            } catch {
                let failed = completed.count < files.count ? files[completed.count].path : pending.path
                let report = rollback(&record,checkTarget:checkTarget)
                throw ImageAssets.failure("替换中止。已完成 \(completed.count)/\(files.count) 个文件的写入。\n" +
                    completed.joined(separator:"\n") + "\n失败位置：" + failed + "\n" + error.localizedDescription + "\n" + report)
            }
        }
    }
    private func rollback(_ record: inout Record, checkTarget: (URL) throws -> Void) -> String {
        var lines = [String](), unresolved = false
        for i in record.files.indices.reversed() {
            let file = record.files[i], url = URL(fileURLWithPath:file.path)
            if file.phase != .armed {
                lines.append((file.phase == .planned ? "未写入：" : "先前已恢复：") + file.path)
                continue
            }
            do {
                guard let owned = file.identity else { throw ImageAssets.failure("缺少本批写入的文件标识") }
                try removeTemporary(record,i)
                let disk = try read(url), hash = digest(disk)
                if hash == file.before { lines.append("已是原文：" + file.path) }
                else {
                    guard hash == file.after, try identity(url) == owned else { throw ImageAssets.failure("字节或文件标识与本批写入不符，已保留当前文件") }
                    try checkTarget(url)
                    let original = try read(backup(pending,i))
                    guard digest(original) == file.before else { throw ImageAssets.failure("原文备份校验失败") }
                    // The system supplies a temporary directory on the target volume.
                    // Only the final rename changes the document; retries use a new directory.
                    let scratch = try replacementDirectory(for:url)
                    defer { _ = rmdir(scratch.path) }
                    try publish(original,to:url,via:scratch.appendingPathComponent("original"),arm:{ _ in },verifyTarget:{
                        guard try read(url) == disk, try identity(url) == owned else { throw ImageAssets.failure("回滚前文件再次变化") }
                    })
                    lines.append("已回滚：" + file.path)
                }
                record.files[i].phase = .restored
                try persist(record,at:pending)
            } catch {
                unresolved = true
                lines.append("待处理：" + file.path + "\n  " + error.localizedDescription + "\n  原文备份：" + backup(pending,i).path)
            }
        }
        if !unresolved {
            do { try finish(); return (["本批已回滚。"] + lines).joined(separator:"\n") }
            catch { lines.append("恢复记录收尾失败：" + error.localizedDescription) }
        }
        return (["恢复记录已保留：" + pending.path, "核对待处理路径后可重试；若要保留当前文件，可在恢复面板归档原文备份。"] + lines).joined(separator:"\n")
    }
    private func matching(_ id: UUID) throws -> Record {
        let record = try load()
        guard record.id == id else { throw ImageAssets.failure("批次已变化，请重新查看。") }
        return record
    }
    func recover(_ id: UUID, checkTarget: (URL) throws -> Void) throws -> String {
        try locked { var record = try matching(id); return rollback(&record,checkTarget:checkTarget) }
    }
    func retain(_ id: UUID) throws -> (archive: URL, leftovers: [String]) {
        try locked {
            let record = try matching(id)
            let destination = directory.appendingPathComponent("Retained-" + id.uuidString)
            try fm.moveItem(at:pending,to:destination)
            var leftovers = [String]()
            for i in record.files.indices {
                do { try removeTemporary(record,i) }
                catch { leftovers.append((record.files[i].temporaryPath ?? record.files[i].path) + "：" + error.localizedDescription) }
            }
            return (destination,leftovers)
        }
    }
}
