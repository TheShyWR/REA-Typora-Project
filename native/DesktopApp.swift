import Cocoa
import CryptoKit
import UniformTypeIdentifiers

struct WindowSession: Codable {
    var path: String?
    var frame: String?
    var workspace: String?
    var expanded: [String] = []
    var position: EditorPosition?
    var digest: String?
}

struct EditorPosition: Codable {
    let source: Bool
    let anchor: Int
    let head: Int
    let scroll: Double

    static func decode(_ value: Any?) -> EditorPosition? {
        guard let fields = value as? [String:Any], let source = fields["source"] as? Bool,
              let anchor = fields["anchor"] as? Int, let head = fields["head"] as? Int,
              let scroll = fields["scroll"] as? Double, anchor >= 0, head >= 0, scroll.isFinite, scroll >= 0 else { return nil }
        return EditorPosition(source:source,anchor:anchor,head:head,scroll:scroll)
    }
}

final class DesktopApp: NSObject, NSApplicationDelegate {
    let recent = RecentDocuments()
    let recentMenu = NSMenu(title:"最近打开")
    private(set) var editors: [EditorWindow] = []
    private var launchURLs: [URL] = []
    private var remaining: [WindowSession] = []
    private var launched = false
    private var deciding = false
    private var terminating = false
    private let sessionKey = "desktopWindows.v1"
    private var active: EditorWindow? {
        editors.first { $0.window == NSApp.mainWindow } ?? editors.last
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        recoverBatch(onLaunch:true)
        launched = true
        if let icon = Bundle.main.url(forResource:"AppIcon",withExtension:"icns") { NSApp.applicationIconImage = NSImage(contentsOf:icon) }
        let defaults = UserDefaults.standard
        var sessions = defaults.data(forKey:sessionKey).flatMap { try? JSONDecoder().decode([WindowSession].self,from:$0) } ?? []
        if sessions.isEmpty {
            sessions = [WindowSession(path:defaults.string(forKey:"lastDocumentPath"),workspace:defaults.string(forKey:"lastWorkspacePath"),expanded:defaults.dictionary(forKey:"workspaceExpansion")?["paths"] as? [String] ?? [])]
        }
        if !launchURLs.isEmpty {
            var first = sessions.last ?? WindowSession()
            first.path = nil; first.position = nil
            create(session:first,url:launchURLs.removeFirst(),recover:true)
        } else {
            remaining = Array(sessions.dropFirst())
            create(session:sessions[0],recover:true)
        }
        NSApp.activate(ignoringOtherApps:true)
    }

    func finishStartup() {
        for session in remaining {
            if let path = session.path, occupant(URL(fileURLWithPath:path),except:nil) != nil { continue }
            create(session:session,recover:false)
        }
        remaining.removeAll()
        for url in launchURLs { open(url) }
        launchURLs.removeAll()
    }

    func create(session: WindowSession = WindowSession(), url: URL? = nil, recover: Bool = false) {
        let editor = EditorWindow(owner:self,session:session,recover:recover)
        editor.pending = url ?? session.path.map { URL(fileURLWithPath:$0) }
        editors.append(editor)
        editor.present()
        if editors.count == 1 { editor.setupMenu() }
    }

    func recover(_ draft: RecoveryDraft, from file: URL) throws {
        if let path = draft.path, occupant(URL(fileURLWithPath:path),except:nil) != nil {
            throw ImageAssets.failure("此路径已在另一窗口打开，已有草稿保留：" + file.path)
        }
        let editor = EditorWindow(owner:self,session:WindowSession(),recover:false)
        try editor.store.restore(draft,from:file)
        editor.dirty = true; editor.recoveredText = draft.text
        editors.append(editor); editor.present()
    }

    func open(_ url: URL) {
        if let existing = occupant(url, except:nil) { existing.window.makeKeyAndOrderFront(nil); return }
        create(url:url)
    }

