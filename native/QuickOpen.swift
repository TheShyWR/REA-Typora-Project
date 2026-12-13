import Cocoa
import Darwin

/// The web picker only returns an opaque ID from its own snapshot.
final class QuickOpen {
    let undoManager = UndoManager()

    struct File {
        let url: URL
        let device: dev_t
        let inode: ino_t

        init?(_ url: URL) {
            var info = stat()
            guard lstat(url.path,&info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
            self.url = url; device = info.st_dev; inode = info.st_ino
        }

        func validate(in root: URL) throws -> URL {
            let fresh = URL(fileURLWithPath:url.path)
            guard fresh.pathComponents.starts(with:root.pathComponents),
                  fresh.resolvingSymlinksInPath().standardizedFileURL.path == url.path,
                  let now = File(fresh), now.device == device, now.inode == inode else {
                throw ImageAssets.failure("文件已移动、删除或被替换，请重新快速打开。")
            }
            return fresh
        }
    }

    private enum Target {
        case tab(String)
        case recent(URL)
        case file(File)
    }
    let root: URL?
    private var targets = [String:Target]()
    private var listed = [String:String]()
    private var scan: Task<([File],String),Error>?

    init(root: URL?) { self.root = root }
    func cancel() { scan?.cancel() }

    private func row(_ target: Target, _ name: String, _ path: String, _ label: String) -> [String:String] {
        let id = UUID().uuidString
        targets[id] = target
        return ["id":id,"name":name,"path":path,"label":label]
    }

    func initial(_ editors: [EditorWindow], recent: [URL], current: EditorWindow) -> [[String:String]] {
        var rows = [[String:String]]()
        for (index,editor) in editors.enumerated() {
            let url = editor.current ?? editor.pending
            let name = url?.lastPathComponent ?? editor.store.displayName
            let path = url?.deletingLastPathComponent().path ?? "文稿 " + String(index+1)
            let label = (editor === current ? "当前" : "已打开") + (editor.dirty ? " · 未保存" : "")
            let item = row(.tab(editor.images.token),name,path,label)
            if let url { listed[url.standardizedFileURL.path] = item["id"] }
            rows.append(item)
        }
        for url in recent where listed[url.standardizedFileURL.path] == nil {
            let item = row(.recent(url),url.lastPathComponent,url.deletingLastPathComponent().path,"最近")
            listed[url.standardizedFileURL.path] = item["id"]
            rows.append(item)
        }
        return rows
    }

    // Enumerate names only. The content-search reader has separate byte and encoding limits.
    static func files(in root: URL) throws -> ([File],String) {
        let keys: Set<URLResourceKey> = [.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.isPackageKey]
        var skipped = 0, files = [File](), limit = ""
        guard root.resolvingSymlinksInPath().standardizedFileURL.path == root.path,
              try root.resourceValues(forKeys:keys).isDirectory == true,
              let items = FileManager.default.enumerator(at:root,includingPropertiesForKeys:Array(keys),
                  options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{ _,_ in skipped += 1; return true }) else {
            throw ImageAssets.failure("无法读取快速打开目录。")
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        for (index,item) in items.enumerated() {
            try Task.checkCancellation()
            if index >= 10000 || files.count >= 1000 || ProcessInfo.processInfo.systemUptime >= deadline {
                limit = "已到扫描上限，请缩小工作空间"; break
            }
            guard let url = item as? URL, let info = try? url.resourceValues(forKeys:keys) else { skipped += 1; continue }
            guard info.isRegularFile == true, info.isSymbolicLink != true, info.isPackage != true,
                  ["md","markdown","txt"].contains(url.pathExtension.lowercased()) else { continue }
            // Enumeration can return /private/tmp for a root standardized to /tmp.
            guard let file = File(url.standardizedFileURL) else { skipped += 1; continue }
            files.append(file)
        }
        if skipped > 0 { limit += " 跳过 \(skipped) 项" }
        return (files.sorted { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending },limit)
    }

    @MainActor func results() async throws -> [String:Any] {
        guard let root else { return ["rows":[],"notice":""] }
        let task = Task.detached(priority:.userInitiated) { try Self.files(in:root) }
        scan = task
        let (files,notice) = try await task.value
        var rows = [[String:String]]()
        for file in files {
            if let id = listed[file.url.path] {
                // A recent result in the scan must pass the same identity check.
                if case .recent = targets[id] { targets[id] = .file(file) }
                continue
            }
            rows.append(row(.file(file),file.url.lastPathComponent,file.url.deletingLastPathComponent().path,""))
        }
        return ["rows":rows,"notice":notice]
    }

    func select(_ id: String, from source: EditorWindow) throws {
        let owner = source.owner
        let stale = ImageAssets.failure("列表已变化，请重新快速打开。")
        guard let target = targets[id], owner.canNavigate(from:source) else { throw stale }
        let url: URL
        switch target {
        case .tab(let token):
            guard let editor = owner.editors.first(where:{ $0.images.token == token }) else { throw stale }
            editor.activate()
            return
        case .recent(let recent):
            guard owner.recent.contains(recent.path), File(recent) != nil else {
                throw ImageAssets.failure("最近文件已移除或不可用，请重新选择。")
            }
            url = recent
        case .file(let file):
            guard let root, root == source.quickRoot else { throw stale }
            url = try file.validate(in:root)
        }
        try owner.openQuick(url,from:source)
    }

    func headingSource(_ id: String, from source: EditorWindow) throws -> String {
        guard case .file(let file) = targets[id], let root, root == source.quickRoot,
              source.owner.canNavigate(from:source) else { throw ImageAssets.failure("文件列表已变化，请重新选择。") }
        let url = try file.validate(in:root)
        let handle = try FileHandle(forReadingFrom:url)
        defer { try? handle.close() }
        let limit = 2 * 1024 * 1024
        let data = try handle.read(upToCount:limit + 1) ?? Data()
        guard data.count <= limit else { throw ImageAssets.failure("文件超过 2 MiB，请手动填写标题片段。") }
        return try DocumentStore.decode(data)
    }
}

extension EditorWindow {
    var quickRoot: URL? {
        workspace.root ?? current?.deletingLastPathComponent().standardizedFileURL
    }
}
