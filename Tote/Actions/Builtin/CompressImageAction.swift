import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 壓縮圖片：維持原本的格式（JPEG、HEIC、AVIF 調品質；PNG 沒有透明度時可以改存 JPEG），
/// 可以限制最長邊、移除位置等中繼資料。適合上傳到網站或傳訊息前用。
struct CompressImageAction: ToteAction {
    let id = "image.compress"
    let name = "壓縮圖片"
    let summary = "縮小圖片檔案大小，適合上傳或傳訊息前使用。產生新檔案，原檔不動。"
    let icon = "arrow.down.right.and.arrow.up.left.circle"
    let acceptedTypes: [UTType] = [.image]

    private static let edges = [
        ActionChoice(id: "0", title: "不縮小尺寸"),
        ActionChoice(id: "3840", title: "最長邊 3840（4K）"),
        ActionChoice(id: "2560", title: "最長邊 2560"),
        ActionChoice(id: "1920", title: "最長邊 1920"),
        ActionChoice(id: "1280", title: "最長邊 1280"),
    ]

    var settings: [ActionSetting] {
        [
            ActionSetting(key: "quality", title: "品質", kind: .slider(0.4...0.95, step: 0.05, percent: true),
                          defaultValue: .number(0.75)),
            ActionSetting(key: "maxEdge", title: "尺寸", kind: .picker(Self.edges), defaultValue: .string("2560")),
            ActionSetting(key: "pngToJPEG", title: "沒有透明度的 PNG 改存成 JPEG（小很多）", kind: .toggle,
                          defaultValue: .bool(true)),
            ActionSetting(key: "stripMetadata", title: "移除位置、相機等中繼資料", kind: .toggle,
                          defaultValue: .bool(true)),
        ]
    }

    /// 維持原格式時能調品質的格式
    private static let lossy: [UTType] = [.jpeg, .heic, UTType("public.avif") ?? .heic]

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let quality = context.options.number("quality") ?? 0.75
        let maxEdge = Int(context.options.string("maxEdge") ?? "2560") ?? 0
        let pngToJPEG = context.options.bool("pngToJPEG") ?? true
        let strip = context.options.bool("stripMetadata") ?? true

        let folder = try Inbox.newFolder()
        var outputs: [URL] = []
        var before: Int64 = 0, after: Int64 = 0
        do {
            for (index, input) in inputs.enumerated() {
                try Task.checkCancellation()
                context.report(file: index, of: inputs.count, fraction: 0)
                guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
                      let image = Self.thumbnail(source, maxEdge: maxEdge)
                else { throw ActionError.failed(input) }

                let inputType = input.contentType ?? .png
                var type: UTType = Self.lossy.first { inputType.conforms(to: $0) } ?? .png
                var finalImage = image
                if type == .png, pngToJPEG, !image.hasAlpha { type = .jpeg }
                if type == .jpeg, image.hasAlpha, let flat = image.flattenedOnWhite() { finalImage = flat }

                let ext = type == .jpeg ? "jpg" : (type.preferredFilenameExtension ?? "png")
                let output = folder.appending(path: "\(input.deletingPathExtension().lastPathComponent)-壓縮.\(ext)")
                guard let destination = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil)
                else { throw ActionError.failed(input) }

                var properties: [CFString: Any] = [:]
                if !strip, let original = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                    properties = original
                }
                // 縮圖已經把方向轉正，不再帶方向標記
                properties[kCGImagePropertyOrientation] = nil
                if type != .png { properties[kCGImageDestinationLossyCompressionQuality] = quality }
                CGImageDestinationAddImage(destination, finalImage, properties as CFDictionary)
                guard CGImageDestinationFinalize(destination) else { throw ActionError.failed(input) }

                // 壓完沒有比較小（例如色塊多的截圖轉 JPEG 反而變大）就不留
                if output.fileSize >= input.fileSize {
                    try? FileManager.default.removeItem(at: output)
                    continue
                }
                before += input.fileSize
                after += output.fileSize
                outputs.append(output)
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        if outputs.isEmpty {
            try? FileManager.default.removeItem(at: folder)
            context.notify("已經很小了，壓縮後不會變小")
        } else {
            let saved = 1 - Double(after) / Double(before)
            let skipped = inputs.count - outputs.count
            context.notify("省下 \(saved.formatted(.percent.precision(.fractionLength(0))))"
                + (skipped > 0 ? "，\(skipped) 個已經夠小沒有處理" : ""))
        }
        return outputs
    }

    /// 讀出圖片並套用方向；`maxEdge` 大於 0 時順便縮小
    private static func thumbnail(_ source: CGImageSource, maxEdge: Int) -> CGImage? {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
        let longest = max(width, height)
        let target = maxEdge > 0 ? min(maxEdge, longest) : longest
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(target, 1),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

extension URL {
    var fileSize: Int64 {
        Int64((try? resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}
