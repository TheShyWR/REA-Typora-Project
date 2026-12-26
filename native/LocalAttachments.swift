import Foundation
import CryptoKit
import Darwin

// A missing reference is a valid source for relinking, never a file to create or delete.
struct LocalAttachment: Equatable {
    typealias Identity = WorkspaceBatchJournal.Identity
    let url: URL
    let parent: Identity?
    let identity: Identity?
    let digest: SHA256.Digest?
    let modified: Date?
    static let images = ["png","jpg","jpeg","gif","webp"]
    static let extensions = images + ["pdf","csv","zip","docx","xlsx","pptx","mp3","mp4","m4a","mov"]

    init(root: URL, relative: String, read: Bool) throws {
        let parts = relative.components(separatedBy:"/")
        let invalid = ImageAssets.failure("请选择工作空间内的普通附件，不能使用隐藏项、链接、应用包或越界路径：" + relative)
        guard root.path != "/", root.resolvingSymlinksInPath().standardizedFileURL.path == root.path,
              parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") && !$0.contains(":") &&
                  $0.rangeOfCharacter(from:.controlCharacters) == nil && $0 == $0.trimmingCharacters(in:.whitespacesAndNewlines) }),
              Self.extensions.contains((relative as NSString).pathExtension.lowercased()) else { throw invalid }
        var directory = root, info = stat()
        guard lstat(root.path,&info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw invalid }
        var exists = true
        for part in parts.dropLast() {
            directory.appendPathComponent(part,isDirectory:true)
            if !exists { continue }
            if lstat(directory.path,&info) != 0 {
                guard errno == ENOENT else { throw invalid }
                exists = false; continue
            }
            guard info.st_mode & S_IFMT == S_IFDIR else { throw invalid }
            let flags = try directory.resourceValues(forKeys:[.isPackageKey,.isHiddenKey])
            guard flags.isPackage != true, flags.isHidden != true else { throw invalid }
        }
        parent = exists ? Identity(info) : nil
        url = directory.appendingPathComponent(parts.last!,isDirectory:false)
        if !exists || lstat(url.path,&info) != 0 {
            guard !exists || errno == ENOENT else { throw invalid }
            identity = nil; digest = nil; modified = nil; return
        }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              try url.resourceValues(forKeys:[.isHiddenKey]).isHidden != true else { throw invalid }
        modified = try url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
        identity = Identity(info)
        guard read else { digest = nil; return }
        guard info.st_size <= ImageAssets.maxBytes else { throw ImageAssets.failure("单个附件不能超过 20 MiB。") }
        let fd = Darwin.open(url.path,O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw invalid }
        let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? handle.close() }
        guard fstat(fd,&info) == 0, Identity(info) == identity else { throw invalid }
        let bytes = try handle.read(upToCount:ImageAssets.maxBytes + 1) ?? Data()
        guard bytes.count == info.st_size, bytes.count <= ImageAssets.maxBytes else { throw invalid }
        if Self.images.contains(url.pathExtension.lowercased()) { _ = try ImageAssets.inspect(bytes) }
        digest = SHA256.hash(data:bytes)
    }
}

struct AttachmentChange {
    let root: URL, from: String, to: String, move: Bool
    let source: LocalAttachment, target: LocalAttachment

    init(root: URL, from: String, to: String, move: Bool) throws {
        self.root = root; self.from = from; self.to = to; self.move = move
        source = try LocalAttachment(root:root,relative:from,read:true)
        target = try LocalAttachment(root:root,relative:to,read:true)
        guard from != to, source.url.pathExtension.lowercased() == target.url.pathExtension.lowercased(),
              source.identity == nil || source.identity != target.identity else {
            throw ImageAssets.failure("请选择不同路径，并保留原扩展名。")
        }
        if move {
            guard source.identity != nil, target.parent != nil else { throw ImageAssets.failure("原附件或目标目录不存在。若附件已移动，请用重新关联。") }
            guard target.identity == nil else { throw ImageAssets.failure("目标已有同名附件，未覆盖：" + target.url.path) }
        } else if target.identity == nil { throw ImageAssets.failure("重新关联需要已存在的目标附件。") }
    }

    func validateTarget(_ repairs: WorkspaceMoveReferences) throws {
        if move && repairs.targetAlreadyReferenced { throw ImageAssets.failure("目标位置已被其他引用使用，请换一个新路径，以免误关联。") }
    }

