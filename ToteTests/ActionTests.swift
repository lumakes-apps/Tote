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

struct SendFilesTests {
    private let plist = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
    private func isolated() -> UserDefaults { UserDefaults(suiteName: "tote-test-\(UUID().uuidString)")! }

    @Test("傳送檔案是通用動作：任何檔案都適用，AirDrop 和「其他…」一定能用")
    func acceptsAnyFile() {
        let action = SendFilesAction()
        #expect(action.accepts([plist]))
        let ids = ActionRegistry.actions(for: [plist], defaults: isolated()).map(\.id)
        #expect(ids.contains("share.send"))
        let services = SendFilesAction.enabledServices(defaults: isolated()).map(\.id)
        #expect(services.contains("airdrop"))
        #expect(services.contains("other"))
    }

    @Test("關掉的傳送方式不會出現")
    func toggledOffServiceIsHidden() {
        let defaults = isolated()
        let airdrop = SendFilesAction.services[0]
        defaults.set(false, forKey: ActionSettingsStore.key(SendFilesAction(), ActionSetting(
            key: SendFilesAction.toggleKey(airdrop), title: "", kind: .toggle, defaultValue: .bool(true))))
        #expect(!SendFilesAction.enabledServices(defaults: defaults).contains { $0.id == "airdrop" })
    }

    @Test("沒裝的 App：開關變灰、說明沒有安裝")
    func uninstalledServiceIsDisabled() {
        let settings = SendFilesAction().settings
        for service in SendFilesAction.services {
            let toggle = settings.first { $0.key == SendFilesAction.toggleKey(service) }
            #expect(toggle?.isDisabled == !SendFilesAction.isAvailable(service))
            if toggle?.isDisabled == true { #expect(toggle?.note?.hasPrefix("沒有安裝") == true) }
        }
    }
}

struct LocalizationTests {
    @Test("系統的檔案類型名稱是中文（App 宣告為繁體中文）")
    func typeNamesAreChinese() {
        let description = ConvertImageAction().typeDescription
        #expect(description != "image", "拿到「\(description)」")
        #expect(SendFilesAction().typeDescription == "任何檔案")
    }
}

struct EditImageTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "tote-edit-\(UUID().uuidString)")

    @Test("找到的編輯器：有預覽程式，排除 QuickTime、ColorSync 這類不是修圖的 App")
    func listsEditors() {
        let ids = EditImageAction.editors(for: []).map(\.bundleID)
        #expect(ids.contains("com.apple.Preview"))
        #expect(!ids.contains("com.apple.QuickTimePlayerX"))
        #expect(!ids.contains("com.apple.ColorSyncUtility"))
        #expect(Set(ids).count == ids.count)
    }

    @Test("App 能開的格式開原檔，開不了的先轉 PNG 副本；非圖片不適用")
    func preparesFiles() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let png = folder.appending(path: "shot.png")
        try Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!.write(to: png)
        let heic = URL(fileURLWithPath: "/Library/User Pictures/Animals/Owl.heic")
        let action = EditImageAction()
        #expect(action.accepts([png, heic]))
        #expect(!action.accepts([URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")]))

        // 預覽程式兩種都能開：不轉檔
        let preview = URL(fileURLWithPath: "/System/Applications/Preview.app")
        let direct = try action.prepare([png, heic], for: preview)
        #expect(direct.toOpen == [png, heic])
        #expect(direct.converted.isEmpty)

        // 計算機開不了圖片：兩個都轉成 PNG 副本
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        let converted = try action.prepare([heic], for: calculator)
        defer { converted.converted.forEach { try? FileManager.default.removeItem(at: $0.deletingLastPathComponent()) } }
        #expect(converted.converted.map(\.lastPathComponent) == ["Owl.png"])
        #expect(converted.toOpen == converted.converted)
    }
}
