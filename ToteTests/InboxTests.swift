import Foundation
import Testing
@testable import Tote

struct InboxTests {
    /// 在暫存的根目錄下建一個收檔資料夾，建立時間設成 `daysAgo` 天前
    private func folder(in root: URL, daysAgo: Double) throws -> URL {
        let folder = root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appending(path: "file.png"))
        try FileManager.default.setAttributes(
            [.creationDate: Date.now.addingTimeInterval(-daysAgo * 86_400)], ofItemAtPath: folder.path)
        return folder
    }

    @Test("只刪超過保留天數、而且不在暫存框裡的資料夾")
    func cleansOnlyOldUnusedFolders() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "tote-inbox-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let old = try folder(in: root, daysAgo: 10)
        let fresh = try folder(in: root, daysAgo: 1)
        let oldButInUse = try folder(in: root, daysAgo: 10)

        let removed = Inbox.cleanUp(olderThan: 7, keeping: [oldButInUse.appending(path: "file.png")], root: root)

        #expect(removed == 1)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: fresh.path))
        #expect(FileManager.default.fileExists(atPath: oldButInUse.path))
    }

    @Test("保留天數設成永不就不刪")
    func neverCleansWhenDisabled() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "tote-inbox-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let old = try folder(in: root, daysAgo: 100)
        #expect(Inbox.cleanUp(olderThan: 0, keeping: [], root: root) == 0)
        #expect(FileManager.default.fileExists(atPath: old.path))
    }
}

struct ShakeSensitivityTests {
    @Test("靈敏度越低，要搖越大、越多下")
    func sensitivityOrdering() {
        var sensitive = ShakeDetector(), relaxed = ShakeDetector()
        ShakeSensitivity.sensitive.configure(&sensitive)
        ShakeSensitivity.relaxed.configure(&relaxed)
        #expect(sensitive.swing < relaxed.swing)
        #expect(sensitive.reversalsNeeded < relaxed.reversalsNeeded)
    }
}
