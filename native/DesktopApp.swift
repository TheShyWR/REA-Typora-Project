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
    var tabGroup: Int?
    var selected: Bool?
    var fullScreen: Bool?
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

final class DesktopApp: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    let recent = RecentDocuments()
    var chosenPandoc: URL?
    let recentMenu = NSMenu(title:"最近打开")
    private(set) var editors: [EditorWindow] = []
    private var launchURLs: [URL] = []
    private var remaining: [WindowSession] = []
    private var restoreFullScreen: [EditorWindow] = []
    private weak var restoreFront: EditorWindow?
    private var launched = false
    private var deciding = false
    private var terminating = false
    private var closedFiles: [URL] = []
    private let sessionKey = "desktopWindows.v1"
    private var active: EditorWindow? {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return nil }
        if let selected = window.tabGroup?.selectedWindow,
           let editor = editors.first(where:{ $0.window === selected }) { return editor }
        return editors.first { $0.window === window }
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
            var first = sessions.last(where:{ $0.selected == true }) ?? sessions.last ?? WindowSession()
            first.path = nil; first.position = nil
            first.tabGroup = nil; first.selected = nil; first.fullScreen = nil
            create(session:first,url:launchURLs.removeFirst(),recover:true)
        } else {
            remaining = Array(sessions.dropFirst())
            create(session:sessions[0],recover:true)
        }
        NSApp.activate(ignoringOtherApps:true)
    }

    func finishStartup() {
        var restored = Array(editors.prefix(1))
        for session in remaining {
            if let path = session.path, occupant(URL(fileURLWithPath:path),except:nil) != nil { continue }
            let previous = session.tabGroup.flatMap { id in restored.last { $0.session.tabGroup == id } }
            restored.append(create(session:session,tabAfter:previous))
        }
        remaining.removeAll()
        if let recovered = restored.first(where:{ $0.dirty }) {
            recovered.activate()
        } else {
            for editor in restored where editor.session.selected == true {
                editor.activate()
                if editor.session.fullScreen == true { restoreFullScreen.append(editor) }
            }
            if !restoreFullScreen.isEmpty {
                restoreFront = active
                restoreNextFullScreen()
            }
        }
        for url in launchURLs { open(url) }
        launchURLs.removeAll()
    }

    func restoreNextFullScreen() {
        while !restoreFullScreen.isEmpty {
            let editor = restoreFullScreen.removeFirst()
            guard editors.contains(editor), !editor.window.styleMask.contains(.fullScreen) else { continue }
            editor.activate()
            editor.window.toggleFullScreen(nil)
            return
        }
        if let front = restoreFront, editors.contains(front) { front.activate() }
        restoreFront = nil
    }

    @discardableResult
    func create(session: WindowSession = WindowSession(), url: URL? = nil, recover: Bool = false, tabAfter: EditorWindow? = nil) -> EditorWindow {
        let editor = EditorWindow(owner:self,session:session,recover:recover)
        editor.pending = url ?? session.path.map { URL(fileURLWithPath:$0) }
        editors.append(editor)
        if editors.count == 1 { editor.setupMenu() }
        editor.present(tabAfter:tabAfter)
        return editor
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

    func openImport(from url: URL, text: String) throws {
        guard !deciding else { throw ImageAssets.failure("请先完成当前文件操作，再重新导入。") }
        let editor = EditorWindow(owner:self,session:WindowSession(),recover:false)
        try editor.store.startImport(from:url,text:text)
        editor.dirty = true; editor.recoveredText = text
        editors.append(editor); editor.present()
    }

    func duplicate(_ source: EditorWindow, text: String) throws {
        guard !deciding else { throw ImageAssets.failure("请先完成当前文件操作。") }
        let editor = EditorWindow(owner:self,session:WindowSession(),recover:false)
        try editor.store.startDuplicate(of:source.store,text:text)
        editor.dirty = true; editor.recoveredText = text
        editors.append(editor); editor.present()
    }

    @discardableResult
    func open(_ url: URL, tabAfter: EditorWindow? = nil) -> EditorWindow? {
        if let existing = occupant(url, except:nil) { existing.activate(); return nil }
        return create(url:url,tabAfter:tabAfter)
    }

    func occupant(_ url: URL, except caller: EditorWindow?) -> EditorWindow? {
        editors.first { editor in
            guard editor !== caller, let other = editor.current ?? editor.pending else { return false }
            return DocumentStore.sameFile(url,other)
        }
    }

    func checkTarget(_ url: URL, except caller: EditorWindow) throws {
        if occupant(url,except:caller) != nil { throw ImageAssets.failure("目标文档已在另一个窗口打开。") }
    }

    func checkDirectory(_ folder: URL, except caller: EditorWindow) throws {
        let components = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        for editor in editors where editor !== caller {
            if [editor.store.imageBase,editor.pending,editor.workspace.root].compactMap({$0}).contains(where:{
                $0.resolvingSymlinksInPath().standardizedFileURL.pathComponents.starts(with:components)
            }) { throw ImageAssets.failure("其他窗口正在使用此目录，请先关闭相关文档或工作空间。") }
        }
    }

    func application(_ app: NSApplication, openFiles filenames: [String]) {
        guard !deciding else { app.reply(toOpenOrPrint:.cancel); return }
        let urls = filenames.map { URL(fileURLWithPath:$0) }
        if launched { urls.forEach { open($0) } } else { launchURLs.append(contentsOf:urls) }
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

    @objc func newWindowForTab(_ sender: Any?) {
        guard !deciding, let active else { return }
        create(tabAfter:active)
    }

    func canNavigate(from source: EditorWindow) -> Bool {
        !deciding && source === active && source.ready && !source.starting
    }

    func openQuick(_ url: URL, from source: EditorWindow, heading: String? = nil) throws {
        if let existing = occupant(url,except:nil) {
            existing.activate()
            if let heading {
                guard existing.ready, !existing.starting else { throw ImageAssets.failure("目标文稿正在载入，请稍后重试。") }
                let request: [String:Any] = ["fragment":heading,"token":existing.images.token,
                    "unchanged":!existing.dirty && existing.store.externalState() == "unchanged"]
                existing.web.evaluateJavaScript("window.__nativeAction('locateHeading',\(existing.json(request)))")
            }
            return
        }
        var session = WindowSession()
        if let root = source.workspace.root, url.standardizedFileURL.pathComponents.starts(with:root.pathComponents) {
            session.workspace = root.path; session.expanded = source.session.expanded
        }
        let editor = EditorWindow(owner:self,session:session,recover:false)
        // Decode and establish the exact baseline before presenting a new tab.
        _ = try editor.store.open(url)
        editor.initialHeading = heading
        editors.append(editor)
        editor.present(tabAfter:source)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.representedObject as? String == "fileInfo" { return active?.current != nil }
        return true
    }

    @objc func menuAction(_ item: NSMenuItem) {
        guard !deciding else { return }
        switch item.representedObject as? String {
        case "quit": NSApp.terminate(nil)
        case "about": NSApp.orderFrontStandardAboutPanel(options:[.applicationIcon:NSApp.applicationIconImage as Any])
        case "recoverReplacement": recoverBatch(onLaunch:false)
        case "showInFinder", "fileInfo":
            guard let url = active?.current, FileManager.default.fileExists(atPath:url.path) else {
                active?.show(ImageAssets.failure("当前文档没有可显示的磁盘文件。")); return
            }
            if item.representedObject as? String == "fileInfo" {
                let board = NSPasteboard.withUniqueName()
                defer { board.releaseGlobally() }
                if !board.writeObjects([url as NSURL]) || !NSPerformService("Finder/Show Info",board) {
                    active?.show(ImageAssets.failure("无法打开访达简介，请在访达中显示文件后按 ⌘I。"))
                }
                return
            }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        case "reopenClosed":
            guard let url = closedFiles.popLast() else { active?.show(ImageAssets.failure("本次运行没有可重新打开的文件。")); return }
            guard FileManager.default.fileExists(atPath:url.path) else { active?.show(ImageAssets.failure("原文件已移动或删除：" + url.path)); return }
            open(url,tabAfter:active)
        case "close": NSApp.keyWindow?.performClose(nil)
        case "closeGroup":
            if let active { handleWindows(closing:true,targets:tabs(of:active)) }
        case "closeAll": handleWindows(closing:true)
        case "saveAll": handleWindows(closing:false)
        case "newWindow": create()
        case "openWindow", "openTab":
            let asTabs = item.representedObject as? String == "openTab"
            var previous = asTabs ? active : nil
            guard !asTabs || previous != nil else { return }
            let panel = NSOpenPanel(); panel.allowedContentTypes = ["md","markdown","txt"].compactMap { UTType(filenameExtension:$0) }; panel.allowsMultipleSelection = true
            if panel.runModal() == .OK {
                previous?.activate()
                for url in panel.urls {
                    if let editor = open(url,tabAfter:previous), asTabs { previous = editor }
                }
            }
        default: active?.menuAction(item)
        }
    }
    @objc func openRecentDocument(_ item: NSMenuItem) { if !deciding { active?.openRecentDocument(item) } }
    @objc func clearRecentDocuments() { if !deciding { active?.clearRecentDocuments() } }
    func clearClosed() { closedFiles.removeAll() }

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
        if let url = editor.current, !terminating {
            closedFiles.removeAll { $0 == url }
            closedFiles.append(url)
            if closedFiles.count > 10 { closedFiles.removeFirst() }
        }
        if editors.count == 1 && !terminating { persist([editor.snapshot()]) }
        editors.removeAll { $0 === editor }
    }

    private func persist(_ sessions: [WindowSession]) {
        if let data = try? JSONEncoder().encode(sessions) { UserDefaults.standard.set(data,forKey:sessionKey) }
    }

    @MainActor private func processWindows(_ list: [EditorWindow], closing: Bool) async -> Bool {
        var completed = [String]()
        var showSummary = !closing
        var target = ""
        func stopped(_ reason: String) {
            var message = target + "\n" + reason
            if !completed.isEmpty {
                message += "\n\n已保存，未回滚：\n" + completed.joined(separator:"\n") + "\n如需恢复覆盖前的内容，请从对应文档的“文档历史”载入并核对。"
            }
            message += "\n\n窗口保持打开。未保存的修改仍可继续编辑，冲突时请另存为。"
            batchReport(closing ? "已停止关闭" : "已停止保存",message)
        }
        do {
            for editor in list {
                target = editor.current?.path ?? editor.window.title
                try await editor.freezeForFileOperation()
            }
            for editor in list where editor.dirty {
                target = editor.current?.path ?? editor.store.displayName
                if closing || editor.current == nil { editor.activate() }
                if closing {
                    let alert = NSAlert(); alert.messageText = "关闭前保存修改？"; alert.informativeText = target
                    alert.addButton(withTitle:"保存"); alert.addButton(withTitle:"取消"); alert.addButton(withTitle:"放弃修改")
                    switch alert.runModal() {
                    case .alertFirstButtonReturn: break
                    case .alertThirdButtonReturn: continue
                    default:
                        if !completed.isEmpty { stopped("已取消。") }
                        return false
                    }
                }
                // Record a native commit even if the WebKit acknowledgement fails.
                var status = "已写入，请核对窗口与磁盘内容。"
                defer {
                    if let url = editor.current, !editor.dirty { completed.append(url.path + "  " + status) }
                }
                let response = try await editor.web.callAsyncJavaScript("return await window.__nativeSaveFrozen()",arguments:[:],in:nil,contentWorld:.page)
                guard let result = response as? [String:Any] else { throw ImageAssets.failure("无法确认保存结果，请核对磁盘文件。") }
                if result["cancelled"] as? Bool == true {
                    if !completed.isEmpty { stopped("已取消保存。") }
                    return false
                }
                if let error = result["error"] as? String { throw ImageAssets.failure(error) }
                guard editor.current != nil, !editor.dirty, let saved = result["status"] as? String else {
                    throw ImageAssets.failure("请核对磁盘文件和最新修改。")
                }
                status = saved
                if saved != "已保存" { showSummary = true }
            }
            if closing {
                // Discard only after every window has agreed to close.
                for editor in list where editor.dirty {
                    target = editor.current?.path ?? editor.store.displayName
                    try editor.store.clearRecovery()
                }
            }
            if showSummary {
                batchReport("已保存 \(completed.count) 份文档",completed.isEmpty ? "没有未保存的修改。" : completed.joined(separator:"\n"))
            }
            return true
        } catch { stopped(error.localizedDescription); return false }
    }

    func closeWindow(_ editor: EditorWindow) {
        handleWindows(closing:true,targets:[editor])
    }

    private func handleWindows(closing: Bool, targets: [EditorWindow]? = nil) {
        let list = targets ?? editors
        guard !deciding else { return }
        deciding = true
        Task { @MainActor in
            let confirmed = await processWindows(list,closing:closing)
            deciding = false
            if confirmed && closing {
                if targets == nil {
                    terminating = true
                    // An empty list would trigger migration of legacy workspace defaults.
                    persist([WindowSession()])
                    UserDefaults.standard.removeObject(forKey:"lastDocumentPath")
                }
                list.forEach { $0.window.close() }
            } else { list.forEach { $0.resumeEditing() } }
        }
    }

    func tabs(of editor: EditorWindow) -> [EditorWindow] {
        guard let windows = editor.window.tabbedWindows else { return [editor] }
        return windows.compactMap { window in editors.first { $0.window === window } }
    }

    // Capture visual order and selection before save prompts bring other tabs forward.
    private func layout() -> [(tabs:[EditorWindow], selected:EditorWindow, frame:String, fullScreen:Bool)] {
        let selected = editors.filter { ($0.window.tabGroup?.selectedWindow ?? $0.window) === $0.window }
        let front = active
        return (selected.filter { $0 !== front } + [front].compactMap { $0 }).map { editor in
            let fullScreen = editor.window.styleMask.contains(.fullScreen)
            let frame = fullScreen ? editor.normalFrame ?? editor.window.frame : editor.window.frame
            return (tabs(of:editor),editor,NSStringFromRect(frame),fullScreen)
        }
    }

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        if editors.isEmpty { return .terminateNow }
        guard !deciding else { return .terminateCancel }
        deciding = true
        let groups = layout()
        let front = active
        let list = editors.filter { $0 !== front } + [front].compactMap { $0 }
        Task { @MainActor in
            let confirmed = await processWindows(list,closing:true)
            if confirmed {
                persist(groups.enumerated().flatMap { index, group in
                    group.tabs.map { editor in
                        var saved = editor.snapshot()
                        saved.frame = group.frame
                        saved.tabGroup = index
                        saved.selected = editor === group.selected
                        saved.fullScreen = group.fullScreen
                        return saved
                    }
                })
                terminating = true
            }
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
        saved.tabGroup = nil; saved.selected = nil; saved.fullScreen = nil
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
