import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Tote

struct UpscaleTests {
    @Test("解析 upscayl-bin 的進度輸出", arguments: [
        ("0.00%", 0.0), ("12.50%", 12.5), ("100.00", 100.0),
    ])
    func parsesProgress(line: String, expected: Double) {
        #expect(UpscaylProcess.parsePercent(line) == expected)
    }

    @Test("不是進度的行不會被誤判", arguments: [
        "🚀 Starting Upscayl", "[0 Apple M1 Pro]  queueC=0[1]", "", "150", "x4",
    ])
    func ignoresOtherLines(line: String) {
        #expect(UpscaylProcess.parsePercent(line) == nil)
    }

    @Test("多個檔案的進度換算成整體進度")
    func overallProgress() {
        let reported = Locked<[Double]>([])
        let context = ActionContext(options: ActionOptions()) { value in reported.mutate { $0.append(value) } }
        context.report(file: 1, of: 4, fraction: 0.5)
        context.report(file: 3, of: 4, fraction: 1)
        #expect(reported.value == [0.375, 1])
    }

    /// 有裝 Upscayl 才跑：實際放大一張小圖
    @Test("放大 2 倍：尺寸變兩倍、檔名加 @2x、進度跑到 100%",
          .enabled(if: UpscaleImageAction.locate() != nil, "沒有安裝 Upscayl"))
    func upscalesForReal() async throws {
        let input = try makeImage(size: 32)
        defer { try? FileManager.default.removeItem(at: input.deletingLastPathComponent()) }
        let reported = Locked<[Double]>([])
        let context = ActionContext(options: ActionOptions()) { value in reported.mutate { $0.append(value) } }

        let outputs = try await UpscaleImageAction().run(
            [input], choice: ActionChoice(id: "2", title: ""), context: context)

        let output = try #require(outputs.first)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        #expect(output.lastPathComponent == "sample@2x.png")
        let source = try #require(CGImageSourceCreateWithURL(output as CFURL, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 64)
        #expect(reported.value.last == 1)
    }

    @Test("執行前就取消：丟出 CancellationError，不留下檔案",
          .enabled(if: UpscaleImageAction.locate() != nil, "沒有安裝 Upscayl"))
    func cancelBeforeStart() async throws {
        let input = try makeImage(size: 32)
        defer { try? FileManager.default.removeItem(at: input.deletingLastPathComponent()) }
        let task = Task {
            try await UpscaleImageAction().run([input], choice: nil, context: ActionContext(options: ActionOptions()))
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    private func makeImage(size: Int) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tote-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "sample.png")
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.2, alpha: 1))
        context.fillEllipse(in: CGRect(x: 4, y: 4, width: size - 8, height: size - 8))
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return url
    }
}

/// 測試用：在 @Sendable 回呼裡收集值
final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value { lock.lock(); defer { lock.unlock() }; return stored }
    func mutate(_ body: (inout Value) -> Void) { lock.lock(); body(&stored); lock.unlock() }
}
