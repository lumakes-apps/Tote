import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 壓縮圖片，做法參考 Squoosh：每種格式交給目前最好的開源壓縮工具，選項也一樣開放出來。
///
/// - JPEG：MozJPEG（同樣畫質檔案小很多），可設漸進式、色彩取樣
/// - PNG：pngquant 減少顏色 + OxiPNG 無損整理
/// - WebP：cwebp；AVIF：avifenc
/// - 縮小尺寸用 vImage 高品質重新取樣，顏色統一轉成 sRGB
///
/// 工具沒裝就改用 macOS 內建的 ImageIO（WebP 除外，系統寫不出來）。
/// 會移除位置、相機等中繼資料（和 Squoosh 一樣）。
struct CompressImageAction: ToteAction {
    let id = "image.compress"
    let name = "壓縮圖片"
    let shortName = "壓縮"
    let summary = "縮小圖片檔案大小，用和 Squoosh 相同的壓縮工具。產生新檔案，原檔不動，並移除位置、相機等資訊。"
    let icon = "arrow.down.right.and.arrow.up.left.circle"
    let acceptedTypes: [UTType] = [.image]

    var statusMessage: String? {
        let parts = ImageTool.allCases.map { "\($0.title) \($0.isInstalled ? "✓" : "✗")" }
        let missing = ImageTool.allCases.filter { !$0.isInstalled }
        var text = parts.joined(separator: "　")
        if !missing.isEmpty {
            text += "\n沒裝的會改用系統內建（WebP 無法輸出）。安裝：brew install "
                + missing.map(\.formula).joined(separator: " ")
        }
        return text
    }

    // MARK: 設定

    private static let formats = [
        ActionChoice(id: "same", title: "維持原格式"),
        ActionChoice(id: "jpeg", title: "JPEG"),
        ActionChoice(id: "webp", title: "WebP"),
        ActionChoice(id: "avif", title: "AVIF"),
        ActionChoice(id: "png", title: "PNG"),
    ]

    private static let edges = [
        ActionChoice(id: "0", title: "不縮小"),
        ActionChoice(id: "3840", title: "最長邊 3840（4K）"),
        ActionChoice(id: "2560", title: "最長邊 2560"),
        ActionChoice(id: "1920", title: "最長邊 1920"),
        ActionChoice(id: "1280", title: "最長邊 1280"),
    ]

    var settings: [ActionSetting] {
        [
            ActionSetting(key: "format", title: "輸出格式", kind: .picker(Self.formats),
                          defaultValue: .string("same"), section: "輸出"),
            ActionSetting(key: "maxEdge", title: "尺寸", kind: .picker(Self.edges),
                          defaultValue: .string("2560"), section: "輸出"),
            ActionSetting(key: "pngToJPEG", title: "維持原格式時，沒有透明度的 PNG 改存 JPEG", kind: .toggle,
                          defaultValue: .bool(false), section: "輸出"),

            ActionSetting(key: "jpegQuality", title: "品質（JPEG、HEIC）", kind: .slider(0.4...0.95, step: 0.05, percent: true),
                          defaultValue: .number(0.75), section: "JPEG"),
            ActionSetting(key: "jpegProgressive", title: "漸進式載入（網頁上先模糊後清楚）", kind: .toggle,
                          defaultValue: .bool(true), section: "JPEG"),
            ActionSetting(key: "jpegSubsampling", title: "色彩取樣", kind: .picker([
                ActionChoice(id: "420", title: "省空間（4:2:0）"),
                ActionChoice(id: "444", title: "彩色文字較銳利（4:4:4）"),
            ]), defaultValue: .string("420"), section: "JPEG"),

            ActionSetting(key: "pngReduceColors", title: "減少顏色（截圖、圖示可以小一半以上）", kind: .toggle,
                          defaultValue: .bool(true), section: "PNG"),
            ActionSetting(key: "pngColors", title: "最多顏色數", kind: .picker([
                ActionChoice(id: "256", title: "256 色"),
                ActionChoice(id: "128", title: "128 色"),
                ActionChoice(id: "64", title: "64 色"),
                ActionChoice(id: "32", title: "32 色"),
            ]), defaultValue: .string("256"), section: "PNG"),
            ActionSetting(key: "pngEffort", title: "無損整理強度", kind: .picker([
                ActionChoice(id: "2", title: "快速"),
                ActionChoice(id: "4", title: "平衡"),
                ActionChoice(id: "max", title: "最小（較慢）"),
            ]), defaultValue: .string("2"), section: "PNG"),

            ActionSetting(key: "webpQuality", title: "品質", kind: .slider(0.4...0.95, step: 0.05, percent: true),
                          defaultValue: .number(0.75), section: "WebP"),
            ActionSetting(key: "webpLossless", title: "無損（完全不損畫質，檔案較大）", kind: .toggle,
                          defaultValue: .bool(false), section: "WebP"),
            ActionSetting(key: "webpEffort", title: "壓縮強度", kind: .picker([
                ActionChoice(id: "2", title: "快速"),
                ActionChoice(id: "4", title: "平衡"),
                ActionChoice(id: "6", title: "最小（較慢）"),
            ]), defaultValue: .string("4"), section: "WebP"),

            ActionSetting(key: "avifQuality", title: "品質", kind: .slider(0.3...0.95, step: 0.05, percent: true),
                          defaultValue: .number(0.6), section: "AVIF"),
            ActionSetting(key: "avifSpeed", title: "速度", kind: .picker([
                ActionChoice(id: "8", title: "快速"),
                ActionChoice(id: "6", title: "平衡"),
                ActionChoice(id: "3", title: "最小（較慢）"),
            ]), defaultValue: .string("6"), section: "AVIF"),
        ]
    }

