import Foundation
import WebKit

extension EditorWindow {
    @MainActor func requestMovePlan(_ expression: String, arguments: [String:Any]) async throws -> Any? {
        // Keep the parser's file and line diagnostic when passing an error across WebKit.
        let script = "try { return " + expression + " } catch (error) { return {issue: String(error.message || error)} }"
        let result = try await web.callAsyncJavaScript(script,arguments:arguments,in:nil,contentWorld:.page)
        if let issue = (result as? [String:Any])?["issue"] as? String { throw ImageAssets.failure(issue) }
        return result
    }

    @MainActor func prepareWorkspaceMoveReferences(root:URL, source:URL, target:URL, directory:Bool, attachment:Bool = false) async throws -> WorkspaceMoveReferences {
        let documents = try await Task.detached(priority:.userInitiated) {
            try WorkspaceMoveReferences.documents(root:root,source:source,target:target,directory:directory,attachment:attachment)
        }.value
        var results = [[String:Any]](), start = 0, pathCount = 0, pathBytes = 0
        // Limit each message as well as the overall scan; a single document can be 2 MiB.
        while start < documents.count {
            var end = start + 1, total = documents[start].bytes.count
            while end < documents.count && end - start < 16 && total + documents[end].bytes.count <= 2 * 1024 * 1024 {
                total += documents[end].bytes.count; end += 1
            }
            let batch = documents[start..<end].map(\.argument)
            let value = try await requestMovePlan("window.__nativePlanMoveReferences(documents, movedFrom, movedTo, directory, attachment)",
                arguments:["documents":batch,"movedFrom":source.path,"movedTo":target.path,"directory":directory,"attachment":attachment])
            guard let planned = value as? [[String:Any]], planned.count == batch.count else {
                throw ImageAssets.failure("工作空间引用规划响应无效。")
            }
            for doc in planned {
                guard let paths = doc["paths"] as? [[String:String]] else { throw ImageAssets.failure("引用路径清单无效。") }
                pathCount += paths.count
                for path in paths { for value in path.values { pathBytes += value.utf8.count } }
                guard pathCount <= 50000, pathBytes <= 20*1024*1024 else { throw ImageAssets.failure("引用路径清单超出范围，请缩小工作空间。") }
            }
            results.append(contentsOf:planned); start = end
        }
        return try WorkspaceMoveReferences(root:root,source:source,target:target,directory:directory,documents:documents,results:results,attachment:attachment)
    }
}
