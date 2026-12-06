import AppKit
import Testing
@testable import Tote

/// 用獨立的剪貼簿模擬各種拖曳內容，確認都能變成本機檔案。
/// 測試會寫進真正的 Inbox，結束時把產生的檔案刪掉。
@MainActor
struct DropPayloadTests {
    private func pasteboard(_ fill: (NSPasteboard) -> Void) -> NSPasteboard {
        let pasteboard = NSPasteboard(name: .init("tote-test-\(UUID().uuidString)"))
        pasteboard.clearContents()
        fill(pasteboard)
        return pasteboard
    }

    private func cleanUp(_ urls: [URL]) {
        // 每個檔案都在自己的 Inbox 子資料夾裡，連資料夾一起刪
        urls.forEach { try? FileManager.default.removeItem(at: $0.deletingLastPathComponent()) }
    }

    private static let onePixelPNG = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    @Test("純文字拖曳不會被當成能收的東西")
    func plainTextIsIgnored() {
        let pb = pasteboard { $0.setString("hello", forType: .string) }
        #expect(!DropPayload.canAccept(pb))
        #expect(DropPayload(pb).isEmpty)
    }

    @Test("Finder 的檔案直接用原路徑，不另存")
    func fileURLIsUsedAsIs() async {
        let file = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
        let pb = pasteboard { $0.writeObjects([file as NSURL]) }
        #expect(DropPayload.canAccept(pb))
        #expect(await DropPayload(pb).resolve() == [file])
    }

    @Test("瀏覽器給的圖片資料存成 PNG")
    func imageDataIsSavedAsPNG() async throws {
        let pb = pasteboard { $0.setData(Self.onePixelPNG, forType: .png) }
        #expect(DropPayload.canAccept(pb))
        let urls = await DropPayload(pb).resolve()
        defer { cleanUp(urls) }
        let url = try #require(urls.first)
        #expect(url.lastPathComponent.hasPrefix("image-"))
        #expect(url.pathExtension == "png")
        #expect(try Data(contentsOf: url) == Self.onePixelPNG)
    }

    @Test("data: 網址的圖片會下載成檔案，用隨機 ID 命名")
    func dataURLIsDownloaded() async throws {
        let web = URL(string: "data:image/png;base64,\(Self.onePixelPNG.base64EncodedString())")!
        let pb = pasteboard { $0.writeObjects([web as NSURL]) }
        #expect(DropPayload.canAccept(pb))
        let urls = await DropPayload(pb).resolve()
        defer { cleanUp(urls) }
        let url = try #require(urls.first)
        #expect(url.lastPathComponent.hasPrefix("image-"))
        #expect(url.pathExtension == "png")
        #expect(url.path.hasPrefix(Inbox.root.path))
    }
}
