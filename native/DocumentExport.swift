import AppKit
import WebKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

enum DocumentExport {
    static func image(_ source: String, assets: ImageAssets, token: String) throws -> String {
        if source.hasPrefix("data:image/"), let comma = source.firstIndex(of:","),
           source[..<comma].hasSuffix(";base64"), source.utf8.count <= 28_000_000,
           let data = Data(base64Encoded:String(source[source.index(after:comma)...])) {
            let type = try ImageAssets.inspect(data)
            return "data:" + ImageAssets.formats[type.identifier]!.1 + ";base64," + data.base64EncodedString()
        }
        guard let folder = assets.document?.deletingLastPathComponent(), !source.isEmpty, !source.hasPrefix("/"),
              URLComponents(string:source)?.scheme == nil else { throw ImageAssets.failure("离线导出需要文档目录内的相对图片：" + String(source.prefix(160))) }
        let path = try assets.resolve(source,token:token).resolvingSymlinksInPath().standardizedFileURL
        let root = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard path.pathComponents.starts(with:root), path.pathComponents.count > root.count else { throw ImageAssets.failure("图片超出文档目录：" + source) }
        let (data,type) = try ImageAssets.inspect(path)
        return "data:" + ImageAssets.formats[type.identifier]!.1 + ";base64," + data.base64EncodedString()
    }

    static func png(_ pdf: Data) throws -> Data {
        guard let provider = CGDataProvider(data:pdf as CFData), let doc = CGPDFDocument(provider), let page = doc.page(at:1), doc.numberOfPages == 1 else { throw ImageAssets.failure("未能取得完整图片页面。") }
        let size = page.getBoxRect(.mediaBox).size
        let w = Int(ceil(size.width)), h = Int(ceil(size.height))
        guard w > 0, h > 0, w <= 16384, h <= 16384, w*h <= 24_000_000,
              let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw ImageAssets.failure("PNG 超出 16384 像素边长或 2400 万像素限制，请使用 PDF。") }
        ctx.setFillColor(gray:1,alpha:1); ctx.fill(CGRect(origin:.zero,size:size)); ctx.drawPDFPage(page)
        let data = NSMutableData()
        guard let image = ctx.makeImage(), let dest = CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil) else { throw ImageAssets.failure("PNG 编码失败。") }
        CGImageDestinationAddImage(dest,image,nil)
        guard CGImageDestinationFinalize(dest) else { throw ImageAssets.failure("PNG 写入失败。") }
        return data as Data
    }

    @MainActor static func writePDF(web: WKWebView, plan: [String:Any], paper: CGSize, title: String?, footer: Bool, to url: URL) async throws {
        guard let width = plan["width"] as? Double, width > 0, width <= 8000,
              let pages = plan["pages"] as? [[String:Any]], !pages.isEmpty, pages.count <= 2000 else { throw ImageAssets.failure("PDF 分页范围无效或超过 2000 页。") }
        let data = NSMutableData()
        var box = CGRect(origin:.zero,size:paper)
        guard let consumer = CGDataConsumer(data:data), let ctx = CGContext(consumer:consumer,mediaBox:&box,nil) else { throw ImageAssets.failure("无法创建 PDF。") }
        func drawPart(_ values: [String:Any], top: CGFloat) async throws -> CGFloat {
            guard let y = values["y"] as? Double, let height = values["height"] as? Double, y >= 0, height > 0, height <= paper.height / 0.75 else { throw ImageAssets.failure("PDF 分页坐标无效。") }
            let config = WKPDFConfiguration(); config.rect = CGRect(x:0,y:y,width:width,height:height)
            let part = try await web.pdf(configuration:config)
            guard let provider = CGDataProvider(data:part as CFData), let doc = CGPDFDocument(provider), let page = doc.page(at:1) else { throw ImageAssets.failure("WebKit 未生成页面。") }
            let target = CGRect(x:36,y:top-height*0.75,width:width*0.75,height:height*0.75)
            ctx.saveGState(); ctx.clip(to:target)
            ctx.concatenate(page.getDrawingTransform(.mediaBox,rect:target,rotate:0,preserveAspectRatio:false))
            ctx.drawPDFPage(page); ctx.restoreGState()
            return target.minY
        }
        func label(_ text: String, y: CGFloat, right: Bool) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[.font:NSFont.systemFont(ofSize:9),.foregroundColor:NSColor.darkGray]))
            let visible = CTLineCreateTruncatedLine(line,paper.width-72,.end,CTLineCreateWithAttributedString(NSAttributedString(string:"…"))) ?? line
            let w = CTLineGetTypographicBounds(visible,nil,nil,nil)
            ctx.textMatrix = .identity; ctx.textPosition = CGPoint(x:right ? paper.width-36-w : 36,y:y); CTLineDraw(visible,ctx)
        }
        for (index, slice) in pages.enumerated() {
            ctx.beginPDFPage(nil)
            var top = paper.height - 36
            if let head = slice["head"] as? [String:Any] { top = try await drawPart(head,top:top) }
            _ = try await drawPart(slice,top:top)
            let y = slice["y"] as! Double, height = slice["height"] as! Double
            for link in plan["links"] as? [[String:Any]] ?? [] {
                guard let href = link["href"] as? String, let x = link["x"] as? Double, let ly = link["y"] as? Double,
                      let w = link["width"] as? Double, let h = link["height"] as? Double, ly >= y, ly < y+height else { continue }
                let area = CGRect(x:36+x*0.75,y:top-(ly-y+h)*0.75,width:w*0.75,height:h*0.75)
                if href.hasPrefix("#"), let target = String(href.dropFirst()).removingPercentEncoding { ctx.setDestination(target as CFString,for:area) }
                else if let u = URL(string:href), ["http","https","mailto"].contains(u.scheme?.lowercased() ?? "") { ctx.setURL(u as CFURL,for:area) }
            }
            for anchor in plan["anchors"] as? [[String:Any]] ?? [] {
                if let id = anchor["id"] as? String, let ay = anchor["y"] as? Double, ay >= y, ay < y+height {
                    ctx.addDestination(id as CFString,at:CGPoint(x:36,y:top-(ay-y)*0.75))
                }
            }
            if let title { label(title,y:paper.height-24,right:false) }
            if footer { label("\(index+1) / \(pages.count)",y:18,right:true) }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        try (data as Data).write(to:url,options:.atomic)
    }

    static var pandoc: URL? {
        ["/opt/homebrew/bin/pandoc","/usr/local/bin/pandoc"].first(where:FileManager.default.isExecutableFile(atPath:)).map { URL(fileURLWithPath:$0) }
    }
    static func word(html: String, executable: URL) throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at:folder) }
        let input = folder.appendingPathComponent("input.html"), output = folder.appendingPathComponent("output.docx")
        try Data(html.utf8).write(to:input)
        let process = Process(); process.executableURL = executable; process.currentDirectoryURL = folder
        process.arguments = ["--sandbox","--from=html","--to=docx","--fail-if-warnings","--output",output.path,input.path]
        let log = folder.appendingPathComponent("diagnostic.txt")
        try Data().write(to:log)
        let errors = try FileHandle(forUpdating:log); defer { try? errors.close() }
        process.standardError = errors
        try process.run(); process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            try errors.seek(toOffset:0)
            let message = String(decoding:try errors.read(upToCount:2048) ?? Data(),as:UTF8.self)
            throw ImageAssets.failure("Pandoc 转换失败（退出码 \(process.terminationStatus)），目标未写入。" + message)
        }
        return try Data(contentsOf:output)
    }
}
