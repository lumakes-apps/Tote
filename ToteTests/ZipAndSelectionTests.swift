import Foundation
import Testing
@testable import Tote

struct ZipActionTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "tote-zip-\(UUID().uuidString)")

    private func file(_ path: String, _ text: String = "hi") throws -> URL {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// 用 ditto 解開 ZIP，列出裡面的檔案（相對路徑，略過資料夾）
    private func entries(_ zip: URL) throws -> [String] {
        let out = folder.appending(path: "unzipped-\(UUID().uuidString)")
        let process = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-x", "-k", zip.path, out.path])
        process.waitUntilExit()
        let enumerator = FileManager.default.enumerator(at: out, includingPropertiesForKeys: [.isDirectoryKey])!
        return enumerator.compactMap { $0 as? URL }
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true }
            .map { String($0.standardizedFileURL.path.dropFirst(out.standardizedFileURL.path.count + 1)) }
            .sorted()
    }

    @Test("任何檔案都適用")
    func acceptsAnything() throws {
        #expect(ZipAction().accepts([try file("a.txt"), folder]))
    }

    @Test("一個資料夾：叫「資料夾名.zip」，裡面保留資料夾")
    func singleFolder() async throws {
        _ = try file("報告/內文.txt")
        let outputs = try await ZipAction().run([folder.appending(path: "報告")], choice: nil, context: ActionContext(options: .init()))
        #expect(outputs.map(\.lastPathComponent) == ["報告.zip"])
        #expect(try entries(outputs[0]) == ["報告/內文.txt"])
    }

    @Test("不同資料夾的多個檔案：合成「封存.zip」，檔案放在最上層")
    func multipleFiles() async throws {
        let a = try file("x/a.txt"), b = try file("y/b.txt")
        let outputs = try await ZipAction().run([a, b], choice: nil, context: ActionContext(options: .init()))
        #expect(outputs.map(\.lastPathComponent) == ["封存.zip"])
        #expect(try entries(outputs[0]) == ["a.txt", "b.txt"])
    }

    @Test("同名的兩個檔案：提示而不是互相蓋掉")
    func duplicateNames() async throws {
        let a = try file("x/a.txt"), b = try file("y/a.txt")
        await #expect(throws: ActionError.self) {
            try await ZipAction().run([a, b], choice: nil, context: ActionContext(options: .init()))
        }
    }
}

@MainActor
struct SelectionTests {
    private func shelf(_ count: Int) -> Shelf {
        let shelf = Shelf(number: 1)
        shelf.items = (0..<count).map { ShelfItem(url: URL(filePath: "/tmp/\($0).txt")) }
        return shelf
    }

    @Test("Shift 點：選取上次點的項目到這一個之間的範圍，往回選也可以")
    func shiftSelectsRange() {
        let shelf = shelf(5)
        let ids = shelf.items.map(\.id)
        shelf.select(ids[1], extending: false)
        shelf.select(ids[3], extending: false, range: true)
        #expect(shelf.selection == Set(ids[1...3]))
        // 起點不變，改點另一邊
        shelf.select(ids[0], extending: false, range: true)
        #expect(shelf.selection == Set(ids[0...1]))
    }

    @Test("還沒點過就按 Shift：當成一般點選")
    func shiftWithoutAnchor() {
        let shelf = shelf(3)
        let ids = shelf.items.map(\.id)
        shelf.select(ids[2], extending: false, range: true)
        #expect(shelf.selection == [ids[2]])
    }

    @Test("⌘ 點照舊是加選或取消")
    func commandToggles() {
        let shelf = shelf(3)
        let ids = shelf.items.map(\.id)
        shelf.select(ids[0], extending: false)
        shelf.select(ids[2], extending: true)
        #expect(shelf.selection == [ids[0], ids[2]])
        shelf.select(ids[0], extending: true)
        #expect(shelf.selection == [ids[2]])
    }
}
