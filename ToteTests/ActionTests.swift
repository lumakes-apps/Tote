import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Tote

struct ActionTests {
    private static let onePixelPNG = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    private func makePNG() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tote-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "photo.png")
        try Self.onePixelPNG.write(to: url)
        return url
    }

    @Test("圖片會配到轉換格式，非圖片不會")
    func registryMatchesByType() throws {
        let png = try makePNG()
        defer { try? FileManager.default.removeItem(at: png.deletingLastPathComponent()) }
        #expect(ActionRegistry.actions(for: [png]).contains { $0.id == "image.convert" })
        let plist = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
        #expect(!ActionRegistry.actions(for: [plist]).contains { $0.id == "image.convert" })
        // 混一個不是圖片的檔案進來，就不適用
        #expect(!ActionRegistry.actions(for: [png, plist]).contains { $0.id == "image.convert" })
    }

    @Test("PNG 的選項裡不會有「轉成 PNG」")
    func choicesSkipCurrentFormat() throws {
        let png = try makePNG()
        defer { try? FileManager.default.removeItem(at: png.deletingLastPathComponent()) }
        let choices = ConvertImageAction().choices(for: [png])
        #expect(!choices.contains { $0.id == UTType.png.identifier })
        #expect(choices.contains { $0.id == UTType.jpeg.identifier })
    }

    @Test("PNG 轉 JPEG：產生新檔放在 Inbox，原檔不動")
    func convertsPNGToJPEG() async throws {
        let png = try makePNG()
        defer { try? FileManager.default.removeItem(at: png.deletingLastPathComponent()) }
        let action = ConvertImageAction()
        let outputs = try await action.run(
            [png],
            choice: ActionChoice(id: UTType.jpeg.identifier, title: ""),
            context: ActionContext(options: ActionSettingsStore.options(for: action, defaults: UserDefaults(suiteName: UUID().uuidString)!))
        )
        let output = try #require(outputs.first)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        #expect(output.lastPathComponent == "photo.jpg")
        #expect(output.path.hasPrefix(Inbox.root.path))
        let source = try #require(CGImageSourceCreateWithURL(output as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
        #expect(try Data(contentsOf: png) == Self.onePixelPNG)
    }

    @Test("沒有存過的設定會用預設值")
    func optionsFallBackToDefaults() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let action = ConvertImageAction()
        #expect(ActionSettingsStore.options(for: action, defaults: defaults).number("quality") == 0.85)
        defaults.set(0.6, forKey: "action.image.convert.quality")
        #expect(ActionSettingsStore.options(for: action, defaults: defaults).number("quality") == 0.6)
    }
}

struct ActionRegistryTests {
    @Test("關掉的插件不會出現在選單")
    func disabledActionIsHidden() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let png = URL(fileURLWithPath: "/System/Library/Desktop Pictures/.thumbnails/x.png")
        let action = ConvertImageAction()
        defaults.set(false, forKey: ActionSettingsStore.enabledKey(action))
        #expect(!ActionRegistry.actions(for: [png], defaults: defaults).contains { $0.id == action.id })
        defaults.set(true, forKey: ActionSettingsStore.enabledKey(action))
        #expect(ActionRegistry.actions(for: [png], defaults: defaults).contains { $0.id == action.id })
    }
}
