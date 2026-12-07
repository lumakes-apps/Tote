import AppKit
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Tote

struct ScriptActionTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "tote-scripts-\(UUID().uuidString)")

    private func write(_ name: String, _ body: String, executable: Bool = true) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try body.write(to: url, atomically: true, encoding: .utf8)
        if executable { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
        return url
    }

    @Test("讀出腳本開頭的名稱、圖示、適用類型")
    func readsMetadata() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = try write("up.sh", """
        #!/bin/zsh
        # @tote.name 上傳圖片
        # @tote.icon icloud.and.arrow.up
        # @tote.types public.image, pdf
        # @tote.share
        echo hi
        """)
        let action = ScriptAction(script: url)
        #expect(action.name == "上傳圖片")
        #expect(action.icon == "icloud.and.arrow.up")
        #expect(action.acceptedTypes == [.image, .pdf])
        #expect(action.group == .share)
        #expect(ScriptLibrary.load(from: folder).map(\.name) == ["上傳圖片"])
    }

    @Test("標頭後面的行尾註解不算進值裡")
    func ignoresTrailingComments() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = try write("up.sh", """
        #!/bin/zsh
        # @tote.name    上傳圖片    # 顯示在動作列
        # @tote.icon    icloud.and.arrow.up	# SF Symbol 名稱
        # @tote.types   public.image, pdf          # UTType 或副檔名
        # @tote.share                              # 歸到「傳送」那一組
        echo hi
        """)
        let action = ScriptAction(script: url)
        #expect(action.name == "上傳圖片")
        #expect(action.icon == "icloud.and.arrow.up")
        #expect(action.acceptedTypes == [.image, .pdf])
        #expect(action.group == .share)
    }

    @Test("沒寫描述就用檔名、任何檔案都適用")
    func defaults() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let action = ScriptAction(script: try write("rename.sh", "echo hi"))
        #expect(action.name == "rename")
        #expect(action.acceptedTypes == [.item])
        #expect(action.group == .process)
    }

    @Test("寫進 TOTE_OUTPUT_DIR 的檔案放回暫存框，參數是選取的檔案")
    func collectsOutputs() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = try write("count.sh", """
        #!/bin/zsh
        echo "50%"
        for f in "$@"; do basename "$f" >> "$TOTE_OUTPUT_DIR/names.txt"; done
        """)
        let input = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
        let progress = Locked<[Double]>([])
        let outputs = try await ScriptAction(script: script).run(
            [input, input], choice: nil,
            context: ActionContext(options: ActionOptions(), report: { value in progress.mutate { $0.append(value) } }))
        let output = try #require(outputs.first)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        #expect(try String(contentsOf: output, encoding: .utf8) == "SystemVersion.plist\nSystemVersion.plist\n")
        #expect(progress.value == [0.5])
    }

    @Test("沒產生檔案時，最後一行輸出當提示；沒有執行權限也能跑")
    func notifiesLastLine() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = try write("say.sh", "echo first\necho 完成了", executable: false)
        let notice = Locked("")
        let outputs = try await ScriptAction(script: script).run(
            [], choice: nil, context: ActionContext(options: ActionOptions(), notify: { notice.set($0) }))
        #expect(outputs.isEmpty)
        #expect(notice.value == "完成了")
    }

    @Test("結束碼不是 0：錯誤訊息帶著輸出")
    func reportsFailure() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = try write("fail.sh", "#!/bin/zsh\necho 找不到設定檔\nexit 3")
        await #expect {
            try await ScriptAction(script: script).run([], choice: nil, context: ActionContext(options: ActionOptions()))
        } throws: { error in
            error.localizedDescription.contains("結束碼 3") && error.localizedDescription.contains("找不到設定檔")
        }
    }

    @Test("範例腳本：裝進資料夾後讀得到描述，執行後顯示提示")
    func exampleScriptWorks() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = try ScriptLibrary.installExample(in: folder)
        let action = try #require(ScriptLibrary.load(from: folder).first)
        #expect(action.script.lastPathComponent == url.lastPathComponent)
        #expect(action.name == "複製檔案路徑")
        #expect(action.icon == "doc.on.clipboard")

        // 範例腳本會用 pbcopy 寫剪貼簿：先存起來，測完還原
        let saved = await MainActor.run { NSPasteboard.general.string(forType: .string) }
        defer {
            Task { @MainActor in
                NSPasteboard.general.clearContents()
                if let saved { NSPasteboard.general.setString(saved, forType: .string) }
            }
        }
        let notice = Locked("")
        let input = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
        let outputs = try await action.run([input], choice: nil,
                                           context: ActionContext(options: ActionOptions(), notify: { notice.set($0) }))
        #expect(outputs.isEmpty)
        #expect(notice.value == "已複製 1 個路徑")
    }
}

struct ShelfHistoryTests {
    @Test("最近關閉：最新的在前面，最多保留 8 筆，取出後移除，不存在的檔案略過")
    func historyLifecycle() {
        let history = ShelfHistory(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let existing = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
        let missing = URL(fileURLWithPath: "/nope/gone.png")
        for i in 0..<10 { history.record([existing], at: Date(timeIntervalSince1970: Double(i))) }
        history.record([existing, missing])
        #expect(history.entries.count == 8)
        #expect(history.entries.first?.paths.count == 2)

        let first = history.entries[0]
        #expect(history.take(first.id) == [existing])
        #expect(history.entries.count == 7)
        #expect(!history.entries.contains(first))
    }

    @Test("空的暫存框不記錄")
    func ignoresEmpty() {
        let history = ShelfHistory(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        history.record([])
        #expect(history.entries.isEmpty)
    }
}