    func occupant(_ url: URL, except caller: EditorWindow?) -> EditorWindow? {
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL
        let identity = try? canonical.resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier
        return editors.first { editor in
            guard editor !== caller, let other = editor.current ?? editor.pending else { return false }
            let path = other.resolvingSymlinksInPath().standardizedFileURL
            if path == canonical { return true }
            guard let identity, let otherID = try? path.resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier else { return false }
            return identity.isEqual(otherID)
        }
    }

    func checkTarget(_ url: URL, except caller: EditorWindow) throws {
        if occupant(url,except:caller) != nil { throw ImageAssets.failure("目标文档已在另一个窗口打开。") }
    }

    func checkDirectory(_ folder: URL, except caller: EditorWindow) throws {
        let components = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        for editor in editors where editor !== caller {
            if [editor.current,editor.pending,editor.workspace.root].compactMap({$0}).contains(where:{
                $0.resolvingSymlinksInPath().standardizedFileURL.pathComponents.starts(with:components)
            }) { throw ImageAssets.failure("其他窗口正在使用此目录，请先关闭相关文档或工作空间。") }
        }
    }

    func application(_ app: NSApplication, openFiles filenames: [String]) {
        guard !deciding else { app.reply(toOpenOrPrint:.cancel); return }
        let urls = filenames.map { URL(fileURLWithPath:$0) }
        if launched { urls.forEach(open) } else { launchURLs.append(contentsOf:urls) }
        app.reply(toOpenOrPrint:.success)
    }

