import AppKit
import Testing
import UniformTypeIdentifiers
@testable import Tote

/// 檔案拖到動作列圖塊上：先放進框，再執行或跳出選單
@MainActor
struct TileDropTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "tote-tile-\(UUID().uuidString)")

    private func makePNG() throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "drop.png")
        let image = NSImage(size: NSSize(width: 40, height: 40), flipped: false) { rect in
            NSColor.systemGreen.setFill(); rect.fill(); return true
        }
        try NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: url)
        return url
    }

    private func pasteboard(with url: URL) -> NSPasteboard {
        let pasteboard = NSPasteboard(name: .init("tote-tile-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        return pasteboard
    }

    @Test("拖到沒有選項的圖塊（壓縮）：檔案放進框裡，直接開始執行")
    func runsActionWithoutChoices() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = ShelfManager(history: ShelfHistory(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        let shelf = manager.openShelf(with: [], at: .zero, expanded: true)
        defer { manager.closeAll() }
        let file = try makePNG()
        var menuShown = false

        let accepted = manager.drop(pasteboard(with: file), onTile: TileTarget(actionIDs: ["image.compress"]),
                                    in: shelf) { _ in menuShown = true }

        #expect(accepted)
        #expect(shelf.items.map(\.url) == [file])
        #expect(shelf.jobs.count == 1)
        #expect(!menuShown)
    }

    @Test("拖到有選項的圖塊（轉格式）：跳出格式選單，列出目標格式")
    func showsChoicesMenu() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = ShelfManager(history: ShelfHistory(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        let shelf = manager.openShelf(with: [], at: .zero, expanded: true)
        defer { manager.closeAll() }
        var menu: NSMenu?

        _ = manager.drop(pasteboard(with: try makePNG()), onTile: TileTarget(actionIDs: ["image.convert"]),
                         in: shelf) { menu = $0 }

        let titles = try #require(menu).items.map(\.title)
        #expect(titles.first == "轉換格式")
        #expect(titles.contains("轉成 JPEG"))
        #expect(shelf.jobs.isEmpty)
    }

    @Test("拖到「傳送」這種多個動作的圖塊：選單列出各個動作")
    func showsActionsMenuForGroup() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = ShelfManager(history: ShelfHistory(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        let shelf = manager.openShelf(with: [], at: .zero, expanded: true)
        defer { manager.closeAll() }
        var menu: NSMenu?

        _ = manager.drop(pasteboard(with: try makePNG()),
                         onTile: TileTarget(actionIDs: ["share.airdrop", "image.compress"]), in: shelf) { menu = $0 }

        #expect(try #require(menu).items.map(\.title) == ["AirDrop", "壓縮圖片"])
    }

    @Test("拖到不適用的圖塊：檔案仍放進框，但不執行並提示")
    func rejectsInapplicableAction() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = ShelfManager(history: ShelfHistory(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        let shelf = manager.openShelf(with: [], at: .zero, expanded: true)
        defer { manager.closeAll() }
        let plist = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")

        _ = manager.drop(pasteboard(with: plist), onTile: TileTarget(actionIDs: ["image.compress"]), in: shelf) { _ in }

        #expect(shelf.items.map(\.url) == [plist])
        #expect(shelf.jobs.isEmpty)
        #expect(shelf.notice == "這個動作不適用這些檔案")
    }
}

/// 拖曳狀態卡住時（拖出項目後沒收到「拖曳結束」），外部拖進來的檔案仍要正常放進框
@MainActor
struct StaleDragTests {
    @Test("上一次從框裡拖出沒正常結束，之後從 Finder 拖進來的檔案照樣放得進去")
    func externalDropIgnoresStaleInternalDrag() {
        let manager = ShelfManager(history: ShelfHistory(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        defer { manager.closeAll() }
        let old = manager.openShelf(with: [URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")], at: .zero)
        // 開始從舊框拖出，但永遠沒收到結束通知
        manager.dragBegan(from: old, itemIDs: Set(old.items.map(\.id)))
        let target = manager.openShelf(with: [], at: .zero)

        let file = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
        let pasteboard = NSPasteboard(name: .init("tote-stale-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([file as NSURL])

        #expect(manager.receive(pasteboard, into: target, fromShelfDrag: false))
        #expect(target.items.map(\.url) == [file])
        #expect(old.items.count == 1)
    }
}

@MainActor
struct PlainDropTests {
    @Test("一般放下（不是拖到圖塊上）：檔案要真的放進框裡")
    func plainDropAddsFile() {
        let manager = ShelfManager(history: ShelfHistory(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        defer { manager.closeAll() }
        let shelf = manager.openShelf(with: [], at: .zero)
        let file = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
        let pasteboard = NSPasteboard(name: .init("tote-plain-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([file as NSURL])

        #expect(manager.receive(pasteboard, into: shelf, fromShelfDrag: false))
        #expect(shelf.items.map(\.url) == [file])
    }
}