    // MARK: 執行

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let options = context.options
        let folder = try Inbox.newFolder()
        let scratch = FileManager.default.temporaryDirectory.appending(path: "tote-compress-\(Inbox.shortID())")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        var outputs: [URL] = []
        var before: Int64 = 0, after: Int64 = 0
        do {
            for (index, input) in inputs.enumerated() {
                try Task.checkCancellation()
                context.report(file: index, of: inputs.count, fraction: 0)
                let decoded = try ImagePipeline.decode(input, maxEdge: Int(options.string("maxEdge") ?? "2560") ?? 0)
                let format = Self.outputFormat(for: input, hasAlpha: decoded.hasAlpha, options: options)
                let output = folder.appending(path: "\(input.deletingPathExtension().lastPathComponent)-壓縮.\(format.ext)")
                let work = scratch.appending(path: "\(index)")
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

                try await Self.encode(decoded, as: format, to: output, work: work, options: options)

                // 維持原格式卻沒有變小（例如已經壓過的檔案）就不留；換格式是使用者要的，照樣保留
                if format.isSameAs(input), output.fileSize >= input.fileSize {
                    try? FileManager.default.removeItem(at: output)
                    continue
                }
                before += input.fileSize
                after += output.fileSize
                outputs.append(output)
                context.report(file: index, of: inputs.count, fraction: 1)
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }

        if outputs.isEmpty {
            try? FileManager.default.removeItem(at: folder)
            context.notify("已經很小了，壓縮後不會變小")
        } else if after < before {
            let saved = 1 - Double(after) / Double(before)
            let skipped = inputs.count - outputs.count
            context.notify("省下 \(saved.formatted(.percent.precision(.fractionLength(0))))"
                + (skipped > 0 ? "，\(skipped) 個已經夠小沒有處理" : ""))
        } else {
            context.notify("已轉換，檔案比原本大 \((Double(after) / Double(before) - 1).formatted(.percent.precision(.fractionLength(0))))")
        }
        return outputs
    }

    // MARK: 輸出格式

    enum Format: Equatable {
        case jpeg, png, webp, avif, heic

        var ext: String {
            switch self {
            case .jpeg: "jpg"
            case .png: "png"
            case .webp: "webp"
            case .avif: "avif"
            case .heic: "heic"
            }
        }

        var type: UTType {
            switch self {
            case .jpeg: .jpeg
            case .png: .png
            case .webp: .webP
            case .avif: UTType("public.avif") ?? .heic
            case .heic: .heic
            }
        }

        func isSameAs(_ url: URL) -> Bool {
            url.contentType?.conforms(to: type) == true
        }
    }

