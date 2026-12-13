import Foundation
import Darwin

/// A rename commits the name first. The reference journal protects byte changes at the new paths.
struct DocumentRename {
    let original: URL
    let source: URL
    private let bytes: Data
    private let fileID: WorkspaceBatchJournal.Identity
    private let folderID: WorkspaceBatchJournal.Identity

    private static func identity(_ url: URL, type: mode_t) throws -> WorkspaceBatchJournal.Identity {
        var info = stat()
        guard lstat(url.path,&info) == 0, info.st_mode & S_IFMT == type else {
            throw ImageAssets.failure("无法确认原路径或文件类型：" + url.path)
        }
        return .init(info)
    }

    init(_ store: DocumentStore) throws {
        guard let current = store.current, let baseline = store.baseline, store.externalState() == "unchanged" else {
            throw ImageAssets.failure("请先保存文档并处理外部变化，再重命名。")
        }
        original = current; bytes = baseline
        source = current.standardizedFileURL
        fileID = try Self.identity(source,type:S_IFREG)
        folderID = try Self.identity(source.deletingLastPathComponent(),type:S_IFDIR)
    }

    func destination(_ name: String, store: DocumentStore) throws -> URL {
        guard store.current == original, store.baseline == bytes,
              original.resolvingSymlinksInPath().standardizedFileURL.path == source.path,
              try Self.identity(source,type:S_IFREG) == fileID,
              try Self.identity(source.deletingLastPathComponent(),type:S_IFDIR) == folderID else {
            throw ImageAssets.failure("文档或目录已变化，请重新核对后改名。")
        }
        return try store.renameDestination(name).standardizedFileURL
    }

    func commit(_ name: String, store: DocumentStore, repairs: WorkspaceMoveReferences?,
                checkTarget: (URL) throws -> Void) throws -> (url: URL, report: String?) {
        let target = try destination(name,store:store)
        guard target.path != source.path else { return (original,nil) }
        let recovery = store.recoveryDirectory
        if let pending = try WorkspaceBatchJournal(recoveryDirectory:recovery).inspect(),
           pending.files.contains(where:{ $0.path == source.path || $0.path == target.path }) {
            throw ImageAssets.failure("改名前请先处理涉及原路径或新路径的待恢复批次。")
        }
        if let repairs {
            guard repairs.source.path == source.path, repairs.target.path == target.path, !repairs.directory else {
                throw ImageAssets.failure("改名与预览路径不一致，请重新操作。")
            }
            try repairs.validateBeforeMove(recoveryDirectory:recovery,checkTarget:checkTarget)
        }
        try checkTarget(source)
        try checkTarget(target)
        _ = try destination(name,store:store)
        let renamed = try store.rename(name)
        guard let repairs, repairs.count > 0 else { return (renamed,nil) }
        do {
            guard try Self.identity(target,type:S_IFREG) == fileID, store.externalState() == "unchanged" else {
                throw ImageAssets.failure("改名后文稿发生变化，未开始引用更新。")
            }
            _ = try repairs.apply(recoveryDirectory:recovery,checkTarget:checkTarget)
            if let updated = repairs.expectedBytes(at:target) { store.baseline = updated }
            return (renamed,nil)
        } catch {
            let report = "已重命名，文件仍在新位置：\n" + original.path + "\n→ " + renamed.path +
                "\n\n引用更新未完成。\n" + error.localizedDescription +
                "\n\n请先核对“文件操作 → 恢复中断的批量替换…”及文档历史，再核对以下文件。若已全部回滚，可在原路径空闲时仅改回原名。\n" +
                repairs.changedPaths.joined(separator:"\n")
            return (renamed,report)
        }
    }
}
