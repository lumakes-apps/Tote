import AppKit
import PDFKit
import UniformTypeIdentifiers

/// 把多個 PDF 和圖片依暫存框裡的順序合併成一份 PDF；單張圖片就是轉成一頁的 PDF。
struct MergePDFAction: ToteAction {
    let id = "pdf.merge"
    let name = "合併成 PDF"
    let shortName = "合併 PDF"
    let summary = "把 PDF 和圖片依暫存框裡的順序合併成一份 PDF，每張圖片一頁。"
    let icon = "file-pdf"
    let acceptedTypes: [UTType] = [.pdf, .image]

    /// 只有一份 PDF 沒什麼好合併；至少兩個檔案，或裡面有圖片要轉
    func accepts(_ urls: [URL]) -> Bool {
        allConform(urls) && (urls.count >= 2 || urls.contains { $0.contentType?.conforms(to: .image) == true })
    }

    private static let pageSizes = [
        ActionChoice(id: "image", title: "依圖片大小"),
        ActionChoice(id: "a4", title: "A4"),
        ActionChoice(id: "letter", title: "Letter"),
    ]

    var settings: [ActionSetting] {
        [ActionSetting(key: "pageSize", title: "圖片的頁面大小", kind: .picker(Self.pageSizes),
                       defaultValue: .string("image"))]
    }

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let pageSize = context.options.string("pageSize") ?? "image"
        let merged = PDFDocument()
        for (index, input) in inputs.enumerated() {
            try Task.checkCancellation()
            context.report(file: index, of: inputs.count, fraction: 0)
            if input.contentType?.conforms(to: .pdf) == true {
                guard let document = PDFDocument(url: input) else { throw ActionError.failed(input) }
                if document.isLocked {
                    throw ActionError.message("「\(input.lastPathComponent)」有密碼保護，無法合併。")
                }
                for pageIndex in 0..<document.pageCount {
                    if let page = document.page(at: pageIndex) { merged.insert(page, at: merged.pageCount) }
                }
            } else {
                guard let image = NSImage(contentsOf: input),
                      let page = Self.page(for: image, size: pageSize)
                else { throw ActionError.failed(input) }
                merged.insert(page, at: merged.pageCount)
            }
        }
        let base = inputs[0].deletingPathExtension().lastPathComponent
        let output = try Inbox.newFolder().appending(path: inputs.count > 1 ? "\(base)-合併.pdf" : "\(base).pdf")
        guard merged.write(to: output) else { throw ActionError.message("無法寫出 PDF。") }
        return [output]
    }

    private static func page(for image: NSImage, size: String) -> PDFPage? {
        let box: CGRect? = switch size {
        case "a4": CGRect(x: 0, y: 0, width: 595, height: 842)
        case "letter": CGRect(x: 0, y: 0, width: 612, height: 792)
        default: nil
        }
        guard let box else { return PDFPage(image: image) }
        // 橫的圖片用橫向頁面
        let landscape = image.size.width > image.size.height
        let media = landscape ? CGRect(x: 0, y: 0, width: box.height, height: box.width) : box
        return PDFPage(image: image, options: [.mediaBox: NSValue(rect: media), .upscaleIfSmaller: false])
    }
}

/// PDF 每一頁轉成一張圖片
struct PDFToImagesAction: ToteAction {
    let id = "pdf.toImages"
    let name = "PDF 轉圖片"
    let shortName = "轉圖片"
    let summary = "把 PDF 的每一頁轉成一張圖片。"
    let icon = "file-image"
    let acceptedTypes: [UTType] = [.pdf]

    func choices(for inputs: [URL]) -> [ActionChoice] {
        [ActionChoice(id: UTType.png.identifier, title: "轉成 PNG"),
         ActionChoice(id: UTType.jpeg.identifier, title: "轉成 JPEG")]
    }

    private static let resolutions = [
        ActionChoice(id: "72", title: "72 dpi（螢幕預覽）"),
        ActionChoice(id: "144", title: "144 dpi（清楚）"),
        ActionChoice(id: "300", title: "300 dpi（列印）"),
    ]