    static func outputFormat(for input: URL, hasAlpha: Bool, options: ActionOptions) -> Format {
        switch options.string("format") ?? "same" {
        case "jpeg": return .jpeg
        case "webp": return .webp
        case "avif": return .avif
        case "png": return .png
        default:
            let type = input.contentType ?? .png
            if type.conforms(to: .jpeg) { return .jpeg }
            if type.conforms(to: .heic) { return .heic }
            if type.conforms(to: Format.avif.type) { return .avif }
            if type.conforms(to: .webP) { return .webp }
            if type.conforms(to: .png) {
                return (options.bool("pngToJPEG") ?? false) && !hasAlpha ? .jpeg : .png
            }
            // GIF、TIFF、BMP…：有透明度存 PNG，沒有存 JPEG
            return hasAlpha ? .png : .jpeg
        }
    }

    // MARK: 各格式的壓縮

    private static func encode(_ decoded: ImagePipeline.Decoded, as format: Format, to output: URL,
                               work: URL, options: ActionOptions) async throws {
        switch format {
        case .jpeg:
            // JPEG 沒有透明度，先鋪白底，免得透明處變黑
            let image = decoded.hasAlpha ? (decoded.image.flattenedOnWhite() ?? decoded.image) : decoded.image
            let quality = options.number("jpegQuality") ?? 0.75
            guard let mozjpeg = ImageTool.mozjpeg.url else {
                return try ImagePipeline.write(image, to: output, type: .jpeg, quality: quality)
            }
            let source = work.appending(path: "in.png")
            try ImagePipeline.write(image, to: source, type: .png)
            var arguments = ["-quality", "\(Int(quality * 100))",
                             "-sample", options.string("jpegSubsampling") == "444" ? "1x1" : "2x2"]
            if options.bool("jpegProgressive") == false { arguments.append("-baseline") }
            try await ChildProcess.run(mozjpeg, arguments: arguments + ["-outfile", output.path, source.path])

        case .png:
            try ImagePipeline.write(decoded.image, to: output, type: .png)
            if options.bool("pngReduceColors") ?? true, let pngquant = ImageTool.pngquant.url {
                let colors = options.string("pngColors") ?? "256"
                do {
                    // --skip-if-larger：減色後沒變小就保留原本的（結束碼 98）
                    try await ChildProcess.run(pngquant, arguments: [
                        "--force", "--skip-if-larger", "--speed", "3", "--strip",
                        "--output", output.path, colors, output.path,
                    ])
                } catch ChildProcess.Failure.exited(let status, _) where status == 98 || status == 99 {
                    // 98：沒變小；99：品質達不到。都保留未減色的版本
                }
            }
            if let oxipng = ImageTool.oxipng.url {
                try await ChildProcess.run(oxipng, arguments: [
                    "-o", options.string("pngEffort") ?? "2", "--strip", "safe", "--quiet", output.path,
                ])
            }

        case .webp:
            guard let cwebp = ImageTool.cwebp.url else {
                throw ActionError.message("輸出 WebP 需要安裝 cwebp：brew install webp")
            }
            let source = work.appending(path: "in.png")
            try ImagePipeline.write(decoded.image, to: source, type: .png)
            var arguments = ["-q", "\(Int((options.number("webpQuality") ?? 0.75) * 100))",
                             "-m", options.string("webpEffort") ?? "4", "-mt", "-metadata", "none", "-quiet"]
            if options.bool("webpLossless") == true { arguments.append("-lossless") }
            try await ChildProcess.run(cwebp, arguments: arguments + [source.path, "-o", output.path])

        case .avif:
            let quality = options.number("avifQuality") ?? 0.6
            guard let avifenc = ImageTool.avifenc.url else {
                return try ImagePipeline.write(decoded.image, to: output, type: Format.avif.type, quality: quality)
            }
            let source = work.appending(path: "in.png")
            try ImagePipeline.write(decoded.image, to: source, type: .png)
            try await ChildProcess.run(avifenc, arguments: [
                "-q", "\(Int(quality * 100))", "-s", options.string("avifSpeed") ?? "6", "-j", "all",
                "--ignore-exif", "--ignore-xmp", source.path, output.path,
            ])

        case .heic:
            try ImagePipeline.write(decoded.image, to: output, type: .heic, quality: options.number("jpegQuality") ?? 0.75)
        }
    }
}

extension URL {
    /// 檔案大小。捷徑（符號連結）讀的是指向的那個檔案，不是連結本身
    var fileSize: Int64 {
        Int64((try? resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}
