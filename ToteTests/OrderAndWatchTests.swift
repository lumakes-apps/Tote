import AppKit
import Testing
@testable import Tote

@MainActor
struct ActionOrderTests {
    private func isolated() -> UserDefaults { UserDefaults(suiteName: "tote-test-\(UUID().uuidString)")! }

    @Test("沒排過就是內建順序")
    func defaultOrder() {
        let defaults = isolated()
        #expect(ActionRegistry.all(defaults: defaults).prefix(ActionRegistry.builtin.count).map(\.id)
                == ActionRegistry.builtin.map(\.id))
    }

    @Test("排過的在前，沒排過的接在後面保持原順序")
    func storedOrderWins() {
        let ids = ActionRegistry.builtin.map(\.id)
        let sorted = ActionRegistry.sorted(ActionRegistry.builtin, by: [ids[3], ids[1]]).map(\.id)
        #expect(sorted.prefix(2) == [ids[3], ids[1]])
        #expect(Array(sorted.dropFirst(2)) == ids.filter { $0 != ids[3] && $0 != ids[1] })
    }

    @Test("拖曳移動後存下新順序，動作列也照新順序")
    func moveIsSaved() throws {
        let defaults = isolated()
        let builtin = ActionRegistry.all(defaults: defaults).filter { !($0 is ScriptAction) }
        // 把第三個（放大）拖到最前面
        ActionRegistry.move(in: builtin, from: [2], to: 0, defaults: defaults)
        let after = ActionRegistry.all(defaults: defaults).map(\.id)
        #expect(after.first == builtin[2].id)
        #expect(after[1] == builtin[0].id)
        #expect(Set(after) == Set(ActionRegistry.all(defaults: defaults).map(\.id)))

        let png = FileManager.default.temporaryDirectory.appending(path: "tote-order-\(UUID().uuidString).png")
        try Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!.write(to: png)
        defer { try? FileManager.default.removeItem(at: png) }
        // 轉格式一定適用；放大要有 Upscayl 才會出現
        let actions = ActionRegistry.actions(for: [png], defaults: defaults).map(\.id)
        let convert = try #require(actions.firstIndex(of: builtin[0].id))
        if let upscale = actions.firstIndex(of: builtin[2].id) {
            #expect(upscale < convert)
        }
    }
}

struct FileWatcherTests {
    private func tempFile() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "tote-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "a.txt")
        try Data("one".utf8).write(to: url)
        return url
    }

    /// 等到第一次通知（最多 3 秒）
    private func firstChange(of url: URL, after change: @escaping @Sendable () throws -> Void) async throws -> Bool {
        try await withThrowingTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await _ in FileWatcher.changes(of: url) { return true }
                return false
            }
            group.addTask {
                try await Task.sleep(for: .milliseconds(300))
                try change()
                try await Task.sleep(for: .seconds(3))
                return false
            }
            let result = try await group.next() ?? false
            group.cancelAll()
            return result
        }
    }

    @Test("直接改寫檔案會通知")
    func inPlaceWrite() async throws {
        let url = try tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let changed = try await firstChange(of: url) {
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(" two".utf8))
            try handle.close()
        }
        #expect(changed)
    }

    @Test("先寫暫存檔再換掉原檔（多數 App 存檔的方式）也會通知")
    func atomicReplace() async throws {
        let url = try tempFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let changed = try await firstChange(of: url) {
            try Data("replaced".utf8).write(to: url, options: .atomic)
        }
        #expect(changed)
    }
}
