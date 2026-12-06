import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Tote

struct VisionActionTests {
    private static let parrot = URL(fileURLWithPath: "/Library/User Pictures/Animals/Parrot.heic")

    @Test("去背：鸚鵡照片輸出成有透明背景的 PNG",
          .enabled(if: FileManager.default.fileExists(atPath: parrot.path), "找不到系統內建的範例照片"))
    func removesBackground() async throws {
        let outputs = try await RemoveBackgroundAction().run(
            [Self.parrot], choice: nil, context: ActionContext(options: ActionOptions()))
        let output = try #require(outputs.first)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        #expect(output.lastPathComponent == "Parrot-去背.png")

        let image = try #require(CGImageSourceCreateWithURL(output as CFURL, nil)
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        // 角落應該是背景，被去掉之後是透明的
        #expect(alpha(of: image, x: 0, y: 0) == 0)
    }

    @Test("去背：沒有主體的純色圖會給出看得懂的錯誤")
    func reportsMissingSubject() async throws {
        let blank = try writeImage(size: CGSize(width: 200, height: 200)) { _ in }
        defer { try? FileManager.default.removeItem(at: blank.deletingLastPathComponent()) }
        await #expect(throws: ActionError.self) {
            try await RemoveBackgroundAction().run([blank], choice: nil, context: ActionContext(options: ActionOptions()))
        }
    }

    @Test("辨識文字：讀出圖片裡的中英文，存成文字檔")
    func recognizesText() async throws {
        let image = try writeImage(size: CGSize(width: 900, height: 220)) { rect in
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 64), .foregroundColor: NSColor.black]
            NSString(string: "Hello Tote 2026\n暫存框測試").draw(in: rect.insetBy(dx: 20, dy: 10), withAttributes: attributes)
        }
        defer { try? FileManager.default.removeItem(at: image.deletingLastPathComponent()) }

        let outputs = try await RecognizeTextAction().run(
            [image], choice: RecognizeTextAction.save, context: ActionContext(options: ActionOptions()))
        let output = try #require(outputs.first)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        #expect(output.pathExtension == "txt")
        let text = try String(contentsOf: output, encoding: .utf8)
        #expect(text.contains("Hello Tote 2026"))
        #expect(text.contains("暫存框測試"))
    }

    // MARK: 工具

    private func alpha(of image: CGImage, x: Int, y: Int) -> UInt8 {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return pixel[3]
    }

    /// 白底的 PNG，`draw` 裡用 AppKit 畫內容
    private func writeImage(size: CGSize, draw: (CGRect) -> Void) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tote-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "sample.png")
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        CGRect(origin: .zero, size: size).fill()
        draw(CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: url)
        return url
    }
}