    func commit(_ repairs: WorkspaceMoveReferences, recovery: URL, check: (URL)throws->Void) throws {
        try validateTarget(repairs)
        guard repairs.root == root, repairs.source == source.url, repairs.target == target.url, repairs.count > 0 else {
            throw ImageAssets.failure("附件与引用预览不一致。")
        }
        try repairs.validateBeforeMove(recoveryDirectory:recovery,checkTarget:check)
        guard try LocalAttachment(root:root,relative:from,read:true) == source,
              try LocalAttachment(root:root,relative:to,read:true) == target else {
            throw ImageAssets.failure("预览后附件或目录发生变化，请重新核对。")
        }
        if move {
            guard renameatx_np(AT_FDCWD,source.url.path,AT_FDCWD,target.url.path,UInt32(RENAME_EXCL)) == 0 else {
                throw ImageAssets.failure("无法移动附件，请核对重名、权限和磁盘。未覆盖目标。")
            }
        }
        do {
            let current = try LocalAttachment(root:root,relative:to,read:true)
            let expected = move ? source : target
            guard current.parent == target.parent, current.identity == expected.identity, current.digest == expected.digest else {
                throw ImageAssets.failure("目标附件已变化，未更新引用。")
            }
            _ = try repairs.apply(recoveryDirectory:recovery,verifyForward:{ final in
                let live = try LocalAttachment(root:root,relative:to,read:final)
                guard live.parent == current.parent, live.identity == current.identity,
                      live.modified == current.modified, !final || live.digest == current.digest else {
                    throw ImageAssets.failure("写入期间目标附件已变化，请核对：" + target.url.path)
                }
            },checkTarget:check)
        } catch {
            let status = move ? "已移动附件至 " + target.url.path : "附件位置未改变"
            throw ImageAssets.failure(status + "，引用更新未完成。\n" + error.localizedDescription)
        }
    }
}

import Cocoa

extension EditorWindow {
    @MainActor private func checkAttachmentWindows(_ change: AttachmentChange, hold: String) async throws {
        guard change.move else { return }
        let windows = owner.editors.filter { $0 !== self }
        let tokens = windows.map { $0.images.token }
        for (editor, token) in zip(windows,tokens) {
            let title = editor.window.title
            let unavailable = ImageAssets.failure("请先完成其他窗口的输入或文件操作，再移动附件：" + title)
            guard editor.ready, !editor.starting, editor.pending == nil else { throw unavailable }
            guard let base = editor.store.imageBase else { continue }
            let response = try await editor.requestMovePlan("window.__nativeAttachmentSnapshot(base, token, hold)",
                arguments:["base":base.path,"token":token,"hold":hold])
            guard let values = response as? [[String:Any]] else { throw unavailable }
            for value in values {
                let path = try MoveReferencePathCheck(value)
                if path.oldTarget.caseInsensitiveCompare(change.source.url.path) == .orderedSame ||
                    path.oldTarget.caseInsensitiveCompare(change.target.url.path) == .orderedSame {
                    throw ImageAssets.failure("其他窗口引用了原附件或目标路径，请先处理并关闭相关文稿或副本：" + title + "\n" + path.oldTraversal)
                }
            }
        }
        let latest = owner.editors.filter { $0 !== self }
        guard windows.elementsEqual(latest,by:{ $0 === $1 }), tokens == latest.map({ $0.images.token }) else {
            throw ImageAssets.failure("预览期间其他窗口发生变化，请重新操作。")
        }
    }

