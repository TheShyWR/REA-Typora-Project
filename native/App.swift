import Cocoa
import UniformTypeIdentifiers
import WebKit

final class EditorWebView: WKWebView {
    var quickOpen: QuickOpen?
    var referenceUndo: UndoManager?
    // Keep edits to the picker input out of the source textarea's undo history.
    override var undoManager: UndoManager? { quickOpen?.undoManager ?? referenceUndo ?? super.undoManager }
}

final class EditorWindow: NSObject, WKScriptMessageHandler, NSWindowDelegate, WKNavigationDelegate, WKURLSchemeHandler {
    unowned let owner: DesktopApp
    var session: WindowSession
    let shouldRecover: Bool
    var position: EditorPosition?
    init(owner: DesktopApp, session: WindowSession, recover: Bool) {
        self.owner = owner; self.session = session; self.shouldRecover = recover
    }
    var window: NSWindow!
    var normalFrame: NSRect?
    var web: EditorWebView!
    let store = DocumentStore()
    let images = ImageAssets()
    var current: URL? { store.current }
    private var printRequest: Int?
    var dirty = false
    var ready = false
    var starting = true
    var recoveredText: String?
    var pending: URL?
    var initialHeading: String?
    let workspace = Workspace()
    var quickOpen: QuickOpen? {
        get { web?.quickOpen }
        set { web?.quickOpen = newValue }
    }
    let watcher = FileWatcher()
    let preferences = WritingPreferences()
    var recent: RecentDocuments { owner.recent }
    var recentMenu: NSMenu { owner.recentMenu }
    var recentWarning: String?
    let bridge = """
    (() => {
      let id = 0; const pending = new Map();
      window.__nativeReply = (id, value, error) => { const p = pending.get(id); if (!p) return; pending.delete(id); error ? p.reject(new Error(error)) : p.resolve(value); };
      const invoke = (method, ...args) => new Promise((resolve, reject) => { const key = ++id; pending.set(key, {resolve, reject}); window.webkit.messageHandlers.desktop.postMessage({id:key,method,args}); });
      const relocate = async (method, ...args) => {
        const active = document.activeElement;
        const inert = document.body.inert;
        document.body.inert = true;
        try { return await invoke(method,...args); }
        finally {
          document.body.inert = inert;
          if (!inert && active?.isConnected) active.focus({preventScroll:true});
        }
      };
      window.desktop = {
        manageAttachments: plan => relocate('manageAttachments',plan),
        moveDocument: plan => relocate('moveDocument',plan), trashDocument: () => invoke('trashDocument'),
        moveFolder: () => relocate('moveFolder'), renameFolder: () => relocate('renameFolder'), trashFolder: () => invoke('trashFolder'),
        imageSize: width => invoke('imageSize',width),
        attachmentFolder: () => invoke('attachmentFolder'), documentHistory: () => invoke('documentHistory'),
        replaceWorkspace: (query,replacement,matchCase,wholeWord,regex) => invoke('replaceWorkspace',query,replacement,matchCase,!!wholeWord,!!regex),
        new: () => invoke('new'), open: file => invoke('open', file || null), openRecent: path => invoke('openRecent',path),
        importDocument: () => invoke('importDocument'),
        duplicate: text => invoke('duplicate',text),
        save: (text, saveAs, images) => invoke('save',text,!!saveAs,images || {sources:[],issue:''}), folder: () => invoke('folder'),
        saveWorkspaceExpansion: (root, paths) => invoke('saveWorkspaceExpansion',root,paths),
        restoreWorkspace: () => invoke('restoreWorkspace'), closeWorkspace: () => invoke('closeWorkspace'),
        listFolder: path => invoke('listFolder', path),
        createDocument: () => invoke('createDocument'), createFolder: () => invoke('createFolder'),
        searchWorkspace: (query, matchCase, wholeWord, regex) => invoke('searchWorkspace',query,matchCase,!!wholeWord,!!regex), openSearch: (path,row) => invoke('openSearch',path,row),
        quickStart: () => invoke('quickStart'), quickFiles: () => invoke('quickFiles'),
        linkStart: () => invoke('linkStart'), linkHeadings: id => invoke('linkHeadings',id),
        openLink: (path,fragment,token) => invoke('openLink',path,fragment,token),
        referenceEditing: active => invoke('referenceEditing',active),
        quickSelect: id => invoke('quickSelect',id), quickCancel: () => invoke('quickCancel'),
        fontFamilies: () => invoke('fontFamilies'), exportImage: (src, token) => invoke('exportImage',src,token),
        png: bounds => invoke('png',bounds), exportFile: (format, html) => invoke('exportFile',format,html), preferences: () => invoke('preferences'), savePreferences: patch => invoke('savePreferences',patch),
        importTheme: () => invoke('importTheme'), exportTheme: css => invoke('exportTheme',css),
        goToLine: count => invoke('goToLine',count), fileState: () => invoke('fileState'), reload: path => invoke('reload', path),
        rename: (path, token, text) => relocate('rename',path,token,text),
        onFilesChanged: callback => window.__nativeFilesChanged = callback,
        viewPosition: (path, token, position) => invoke('viewPosition',path,token,position),
        dirty: (value, text, token) => invoke('dirty',value,text,token || null), pdfPaper: () => invoke('pdfPaper'), pdf: plan => invoke('pdf',plan), print: () => invoke('print'),
        copyMarkdown: text => invoke('copyMarkdown',text), plainText: () => invoke('plainText'),
        pickImage: () => invoke('pickImage'), importImages: (images, token) => invoke('importImages', images, token),
        ready: () => invoke('ready'), onAction: callback => window.__nativeAction = callback,
        onDocument: callback => window.__nativeDocument = callback
      };
    })();
    """
    func present(tabAfter: EditorWindow? = nil) {
        images.attachmentFolder = UserDefaults.standard.string(forKey:"attachmentFolder")
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(self,forURLScheme:"rea-image")
        config.userContentController.add(self, name: "desktop")
        config.userContentController.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = EditorWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 820), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = pending?.lastPathComponent ?? store.displayName
        window.minSize = NSSize(width: 720, height: 500)
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.tabbingIdentifier = "REAEditor"
        // Standalone windows and restored groups must not auto-merge on first show.
        if tabAfter == nil { window.tabbingMode = .disallowed }
        window.contentView = web; window.delegate = self; window.center()
        if let tabAfter, let group = tabAfter.window.tabGroup,
           let index = group.windows.firstIndex(of:tabAfter.window) {
            normalFrame = tabAfter.normalFrame
            group.insertWindow(window,at:index+1)
        } else if let frame = session.frame {
            let rect = NSRectFromString(frame)
            if rect.width >= 720, rect.height >= 500, let screen = NSScreen.screens.first(where:{ $0.visibleFrame.intersects(rect) }) {
                window.setFrame(window.constrainFrameRect(rect,to:screen),display:false)
            }
        } else if let prior = owner.editors.dropLast().last?.window {
            window.setFrameTopLeftPoint(NSPoint(x:prior.frame.minX+24,y:prior.frame.maxY-24))
        }
        let root = Bundle.main.resourceURL!.appendingPathComponent("web")
        web.loadFileURL(root.appendingPathComponent("index.html"), allowingReadAccessTo: root)
        watcher.onChange = { [weak self] in
            guard let self, self.ready else { return }
            self.updateWatches(force:true)
            self.web.evaluateJavaScript("window.__nativeFilesChanged?.(\(self.json(["root":self.workspace.root?.path ?? "", "path":self.current?.path ?? ""])))")
        }
        activate()
        window.tabbingMode = .automatic
        NSApp.activate(ignoringOtherApps: true)
    }
    func activate() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        if let group = window.tabGroup, group.selectedWindow !== window { group.selectedWindow = window }
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillEnterFullScreen(_ notification: Notification) {
        for editor in owner.tabs(of:self) { editor.normalFrame = window.frame }
    }
    func windowDidEnterFullScreen(_ notification: Notification) {
        owner.restoreNextFullScreen()
    }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        owner.restoreNextFullScreen()
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allowed = Bundle.main.resourceURL!.appendingPathComponent("web").standardizedFileURL.path + "/"
        guard action.navigationType != .linkActivated, let url = action.request.url, url.isFileURL, url.standardizedFileURL.path.hasPrefix(allowed) else { decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        do {
            guard let url = urlSchemeTask.request.url,
                  let token = url.host,
                  let source = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where: { $0.name == "src" })?.value else { throw ImageAssets.failure("无效图片请求") }
            let (data,mime) = try images.read(source,token:token)
            urlSchemeTask.didReceive(URLResponse(url:url,mimeType:mime,expectedContentLength:data.count,textEncodingName:nil))
            urlSchemeTask.didReceive(data); urlSchemeTask.didFinish()
        } catch { urlSchemeTask.didFailWithError(error) }
    }
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
    func setupMenu() {
        let menu = NSMenu()
        func section(_ name: String, _ entries: [(String,String,String)]) {
            let top = NSMenuItem(); let sub = NSMenu(title: name); top.submenu = sub; menu.addItem(top)
            for (title, action, key) in entries {
                let item = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: key)
                item.representedObject = action; item.target = owner; sub.addItem(item)
            }
        }
        section("REA Markdown", [("关于 REA Markdown","about",""),("写作设置…","preferences",","),("退出 REA Markdown","quit","q")])
        section("扩展", [("插入引用链接","extensionReferenceLink",""),("链接与脚注…","extensionReferences",""),("插入脚注","extensionFootnote",""),("插入正文目录","extensionTOC",""),("插入行内公式","extensionMath",""),("插入公式块","extensionMathBlock",""),("插入 Mermaid 图表","extensionDiagram",""),("表格：在后面插入行","formatTableRow",""),("表格：在后面插入列","formatTableColumn",""),("表格：删除当前行","formatTableDeleteRow",""),("表格：删除当前列","formatTableDeleteColumn",""),("表格：左对齐","formatTableLeft",""),("表格：居中","formatTableCenter",""),("表格：右对齐","formatTableRight","")])
        section("表格", [
            ("插入表格…","formatTableInsert",""),("上方插入行","formatTableRowBefore",""),("下方插入行","formatTableRow",""),
            ("左侧插入列","formatTableColumnBefore",""),("右侧插入列","formatTableColumn",""),
            ("上移当前行","formatTableUp",""),("下移当前行","formatTableDown",""),
            ("左移当前列","formatTableMoveLeft",""),("右移当前列","formatTableMoveRight",""),
            ("删除行","formatTableDeleteRow",""),("删除列","formatTableDeleteColumn",""),
            ("选择当前行","formatTableSelectRow",""),("选择当前列","formatTableSelectColumn",""),("选择全部单元格","formatTableSelectAll",""),
            ("选中列左对齐","formatTableLeft",""),("选中列居中","formatTableCenter",""),("选中列右对齐","formatTableRight",""),
            ("复制单元格为 TSV","formatTableTSV",""),("粘贴矩形数据","formatTablePaste",""),("清空选中单元格","formatTableClear",""),
            ("格式化表格源码","formatTableSource",""),
            ("复制表格 Markdown","formatTableCopy",""),("删除表格","formatTableDelete","")
        ])
        section("代码工具", [
            ("编辑代码块…","formatCodeEdit",""),("复制代码块内容","formatCodeCopy",""),("复制含围栏的代码块","formatCodeFenceCopy",""),
            ("选中行增加缩进","formatCodeIndent",""),("选中行减少缩进","formatCodeOutdent",""),
            ("整块增加缩进","formatCodeIndentAll",""),("整块减少缩进","formatCodeOutdentAll","")
        ])
        section("文件操作", [("恢复中断的批量替换…","recoverReplacement",""),("移动当前文档…","moveDocument",""),("当前文档移到废纸篓…","trashDocument",""),("移动工作空间子目录…","moveFolder",""),("重命名工作空间子目录…","renameFolder",""),("子目录移到废纸篓…","trashFolder",""),("管理本地附件…","manageAttachments",""),("附件目录设置…","attachmentFolder",""),("选中图片的显示宽度…","imageSize",""),("文档历史…","documentHistory","")])
        section("文件", [
            ("新建","new","n"),("新建窗口","newWindow","N"),("在新标签页打开…","openTab",""),("在新窗口打开…","openWindow","o"),("打开…","open","o"),
            ("快速打开…","quickOpen","O"),("显示简介…","fileInfo",""),
            ("在访达中显示","showInFinder",""),("关闭","close","w"),("全部关闭","closeAll","w"),
            ("保存","save","s"),("另存为…","saveAs","S"),("复制","duplicate",""),("保存全部打开的文件…","saveAll","s"),
            ("重新载入","reload",""),("文档历史…","documentHistory",""),("重命名当前文件…","rename",""),("移动当前文档…","moveDocument",""),
            ("打开文件夹…","folder",""),("关闭工作空间","closeWorkspace",""),("在工作空间新建文档…","createDocument",""),
            ("在工作空间新建文件夹…","createFolder",""),("刷新目录","refreshFolder",""),("定位当前文件","revealFile",""),
            ("插入图片…","image",""),("插入 YAML 元数据","frontMatter",""),("导入…","importDocument",""),
            ("导出 HTML…","html",""),("导出 HTML（无样式）…","htmlPlain",""),("导出 PNG…","png",""),
            ("导出 OpenDocument…","odt",""),("导出 RTF…","rtf",""),("导出 EPUB…","epub",""),
            ("导出 Word…","docx",""),("导出 PDF…","pdf",""),("打印…","print","p")
        ])
        let recentItem = NSMenuItem(title:"最近打开",action:nil,keyEquivalent:""); recentItem.submenu = recentMenu
        if let file = menu.items.first(where:{ $0.submenu?.title == "文件" })?.submenu {
            file.insertItem(withTitle:"新建标签页",action:#selector(DesktopApp.newWindowForTab(_:)),keyEquivalent:"t",at:1).target = owner
            file.insertItem(recentItem,at:3)
        }
        refreshRecentMenu()
        let edit = NSMenuItem(); let editMenu = NSMenu(title:"编辑"); edit.submenu = editMenu; menu.addItem(edit)
        for (title, selector, key) in [("撤销","undo:","z"),("重做","redo:","Z"),("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {
            editMenu.addItem(withTitle:title, action:Selector(selector), keyEquivalent:key)
        }
        section("视图",[("源码模式","source","/"),("跳转到行…","goToLine","l"),("查找","find","f"),("查找下一个","findNext","g"),("查找上一个","findPrevious","G"),("查找与替换","replace",""),("搜索工作空间…","workspaceSearch","F"),("专注模式","focus",""),("打字机模式","typewriter",""),("切换主题","theme",""),("放大","zoomIn","+"),("缩小","zoomOut","-"),("实际大小","zoomReset",""),("聚焦正文","focusEditor","j"),("聚焦文档导航","focusNavigation","k")])
        section("主题", [
            ("素纸","palette-sage",""),("麦田","palette-wheat",""),("海盐","palette-mist",""),
            ("松夜","palette-pine",""),("夜航","palette-ocean",""),("墨灰","palette-graphite",""),
            ("跟随系统","themeSystem",""),("导入主题…","importTheme",""),("导出当前主题…","exportTheme",""),
            ("写作设置…","preferences","")
        ])
        for item in menu.items.compactMap({$0.submenu}).flatMap({$0.items}) where ["focusEditor","focusNavigation","saveAll","closeAll","openWindow"].contains(item.representedObject as? String ?? "") {
            item.keyEquivalentModifierMask = [.command,.option]
        }
        for (title, action, key) in [("复制为纯文本","copyPlain",""),("复制为 Markdown","copyMarkdown",""),("粘贴为纯文本","pastePlain","V")] {
            let item = NSMenuItem(title:title,action:#selector(menuAction(_:)),keyEquivalent:key)
            item.representedObject = action; item.target = owner; editMenu.addItem(item)
        }
        section("格式", [
            ("超链接…","editLink","k"),("打开链接","openLink",""),("复制链接地址","copyLink",""),
            ("正文","formatParagraph","0"),
            ("一级标题","formatHeading1","1"),("二级标题","formatHeading2","2"),("三级标题","formatHeading3","3"),
            ("四级标题","formatHeading4","4"),("五级标题","formatHeading5","5"),("六级标题","formatHeading6","6"),
            ("加粗","formatBold","b"),("斜体","formatItalic","i"),("删除线","formatStrike","x"),("行内代码","formatInlineCode","e"),
            ("下划线","formatUnderline","u"),("高亮","formatHighlight",""),("上标","formatSuperscript",""),("下标","formatSubscript",""),
            ("清除行内样式","formatClear",""),("编辑行内标记…","formatEditMarkers",""),
            ("无序列表","formatBulletList","8"),("有序列表","formatOrderedList","7"),("任务列表","formatTaskList",""),
            ("引用","formatQuote",""),("代码块","formatCodeBlock",""),
            ("增加缩进","formatIndent","]"),("减少缩进","formatOutdent","[")
        ])
        if let formatMenu = menu.items.first(where:{ $0.submenu?.title == "格式" })?.submenu {
            for item in formatMenu.items where ["formatStrike","formatBulletList","formatOrderedList"].contains(item.representedObject as? String ?? "") {
                item.keyEquivalentModifierMask = [.command,.option]
            }
        }
        if let view = menu.items.first(where:{ $0.submenu?.title == "视图" })?.submenu {
            view.addItem(.separator())
            view.addItem(withTitle:"显示标签页栏",action:#selector(NSWindow.toggleTabBar(_:)),keyEquivalent:"")
            view.addItem(withTitle:"显示所有标签页",action:#selector(NSWindow.toggleTabOverview(_:)),keyEquivalent:"")
            view.addItem(withTitle:"进入全屏幕",action:#selector(NSWindow.toggleFullScreen(_:)),keyEquivalent:"f").keyEquivalentModifierMask = [.command,.control]
        }
        let windows = NSMenu(title:"窗口")
        let top = NSMenuItem(); top.submenu = windows; menu.addItem(top)
        let closeGroup = windows.addItem(withTitle:"关闭窗口",action:#selector(menuAction(_:)),keyEquivalent:"W")
        closeGroup.target = owner; closeGroup.representedObject = "closeGroup"
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"缩放",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        windows.addItem(.separator())
        windows.addItem(withTitle:"显示上一个标签页",action:#selector(NSWindow.selectPreviousTab(_:)),keyEquivalent:"[").keyEquivalentModifierMask = [.command,.shift]
        windows.addItem(withTitle:"显示下一个标签页",action:#selector(NSWindow.selectNextTab(_:)),keyEquivalent:"]").keyEquivalentModifierMask = [.command,.shift]
        windows.addItem(withTitle:"将标签页移到新窗口",action:#selector(NSWindow.moveTabToNewWindow(_:)),keyEquivalent:"")
        windows.addItem(withTitle:"合并所有窗口",action:#selector(NSWindow.mergeAllWindows(_:)),keyEquivalent:"")
        windows.addItem(.separator())
        windows.addItem(withTitle:"全部移到前面",action:#selector(NSApplication.arrangeInFront(_:)),keyEquivalent:"")
        NSApp.mainMenu = menu; NSApp.windowsMenu = windows
    }
    func refreshRecentMenu() {
        recentMenu.removeAllItems()
        let reopen = NSMenuItem(title:"重新打开关闭的文件",action:#selector(menuAction(_:)),keyEquivalent:"T")
        reopen.target = owner; reopen.representedObject = "reopenClosed"
        recentMenu.addItem(reopen); recentMenu.addItem(.separator())
        for url in recent.urls {
            let item = NSMenuItem(title:url.lastPathComponent + " — " + url.deletingLastPathComponent().lastPathComponent,action:#selector(openRecentDocument(_:)),keyEquivalent:"")
            item.target = owner; item.representedObject = url.path; item.toolTip = url.path; recentMenu.addItem(item)
        }
        if recent.urls.isEmpty {
            let empty = NSMenuItem(title:"暂无最近文档",action:nil,keyEquivalent:""); empty.isEnabled = false; recentMenu.addItem(empty)
        } else {
            recentMenu.addItem(.separator())
            let clear = NSMenuItem(title:"清空最近记录",action:#selector(clearRecentDocuments),keyEquivalent:"")
            clear.target = owner; recentMenu.addItem(clear)
        }
    }
    func remember(_ url: URL, replacing old: URL? = nil) {
        UserDefaults.standard.set(url.path,forKey:"lastDocumentPath")
        do { try recent.record(url,replacing:old); recentWarning = nil; refreshRecentMenu() }
        catch { recentWarning = "文档操作已完成，但最近记录保存失败：" + error.localizedDescription }
    }
    @objc func openRecentDocument(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        web.evaluateJavaScript("window.__nativeAction?.('openRecent',\(json(path)))")
    }
    @objc func clearRecentDocuments() {
        do { try recent.clear(); owner.clearClosed(); recentWarning = nil; refreshRecentMenu() }
        catch { show(error) }
    }
    @objc func menuAction(_ sender: NSMenuItem) {
        let action = sender.representedObject as! String
        web.evaluateJavaScript("window.__nativeAction?.(\(json(action)))")
    }
    func json(_ value: Any) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed,.sortedKeys]), encoding: .utf8)!
    }
    func reply(_ id: Int, _ value: Any = NSNull(), error: String? = nil) {
        web?.evaluateJavaScript("window.__nativeReply(\(id),\(json(value)),\(json(error as Any? ?? NSNull())))")
    }
    func mayDiscard() -> Bool {
        if !dirty { return true }
        let alert = NSAlert(); alert.messageText = "当前文档尚未保存"; alert.informativeText = (current?.path ?? window.title) + "\n取消后可先保存；放弃修改将丢失未保存内容。"
        alert.addButton(withTitle:"取消"); alert.addButton(withTitle:"放弃修改")
        return alert.runModal() == .alertSecondButtonReturn
    }
    func updateWatches(force: Bool = false) {
        var paths = workspace.observedDirectories
        if let root = workspace.root { paths.insert(root.deletingLastPathComponent()) }
        if let current { paths.insert(current); paths.insert(current.deletingLastPathComponent()) }
        watcher.watch(paths,force:force)
    }
    func windowDidBecomeKey(_ notification: Notification) {
        images.attachmentFolder = UserDefaults.standard.string(forKey:"attachmentFolder")
        guard ready else { return }
        updateWatches(force:true)
        web.evaluateJavaScript("window.__nativeFilesChanged?.(\(json(["root":workspace.root?.path ?? "", "path":current?.path ?? ""])))")
    }
    func payload(_ text: String) -> [String: String] {
        var result = ["name":store.displayName, "text":text, "savedText":store.savedText, "imageToken":images.token]
        if let origin = store.duplicate { result["duplicate"] = origin.importedFrom == nil ? "true" : "import" }
        if let current { result["path"] = current.path }
        if let recentWarning { result["recentWarning"] = recentWarning }
        return result
    }
    func document(_ url: URL) throws -> [String: String] {
        try owner.checkTarget(url,except:self)
        if current != nil { owner.rememberPosition(snapshot()) }
        return try opened(url,text:store.open(url))
    }
    private func opened(_ url: URL, text: String) -> [String:String] {
        position = nil
        images.setDocument(url); updateWatches(); remember(url)
        dirty = false; window.isDocumentEdited = false; window.title = url.lastPathComponent
        var result = payload(text)
        if let saved = restoredPosition() { result["viewPosition"] = saved }
        session.position = nil; session.digest = nil
        return result
    }
    func restoreDrafts() {
        do {
            let drafts = try store.recoverable()
            if !store.damagedDrafts.isEmpty {
                let alert = NSAlert(); alert.messageText = "部分恢复草稿无法读取"
                alert.informativeText = "这些文件已保留，可手动检查：\n" + store.damagedDrafts.map(\.path).joined(separator:"\n")
                alert.runModal()
            }
            for (url, draft) in drafts {
                let alert = NSAlert(); alert.messageText = draft.duplicate == nil ? "发现未保存的恢复草稿" : "发现未保存的文档副本"
                alert.informativeText = (draft.path ?? draft.duplicate?.importedFrom ?? draft.duplicate?.path.map { $0 + " 的副本" } ?? "未命名文档") + "\n恢复后不会改写原文件。保留将留待下次启动处理。"
                alert.addButton(withTitle:"恢复"); alert.addButton(withTitle:"保留，下次处理"); alert.addButton(withTitle:"丢弃草稿")
                let choice = alert.runModal()
                if choice == .alertFirstButtonReturn {
                    if dirty {
                        do { try owner.recover(draft,from:url) } catch { show(error) }
                        continue
                    }
                    try store.restore(draft, from:url)
                    images.setDocument(store.imageBase); updateWatches()
                    dirty = true; window.isDocumentEdited = true; window.title = store.displayName
                    web.evaluateJavaScript("window.__nativeDocument(\(json(payload(draft.text))))")
                } else if choice == .alertThirdButtonReturn { try FileManager.default.removeItem(at:url) }
            }
        } catch { show(error) }
    }
    @MainActor func freezeForFileOperation() async throws {
        guard ready && !starting else { throw ImageAssets.failure("请等待文档加载完成。") }
        let result = try await web.evaluateJavaScript("window.__nativeCloseState()")
        guard let snapshot = result as? [String:Any], let edited = snapshot["dirty"] as? Bool,
              snapshot["path"] as? String == (current?.path ?? "") else { throw ImageAssets.failure("请先完成当前输入或文件操作。") }
        if let value = EditorPosition.decode(snapshot["position"]) { position = value }
        if edited {
            guard let text = snapshot["text"] as? String else { throw ImageAssets.failure("无法获取未保存的内容。") }
            try store.checkpoint(text)
        }
        dirty = edited; window.isDocumentEdited = edited
    }
    func resumeEditing() { web?.evaluateJavaScript("window.__nativeResumeEditing?.()") }
    @objc private func printFinished(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        guard let id = printRequest else { return }
        printRequest = nil; reply(id,success)
    }
    func show(_ error: Error) { let alert = NSAlert(error:error); alert.runModal() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { owner.closeWindow(self); return false }
    func windowWillClose(_ notification: Notification) {
        quickOpen?.cancel(); quickOpen = nil
        web.configuration.userContentController.removeScriptMessageHandler(forName:"desktop")
        watcher.onChange = nil; watcher.watch([])
        web.navigationDelegate = nil; window.contentView = nil
        owner.closed(self); ready = false; web = nil
    }
    @MainActor private func moveCurrentDocument(sources: [String]) async throws -> [String:String]? {
        guard let original = current, !dirty, let baseline = store.baseline, store.externalState() == "unchanged" else {
            throw ImageAssets.failure("请先保存文档并处理外部修改，再移动。")
        }
        let token = images.token, root = workspace.root
        let info = try URL(fileURLWithPath:original.path).resourceValues(forKeys:[.isSymbolicLinkKey,.fileResourceIdentifierKey])
        guard info.isSymbolicLink != true, let identity = info.fileResourceIdentifier else { throw ImageAssets.failure("无法核对原文档标识。") }
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.message = "选择目标目录。将修复可识别的相对引用，并复制原目录内的相对图片。"; panel.prompt = "移动到此处"
        guard panel.runModal() == .OK, let directory = panel.url else { return nil }
        let from = original.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent(original.lastPathComponent)
        let target = directory.resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent(original.lastPathComponent)
        let parent = target.deletingLastPathComponent()
        guard let parentID = try URL(fileURLWithPath:parent.path).resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier else {
            throw ImageAssets.failure("无法核对目标目录标识。")
        }
        func revalidate() throws {
            let parentInfo = try URL(fileURLWithPath:parent.path).resourceValues(forKeys:[.isDirectoryKey,.fileResourceIdentifierKey])
            let disk = try URL(fileURLWithPath:original.path).resourceValues(forKeys:[.isSymbolicLinkKey,.fileResourceIdentifierKey])
            guard ready, !starting, !dirty, current == original, images.token == token, workspace.root == root,
                  store.baseline == baseline, store.externalState() == "unchanged", disk.isSymbolicLink != true,
                  parentInfo.isDirectory == true, let liveParentID = parentInfo.fileResourceIdentifier, parentID.isEqual(liveParentID),
                  let diskID = disk.fileResourceIdentifier, identity.isEqual(diskID),
                  original.resolvingSymlinksInPath().standardizedFileURL.path == from.path,
                  directory.resolvingSymlinksInPath().standardizedFileURL.path == target.deletingLastPathComponent().path else {
                throw ImageAssets.failure("移动规划期间文档、工作空间或目标目录已变化，请重新操作。")
            }
            try owner.checkTarget(target,except:self)
            if from != target && FileManager.default.fileExists(atPath:target.path) { throw ImageAssets.failure("目标已存在，未移动：" + target.path) }
        }
        try revalidate()
        if from == target {
            var result = payload(store.savedText); result["operationStatus"] = "位置未改变"; return result
        }
        let copies = try ImageTransfer.copiedMoveSources(sources,from:from)
        let request: [String:Any] = ["from":original.path,"to":target.path,"fromCanonical":from.path,"toCanonical":target.path,
                                     "text":try DocumentStore.decode(baseline),"sources":copies,"token":token]
        let response = try await requestMovePlan("window.__nativePlanDocumentMove(request)",arguments:["request":request])
        guard let rewrite = response as? [String:Any], let text = rewrite["text"] as? String, let count = rewrite["count"] as? Int,
              count >= 0, let warnings = rewrite["warnings"] as? [String], let paths = rewrite["paths"] as? [[String:Any]] else {
            throw ImageAssets.failure("文档引用规划结果无效，未移动。")
        }
        try revalidate()
        var repairs: WorkspaceMoveReferences?
        if let root, from.pathComponents.starts(with:root.pathComponents) {
            repairs = try await prepareWorkspaceMoveReferences(root:root,source:from,target:target,directory:false)
        }
        if !warnings.isEmpty {
            let alert = NSAlert(); alert.messageText = "以下引用需要手动核对"
            alert.informativeText = warnings.joined(separator:"\n")
            alert.addButton(withTitle:"取消"); alert.addButton(withTitle:"保留这些引用并移动")
            guard alert.runModal() == .alertSecondButtonReturn else { return nil }
        }
        if let repairs, !confirmMoveRepairs(repairs,source:from,target:target) { return nil }
        try revalidate()
        try MoveReferencePathCheck.validate(paths,oldDoc:from,newDoc:target,source:from,target:target,directory:false)
        let check: (URL) throws -> Void = { try self.owner.checkTarget($0,except:self) }
        if let repairs {
            try repairs.validateBeforeMove(recoveryDirectory:store.recoveryDirectory,checkTarget:check)
        } else if let pending = try WorkspaceBatchJournal(recoveryDirectory:store.recoveryDirectory).inspect(),
                  pending.files.contains(where:{ $0.path == from.path }) {
            throw ImageAssets.failure("此文件仍在待恢复批次中，请先核对恢复记录。")
        }
        let result = try store.move(to:target,sources:copies,rewrittenText:text)
        var status = result.status + " 文档内修复 \(count) 处引用。"
        if let repairs, repairs.count > 0 {
            if result.removedSource {
                do {
                    let completed = try repairs.apply(recoveryDirectory:store.recoveryDirectory,checkTarget:check)
                    status += " 工作空间修复 \(completed.count) 个文件、\(repairs.count) 处引用。"
                } catch {
                    status += " 文档已从 \(from.path) 移至 \(target.path)，工作空间引用更新未完成：" + error.localizedDescription +
                        "。请先处理待恢复批次，再核对以下路径和文档历史。\n" + repairs.changedPaths.joined(separator:"\n")
                    showMoveReport("文档已移动，引用需核对",status)
                }
            } else { status += " 原路径未确认移除，工作空间入站引用保留原样。" }
        }
        if !result.removedSource { showMoveReport("目标已保存，原路径需核对",status) }
        let warningCount = warnings.count + (repairs?.warnings.count ?? 0)
        if warningCount > 0 { status += " 有 \(warningCount) 项引用需手动核对，见移动预览。" }
        remember(target,replacing:result.removedSource ? original : nil)
        images.setDocument(target); updateWatches(force:true); window.title = target.lastPathComponent
        var doc = payload(store.savedText); doc["operationStatus"] = status
        return doc
    }

    func showMoveReport(_ title:String, _ message:String) {
        let report = NSAlert(); report.messageText = title
        let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:520,height:220)); scroll.hasVerticalScroller = true
        let text = NSTextView(frame:scroll.bounds); text.isEditable = false; text.string = message
        text.textContainer?.widthTracksTextView = true; scroll.documentView = text; report.accessoryView = scroll
        report.addButton(withTitle:"关闭"); report.runModal()
    }

    func confirmMoveRepairs(_ repairs: WorkspaceMoveReferences, source: URL, target: URL, rename: Bool = false) -> Bool {
        guard rename || !repairs.changedPaths.isEmpty || !repairs.warnings.isEmpty else { return true }
        let panel = NSAlert()
        panel.messageText = rename ? "重命名并更新工作空间引用？" : "移动并更新工作空间引用？"
        panel.informativeText = source.path + "\n→ " + target.path +
            "\n将修改 \(repairs.changedPaths.count) 份文档中的 \(repairs.count) 处地址。改写前会备份原文。若后续引用修复失败，项目仍在新位置。"
        if rename && repairs.expectedBytes(at:target) != nil {
            panel.informativeText += "\n当前文稿含自链接。更新后会重新载入正文，改写前的版本保留在文档历史。"
        }
        let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:520,height:165))
        scroll.hasVerticalScroller = true
        let text = NSTextView(frame:scroll.bounds)
        text.isEditable = false; text.textContainer?.widthTracksTextView = true
        let lines = (rename ? repairs.preview : repairs.changedPaths) + repairs.warnings
        text.string = lines.isEmpty ? "没有需要更新的工作空间引用。" : lines.joined(separator:"\n")
        scroll.documentView = text; panel.accessoryView = scroll
        panel.addButton(withTitle:"取消"); panel.addButton(withTitle:rename ? "重命名并更新" : "移动并更新")
        return panel.runModal() == .alertSecondButtonReturn
    }

    @MainActor private func renameDocument() async throws -> [String:String]? {
        let request = try DocumentRename(store)
        let root = workspace.root, token = images.token
        let inWorkspace = root.map { request.source.pathComponents.starts(with:$0.pathComponents) } ?? false
        let panel = NSAlert(); panel.messageText = "重命名当前文件"
        panel.informativeText = "保留 .md、.markdown 或 .txt 扩展名。附件目录保持不变。" +
            (inWorkspace ? "可预览工作空间内的相对链接和当前文稿的自链接。" : "当前文稿不在已选工作空间内，仅修改文件名。")
        let input = NSTextField(string:request.original.lastPathComponent)
        input.frame = NSRect(x:0,y:0,width:340,height:24)
        panel.accessoryView = input; panel.window.initialFirstResponder = input
        panel.addButton(withTitle:inWorkspace ? "预览引用…" : "重命名")
        panel.addButton(withTitle:"取消")
        if inWorkspace { panel.addButton(withTitle:"仅重命名") }
        let choice = panel.runModal()
        guard choice == .alertFirstButtonReturn || (inWorkspace && choice == .alertThirdButtonReturn) else { return nil }
        let name = input.stringValue
        let target = try request.destination(name,store:store)
        guard target.path != request.source.path else { return nil }
        try owner.checkTarget(target,except:self)
        func validate() throws {
            guard ready, !starting, !dirty, images.token == token, workspace.root == root else {
                throw ImageAssets.failure("文稿或工作空间已变化，请重新操作。")
            }
        }
        var repairs: WorkspaceMoveReferences?
        if inWorkspace, let root, choice == .alertFirstButtonReturn {
            let plan = try await prepareWorkspaceMoveReferences(root:root,source:request.source,target:target,directory:false)
            try validate()
            guard confirmMoveRepairs(plan,source:request.source,target:target,rename:true) else { return nil }
            repairs = plan
        }
        try validate()
        let result = try request.commit(name,store:store,repairs:repairs) { url in
            if owner.occupant(url,except:self) != nil {
                throw ImageAssets.failure("请先关闭占用该文档的标签页或窗口：" + url.path)
            }
        }
        remember(result.url,replacing:request.source)
        images.setDocument(result.url); updateWatches(force:true); window.title = result.url.lastPathComponent
        var status = "文件已重命名，附件保留原位"
        if let report = result.report {
            status = "文件已重命名，引用更新未完成，请核对恢复记录"
            showMoveReport("文件已重命名，引用需核对",report)
        } else if let repairs {
            status += "，已更新 \(repairs.changedPaths.count) 份文档中的 \(repairs.count) 处引用"
            if !repairs.warnings.isEmpty { status += "，另有 \(repairs.warnings.count) 项需手动核对" }
        }
        if let warning = store.historyWarning { status += "；" + warning }
        var doc = payload(store.savedText); doc["operationStatus"] = status
        return doc
    }

    @MainActor private func relocateFolder(from source: URL, to chosenTarget: URL, root: URL) async throws -> [String:String]? {
        let target = try workspace.relocationDestination(source,to:chosenTarget)
        let previous = current, token = images.token, baseline = store.baseline
        let oldCanonical = previous?.resolvingSymlinksInPath().standardizedFileURL
        let parentPath = target.deletingLastPathComponent().path
        let parentID = try URL(fileURLWithPath:parentPath).resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier
        let sourceID = try source.resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier
        func validateWindow() throws {
            guard ready, !starting, !dirty, workspace.root == root, current == previous, images.token == token,
                  store.baseline == baseline, store.externalState() == "unchanged",
                  let sourceID, let now = try URL(fileURLWithPath:source.path).resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier,
                  now.isEqual(sourceID), let parentID, let parentNow = try URL(fileURLWithPath:parentPath).resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier,
                  parentNow.isEqual(parentID) else { throw ImageAssets.failure("文档、工作空间或目录已变化，请重新选择。") }
            try owner.checkDirectory(source,except:self)
        }
        try validateWindow()
        let repairs = try await prepareWorkspaceMoveReferences(root:root, source:source, target:target, directory:true)
        try validateWindow()
        guard confirmMoveRepairs(repairs,source:source,target:target) else { return nil }
        try validateWindow()
        let check: (URL) throws -> Void = { try self.owner.checkTarget($0,except:self) }
        try repairs.validateBeforeMove(recoveryDirectory:store.recoveryDirectory,checkTarget:check)
        try workspace.relocate(source,to:target)
        // The directory rename has committed. Report subsequent failures against its actual location.
        var status = "目录已移动：" + source.path + " → " + target.path
        let affected = oldCanonical.map { $0.path.hasPrefix(source.path + "/") } ?? false
        if affected, let old = previous, let oldCanonical {
            let moved = URL(fileURLWithPath:target.path + oldCanonical.path.dropFirst(source.path.count))
            store.current = moved
            do { try store.copyHistory(from:old,to:moved) }
            catch { status += "；旧路径历史仍保留：" + error.localizedDescription }
        }
        do {
            _ = try repairs.apply(recoveryDirectory:store.recoveryDirectory,checkTarget:check)
            if let current, let bytes = repairs.expectedBytes(at:current.resolvingSymlinksInPath().standardizedFileURL) { store.baseline = bytes }
            status += "；已更新 \(repairs.count) 处引用"
        } catch {
            status += "\n引用更新未完成。目录现位于 " + target.path +
                "。请先处理待恢复批次，再核对下列路径和文档历史。\n" + error.localizedDescription + "\n" + repairs.changedPaths.joined(separator:"\n")
            showMoveReport("目录已移动，引用需核对",status)
        }
        if !repairs.warnings.isEmpty { status += "；有 \(repairs.warnings.count) 项需手动核对，见移动预览" }
        do { try recent.relocate(from:source,to:target); recentWarning = nil; refreshRecentMenu() }
        catch { recentWarning = "目录已移动，但最近记录更新失败：" + error.localizedDescription }
        if affected, let current { remember(current); images.setDocument(current); window.title = current.lastPathComponent }
        session.expanded = []; updateWatches(force:true)
        var result = current == nil ? [:] : payload(store.savedText)
        result["operationStatus"] = status
        return result
    }

    private func confirmReplacement(_ plan:WorkspaceReplacement, root:URL, token:String, regex:Bool, whole:Bool) throws -> [String:Any]? {
        func revalidateWindow() throws {
            guard ready, workspace.root == root, images.token == token, !dirty, store.externalState() == "unchanged" else {
                throw ImageAssets.failure("预览期间文档或工作空间发生变化，请保存并重新预览。")
            }
            for entry in plan.entries { try owner.checkTarget(entry.url,except:self) }
        }
        try revalidateWindow()
        guard !plan.entries.isEmpty else { return ["status":"没有需要替换的内容"] }
        let panel = NSAlert()
        panel.messageText = regex ? "按正则表达式替换工作空间？" : "替换工作空间中的文本？"
        panel.informativeText = (whole ? "已启用全词。 " : "") + "\(plan.entries.count) 个文件，\(plan.count) 处改动。以下为每个文件的第一处改动。确认后保存恢复记录并逐文件写入。中途失败时回滚仍与本批写入相符的文件。"
        let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:490,height:140)); scroll.hasVerticalScroller = true
        let preview = NSTextView(frame:scroll.bounds); preview.isEditable = false; preview.textContainer?.widthTracksTextView = true
        preview.string = plan.entries.map { $0.url.path + "（\($0.count) 处）\n" + $0.example }.joined(separator:"\n\n")
        scroll.documentView = preview; panel.accessoryView = scroll
        panel.addButton(withTitle:"取消"); panel.addButton(withTitle:"替换并备份")
        guard panel.runModal() == .alertSecondButtonReturn else { return nil }
        try revalidateWindow()
        let completed: [String]
        do { completed = try plan.apply(historyRoot:store.recoveryDirectory) { try owner.checkTarget($0,except:self) } }
        catch {
            let report = NSAlert(); report.messageText = "跨文件替换未全部完成"
            let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:520,height:240)); scroll.hasVerticalScroller = true
            let text = NSTextView(frame:NSRect(x:0,y:0,width:500,height:240)); text.isEditable = false; text.string = error.localizedDescription
            text.isVerticallyResizable = true; text.textContainer?.widthTracksTextView = true; scroll.documentView = text
            report.accessoryView = scroll; report.addButton(withTitle:"关闭"); report.runModal()
            throw error
        }
        var result: [String:Any] = ["status":"已替换 \(completed.count) 个文件；旧内容可从文档历史恢复。"]
        if let current, completed.contains(current.path) { result["document"] = try document(current) }
        updateWatches(force:true); return result
    }

    private func choosePandoc() throws -> URL? {
        if let tool = owner.chosenPandoc ?? DocumentExport.pandoc { return tool }
        let panel = NSOpenPanel(); panel.title = "选择已安装的 Pandoc"
        panel.message = "导入与文档转换需要可信的 pandoc 可执行文件（支持 --sandbox 和 Lua）。本次运行将使用你选择的程序。"
        guard panel.runModal() == .OK, let tool = panel.url else { return nil }
        guard tool.lastPathComponent == "pandoc", FileManager.default.isExecutableFile(atPath:tool.path) else {
            throw ImageAssets.failure("请选择名为 pandoc 的可执行文件。")
        }
        owner.chosenPandoc = tool
        return tool
    }

    private func checkExportTarget(_ url: URL) throws {
        try owner.checkTarget(url,except:self)
        for editor in owner.editors {
            if let path = editor.store.duplicate?.importedFrom, DocumentStore.sameFile(url,URL(fileURLWithPath:path)) {
                throw ImageAssets.failure("不能覆盖正在使用的导入原件，请选择其他文件名。")
            }
        }
        if let current, DocumentStore.sameFile(url,current) { throw ImageAssets.failure("不能覆盖当前文档。") }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        guard let body = message.body as? [String:Any], let id = body["id"] as? Int, let method = body["method"] as? String, let args = body["args"] as? [Any] else { return }
        do {
            switch method {
            case "ready":
                guard !ready else { reply(id); return }
                ready = true
                defer { if shouldRecover { owner.finishStartup() } }
                if let text = recoveredText {
                    images.setDocument(store.imageBase); updateWatches()
                    dirty = true; window.isDocumentEdited = true; window.title = store.displayName
                    web.evaluateJavaScript("window.__nativeDocument(\(json(payload(text))))")
                    recoveredText = nil
                }
                if shouldRecover { restoreDrafts() }
                starting = false
                if let url = pending {
                    pending = nil
                    if dirty {
                        if current?.standardizedFileURL != url.standardizedFileURL { owner.open(url) }
                    } else {
                        do { web.evaluateJavaScript("window.__nativeDocument(\(json(try document(url))))") }
                        catch { window.title = store.displayName; reply(id,["warning":"文档无法打开：" + error.localizedDescription]); return }
                    }
                } else if !dirty, let current {
                    var doc = opened(current,text:store.savedText)
                    doc["initialHeading"] = initialHeading
                    initialHeading = nil
                    web.evaluateJavaScript("window.__nativeDocument(\(json(doc)))")
                } else if !dirty && (!shouldRecover || session.frame != nil) {
                    web.evaluateJavaScript("window.__nativeDocument(\(json(payload("")))); window.__nativeAction('focusEditor')")
                }
                reply(id)
            case "viewPosition":
                if args.count == 3, let path = args[0] as? String, path == current?.path,
                   args[1] as? String == images.token, let value = EditorPosition.decode(args[2]) { position = value }
                reply(id)
            case "copyMarkdown":
                guard let text = args.first as? String else { reply(id,error:"缺少复制内容。"); return }
                NSPasteboard.general.clearContents()
                guard NSPasteboard.general.setString(text,forType:.string) else { reply(id,error:"无法写入剪贴板。"); return }
                reply(id,true)
            case "plainText": reply(id,NSPasteboard.general.string(forType:.string) as Any? ?? NSNull())
            case "importTheme":
                let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension:"css") ?? .plainText]
                panel.message = "读取 UTF-8 主题配色（最多 4 KiB）。预览后再决定是否应用。"
                guard panel.runModal() == .OK, let url = panel.url else { reply(id); return }
                reply(id,try WritingPreferences.readTheme(url))
            case "exportTheme":
                guard let css = args.first as? String, !css.isEmpty, css.utf8.count <= 4096 else {
                    throw ImageAssets.failure("主题内容无效。")
                }
                let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(filenameExtension:"css") ?? .plainText]; panel.nameFieldStringValue = "REA Theme.css"
                panel.message = "导出当前纸张、正文与链接配色。请选择新文件名，不覆盖已有主题。"
                guard panel.runModal() == .OK, let url = panel.url else { reply(id,false); return }
                guard url.pathExtension.lowercased() == "css" else { throw ImageAssets.failure("请使用 .css 扩展名。") }
                try checkExportTarget(url)
                try DocumentStore.write(Data(css.utf8),to:url,exclusive:true)
                reply(id,true)
            case "preferences": reply(id,preferences.load())
            case "savePreferences":
                guard let value = args.first as? [String:Any] else { reply(id,error:"缺少写作设置"); return }
                let saved = try preferences.update(value)
                for editor in owner.editors where editor !== self && editor.ready {
                    editor.web?.evaluateJavaScript("window.__nativeRefreshSettings?.()")
                }
                reply(id,saved)
            case "dirty":
                guard ready && !starting else { reply(id); return }
                guard args.count == 3, (args[2] as? String == images.token || (args[2] is NSNull && current == nil)) else { reply(id); return }
                guard let value = args.first as? Bool, args.count > 1, let text = args[1] as? String else { reply(id,error:"缺少恢复草稿内容"); return }
                dirty = value; window.isDocumentEdited = dirty
                if dirty { try store.checkpoint(text) } else { try store.clearRecovery() }
                reply(id)
            case "new":
                guard mayDiscard() else { reply(id); return }; owner.rememberPosition(snapshot()); try store.new(); position = nil; UserDefaults.standard.removeObject(forKey:"lastDocumentPath"); recentWarning = nil; images.setDocument(nil); updateWatches(); dirty = false; window.isDocumentEdited = false; window.title = "未命名.md"; reply(id,payload(""))
            case "referenceEditing":
                web.referenceUndo = args.first as? Bool == true ? UndoManager() : nil
                reply(id)
            case "openLink":
                guard owner.canNavigate(from:self), args.count == 3, let path = args[0] as? String,
                      let fragment = args[1] as? String, let current, let root = quickRoot,
                      args[2] as? String == images.token else { throw ImageAssets.failure("请先保存当前文稿，或重新选择链接。") }
                let target = try Workspace.linkTarget(path,from:current,root:root)
                if DocumentStore.sameFile(target,current) { reply(id,true); return }
                try owner.openQuick(target,from:self,heading:fragment.isEmpty ? nil : fragment)
                reply(id,false)
            case "linkHeadings":
                guard let picker = quickOpen, let key = args.first as? String else { throw ImageAssets.failure("请重新选择文档。") }
                reply(id,try picker.headingSource(key,from:self))
            case "quickStart", "linkStart":
                guard owner.canNavigate(from:self) else { throw ImageAssets.failure("请先返回当前文稿。") }
                quickOpen?.cancel()
                let picker = QuickOpen(root:quickRoot)
                quickOpen = picker
                if method == "linkStart" {
                    guard let current, let root = quickRoot,
                          current.standardizedFileURL.pathComponents.starts(with:root.pathComponents) else {
                        reply(id,error:"保存到当前工作空间后可选择文档，也可手动填写地址。"); return
                    }
                    reply(id,current.standardizedFileURL.path)
                } else { reply(id,picker.initial(owner.editors,recent:recent.urls,current:self)) }
            case "quickFiles":
                guard let picker = quickOpen else { reply(id); return }
                Task { @MainActor [weak self] in
                    guard self?.quickOpen === picker else { self?.reply(id); return }
                    do {
                        let data = try await picker.results()
                        self?.reply(id,self?.quickOpen === picker ? data : NSNull())
                    } catch { self?.reply(id,error:error.localizedDescription) }
                }
            case "quickCancel":
                quickOpen?.cancel(); quickOpen = nil; reply(id)
            case "quickSelect":
                guard let picker = quickOpen, let key = args.first as? String else { throw ImageAssets.failure("请重新快速打开。") }
                try picker.select(key,from:self)
                quickOpen = nil; picker.cancel(); reply(id,true)
            case "openRecent":
                guard let path = args.first as? String, recent.contains(path) else { reply(id,error:"该文档已不在最近记录中。"); return }
                let url = URL(fileURLWithPath:path)
                if let other = owner.occupant(url,except:nil) { other.activate(); reply(id); return }
                guard mayDiscard() else { reply(id); return }
                reply(id,try document(url))
            case "open", "openSearch":
                var url: URL?
                if let file = args.first as? String { url = try workspace.document(file) }
                else { let panel = NSOpenPanel(); panel.allowedFileTypes = ["md","markdown","txt"]; panel.allowsMultipleSelection = false; if panel.runModal() == .OK { url = panel.url } }
                if let url {
                    if let other = owner.occupant(url,except:nil) {
                        other.activate()
                        if method == "openSearch", args.count == 2, var row = args[1] as? [String:Any] {
                            guard let path = other.current?.path, other.ready, !other.starting else {
                                throw ImageAssets.failure("请等待目标文稿载入后重新搜索。")
                            }
                            row["path"] = path
                            row["token"] = other.images.token
                            row["unchanged"] = other.store.externalState() == "unchanged" &&
                                row["fingerprint"] as? String == WorkspaceSearch.fingerprint(other.store.savedText)
                            if other === self { reply(id,["existing":row]); return }
                            other.web.evaluateJavaScript("window.__nativeAction('locateSearch',\(json(row)))")
                        }
                        reply(id)
                        return
                    }
                    guard mayDiscard() else { reply(id); return }
                    var result = try document(url)
                    if method == "openSearch" { result["searchFingerprint"] = WorkspaceSearch.fingerprint(result["text"] ?? "") }
                    reply(id,result)
                } else { reply(id) }
            case "duplicate":
                guard let text = args.first as? String else { throw ImageAssets.failure("缺少文档内容。") }
                try owner.duplicate(self,text:text)
                reply(id)
            case "save":
                guard let text = args.first as? String, args.count == 3, let saveAs = args[1] as? Bool, let plan = args[2] as? [String:Any], let sources = plan["sources"] as? [String], let issue = plan["issue"] as? String else { reply(id,error:"无效保存请求"); return }
                let origin = store.imageBase
                var url = current, copyImages = false
                if url == nil || saveAs {
                    let panel = NSSavePanel(); panel.allowedFileTypes = ["md"]; panel.nameFieldStringValue = store.displayName
                    if let origin { panel.directoryURL = origin.deletingLastPathComponent() }
                    if store.duplicate != nil { panel.message = "请选择新文件名，不覆盖已有文档。" }
                    let copy = NSButton(checkboxWithTitle:"同时复制本地相对图片（保留路径，不覆盖不同内容）",target:nil,action:nil)
                    copy.state = .on; copy.frame = NSRect(x:0,y:0,width:430,height:28)
                    if origin != nil { panel.accessoryView = copy }
                    guard panel.runModal() == .OK else { reply(id); return }
                    url = panel.url; copyImages = origin != nil && copy.state == .on
                }
                guard let url else { reply(id); return }
                try owner.checkTarget(url,except:self)
                let changedDirectory = origin.map { $0.deletingLastPathComponent().resolvingSymlinksInPath() != url.deletingLastPathComponent().resolvingSymlinksInPath() } ?? false
                let status: String
                if copyImages && changedDirectory, let origin {
                    guard issue.isEmpty else { throw ImageAssets.failure(issue) }
                    status = try ImageTransfer(from:origin,to:url,sources:sources).save(text,store:store)
                } else {
                    status = try store.save(text,to:url) ?? (changedDirectory && (!sources.isEmpty || !issue.isEmpty) ? "已另存文档，未复制图片，请核对相对链接" : "已保存")
                }
                remember(url)
                if images.document != current { images.setDocument(current) }
                updateWatches(force:true); dirty = false; window.isDocumentEdited = false; window.title = url.lastPathComponent
                var result = payload(text); result["saveStatus"] = status; reply(id,result)
            case "importImages":
                guard current != nil else { throw ImageAssets.failure("请先保存文档，再插入图片。") }
                guard args.count == 2, let inputs = args[0] as? [[String:String]], let token = args[1] as? String else { throw ImageAssets.failure("无效图片请求") }
                reply(id,try images.importImages(inputs,token:token))
            case "pickImage":
                guard current != nil else { throw ImageAssets.failure("请先保存文档，再插入图片。") }
                let panel = NSOpenPanel(); panel.allowedFileTypes = ["png","jpg","jpeg","gif","webp"]; panel.allowsMultipleSelection = false
                guard panel.runModal() == .OK, let url = panel.url else { reply(id); return }
                reply(id,try images.importImage(url))
            case "saveWorkspaceExpansion":
                guard args.count == 2, let root = args[0] as? String,
                      let paths = args[1] as? [String], root == workspace.root?.path else { reply(id); return }
                let prefix = root == "/" ? "/" : root + "/"
                guard paths.allSatisfy({ $0.hasPrefix(prefix) && URL(fileURLWithPath:$0).standardizedFileURL.path == $0 }) else {
                    reply(id,error:"目录展开记录包含无效路径。"); return
                }
                session.expanded = paths
                reply(id,true)
            case "restoreWorkspace":
                guard let path = session.workspace, path.hasPrefix("/"), path.rangeOfCharacter(from:.controlCharacters) == nil else { reply(id); return }
                var result = try workspace.select(URL(fileURLWithPath:path))
                result["expanded"] = session.expanded
                updateWatches(); reply(id,result)
            case "closeWorkspace":
                session.workspace = nil
                session.expanded = []
                workspace.close(); updateWatches(force:true); reply(id,true)
            case "folder":
                let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
                guard panel.runModal() == .OK, let url = panel.url else { reply(id); return }
                let result = try workspace.select(url)
                session.workspace = workspace.root?.path
                session.expanded = []
                updateWatches(); reply(id,result)
            case "createDocument", "createFolder":
                guard let root = workspace.root else { reply(id,error:"请先打开工作空间文件夹。"); return }
                let directory = method == "createFolder"
                if !directory && !mayDiscard() { reply(id); return }
                let chooser = NSOpenPanel(); chooser.canChooseFiles = false; chooser.canChooseDirectories = true
                chooser.allowsMultipleSelection = false; chooser.canCreateDirectories = false; chooser.directoryURL = root
                chooser.message = "在当前工作空间内选择新建位置"; chooser.prompt = "选择位置"
                guard chooser.runModal() == .OK, let parent = chooser.url else { reply(id); return }
                let panel = NSAlert(); panel.messageText = directory ? "新建文件夹" : "新建文档"
                panel.informativeText = parent.path + (directory ? "" : "\n不填扩展名时自动添加 .md。")
                let input = NSTextField(string:directory ? "新文件夹" : "未命名.md")
                input.frame = NSRect(x:0,y:0,width:320,height:24); panel.accessoryView = input
                panel.addButton(withTitle:"创建"); panel.addButton(withTitle:"取消"); panel.window.initialFirstResponder = input
                guard panel.runModal() == .alertFirstButtonReturn else { reply(id); return }
                let created = try workspace.create(in:parent.path,name:input.stringValue,directory:directory)
                updateWatches(force:true)
                if directory { reply(id,["path":created.path,"name":created.lastPathComponent]) }
                else {
                    do { reply(id,try document(created)) }
                    catch { reply(id,error:"文件已创建，但未能打开：" + error.localizedDescription) }
                }
            case "listFolder":
                guard let path = args.first as? String else { reply(id,error:"缺少文件夹路径"); return }
                let result = try workspace.list(path); updateWatches(); reply(id,result)
            case "searchWorkspace":
                guard let root = workspace.root, let query = args.first as? String, (2...4).contains(args.count), let matchCase = args[1] as? Bool else { reply(id,error:"请先打开工作空间并输入搜索文本。"); return }
                DispatchQueue.global(qos:.userInitiated).async {
                    do {
                        let result = try WorkspaceSearch.search(root:root,query:query,caseSensitive:matchCase,wholeWord:args.count > 2 && args[2] as? Bool == true,regex:args.count > 3 && args[3] as? Bool == true)
                        DispatchQueue.main.async { self.reply(id,result) }
                    } catch {
                        DispatchQueue.main.async { self.reply(id,error:error.localizedDescription) }
                    }
                }
            case "goToLine":
                guard let count = args.first as? Int, count > 0 else { reply(id,error:"无法读取文档行数。"); return }
                let panel = NSAlert(); panel.messageText = "跳转到行"
                panel.informativeText = "请输入 1–\(count) 之间的源码行号。"
                let input = NSTextField(string:"1"); input.frame = NSRect(x:0,y:0,width:260,height:24)
                panel.accessoryView = input; panel.addButton(withTitle:"跳转"); panel.addButton(withTitle:"取消")
                panel.window.initialFirstResponder = input
                guard panel.runModal() == .alertFirstButtonReturn else { reply(id); return }
                let value = input.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !value.isEmpty, value.allSatisfy({ $0 >= "0" && $0 <= "9" }),
                      let line = Int(value), (1...count).contains(line) else {
                    reply(id,error:"请输入 1–\(count) 之间的整数行号。"); return
                }
                reply(id,line)
            case "imageSize":
                let panel = NSAlert(); panel.messageText = "图片显示宽度"
                panel.informativeText = "输入 16–4096 像素，或 0 恢复原始尺寸。只改变显示，原图片不修改；Markdown 将使用明确宽度的 HTML 图片标签。"
                let input = NSTextField(string:String(args.first as? Int ?? 0)); input.frame = NSRect(x:0,y:0,width:260,height:24)
                panel.accessoryView = input; panel.addButton(withTitle:"应用"); panel.addButton(withTitle:"取消"); panel.window.initialFirstResponder = input
                guard panel.runModal() == .alertFirstButtonReturn else { reply(id); return }
                guard let width = Int(input.stringValue), width == 0 || (16...4096).contains(width) else { throw ImageAssets.failure("请输入 0 或 16–4096 之间的整数。") }
                reply(id,width)
            case "attachmentFolder":
                let panel = NSAlert(); panel.messageText = "新导入图片的附件目录"
                panel.informativeText = "留空使用“文档名.assets”；或填写文档旁的普通文件夹名称，如 assets。只影响以后导入的图片。"
                let input = NSTextField(string:UserDefaults.standard.string(forKey:"attachmentFolder") ?? "")
                input.frame = NSRect(x:0,y:0,width:320,height:24); panel.accessoryView = input
                panel.addButton(withTitle:"保存设置"); panel.addButton(withTitle:"取消"); panel.window.initialFirstResponder = input
                guard panel.runModal() == .alertFirstButtonReturn else { reply(id); return }
                let name = input.stringValue
                guard name.isEmpty || (!name.hasPrefix(".") && !name.contains("/") && !name.contains("\\") && !name.contains(":") && name.rangeOfCharacter(from:.controlCharacters) == nil && name == name.trimmingCharacters(in:.whitespacesAndNewlines)) else { throw ImageAssets.failure("请输入普通文件夹名称，不含路径或首尾空白。") }
                images.attachmentFolder = name.isEmpty ? nil : name
                UserDefaults.standard.set(images.attachmentFolder,forKey:"attachmentFolder"); reply(id,true)
            case "documentHistory":
                guard let current else { throw ImageAssets.failure("请先保存文档。") }
                guard !dirty else { throw ImageAssets.failure("请先保存当前修改，再恢复历史版本。") }
                let versions = try store.versions(for:current)
                guard !versions.isEmpty else { throw ImageAssets.failure("暂无历史版本。首次修改并保存后会保留上一个磁盘版本。") }
                let panel = NSAlert(); panel.messageText = "恢复文档历史"
                panel.informativeText = "选择后仅载入编辑器，需再次保存才会覆盖磁盘。显示最近 100 个版本，旧版本保存在本机应用支持目录，不自动删除。"
                let list = NSPopUpButton(frame:NSRect(x:0,y:0,width:420,height:28))
                let formatter = DateFormatter(); formatter.dateStyle = .medium; formatter.timeStyle = .medium
                for version in versions { list.addItem(withTitle:formatter.string(from:version.date) + " · \(version.bytes.count) 字节 · " + version.id.prefix(8)) }
                panel.accessoryView = list; panel.addButton(withTitle:"载入版本"); panel.addButton(withTitle:"取消")
                guard panel.runModal() == .alertFirstButtonReturn else { reply(id); return }
                let text = try store.versionText(versions[list.indexOfSelectedItem].id)
                reply(id,payload(text))
            case "manageAttachments":
                guard let plan = args.first as? [String:Any] else { throw ImageAssets.failure("缺少附件清单。") }
                Task { @MainActor in
                    do { self.reply(id,try await self.manageAttachments(plan) as Any? ?? NSNull()) }
                    catch { self.reply(id,error:error.localizedDescription) }
                }
            case "moveDocument":
                guard let plan = args.first as? [String:Any], let sources = plan["sources"] as? [String], let issue = plan["issue"] as? String else { throw ImageAssets.failure("缺少附件迁移清单。") }
                guard issue.isEmpty else { throw ImageAssets.failure(issue) }
                Task { @MainActor in
                    do { self.reply(id,try await self.moveCurrentDocument(sources:sources) as Any? ?? NSNull()) }
                    catch { self.reply(id,error:error.localizedDescription) }
                }
            case "trashDocument":
                guard let current, !dirty, store.externalState() == "unchanged", let baseline = store.baseline else { throw ImageAssets.failure("请先保存文档并处理外部修改。") }
                let panel = NSAlert(); panel.messageText = "将当前文档移到废纸篓？"; panel.informativeText = current.path + "\n只移动文档，附件保留。可以从 Finder 废纸篓恢复。"
                panel.addButton(withTitle:"取消"); panel.addButton(withTitle:"移到废纸篓")
                guard panel.runModal() == .alertSecondButtonReturn else { reply(id); return }
                guard store.externalState() == "unchanged" else { throw ImageAssets.failure("确认期间磁盘已变化，未移到废纸篓。") }
                try store.recordVersion(baseline,for:current); try store.clearRecovery()
                try FileManager.default.trashItem(at:current,resultingItemURL:nil)
                store.current = nil; store.baseline = nil; images.setDocument(nil)
                do { try recent.relocate(from:current,to:nil); recentWarning = nil; refreshRecentMenu() } catch { recentWarning = "文件已移到废纸篓，但最近记录更新失败：" + error.localizedDescription }
                UserDefaults.standard.removeObject(forKey:"lastDocumentPath"); updateWatches(force:true); window.title = "未命名.md"
                var result = payload(""); result["operationStatus"] = "文档已移到废纸篓；附件保留。"; reply(id,result)
            case "moveFolder", "renameFolder", "trashFolder":
                guard let root = workspace.root, !dirty else { throw ImageAssets.failure("请先选择工作空间并保存当前修改。") }
                guard store.externalState() == "unchanged" else { throw ImageAssets.failure("当前文档有外部变化，请先处理。") }
                let chooser = NSOpenPanel(); chooser.canChooseDirectories = true; chooser.canChooseFiles = false; chooser.directoryURL = root
                chooser.message = "选择工作空间内要操作的子目录"; chooser.prompt = "选择目录"
                guard chooser.runModal() == .OK, let chosen = chooser.url else { reply(id); return }
                let source = try workspace.operationTarget(chosen.path)
                try owner.checkDirectory(source,except:self)
                let affected = current.map { $0.path.hasPrefix(source.path + "/") } ?? false
                var target: URL?
                if method == "trashFolder" {
                    let panel = NSAlert(); panel.messageText = "将整个目录移到废纸篓？"; panel.informativeText = source.path + "\n目录内全部文档和附件一起移动。其他文档指向此目录的链接不会自动更新。"
                    panel.addButton(withTitle:"取消"); panel.addButton(withTitle:"移到废纸篓")
                    guard panel.runModal() == .alertSecondButtonReturn else { reply(id); return }
                    _ = try workspace.operationTarget(source.path)
                    guard store.externalState() == "unchanged" else { throw ImageAssets.failure("确认期间文档已变化，未移到废纸篓。") }
                    if affected, let current, let bytes = store.baseline { try store.recordVersion(bytes,for:current); try store.clearRecovery() }
                    try FileManager.default.trashItem(at:source,resultingItemURL:nil)
                } else {
                    if method == "moveFolder" {
                        let destination = NSOpenPanel(); destination.canChooseDirectories = true; destination.canChooseFiles = false; destination.directoryURL = root
                        destination.message = "选择工作空间内的目标目录，移动前将检查受影响的文档与附件引用。"; destination.prompt = "移动"
                        guard destination.runModal() == .OK, let parent = destination.url else { reply(id); return }
                        target = parent.appendingPathComponent(source.lastPathComponent)
                    } else {
                        let panel = NSAlert(); panel.messageText = "重命名目录"; panel.informativeText = "改名前将检查工作空间内受影响的相对引用。"
                        let input = NSTextField(string:source.lastPathComponent); input.frame = NSRect(x:0,y:0,width:320,height:24); panel.accessoryView = input
                        panel.addButton(withTitle:"重命名"); panel.addButton(withTitle:"取消"); panel.window.initialFirstResponder = input
                        guard panel.runModal() == .alertFirstButtonReturn else { reply(id); return }
                        let name = input.stringValue
                        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains("\\"), !name.contains(":"), name.rangeOfCharacter(from:.controlCharacters) == nil, name == name.trimmingCharacters(in:.whitespacesAndNewlines), !["app","bundle","framework","plugin"].contains((name as NSString).pathExtension.lowercased()) else { throw ImageAssets.failure("目录名称无效。") }
                        target = source.deletingLastPathComponent().appendingPathComponent(name)
                    }
                    guard let target else { throw ImageAssets.failure("缺少目标目录。") }
                    Task { @MainActor in
                        do {
                            let result = try await relocateFolder(from:source,to:target,root:root)
                            reply(id,result as Any? ?? NSNull())
                        } catch { reply(id,error:error.localizedDescription) }
                    }
                    return
                }
                do { try recent.relocate(from:source,to:nil); recentWarning = nil; refreshRecentMenu() }
                catch { recentWarning = "目录操作已完成，但最近记录更新失败：" + error.localizedDescription }
                if affected {
                    store.current = nil; store.baseline = nil
                    UserDefaults.standard.removeObject(forKey:"lastDocumentPath")
                    images.setDocument(nil); window.title = "未命名.md"
                }
                session.expanded = []; updateWatches(force:true)
                var result = payload(store.savedText); result["operationStatus"] = "目录已移到废纸篓；请核对跨目录链接。"; reply(id,result)
            case "replaceWorkspace":
                guard let root = workspace.root, (3...5).contains(args.count), !dirty, store.externalState() == "unchanged",
                      let query = args[0] as? String, let replacement = args[1] as? String, let matchCase = args[2] as? Bool else { throw ImageAssets.failure("请先保存当前文档并选择工作空间。") }
                let whole = args.count > 3 && args[3] as? Bool == true, regex = args.count > 4 && args[4] as? Bool == true
                let token = images.token
                Task { @MainActor in
                    do {
                        let plan = try await Task.detached(priority:.userInitiated) {
                            try WorkspaceReplacement(root:root,query:query,replacement:replacement,caseSensitive:matchCase,wholeWord:whole,regex:regex)
                        }.value
                        let result = try confirmReplacement(plan,root:root,token:token,regex:regex,whole:whole)
                        reply(id,result as Any? ?? NSNull())
                    } catch { reply(id,error:error.localizedDescription) }
                }
            case "fileState":
                reply(id,["path":current?.path ?? "", "state":store.externalState()])
            case "reload":
                guard let path = args.first as? String, let current, current.path == path else { reply(id,error:"当前文档已切换"); return }
                guard mayDiscard() else { reply(id); return }
                reply(id,try document(current))
            case "rename":
                guard args.count == 3, !dirty, let current, args[0] as? String == current.path,
                      args[1] as? String == images.token, let text = args[2] as? String,
                      text.utf8.elementsEqual(store.savedText.utf8) else {
                    throw ImageAssets.failure("请先保存当前文稿，再重命名。")
                }
                Task { @MainActor in
                    do { self.reply(id,try await self.renameDocument() as Any? ?? NSNull()) }
                    catch { self.reply(id,error:error.localizedDescription) }
                }
            case "fontFamilies": reply(id,NSFontManager.shared.availableFontFamilies.sorted())
            case "importDocument":
                let panel = NSOpenPanel(); panel.allowedContentTypes = DocumentExport.importTypes.compactMap { UTType(filenameExtension:$0) }
                panel.message = "导入 Word、ODT、RTF、EPUB 或 HTML 到新窗口。图片将嵌入正文，HTML 仅读取文件目录内的相对图片和内嵌图片。"
                guard panel.runModal() == .OK, let url = panel.url, let tool = try choosePandoc() else { reply(id,false); return }
                Task { @MainActor in
                    do {
                        let text = try await Task.detached(priority:.userInitiated) {
                            try DocumentExport.importDocument(url,executable:tool)
                        }.value
                        try owner.openImport(from:url,text:text)
                        reply(id,true)
                    } catch { reply(id,error:error.localizedDescription) }
                }
            case "exportImage":
                guard args.count == 2, let source = args[0] as? String, let token = args[1] as? String else { throw ImageAssets.failure("缺少图片文档标识。") }
                reply(id,try DocumentExport.image(source,assets:images,token:token))
            case "exportFile", "png":
                let format = method == "png" ? "png" : args.first as? String ?? ""
                let needsPandoc = DocumentExport.exportTypes.contains(format)
                guard ["png","html"].contains(format) || needsPandoc else { throw ImageAssets.failure("不支持的导出格式。") }
                let executable = try needsPandoc ? choosePandoc() : nil
                if needsPandoc && executable == nil { reply(id,false); return }
                let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(filenameExtension:format) ?? .data]
                panel.nameFieldStringValue = (store.displayName as NSString).deletingPathExtension + "." + format
                guard panel.runModal() == .OK, let url = panel.url else { reply(id,false); return }
                guard url.pathExtension.lowercased() == format else { throw ImageAssets.failure("导出扩展名不匹配。") }
                try checkExportTarget(url)
                let target = try ExportTarget(url)
                if format == "png" {
                    guard let rect = args.first as? [String:Double], let x = rect["x"], let y = rect["y"], let width = rect["width"], let height = rect["height"],
                          width > 0, height > 0, width <= 16384, height <= 16384, width * height <= 24_000_000 else { throw ImageAssets.failure("PNG 尺寸超过限制，请使用 PDF。") }
                    let config = WKPDFConfiguration(); config.rect = CGRect(x:x,y:y,width:ceil(width),height:ceil(height))
                    web.createPDF(configuration:config) { result in
                        do { try self.checkExportTarget(url); try target.write(DocumentExport.png(result.get())); self.reply(id,true) }
                        catch { self.reply(id,error:error.localizedDescription) }
                    }
                } else {
                    guard args.count == 2, let html = args[1] as? String, html.utf8.count < 80*1024*1024 else { throw ImageAssets.failure("导出内容过大。") }
                    Task { @MainActor in
                        do {
                            let data = try await Task.detached(priority:.userInitiated) {
                                guard let executable else { return Data(html.utf8) }
                                return try DocumentExport.exportDocument(html,format:format,executable:executable)
                            }.value
                            try checkExportTarget(url)
                            try target.write(data)
                            reply(id,true)
                        } catch { reply(id,error:error.localizedDescription) }
                    }
                }
            case "pdfPaper", "pdf":
                let options = preferences.load()
                var size = NSPrintInfo.shared.paperSize
                switch options["paper"] as? String {
                case "A4": size = CGSize(width:595.28,height:841.89)
                case "Letter": size = CGSize(width:612,height:792)
                default: break
                }
                if method == "pdfPaper" { reply(id,["width":size.width,"height":size.height]); return }
                guard let plan = args.first as? [String:Any] else { throw ImageAssets.failure("缺少 PDF 分页信息。") }
                let title = current?.deletingPathExtension().lastPathComponent ?? "未命名"
                let panel = NSSavePanel(); panel.allowedFileTypes = ["pdf"]; panel.nameFieldStringValue = title + ".pdf"
                guard panel.runModal() == .OK, let url = panel.url else { reply(id,false); return }
                Task { @MainActor in
                    do {
                        let header = plan["title"] as? String ?? title
                        try await DocumentExport.writePDF(web:web,plan:plan,paper:size,title:options["pdfHeader"] as? Bool == true ? header : nil,footer:options["pdfFooter"] as? Bool == true,to:url)
                        reply(id,true)
                    } catch { reply(id,error:error.localizedDescription) }
                }
            case "print":
                guard printRequest == nil else { reply(id,error:"已有打印操作正在进行。"); return }
                let info = NSPrintInfo.shared.copy() as! NSPrintInfo
                info.horizontalPagination = .fit; info.verticalPagination = .automatic; info.isVerticallyCentered = false
                let operation = web.printOperation(with:info)
                operation.view?.frame = web.bounds
                operation.jobTitle = current?.deletingPathExtension().lastPathComponent ?? "未命名"
                operation.showsPrintPanel = true; operation.canSpawnSeparateThread = true
                printRequest = id
                operation.runModal(for:window,delegate:self,didRun:#selector(printFinished(_:success:contextInfo:)),contextInfo:nil)
            default: reply(id,error:"未知操作")
            }
        } catch { reply(id,error:error.localizedDescription) }
    }
}
let app = NSApplication.shared
let delegate = DesktopApp()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
