import Foundation
import Darwin

/// Lists only the expanded directory; document access stays inside the selected root.
final class Workspace {
    private(set) var root: URL?
    private(set) var observedDirectories = Set<URL>()
    private let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey]
    private static let extensions: Set<String> = ["md", "markdown", "txt"]
    private func failure(_ message: String) -> NSError {
        NSError(domain:"Workspace",code:1,userInfo:[NSLocalizedDescriptionKey:message])
    }
    func select(_ url: URL) throws -> [String:Any] {
        let selected = url.resolvingSymlinksInPath().standardizedFileURL
        let result = try listing(selected)
        root = selected; observedDirectories = [selected]
        return result
    }
    func close() { root = nil; observedDirectories.removeAll() }
    private func inside(_ path: String) throws -> URL {
        guard let root else { throw failure("请先打开工作空间文件夹。") }
        let url = URL(fileURLWithPath:path).standardizedFileURL
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        let prefix = root.path == "/" ? "/" : root.path + "/"
        guard (url.path == root.path || url.path.hasPrefix(prefix)),
              (resolved.path == root.path || resolved.path.hasPrefix(prefix)), url.path == resolved.path else {
            throw failure("该路径不属于当前工作空间，或是符号链接。")
        }
        return url
    }
    func list(_ path: String) throws -> [String:Any] {
        let url = try inside(path)
        let result = try listing(url)
        observedDirectories.insert(url)
        return result
    }
    func document(_ path: String) throws -> URL {
        let url = try inside(path)
        let info = try url.resourceValues(forKeys:keys)
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              Self.extensions.contains(url.pathExtension.lowercased()) else {
            throw failure("请选择当前工作空间中的 Markdown 或文本文件。")
        }
        return url
    }
    // Validate every component before consuming ".." so a symlink cannot disappear in normalization.
    static func linkTarget(_ path: String, from document: URL, root: URL) throws -> URL {
        let invalid = ImageAssets.failure("仅能打开工作空间内的相对文档链接，不能越界或经过符号链接。")
        let source = document.standardizedFileURL
        let base = root.standardizedFileURL
        guard !path.isEmpty, !path.hasPrefix("/"), !path.hasSuffix("/"), !path.contains("?"), !path.contains("#"),
              source.pathComponents.starts(with:base.pathComponents),
              source.resolvingSymlinksInPath().standardizedFileURL.path == source.path,
              base.resolvingSymlinksInPath().standardizedFileURL.path == base.path else { throw invalid }
        var url = source.deletingLastPathComponent()
        let parts = path.components(separatedBy:"/")
        for (i, part) in parts.enumerated() {
            if part == "." { continue }
            if part == ".." {
                guard url.path != base.path else { throw invalid }
                url.deleteLastPathComponent()
                continue
            }
            guard let name = part.removingPercentEncoding, !name.isEmpty, !name.hasPrefix("."),
                  !name.contains("/"), !name.contains("\\"), !name.contains(":"),
                  name.rangeOfCharacter(from:.controlCharacters) == nil else { throw invalid }
            url.appendPathComponent(name)
            guard let info = try? url.resourceValues(forKeys:[.isSymbolicLinkKey,.isPackageKey,.isHiddenKey,.isDirectoryKey,.isRegularFileKey]) else {
                throw ImageAssets.failure("未找到链接目标或无法读取：" + url.path)
            }
            guard info.isSymbolicLink != true, info.isPackage != true, info.isHidden != true,
                  i == parts.count - 1 ? info.isRegularFile == true : info.isDirectory == true else { throw invalid }
        }
        guard parts.last != ".", parts.last != "..", extensions.contains(url.pathExtension.lowercased()),
              url.resolvingSymlinksInPath().standardizedFileURL.path == url.path else { throw invalid }
        return url
    }
    func create(in parentPath: String, name: String, directory: Bool) throws -> URL {
        let parent = try inside(parentPath)
        let info = try parent.resourceValues(forKeys:keys)
        guard info.isDirectory == true, info.isPackage != true else { throw failure("请选择普通工作空间目录。") }
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains("\\"), !name.contains(":"),
              name.rangeOfCharacter(from:.controlCharacters) == nil,
              name == name.trimmingCharacters(in:.whitespacesAndNewlines) else { throw failure("请输入有效名称，不包含路径、隐藏前缀或首尾空白。") }
        var filename = name
        if directory {
            guard !["app","bundle","framework","plugin"].contains((name as NSString).pathExtension.lowercased()) else { throw failure("不支持创建应用包目录。") }
        } else {
            if (name as NSString).pathExtension.isEmpty { filename += ".md" }
            guard Self.extensions.contains((filename as NSString).pathExtension.lowercased()) else { throw failure("文档扩展名须为 .md、.markdown 或 .txt。") }
        }
        let target = parent.appendingPathComponent(filename,isDirectory:directory)
        if directory {
            guard Darwin.mkdir(target.path,0o755) == 0 else { throw failure("无法创建文件夹，可能同名项目已存在或目录不可写。") }
        } else {
            try Data().write(to:target,options:.withoutOverwriting)
        }
        return target
    }
    func operationTarget(_ path: String) throws -> URL {
        let url = try inside(path)
        guard url.path != root?.path else { throw failure("不能移动、重命名或删除工作空间根目录。") }
        let info = try url.resourceValues(forKeys:keys)
        guard info.isPackage != true, info.isSymbolicLink != true,
              info.isDirectory == true || info.isRegularFile == true else { throw failure("请选择普通文件或目录。") }
        return url
    }
    func relocationDestination(_ source: URL, to target: URL) throws -> URL {
        let source = try operationTarget(source.path)
        // macOS can standardize an existing /private/tmp parent even when the new child does not exist yet.
        let folder = try inside(target.deletingLastPathComponent().path)
        let destination = try inside(folder.appendingPathComponent(target.lastPathComponent).path)
        let parent = try folder.resourceValues(forKeys:keys)
        guard parent.isDirectory == true, parent.isPackage != true,
              destination.path != root?.path, !destination.path.hasPrefix(source.path + "/") else { throw failure("目标目录无效，不能移入自身。") }
        guard !FileManager.default.fileExists(atPath:destination.path) else { throw failure("目标已存在，未移动：" + destination.path) }
        return destination
    }
    func relocate(_ source: URL, to target: URL) throws {
        let destination = try relocationDestination(source,to:target)
        guard renameatx_np(AT_FDCWD,source.path,AT_FDCWD,destination.path,UInt32(RENAME_EXCL)) == 0 else { throw failure("移动失败：目标已存在、跨磁盘或目录不可写；未覆盖目标。") }
        observedDirectories = [root!]
    }
    private func listing(_ directory: URL) throws -> [String:Any] {
        let info = try directory.resourceValues(forKeys:keys)
        guard info.isDirectory == true, info.isPackage != true else { throw failure("无法展开该文件夹。") }
        let urls = try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles])
        let entries: [(URL,Bool)] = urls.compactMap { entry in
            let url = entry.standardizedFileURL
            guard let item = try? url.resourceValues(forKeys:keys), item.isSymbolicLink != true, item.isPackage != true else { return nil }
            if item.isDirectory == true { return (url,true) }
            if item.isRegularFile == true, Self.extensions.contains(url.pathExtension.lowercased()) { return (url,false) }
            return nil
        }.sorted { a,b in
            if a.1 != b.1 { return a.1 }
            return a.0.lastPathComponent.localizedStandardCompare(b.0.lastPathComponent) == .orderedAscending
        }
        return ["path":directory.path,"name":directory.lastPathComponent,"entries":entries.map { url,isDirectory in
            ["name":url.lastPathComponent,"path":url.path,"directory":isDirectory] as [String:Any]
        }]
    }
}
