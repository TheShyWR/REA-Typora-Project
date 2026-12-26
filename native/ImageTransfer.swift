import Foundation
import Darwin

/// Preserve Markdown bytes by copying referenced images to the same relative paths.
final class ImageTransfer {
    private let target: URL
    private let root: URL
    private var originals: [(URL,Data)] = []
    private var entries: [(URL,Data)] = []
    private var reused: [(URL,Data)] = []
    private var createdFiles: [(url:URL, device:dev_t, inode:ino_t, expected:Data)] = []
    private var createdDirectories: [URL] = []
    private let fm = FileManager.default
    init(from original: URL, to target: URL, sources: [String]) throws {
        self.target = target
        root = target.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let originalRoot = original.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let images = ImageAssets()
        images.setDocument(originalRoot.appendingPathComponent(original.lastPathComponent))
        let prefix = originalRoot.path == "/" ? "/" : originalRoot.path + "/"
        var seen = Set<String>(), total = 0
        for source in sources {
            // Remote/data/absolute links retain their existing meaning and are not fetched.
            if source.hasPrefix("/") || URLComponents(string:source)?.scheme != nil { continue }
            let local = try images.resolve(source,token:images.token)
            let resolved = local.resolvingSymlinksInPath().standardizedFileURL
            guard resolved.path.hasPrefix(prefix) else { throw Self.failure("图片位于原文档目录之外，未复制：" + source) }
            // Reject symlink components instead of changing a relative link's meaning.
            let parts = URL(fileURLWithPath:local.path).standardizedFileURL.pathComponents
            let base = originalRoot.pathComponents
            guard parts.starts(with:base), parts.count > base.count else { throw Self.failure("无法安全解析相对图片：" + source) }
            let relative = parts.dropFirst(base.count)
            var origin = originalRoot, destination = root
            for part in relative {
                origin.appendPathComponent(part); destination.appendPathComponent(part)
                try rejectSymlink(origin); try rejectSymlink(destination)
            }
            guard destination.standardizedFileURL != target.resolvingSymlinksInPath().standardizedFileURL else { throw Self.failure("图片目标与文档文件同名，未保存。") }
            guard seen.insert(destination.path).inserted else { continue }
            let data: Data
            do { data = try ImageAssets.inspect(resolved).0 }
            catch { throw Self.failure("无法复制图片 " + source + "（" + resolved.path + "）：" + error.localizedDescription) }
            originals.append((resolved,data))
            total += data.count
            guard total <= 100 * 1024 * 1024 else { throw Self.failure("一次另存为的本地图片总大小不能超过 100 MB。") }
            if fm.fileExists(atPath:destination.path) {
                guard (try? Data(contentsOf:destination)) == data else { throw Self.failure("目标存在同名但内容不同的图片，未覆盖：" + relative.joined(separator:"/")) }
                reused.append((destination,data))
            } else { entries.append((destination,data)) }
        }
    }
    private static func failure(_ text: String) -> NSError { NSError(domain:"ImageTransfer",code:1,userInfo:[NSLocalizedDescriptionKey:text]) }
    private func rejectSymlink(_ url: URL) throws {
        if (try? url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) == true {
            throw Self.failure("图片路径包含符号链接，未复制：" + url.lastPathComponent)
        }
    }
    private func makeParents(_ directory: URL) throws {
        var current = root
        for part in directory.pathComponents.dropFirst(root.pathComponents.count) {
            current.appendPathComponent(part)
            try rejectSymlink(current)
            if !fm.fileExists(atPath:current.path) {
                try fm.createDirectory(at:current,withIntermediateDirectories:false)
                createdDirectories.append(current)
            }
        }
    }
    func save(_ text: String, store: DocumentStore, exclusive: Bool = false) throws -> String {
        do {
            for (destination,data) in entries {
                try makeParents(destination.deletingLastPathComponent())
                let fd = Darwin.open(destination.path,O_WRONLY | O_CREAT | O_EXCL,0o644)
                guard fd >= 0 else { throw Self.failure("无法创建图片，未覆盖目标：" + destination.lastPathComponent) }
                let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
                var identity = stat()
                guard fstat(fd,&identity) == 0 else { throw Self.failure("无法核对新附件标识，请核对：" + destination.path) }
                createdFiles.append((destination,identity.st_dev,identity.st_ino,data))
                try handle.write(contentsOf:data); try handle.close()
            }
            for (file,expected) in originals {
                guard file.resolvingSymlinksInPath().standardizedFileURL.path == file.path,
                      (try? ImageAssets.inspect(file).0) == expected else { throw Self.failure("原附件在提交前变化，已停止保存：" + file.path) }
            }
            for (file,expected) in reused + entries {
                guard file.resolvingSymlinksInPath().standardizedFileURL.path == file.path,
                      (try? Data(contentsOf:file)) == expected else { throw Self.failure("目标附件在提交前变化，已停止保存：" + file.path) }
            }
            let warning = try store.save(text,to:target,exclusive:exclusive)
            if let warning { return warning }
            let summary = "复制 \(entries.count) 张图片，复用 \(reused.count) 张同内容图片"
            if exclusive { return summary }
            return entries.isEmpty && reused.isEmpty ? "已保存" : "已另存为，" + summary
        } catch {
            var remaining = [String]()
            for file in createdFiles.reversed() {
                var info = stat()
                guard lstat(file.url.path,&info) == 0 else {
                    if errno != ENOENT { remaining.append(file.url.path) }
                    continue
                }
                guard file.url.resolvingSymlinksInPath().standardizedFileURL.path == file.url.path,
                      info.st_dev == file.device, info.st_ino == file.inode,
                      (try? Data(contentsOf:file.url)) == file.expected else { remaining.append(file.url.path); continue }
                do { try fm.removeItem(at:file.url) } catch { remaining.append(file.url.path) }
            }
            for directory in createdDirectories.reversed() {
                do {
                    if directory.resolvingSymlinksInPath().standardizedFileURL.path == directory.path,
                       try fm.contentsOfDirectory(atPath:directory.path).isEmpty { try fm.removeItem(at:directory) }
                } catch { remaining.append(directory.path) }
            }
            if !remaining.isEmpty { throw Self.failure(error.localizedDescription + "；请核对目标附件：" + remaining.joined(separator:"\n")) }
            throw error
        }
    }
}

extension ImageTransfer {
    // Only images inside the original document's directory tree are copied.
    // Other relative images stay where they are and the front end rebases their URLs.
    static func copiedMoveSources(_ sources: [String], from document: URL) throws -> [String] {
        let parent = document.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let prefix = parent.path == "/" ? "/" : parent.path + "/"
        let images = ImageAssets()
        images.setDocument(document)
        return try sources.filter { source in
            guard !source.isEmpty, !source.hasPrefix("#"), !source.hasPrefix("?"),
                  !source.hasPrefix("/"), URLComponents(string:source)?.scheme == nil else { return false }
            return try images.resolve(source,token:images.token).path.hasPrefix(prefix)
        }
    }
}
