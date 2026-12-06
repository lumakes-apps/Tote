import AppKit
import Testing
@testable import Tote

@MainActor
@Suite(.serialized)
struct ShakeSummonTests {
    private func manager() -> ShelfManager {
        ShelfManager(history: ShelfHistory(defaults: UserDefaults(suiteName: "tote-test-\(UUID().uuidString)")!))
    }

    @Test("搖出框後沒放東西就放開：空框自動收掉")
    func emptySummonedShelfCloses() async throws {
        let manager = manager()
        defer { manager.closeAll() }
        manager.newShelf(at: NSPoint(x: 600, y: 500))
        #expect(manager.controllers.count == 1)
        manager.shakeDragEnded()
        try await Task.sleep(for: .milliseconds(900))
        #expect(manager.controllers.isEmpty)
    }

    @Test("搖出框後放了檔案：框留著")
    func filledShelfStays() async throws {
        let manager = manager()
        defer { manager.closeAll() }
        manager.newShelf(at: NSPoint(x: 600, y: 500))
        let shelf = try #require(manager.controllers.first?.shelf)
        shelf.items.append(ShelfItem(url: URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")))
        manager.shakeDragEnded()
        try await Task.sleep(for: .milliseconds(900))
        #expect(manager.controllers.count == 1)
    }

    @Test("沒有搖出框的框（例如之前留下、有東西的框）不受影響")
    func otherShelvesUntouched() async throws {
        let manager = manager()
        defer { manager.closeAll() }
        let kept = manager.openShelf(with: [URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")],
                                     at: NSPoint(x: 300, y: 300), expanded: false)
        manager.shakeDragEnded()
        try await Task.sleep(for: .milliseconds(900))
        #expect(manager.controllers.map(\.shelf) .contains { $0 === kept })
    }
}