    var settings: [ActionSetting] {
        [ActionSetting(key: "dpi", title: "解析度", kind: .picker(Self.resolutions), defaultValue: .string("144"))]
    }

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let type = choice.flatMap { UTType($0.id) } ?? .png
        let ext = type == .jpeg ? "jpg" : "png"
        let scale = (Double(context.options.string("dpi") ?? "144") ?? 144) / 72
        let folder = try Inbox.newFolder()
        do {
            var outputs: [URL] = []
            for (fileIndex, input) in inputs.enumerated() {
                guard let document = PDFDocument(url: input), !document.isLocked else { throw ActionError.failed(input) }
                let base = input.deletingPathExtension().lastPathComponent
                for pageIndex in 0..<document.pageCount {
                    try Task.checkCancellation()
                    context.report(file: fileIndex, of: inputs.count,
                                   fraction: Double(pageIndex) / Double(max(document.pageCount, 1)))
                    guard let page = document.page(at: pageIndex),
                          let image = Self.render(page, scale: scale)
                    else { throw ActionError.failed(input) }
                    let name = document.pageCount == 1 ? base : "\(base)-\(pageIndex + 1)"
                    let output = folder.appending(path: "\(name).\(ext)")
                    guard let destination = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil)
                    else { throw ActionError.failed(input) }
                    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
                    guard CGImageDestinationFinalize(destination) else { throw ActionError.failed(input) }
                    outputs.append(output)
                }
            }
            return outputs
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// 白底畫出一頁，考慮頁面旋轉
    static func render(_ page: PDFPage, scale: Double) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        let rotated = page.rotation % 180 != 0
        let size = CGSize(width: (rotated ? bounds.height : bounds.width) * scale,
                          height: (rotated ? bounds.width : bounds.height) * scale)
        guard let context = CGContext(data: nil, width: Int(size.width.rounded()), height: Int(size.height.rounded()),
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: context)
        return context.makeImage()
    }
}

/// 用 BentoPDF（bentopdf.com，在瀏覽器裡處理 PDF、不上傳）打開工具頁。
/// BentoPDF 沒有從外部帶檔案進去的方法，所以只打開頁面，並選取這些檔案，讓使用者一次拖進網頁。
struct BentoPDFAction: ToteAction {
    let id = "pdf.bentopdf"
    let name = "BentoPDF"
    let summary = "在瀏覽器打開 BentoPDF 的工具頁（合併、壓縮、分割、編輯…），再把檔案從暫存框拖進網頁。"
    let icon = "browser"
    let acceptedTypes: [UTType] = [.pdf]
    let selectsInputsAfterRun = true

    static let baseURL = URL(string: "https://www.bentopdf.com/zh-TW")!
    static let askEveryTime = "ask"
    static let home = "home"

    /// 工具 id 就是 BentoPDF 的網址路徑；merge 要兩個以上的 PDF 才列出
    static let tools = [
        ActionChoice(id: "merge-pdf", title: "合併 PDF"),
        ActionChoice(id: "compress-pdf", title: "壓縮 PDF"),
        ActionChoice(id: "split-pdf", title: "分割 PDF"),
        ActionChoice(id: "edit-pdf", title: "編輯 PDF"),
        ActionChoice(id: "organize-pdf", title: "整理頁面"),
        ActionChoice(id: "pdf-multi-tool", title: "多功能工具"),
        ActionChoice(id: home, title: "打開首頁"),
    ]

    static func tools(for inputs: [URL]) -> [ActionChoice] {
        tools.filter { $0.id != "merge-pdf" || inputs.count >= 2 }
    }

    static func url(for tool: String) -> URL {
        tool == home ? baseURL : baseURL.appending(path: tool)
    }

    var settings: [ActionSetting] {
        [ActionSetting(key: "defaultTool", title: "點一下直接用",
                       kind: .picker([ActionChoice(id: Self.askEveryTime, title: "每次選擇")] + Self.tools),
                       defaultValue: .string(Self.askEveryTime))]
    }

    /// 設定的預設工具（這些檔案用得了的話）
    private func defaultTool(for inputs: [URL], options: ActionOptions) -> ActionChoice? {
        let id = options.string("defaultTool") ?? Self.askEveryTime
        return Self.tools(for: inputs).first { $0.id == id }
    }

    /// 有設定預設工具就直接打開；否則列出工具
    func choices(for inputs: [URL]) -> [ActionChoice] {
        defaultTool(for: inputs, options: ActionSettingsStore.options(for: self)) == nil ? Self.tools(for: inputs) : []
    }

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        guard let tool = choice ?? defaultTool(for: inputs, options: context.options)
        else { throw ActionError.message("請選擇要打開的 BentoPDF 工具。") }
        let opened = await MainActor.run { NSWorkspace.shared.open(Self.url(for: tool.id)) }
        guard opened else { throw ActionError.message("無法打開瀏覽器。") }
        context.notify(inputs.count > 1 ? "已打開 BentoPDF，把選取的 \(inputs.count) 個檔案拖進網頁" : "已打開 BentoPDF，把檔案拖進網頁")
        return []
    }
}
