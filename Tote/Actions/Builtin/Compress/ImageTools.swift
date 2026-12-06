import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 外部壓縮工具（和 Squoosh 用的是同一批）。有裝就用，沒裝就改用 macOS 內建的 ImageIO。
/// 用 Homebrew 安裝：brew install mozjpeg oxipng pngquant webp libavif
enum ImageTool: String, CaseIterable, Sendable {
    case mozjpeg, oxipng, pngquant, cwebp, avifenc

    var title: String {
        switch self {
        case .mozjpeg: "MozJPEG"
        case .oxipng: "OxiPNG"
        case .pngquant: "pngquant"
        case .cwebp: "WebP"
        case .avifenc: "AVIF"
        }
    }

    /// Homebrew 套件名稱
    var formula: String {
        switch self {
        case .cwebp: "webp"
        case .avifenc: "libavif"
        default: rawValue
        }
    }

    private var candidates: [String] {
        switch self {
        // mozjpeg 是 keg-only，不會連到 bin；PATH 上的 cjpeg 通常是 libjpeg-turbo，不能用
        case .mozjpeg: ["/opt/homebrew/opt/mozjpeg/bin/cjpeg", "/usr/local/opt/mozjpeg/bin/cjpeg"]
        default: ["/opt/homebrew/bin/\(rawValue)", "/usr/local/bin/\(rawValue)"]
        }
    }

    var url: URL? {
        candidates.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    var isInstalled: Bool { url != nil }
}

/// 解碼、縮放、轉 sRGB，產生交給壓縮工具的中間檔
enum ImagePipeline {
    struct Decoded {
        let image: CGImage
        let hasAlpha: Bool
    }

    /// 讀入圖片：套用 EXIF 方向、轉成 sRGB；`maxEdge` 大於 0 且圖片比較大時，用 vImage 高品質重新取樣縮小
    static func decode(_ url: URL, maxEdge: Int) throws -> Decoded {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { throw ActionError.failed(url) }
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        // 用縮圖 API 但不縮小（尺寸 = 原圖最長邊），只是為了讓它幫忙套用方向
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height, 1),
        ]
        guard let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw ActionError.failed(url) }

        let hasAlpha = oriented.hasAlpha
        let longest = max(oriented.width, oriented.height)
        let scale = maxEdge > 0 && longest > maxEdge ? Double(maxEdge) / Double(longest) : 1
        let size = (width: max(Int((Double(oriented.width) * scale).rounded()), 1),
                    height: max(Int((Double(oriented.height) * scale).rounded()), 1))
        let image = try resample(oriented, width: size.width, height: size.height, alpha: hasAlpha)
        return Decoded(image: image, hasAlpha: hasAlpha)
    }

    /// vImage 的高品質重新取樣（Lanczos），同時轉成 sRGB
    private static func resample(_ image: CGImage, width: Int, height: Int, alpha: Bool) throws -> CGImage {
        let info: CGImageAlphaInfo = alpha ? .premultipliedFirst : .noneSkipFirst
        guard let format = vImage_CGImageFormat(
            bitsPerComponent: 8, bitsPerPixel: 32,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: info.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        else { throw ActionError.message("無法建立影像格式") }

        var source = try vImage_Buffer(cgImage: image, format: format)
        defer { source.free() }
        if width == image.width, height == image.height {
            return try source.createCGImage(format: format)
        }
        var destination = try vImage_Buffer(width: width, height: height, bitsPerPixel: 32)
        defer { destination.free() }
        let error = vImageScale_ARGB8888(&source, &destination, nil, vImage_Flags(kvImageHighQualityResampling))
        guard error == kvImageNoError else { throw ActionError.message("縮放圖片失敗（\(error)）") }
        return try destination.createCGImage(format: format)
    }

    /// 用 ImageIO 寫檔（中間檔或沒有外部工具時的備案）
    static func write(_ image: CGImage, to url: URL, type: UTType, quality: Double? = nil) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)
        else { throw ActionError.message("無法寫出 \(type.preferredFilenameExtension ?? "圖片")") }
        var properties: [CFString: Any] = [:]
        if let quality { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ActionError.message("無法寫出圖片") }
    }
}
