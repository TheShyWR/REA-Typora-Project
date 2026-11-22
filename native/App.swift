import Cocoa
import WebKit

final class EditorApp: NSObject, NSApplicationDelegate, WKScriptMessageHandler, NSWindowDelegate, WKNavigationDelegate, WKURLSchemeHandler {
    var window: NSWindow!
    var web: WKWebView!
    let store = DocumentStore()
    let images = ImageAssets()
    var current: URL? { store.current }
    private var pendingPrint: (id: Int, destination: URL?, temporary: URL)?
    var dirty = false
    var ready = false
    var starting = true
    var pending: URL?
    let workspace = Workspace()
    let watcher = FileWatcher()
    let preferences = WritingPreferences()
    let recent = RecentDocuments()
    let recentMenu = NSMenu(title:"最近打开")
    var recentWarning: String?
    let bridge = """
    (() => {
      let id = 0; const pending = new Map();
      window.__nativeReply = (id, value, error) => { const p = pending.get(id); if (!p) return; pending.delete(id); error ? p.reject(new Error(error)) : p.resolve(value); };
      const invoke = (method, ...args) => new Promise((resolve, reject) => { const key = ++id; pending.set(key, {resolve, reject}); window.webkit.messageHandlers.desktop.postMessage({id:key,method,args}); });
      window.desktop = {
        new: () => invoke('new'), open: file => invoke('open', file || null), openRecent: path => invoke('openRecent',path),
        save: (text, saveAs, images) => invoke('save',text,!!saveAs,images || {sources:[],issue:''}), folder: () => invoke('folder'),
        saveWorkspaceExpansion: (root, paths) => invoke('saveWorkspaceExpansion',root,paths),
        restoreWorkspace: () => invoke('restoreWorkspace'), closeWorkspace: () => invoke('closeWorkspace'),
        listFolder: path => invoke('listFolder', path),
        createDocument: () => invoke('createDocument'), createFolder: () => invoke('createFolder'),
        searchWorkspace: (query, matchCase) => invoke('searchWorkspace',query,matchCase), openSearch: path => invoke('openSearch',path),
        preferences: () => invoke('preferences'), savePreferences: value => invoke('savePreferences',value),
        goToLine: count => invoke('goToLine',count), fileState: () => invoke('fileState'), reload: path => invoke('reload', path), rename: () => invoke('rename'),
        onFilesChanged: callback => window.__nativeFilesChanged = callback,
        dirty: (value, text) => invoke('dirty',value,text), pdf: () => invoke('pdf'), print: () => invoke('print'),
        copyMarkdown: text => invoke('copyMarkdown',text), plainText: () => invoke('plainText'),
        pickImage: () => invoke('pickImage'), importImages: (images, token) => invoke('importImages', images, token),
        ready: () => invoke('ready'), onAction: callback => window.__nativeAction = callback,
        onDocument: callback => window.__nativeDocument = callback
      };
    })();
    """
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let icon = Bundle.main.url(forResource:"AppIcon",withExtension:"icns") { NSApp.applicationIconImage = NSImage(contentsOf:icon) }
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(self,forURLScheme:"rea-image")
        config.userContentController.add(self, name: "desktop")
        config.userContentController.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 820), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "REA Markdown"; window.minSize = NSSize(width: 720, height: 500)
        window.contentView = web; window.delegate = self; window.center()
        let root = Bundle.main.resourceURL!.appendingPathComponent("web")
        web.loadFileURL(root.appendingPathComponent("index.html"), allowingReadAccessTo: root)
        setupMenu()
        watcher.onChange = { [weak self] in
            guard let self, self.ready else { return }
            self.updateWatches(force:true)
            self.web.evaluateJavaScript("window.__nativeFilesChanged?.(\(self.json(["root":self.workspace.root?.path ?? "", "path":self.current?.path ?? ""])))")
        }
        window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allowed = Bundle.main.resourceURL!.appendingPathComponent("web").standardizedFileURL.path + "/"
        guard let url = action.request.url, url.isFileURL, url.standardizedFileURL.path.hasPrefix(allowed) else { decisionHandler(.cancel); return }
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
                item.representedObject = action; item.target = self; sub.addItem(item)
            }
        }
        section("REA Markdown", [("关于 REA Markdown","about",""),("写作设置…","preferences",","),("退出 REA Markdown","quit","q")])
        section("扩展", [("插入脚注","extensionFootnote",""),("插入正文目录","extensionTOC",""),("插入行内公式","extensionMath",""),("插入公式块","extensionMathBlock",""),("插入 Mermaid 图表","extensionDiagram",""),("表格：在后面插入行","formatTableRow",""),("表格：在后面插入列","formatTableColumn",""),("表格：删除当前行","formatTableDeleteRow",""),("表格：删除当前列","formatTableDeleteColumn",""),("表格：左对齐","formatTableLeft",""),("表格：居中","formatTableCenter",""),("表格：右对齐","formatTableRight","")])
        section("文件", [("新建","new","n"),("打开…","open","o"),("保存","save","s"),("另存为…","saveAs",""),("打开文件夹…","folder",""),("关闭工作空间","closeWorkspace",""),("在工作空间新建文档…","createDocument",""),("在工作空间新建文件夹…","createFolder",""),("刷新目录","refreshFolder",""),("定位当前文件","revealFile",""),("重命名当前文件…","rename",""),("插入图片…","image",""),("插入 YAML 元数据","frontMatter",""),("导出 PDF…","pdf",""),("打印…","print","p")])
        let recentItem = NSMenuItem(title:"最近打开",action:nil,keyEquivalent:""); recentItem.submenu = recentMenu
        menu.items.first(where:{ $0.submenu?.title == "文件" })?.submenu?.insertItem(recentItem,at:2)
        refreshRecentMenu()
        let edit = NSMenuItem(); let editMenu = NSMenu(title:"编辑"); edit.submenu = editMenu; menu.addItem(edit)
        for (title, selector, key) in [("撤销","undo:","z"),("重做","redo:","Z"),("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {
            editMenu.addItem(withTitle:title, action:Selector(selector), keyEquivalent:key)
        }
        section("视图",[("源码模式","source","/"),("跳转到行…","goToLine","l"),("查找","find","f"),("查找下一个","findNext","g"),("查找上一个","findPrevious","G"),("查找与替换","replace",""),("搜索工作空间…","workspaceSearch","F"),("专注模式","focus",""),("打字机模式","typewriter",""),("切换主题","theme","")])
        for (title, action, key) in [("复制为 Markdown","copyMarkdown",""),("粘贴为纯文本","pastePlain","V")] {
            let item = NSMenuItem(title:title,action:#selector(menuAction(_:)),keyEquivalent:key)
            item.representedObject = action; item.target = self; editMenu.addItem(item)
        }
        section("格式", [
            ("正文","formatParagraph","0"),
            ("一级标题","formatHeading1","1"),("二级标题","formatHeading2","2"),("三级标题","formatHeading3","3"),
            ("四级标题","formatHeading4","4"),("五级标题","formatHeading5","5"),("六级标题","formatHeading6","6"),
            ("加粗","formatBold","b"),("斜体","formatItalic","i"),("删除线","formatStrike","x"),("行内代码","formatInlineCode","e"),
            ("无序列表","formatBulletList","8"),("有序列表","formatOrderedList","7"),("任务列表","formatTaskList",""),
            ("引用","formatQuote",""),("代码块","formatCodeBlock",""),
            ("增加缩进","formatIndent","]"),("减少缩进","formatOutdent","[")
        ])
        if let formatMenu = menu.items.first(where:{ $0.submenu?.title == "格式" })?.submenu {
            for item in formatMenu.items where ["formatStrike","formatBulletList","formatOrderedList"].contains(item.representedObject as? String ?? "") {
                item.keyEquivalentModifierMask = [.command,.option]
            }
        }
        NSApp.mainMenu = menu
    }
    func refreshRecentMenu() {
        recentMenu.removeAllItems()
        for url in recent.urls {
            let item = NSMenuItem(title:url.lastPathComponent + " — " + url.deletingLastPathComponent().lastPathComponent,action:#selector(openRecentDocument(_:)),keyEquivalent:"")
            item.target = self; item.representedObject = url.path; item.toolTip = url.path; recentMenu.addItem(item)
        }
        if recent.urls.isEmpty {
            let empty = NSMenuItem(title:"暂无最近文档",action:nil,keyEquivalent:""); empty.isEnabled = false; recentMenu.addItem(empty)
        } else {
            recentMenu.addItem(.separator())
            let clear = NSMenuItem(title:"清空最近记录",action:#selector(clearRecentDocuments),keyEquivalent:"")
            clear.target = self; recentMenu.addItem(clear)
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
        do { try recent.clear(); recentWarning = nil; refreshRecentMenu() }
        catch { show(error) }
    }
    @objc func menuAction(_ sender: NSMenuItem) {
        let action = sender.representedObject as! String
        if action == "quit" { NSApp.terminate(nil); return }
        if action == "about" { NSApp.orderFrontStandardAboutPanel(options:[.applicationIcon:NSApp.applicationIconImage as Any]); return }
        web.evaluateJavaScript("window.__nativeAction?.(\(json(action)))")
    }
    func json(_ value: Any) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed,.sortedKeys]), encoding: .utf8)!
    }
    func reply(_ id: Int, _ value: Any = NSNull(), error: String? = nil) {
        web.evaluateJavaScript("window.__nativeReply(\(id),\(json(value)),\(json(error as Any? ?? NSNull())))")
    }
    func mayDiscard() -> Bool {
        if !dirty { return true }
        let alert = NSAlert(); alert.messageText = "当前文档尚未保存"; alert.informativeText = "取消后可先保存；放弃修改将丢失未保存内容。"
        alert.addButton(withTitle:"取消"); alert.addButton(withTitle:"放弃修改")
        return alert.runModal() == .alertSecondButtonReturn
    }
    func updateWatches(force: Bool = false) {
        var paths = workspace.observedDirectories
        if let root = workspace.root { paths.insert(root.deletingLastPathComponent()) }
        if let current { paths.insert(current); paths.insert(current.deletingLastPathComponent()) }
        watcher.watch(paths,force:force)
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        guard ready else { return }
        updateWatches(force:true)
        web.evaluateJavaScript("window.__nativeFilesChanged?.(\(json(["root":workspace.root?.path ?? "", "path":current?.path ?? ""])))")
    }
    func payload(_ text: String) -> [String: String] {
        var result = ["name":current?.lastPathComponent ?? "未命名.md", "text":text, "savedText":store.savedText, "imageToken":images.token]
        if let current { result["path"] = current.path }
        if let recentWarning { result["recentWarning"] = recentWarning }
        return result
    }
    func document(_ url: URL) throws -> [String: String] {
        let text = try store.open(url)
        images.setDocument(url); updateWatches(); remember(url)
        dirty = false; window.isDocumentEdited = false; window.title = url.lastPathComponent
        return payload(text)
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
                let alert = NSAlert(); alert.messageText = "发现未保存的恢复草稿"
                alert.informativeText = (draft.path ?? "未命名文档") + "\n恢复后不会改写原文件。保留将留待下次启动处理。"
                alert.addButton(withTitle:"恢复"); alert.addButton(withTitle:"保留，下次处理"); alert.addButton(withTitle:"丢弃草稿")
                let choice = alert.runModal()
                if choice == .alertFirstButtonReturn {
                    try store.restore(draft, from:url)
                    images.setDocument(current); updateWatches()
                    dirty = true; window.isDocumentEdited = true; window.title = current?.lastPathComponent ?? "恢复的未命名.md"
                    web.evaluateJavaScript("window.__nativeDocument(\(json(payload(draft.text))))")
                    break
                } else if choice == .alertThirdButtonReturn { try FileManager.default.removeItem(at:url) }
            }
        } catch { show(error) }
    }
    func mayClose() -> Bool {
        guard mayDiscard() else { return false }
        do { try store.clearRecovery(); dirty = false; return true }
        catch { show(error); return false }
    }
    func openExternal(_ url: URL) {
        if !ready || starting { pending = url; return }
        guard mayDiscard() else { return }
        do { web.evaluateJavaScript("window.__nativeDocument(\(json(try document(url))))"); window.makeKeyAndOrderFront(nil) }
        catch { show(error) }
    }
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        if let file = filenames.first { openExternal(URL(fileURLWithPath: file)) }
        sender.reply(toOpenOrPrint: .success)
    }
    @objc private func printFinished(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        guard let job = pendingPrint else { return }
        pendingPrint = nil
        guard let destination = job.destination else { reply(job.id,success); return }
        defer { try? FileManager.default.removeItem(at:job.temporary) }
        guard success else { reply(job.id,error:"PDF 分页生成失败。"); return }
        do {
            let data = try Data(contentsOf:job.temporary)
            guard !data.isEmpty else { reply(job.id,error:"PDF 未生成。"); return }
            try data.write(to:destination,options:.atomic)
            reply(job.id,true)
        } catch { reply(job.id,error:error.localizedDescription) }
    }
    func show(_ error: Error) { let alert = NSAlert(error:error); alert.runModal() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { mayClose() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { mayClose() ? .terminateNow : .terminateCancel }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { dirty = false; return true }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        guard let body = message.body as? [String:Any], let id = body["id"] as? Int, let method = body["method"] as? String, let args = body["args"] as? [Any] else { return }
        do {
            switch method {
            case "ready":
                guard !ready else { reply(id); return }
                ready = true
                restoreDrafts()
                starting = false
                if let url = pending {
                    pending = nil; openExternal(url)
                } else if !dirty, current == nil,
                          let path = UserDefaults.standard.string(forKey:"lastDocumentPath"),
                          path.hasPrefix("/"), path.rangeOfCharacter(from:.controlCharacters) == nil {
                    do {
                        let restored = try document(URL(fileURLWithPath:path))
                        web.evaluateJavaScript("window.__nativeDocument(\(json(restored)))")
                    } catch {
                        reply(id,["warning":"上次文档无法打开，可使用“打开”重新选择：" + error.localizedDescription]); return
                    }
                }
                reply(id)
            case "copyMarkdown":
                guard let text = args.first as? String else { reply(id,error:"缺少复制内容。"); return }
                NSPasteboard.general.clearContents()
                guard NSPasteboard.general.setString(text,forType:.string) else { reply(id,error:"无法写入剪贴板。"); return }
                reply(id,true)
            case "plainText": reply(id,NSPasteboard.general.string(forType:.string) as Any? ?? NSNull())
            case "preferences": reply(id,preferences.load())
            case "savePreferences":
                guard let value = args.first as? [String:Any] else { reply(id,error:"缺少写作设置"); return }
                reply(id,try preferences.save(value))
            case "dirty":
                guard let value = args.first as? Bool, args.count > 1, let text = args[1] as? String else { reply(id,error:"缺少恢复草稿内容"); return }
                dirty = value; window.isDocumentEdited = dirty
                if dirty { try store.checkpoint(text) } else { try store.clearRecovery() }
                reply(id)
            case "new":
                guard mayDiscard() else { reply(id); return }; try store.new(); UserDefaults.standard.removeObject(forKey:"lastDocumentPath"); recentWarning = nil; images.setDocument(nil); updateWatches(); dirty = false; window.isDocumentEdited = false; window.title = "未命名.md"; reply(id,payload(""))
            case "openRecent":
                guard let path = args.first as? String, recent.contains(path) else { reply(id,error:"该文档已不在最近记录中。"); return }
                guard mayDiscard() else { reply(id); return }
                reply(id,try document(URL(fileURLWithPath:path)))
            case "open", "openSearch":
                guard mayDiscard() else { reply(id); return }
                var url: URL?
                if let file = args.first as? String { url = try workspace.document(file) }
                else { let panel = NSOpenPanel(); panel.allowedFileTypes = ["md","markdown","txt"]; panel.allowsMultipleSelection = false; if panel.runModal() == .OK { url = panel.url } }
                if let url {
                    var result = try document(url)
                    if method == "openSearch" { result["searchFingerprint"] = WorkspaceSearch.fingerprint(result["text"] ?? "") }
                    reply(id,result)
                } else { reply(id) }
            case "save":
                guard let text = args.first as? String, args.count == 3, let saveAs = args[1] as? Bool, let plan = args[2] as? [String:Any], let sources = plan["sources"] as? [String], let issue = plan["issue"] as? String else { reply(id,error:"无效保存请求"); return }
                var url = current, copyImages = false
                if url == nil || saveAs {
                    let panel = NSSavePanel(); panel.allowedFileTypes = ["md"]; panel.nameFieldStringValue = current?.lastPathComponent ?? "未命名.md"
                    let copy = NSButton(checkboxWithTitle:"同时复制本地相对图片（保留路径，不覆盖不同内容）",target:nil,action:nil)
                    copy.state = .on; copy.frame = NSRect(x:0,y:0,width:430,height:28)
                    if current != nil { panel.accessoryView = copy }
                    guard panel.runModal() == .OK else { reply(id); return }
                    url = panel.url; copyImages = current != nil && copy.state == .on
                }
                guard let url else { reply(id); return }
                let changedDirectory = current.map { $0.deletingLastPathComponent().resolvingSymlinksInPath() != url.deletingLastPathComponent().resolvingSymlinksInPath() } ?? false
                let status: String
                if copyImages && changedDirectory, let current {
                    guard issue.isEmpty else { throw ImageAssets.failure(issue) }
                    status = try ImageTransfer(from:current,to:url,sources:sources).save(text,store:store)
                } else {
                    status = try store.save(text,to:url) ?? (changedDirectory && (!sources.isEmpty || !issue.isEmpty) ? "已另存文档，未复制图片，请核对相对链接" : "已保存")
                }
                remember(url)
                if images.document != current { images.setDocument(current) }
                updateWatches(force:true); dirty = false; window.isDocumentEdited = false; window.title = url.lastPathComponent
                var result = payload(text); result["saveStatus"] = status; reply(id,result)
            case "importImages":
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
                UserDefaults.standard.set(["root":root,"paths":paths],forKey:"workspaceExpansion")
                reply(id,true)
            case "restoreWorkspace":
                guard let path = UserDefaults.standard.string(forKey:"lastWorkspacePath"),
                      path.hasPrefix("/"), path.rangeOfCharacter(from:.controlCharacters) == nil else { reply(id); return }
                var result = try workspace.select(URL(fileURLWithPath:path))
                if let saved = UserDefaults.standard.dictionary(forKey:"workspaceExpansion"),
                   saved["root"] as? String == workspace.root?.path, let paths = saved["paths"] as? [String] {
                    result["expanded"] = paths
                }
                updateWatches(); reply(id,result)
            case "closeWorkspace":
                UserDefaults.standard.removeObject(forKey:"lastWorkspacePath")
                UserDefaults.standard.removeObject(forKey:"workspaceExpansion")
                workspace.close(); updateWatches(force:true); reply(id,true)
            case "folder":
                let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
                guard panel.runModal() == .OK, let url = panel.url else { reply(id); return }
                let result = try workspace.select(url)
                UserDefaults.standard.set(workspace.root!.path,forKey:"lastWorkspacePath")
                UserDefaults.standard.removeObject(forKey:"workspaceExpansion")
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
                guard let root = workspace.root, let query = args.first as? String, args.count == 2, let matchCase = args[1] as? Bool else { reply(id,error:"请先打开工作空间并输入搜索文本。"); return }
                DispatchQueue.global(qos:.userInitiated).async {
                    do {
                        let result = try WorkspaceSearch.search(root:root,query:query,caseSensitive:matchCase)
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
            case "fileState":
                reply(id,["path":current?.path ?? "", "state":store.externalState()])
            case "reload":
                guard let path = args.first as? String, let current, current.path == path else { reply(id,error:"当前文档已切换"); return }
                guard mayDiscard() else { reply(id); return }
                reply(id,try document(current))
            case "rename":
                guard let current else { reply(id,error:"请先保存文档。"); return }
                guard !dirty else { reply(id,error:"请先保存修改，再重命名。"); return }
                let panel = NSAlert(); panel.messageText = "重命名当前文件"
                panel.informativeText = "仅修改文件名，保留扩展名。现有图片附件路径保持不变。"
                let input = NSTextField(string:current.lastPathComponent); input.frame = NSRect(x:0,y:0,width:320,height:24)
                panel.accessoryView = input; panel.addButton(withTitle:"重命名"); panel.addButton(withTitle:"取消")
                panel.window.initialFirstResponder = input
                guard panel.runModal() == .alertFirstButtonReturn else { reply(id); return }
                let renamed = try store.rename(input.stringValue)
                remember(renamed,replacing:current)
                images.setDocument(renamed); updateWatches(force:true); window.title = renamed.lastPathComponent
                reply(id,payload(store.savedText))
            case "pdf", "print":
                guard pendingPrint == nil else { reply(id,error:"已有打印操作正在进行。"); return }
                let info = NSPrintInfo.shared.copy() as! NSPrintInfo
                info.horizontalPagination = .fit
                info.verticalPagination = .automatic
                info.isVerticallyCentered = false
                let title = current?.deletingPathExtension().lastPathComponent ?? "未命名"
                var destination: URL?
                if method == "pdf" {
                    let panel = NSSavePanel(); panel.allowedFileTypes = ["pdf"]; panel.nameFieldStringValue = title + ".pdf"
                    guard panel.runModal() == .OK, let url = panel.url else { reply(id,false); return }
                    destination = url
                }
                // Render to a unique temporary file before replacing any existing PDF.
                let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
                if destination != nil {
                    info.jobDisposition = .save
                    info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = temporary
                }
                let operation = web.printOperation(with:info)
                // WebKit can supply a zero-sized printing view, yielding blank PDF pages.
                operation.view?.frame = web.bounds
                operation.jobTitle = title
                operation.showsPrintPanel = destination == nil
                operation.canSpawnSeparateThread = true
                pendingPrint = (id,destination,temporary)
                operation.runModal(for:window,delegate:self,didRun:#selector(printFinished(_:success:contextInfo:)),contextInfo:nil)
            default: reply(id,error:"未知操作")
            }
        } catch { reply(id,error:error.localizedDescription) }
    }
}
let app = NSApplication.shared
let delegate = EditorApp()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