    private func batchReport(_ title: String, _ message: String) {
        let alert = NSAlert(); alert.messageText = title
        let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:540,height:220)); scroll.hasVerticalScroller = true
        let text = NSTextView(frame:scroll.bounds); text.isEditable = false; text.string = message
        text.isVerticallyResizable = true; text.textContainer?.widthTracksTextView = true
        scroll.documentView = text; alert.accessoryView = scroll
        alert.addButton(withTitle:"关闭"); alert.runModal()
    }
    private func recoverBatch(onLaunch: Bool) {
        let journal = WorkspaceBatchJournal(recoveryDirectory:DocumentStore().recoveryDirectory)
        do {
            guard let record = try journal.inspect() else {
                if !onLaunch { let panel = NSAlert(); panel.messageText = "没有待恢复的批量替换"; panel.runModal() }
                return
            }
            let alert = NSAlert(); alert.messageText = "发现未结束的批量替换"
            let count = record.files.filter { $0.phase == .armed }.count
            alert.informativeText = record.root + "\n本批共 \(record.files.count) 个文件，\(count) 个需核对。恢复时逐个比较磁盘字节，跳过外部改写和正在使用的文件。"
            alert.addButton(withTitle:"稍后"); alert.addButton(withTitle:"核对并回滚"); alert.addButton(withTitle:"保留当前文件…")
            switch alert.runModal() {
            case .alertSecondButtonReturn:
                let report = try journal.recover(record.id) { url in
                    if self.occupant(url,except:nil) != nil { throw ImageAssets.failure("请先关闭占用此文件的窗口，再重试恢复") }
                }
                batchReport("批量恢复结果",report)
            case .alertThirdButtonReturn:
                let confirm = NSAlert(); confirm.messageText = "保留磁盘现状并结束此批恢复？"
                confirm.informativeText = "原文备份与路径清单将归档，仍可手动核对。"
                confirm.addButton(withTitle:"取消"); confirm.addButton(withTitle:"归档原文备份")
                if confirm.runModal() == .alertSecondButtonReturn {
                    let archived = try journal.retain(record.id)
                    batchReport("已保留当前文件","原文备份与恢复记录：" + archived.archive.path + "\njournal.json 的 files 数组依次对应 0.before、1.before 等原字节文件。" + (archived.leftovers.isEmpty ? "" : "\n另请核对临时路径：\n" + archived.leftovers.joined(separator:"\n")))
                }
            default: break
            }
        } catch { batchReport("批量恢复未完成",error.localizedDescription) }
    }

    @objc func menuAction(_ item: NSMenuItem) {
        guard !deciding else { return }
        switch item.representedObject as? String {
        case "recoverReplacement": recoverBatch(onLaunch:false)
        case "newWindow": create()
        case "openWindow":
            let panel = NSOpenPanel(); panel.allowedContentTypes = ["md","markdown","txt"].compactMap { UTType(filenameExtension:$0) }; panel.allowsMultipleSelection = true
            if panel.runModal() == .OK { panel.urls.forEach(open) }
        default: active?.menuAction(item)
        }
    }
    @objc func openRecentDocument(_ item: NSMenuItem) { active?.openRecentDocument(item) }
    @objc func clearRecentDocuments() { active?.clearRecentDocuments() }

    func rememberPosition(_ saved: WindowSession) {
        guard let path = saved.path, let position = saved.position, let digest = saved.digest else { return }
        let key = "desktopPositions.v1"
        var list = UserDefaults.standard.data(forKey:key).flatMap { try? JSONDecoder().decode([WindowSession].self,from:$0) } ?? []
        list.removeAll { $0.path == path }
        list.insert(WindowSession(path:path,position:position,digest:digest),at:0)
        if let data = try? JSONEncoder().encode(Array(list.prefix(100))) { UserDefaults.standard.set(data,forKey:key) }
    }

    func lastPosition(for path: String) -> WindowSession? {
        guard let data = UserDefaults.standard.data(forKey:"desktopPositions.v1") else { return nil }
        return (try? JSONDecoder().decode([WindowSession].self,from:data))?.first { $0.path == path }
    }

    func closed(_ editor: EditorWindow) {
        rememberPosition(editor.snapshot())
        if editors.count == 1 && !terminating { persist([editor]) }
        editors.removeAll { $0 === editor }
    }

    private func persist(_ list: [EditorWindow]) {
        let sessions = list.map { $0.snapshot() }
        if let data = try? JSONEncoder().encode(sessions) { UserDefaults.standard.set(data,forKey:sessionKey) }
    }

    @MainActor private func confirmClosing(_ list: [EditorWindow]) async -> Bool {
        do {
            for editor in list { try await editor.freezeForClose() }
            for editor in list where editor.dirty {
                editor.window.makeKeyAndOrderFront(nil)
                if !editor.mayDiscard() { return false }
            }
            for editor in list { try editor.store.clearRecovery() }
            return true
        } catch { active?.show(error); return false }
    }

    func closeWindow(_ editor: EditorWindow) {
        guard !deciding else { return }
        deciding = true
        Task { @MainActor in
            let confirmed = await confirmClosing([editor])
            deciding = false
            if confirmed { editor.window.close() } else { editor.resumeEditing() }
        }
    }

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        if editors.isEmpty { return .terminateNow }
        guard !deciding else { return .terminateCancel }
        deciding = true
        let list = editors.filter { $0 !== active } + [active].compactMap { $0 }
        Task { @MainActor in
            let confirmed = await confirmClosing(list)
            if confirmed { persist(list); terminating = true }
            else { list.forEach { $0.resumeEditing() } }
            deciding = false; app.reply(toApplicationShouldTerminate:confirmed)
        }
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

extension EditorWindow {
    func snapshot() -> WindowSession {
        var saved = session
        saved.path = current?.path ?? pending?.path
        saved.frame = NSStringFromRect(window.frame)
        saved.workspace = workspace.root?.path
        if !dirty, let bytes = store.baseline, let position {
            saved.position = position; saved.digest = SHA256.hash(data:bytes).description
        } else { saved.position = nil; saved.digest = nil }
        return saved
    }
    func restoredPosition() -> String? {
        guard let current, let saved = (current.path == session.path && session.position != nil ? session : owner.lastPosition(for:current.path)),
              let position = saved.position, let bytes = store.baseline,
              saved.digest == SHA256.hash(data:bytes).description,
              let encoded = try? JSONEncoder().encode(position) else { return nil }
        return String(data:encoded,encoding:.utf8)
    }
}