    @MainActor func manageAttachments(_ plan: [String:Any]) async throws -> [String:String]? {
        guard let root = workspace.root, let doc = current, let baseline = store.baseline,
              doc.pathComponents.starts(with:root.pathComponents), let token = plan["token"] as? String,
              let text = plan["text"] as? String, text.utf8.elementsEqual(store.savedText.utf8),
              let paths = plan["paths"] as? [[String:String]], paths.count <= 10000 else {
            throw ImageAssets.failure("请先保存文稿并打开它所在的工作空间。")
        }
        func validate() throws {
            guard ready, !starting, !dirty, workspace.root == root, current == doc, images.token == token,
                  store.baseline == baseline, store.externalState() == "unchanged" else {
                throw ImageAssets.failure("文稿或工作空间有变化，请先保存并处理外部修改。")
            }
        }
        try validate()
        let prefix = root.path + "/"
        var names = [String](), items = [LocalAttachment](), seen = Set<String>(), skipped = 0
        let list = NSPopUpButton(frame:NSRect(x:0,y:44,width:480,height:28))
        for path in paths {
            guard let absolute = path["oldTarget"], absolute.hasPrefix(prefix) else { skipped += 1; continue }
            let name = String(absolute.dropFirst(prefix.count))
            guard seen.insert(name).inserted else { continue }
            guard let file = try? LocalAttachment(root:root,relative:name,read:false) else { skipped += 1; continue }
            let kind = path["kind"] == "image" ? "图片" : "链接"
            list.addItem(withTitle:(file.identity == nil ? "缺失" : "正常") + " · " + kind + " · " + name)
            names.append(name); items.append(file)
        }
        let warnings = (plan["warnings"] as? [String] ?? []).joined(separator:"\n")
        guard !names.isEmpty else { throw ImageAssets.failure("当前文稿没有可管理的工作空间相对附件。请手动核对其他链接。" + warnings) }
        let panel = NSAlert(); panel.messageText = "管理本地附件"
        panel.informativeText = "从当前文稿选择附件，输入相对工作空间「" + root.lastPathComponent + "」的目标路径，保留扩展名。\n移动或改名使用新路径。重新关联指向已有文件，保留原件。两者均会预览整个工作空间的引用。\n未列入 \(skipped) 个其他或受限目标。\n" + warnings
        let input = NSTextField(frame:NSRect(x:0,y:0,width:480,height:26))
        input.placeholderString = "目标路径，例如 images/photo.png"
        let view = NSView(frame:NSRect(x:0,y:0,width:480,height:76))
        view.addSubview(list); view.addSubview(input); panel.accessoryView = view
        panel.addButton(withTitle:"预览移动或改名…"); panel.addButton(withTitle:"取消"); panel.addButton(withTitle:"预览重新关联…")
        panel.window.initialFirstResponder = input
        let choice = panel.runModal()
        guard choice == .alertFirstButtonReturn || choice == .alertThirdButtonReturn else { return nil }
        try validate()
        let move = choice == .alertFirstButtonReturn, index = list.indexOfSelectedItem
        let change = try AttachmentChange(root:root,from:names[index],to:input.stringValue,move:move)
        guard items[index].identity == change.source.identity, items[index].modified == change.source.modified, items[index].parent == change.source.parent else { throw ImageAssets.failure("附件清单已变化，请重新打开。") }
        let source = change.source.url, target = change.target.url
        let repairs = try await prepareWorkspaceMoveReferences(root:root,source:source,target:target,directory:false,attachment:true)
        try await checkAttachmentWindows(change,hold:"")
        try validate()
        guard let updated = repairs.expectedBytes(at:doc) else { throw ImageAssets.failure("未找到当前文稿的有效引用，请重新核对。") }
        try change.validateTarget(repairs)
        let confirm = NSAlert()
        confirm.messageText = move ? "移动附件并更新引用？" : "重新关联附件？"
        confirm.informativeText = source.path + "\n→ " + target.path +
            "\n将更新 \(repairs.changedPaths.count) 份文稿中的 \(repairs.count) 处引用。当前稿会重新载入，改写前的原文可从文档历史恢复。\n" +
            (move ? "原路径将失效。引用更新失败时附件仍在新位置。请核对工作空间外及未识别的引用。" : "仅修改引用，不移动或删除附件。请确认目标内容正确。")
        let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:520,height:160))
        scroll.hasVerticalScroller = true
        let preview = NSTextView(frame:scroll.bounds)
        preview.isEditable = false; preview.textContainer?.widthTracksTextView = true
        preview.string = (repairs.preview + repairs.warnings).joined(separator:"\n")
        scroll.documentView = preview; confirm.accessoryView = scroll
        confirm.addButton(withTitle:"取消"); confirm.addButton(withTitle:move ? "移动并更新" : "重新关联")
        guard confirm.runModal() == .alertSecondButtonReturn else { return nil }
        let hold = UUID().uuidString
        let others = owner.editors.filter { $0 !== self && move }
        defer {
            for editor in others {
                editor.web?.evaluateJavaScript("window.__nativeReleaseAttachment?.(\(json(hold)))")
            }
        }
        try await checkAttachmentWindows(change,hold:hold)
        try validate()
        do {
            try change.commit(repairs,recovery:store.recoveryDirectory) { try self.owner.checkTarget($0,except:self) }
        } catch {
            showMoveReport("附件操作未完成",error.localizedDescription + "\n\n请先核对实际位置和待恢复批次，再按文档历史核对引用。若原附件已移动，可用重新关联修复失效引用。\n" +
                source.path + "\n→ " + target.path + "\n" + repairs.changedPaths.joined(separator:"\n"))
            return nil
        }
        store.baseline = updated
        images.setDocument(doc); updateWatches(force:true)
        var result = payload(store.savedText)
        result["operationStatus"] = (move ? "附件已移动" : "已重新关联") + "，已更新 \(repairs.changedPaths.count) 份文稿中的 \(repairs.count) 处引用"
        return result
    }
}
