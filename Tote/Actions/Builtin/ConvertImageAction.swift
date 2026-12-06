import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 轉換圖片格式。只用系統內建的 ImageIO，列出的格式依這台 Mac 實際能寫出的為準
/// （例如目前系統讀得了 WebP 但寫不出來，就不會出現）。
struct ConvertImageAction: ToteAction {
    let id = "image.convert"
    let name = "轉換格式"
    let shortName = "轉格式"
    let summary = "把圖片轉成其他格式，產生新檔案，原檔不動。"
    let icon = "arrow.triangle.2.circlepath"
    let acceptedTypes: [UTType] = [.image]

    private static let candidates: [(type: UTType, title: String)] = [
        (.png, "PNG"),
        (.jpeg, "JPEG"),
        (.heic, "HEIC"),
        (.webP, "WebP"),
        (UTType("public.avif") ?? .heic, "AVIF"),
        (.tiff, "TIFF"),
    ]

    private static let lossy: Set<UTType> = [.jpeg, .heic, .webP, UTType("public.avif") ?? .heic]

    /// 這台 Mac 能寫出的格式
    static let writable: [(type: UTType, title: String)] = {
        let ids = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
        return candidates.filter { ids.contains($0.type.identifier) }
    }()

    var settings: [ActionSetting] {
        [ActionSetting(key: "quality", title: "壓縮品質（JPEG、HEIC、AVIF）",
                       kind: .slider(0.5...1, step: 0.05, percent: true), defaultValue: .number(0.85))]
    }

    func choices(for inputs: [URL]) -> [ActionChoice] {
        // 全部都已經是某個格式時，就不列那個格式
        let types = Set(inputs.compactMap(\.contentType))
        return Self.writable
            .filter { !(types.count == 1 && types.first == $0.type) }
            .map { ActionChoice(id: $0.type.identifier, title: "轉成 \($0.title)") }
    }

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        guard let choice, let target = UTType(choice.id),
              let preferred = target.preferredFilenameExtension else { return [] }
        // 系統偏好 .jpeg，但一般習慣 .jpg
        let ext = target == .jpeg ? "jpg" : preferred
        let quality = context.options.number("quality") ?? 0.85
        let folder = try Inbox.newFolder()
        var outputs: [URL] = []
        for (index, input) in inputs.enumerated() {
            try Task.checkCancellation()
            context.report(file: index, of: inputs.count, fraction: 0)
            if input.contentType == target { continue }
            let output = folder.appending(path: input.deletingPathExtension().lastPathComponent)
                .appendingPathExtension(ext)
            try Self.convert(input, to: output, type: target, quality: quality)
            outputs.append(output)
        }
        return outputs
    }

    static func convert(_ input: URL, to output: URL, type: UTType, quality: Double) throws {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              var image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let destination = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil)
        else { throw ActionError.failed(input) }

        // 保留原本的中繼資料（方向、色彩描述檔、EXIF）
        var properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        if lossy.contains(type) {
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        }
        // JPEG 沒有透明度，直接轉透明處會變黑，先鋪白底
        if type == .jpeg, image.hasAlpha, let flattened = image.flattenedOnWhite() {
            image = flattened
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ActionError.failed(input) }
    }
}

extension CGImage {
    var hasAlpha: Bool {
        switch alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    func flattenedOnWhite() -> CGImage? {
        let space = colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space.model == .rgb ? space : CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.draw(self, in: rect)
        return context.makeImage()
    }
}
