import AppKit
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Tote

/// 壓縮圖片：外部工具有裝的測試才跑（沒裝會改用系統內建，另有測試）
struct CompressImageTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "tote-compress-\(UUID().uuidString)")
    private static let parrot = URL(fileURLWithPath: "/Library/User Pictures/Animals/Parrot.heic")

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func options(_ values: [String: SettingValue]) -> ActionContext {
        var options = ActionSettingsStore.options(for: CompressImageAction(), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        values.forEach { options.values[$0] = $1 }
        return ActionContext(options: options)
    }

    private func run(_ inputs: [URL], _ values: [String: SettingValue] = [:], notice: Locked<String>? = nil) async throws -> [URL] {
        var context = options(values)
        if let notice { context.notify = { notice.set($0) } }
        return try await CompressImageAction().run(inputs, choice: nil, context: context)
    }

    private func properties(_ url: URL) -> [CFString: Any] {
        CGImageSourceCreateWithURL(url as CFURL, nil)
            .flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
    }

    /// 截圖風格的 PNG：大片純色加文字
    private func screenshotPNG() throws -> URL {
        let image = NSImage(size: NSSize(width: 1200, height: 800), flipped: false) { rect in
            NSColor.windowBackgroundColor.setFill(); rect.fill()
            for row in 0..<20 {
                let text = "第 \(row + 1) 行：Tote 暫存框壓縮測試 The quick brown fox 1234567890"
                NSString(string: text).draw(at: NSPoint(x: 30, y: 760 - row * 38),
                                            withAttributes: [.font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.labelColor])
            }
            NSColor.systemBlue.setFill(); NSBezierPath(roundedRect: NSRect(x: 900, y: 80, width: 240, height: 120), xRadius: 16, yRadius: 16).fill()
            return true
        }
        let url = folder.appending(path: "screen.png")
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        try rep.representation(using: .png, properties: [:])!.write(to: url)
        return url
    }

    @Test("照片：MozJPEG 壓成漸進式 JPEG，縮到最長邊，檔案變小",
          .enabled(if: ImageTool.mozjpeg.isInstalled, "沒裝 mozjpeg"))
    func photoToMozJPEG() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let outputs = try await run([Self.parrot], ["format": .string("jpeg"), "maxEdge": .string("1280")])
        let output = try #require(outputs.first)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        #expect(output.lastPathComponent == "Parrot-壓縮.jpg")
        let props = properties(output)
        #expect(max(props[kCGImagePropertyPixelWidth] as? Int ?? 0, props[kCGImagePropertyPixelHeight] as? Int ?? 0) <= 1280)
        let jfif = props[kCGImagePropertyJFIFDictionary] as? [CFString: Any]
        #expect(jfif?[kCGImagePropertyJFIFIsProgressive] as? Bool == true)
        #expect(output.fileSize < Self.parrot.fileSize)
    }

    @Test("截圖 PNG：pngquant + OxiPNG 維持 PNG、檔案明顯變小",
          .enabled(if: ImageTool.pngquant.isInstalled && ImageTool.oxipng.isInstalled, "沒裝 pngquant／oxipng"))
    func screenshotPNGShrinks() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = try screenshotPNG()
        let notice = Locked("")
        let outputs = try await run([input], ["maxEdge": .string("0")], notice: notice)
        let output = try #require(outputs.first)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        #expect(output.pathExtension == "png")
        #expect(Double(output.fileSize) < Double(input.fileSize) * 0.7, "\(input.fileSize) → \(output.fileSize)")
        #expect(notice.value.hasPrefix("省下"))
    }

    @Test("轉成 WebP、AVIF 都讀得回來",
          .enabled(if: ImageTool.cwebp.isInstalled && ImageTool.avifenc.isInstalled, "沒裝 cwebp／avifenc"),
          arguments: ["webp", "avif"])
    func convertsToModernFormats(format: String) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let outputs = try await run([Self.parrot], ["format": .string(format), "maxEdge": .string("1280")])
        let output = try #require(outputs.first)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        #expect(output.pathExtension == format)
        #expect(properties(output)[kCGImagePropertyPixelWidth] as? Int != nil)
        #expect(output.fileSize < Self.parrot.fileSize)
    }

    @Test("維持原格式卻沒變小：不產生檔案",
          .enabled(if: ImageTool.mozjpeg.isInstalled, "沒裝 mozjpeg"))
    func skipsWhenNotSmaller() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // 先用低品質壓一次，再用高品質「壓縮」：一定變大
        let first = try #require(try await run([Self.parrot], ["format": .string("jpeg"), "jpegQuality": .number(0.4)]).first)
        defer { try? FileManager.default.removeItem(at: first.deletingLastPathComponent()) }
        let notice = Locked("")
        let outputs = try await run([first], ["jpegQuality": .number(0.95), "maxEdge": .string("0")], notice: notice)
        #expect(outputs.isEmpty)
        #expect(notice.value.contains("已經很小"))
    }

    @Test("透明 PNG 轉 JPEG 時鋪白底，不會變黑")
    func transparentToJPEGIsWhite() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSColor.clear.setFill(); rect.fill()
            NSColor.systemRed.setFill(); NSBezierPath(ovalIn: rect.insetBy(dx: 60, dy: 60)).fill()
            return true
        }
        let input = folder.appending(path: "clear.png")
        try NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: input)
        let output = try #require(try await run([input], ["format": .string("jpeg")]).first)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        let decoded = try #require(NSBitmapImageRep(data: try Data(contentsOf: output)))
        let corner = try #require(decoded.colorAt(x: 2, y: 2))
        #expect(corner.brightnessComponent > 0.95)
    }

    @Test("設定頁依格式分組：輸出、JPEG、PNG、WebP、AVIF")
    func settingsAreGrouped() {
        #expect(CompressImageAction().settingSections.map(\.title) == ["輸出", "JPEG", "PNG", "WebP", "AVIF"])
    }
}
