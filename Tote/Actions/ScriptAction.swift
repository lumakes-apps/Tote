import Foundation
import UniformTypeIdentifiers

/// 使用者自己的腳本當成插件：放進 Scripts 資料夾就出現在選單和動作列。
///
/// 腳本開頭用註解描述自己（都可以省略）：
///
///     #!/bin/zsh
///     # @tote.name   上傳到圖床
///     # @tote.icon   icloud.and.arrow.up        （SF Symbol 名稱）
///     # @tote.types  public.image, pdf          （UTType 或副檔名，預設任何檔案）
///     # @tote.share                             （歸到「傳送」那一組）
///
/// 執行方式：
/// - 選取的檔案路徑當參數傳入（"$@"）
/// - 寫進 `$TOTE_OUTPUT_DIR` 的檔案會放回暫存框
/// - 沒產生檔案時，輸出的最後一行會顯示在暫存框上
/// - 印出「42%」這種行會更新進度條；結束碼不是 0 就算失敗
struct ScriptAction: ToteAction {
    let script: URL
    let id: String
    let name: String
    let summary: String
    let icon: String
    let acceptedTypes: [UTType]
    let group: ActionGroup

    init(script: URL) {
        self.script = script
        let meta = Self.metadata(of: script)
        id = "script.\(script.lastPathComponent)"
        name = meta["name"] ?? script.deletingPathExtension().lastPathComponent
        summary = meta["summary"] ?? "自訂腳本：\(script.lastPathComponent)"
        icon = meta["icon"] ?? "terminal"
        acceptedTypes = Self.types(from: meta["types"])
        group = meta["share"] != nil ? .share : .process
    }

    var statusMessage: String? { script.path(percentEncoded: false) }

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let folder = try Inbox.newFolder()
        // 有執行權限就直接跑（看 shebang），沒有就交給 zsh
        let executable = FileManager.default.isExecutableFile(atPath: script.path)
        let lastLine = Locked("")
        let log: String
        do {
            log = try await ChildProcess.run(
                executable ? script : URL(fileURLWithPath: "/bin/zsh"),
                arguments: (executable ? [] : [script.path]) + inputs.map(\.path),
                environment: ["TOTE_OUTPUT_DIR": folder.path],
                currentDirectory: folder
            ) { line in
                if let percent = UpscaylProcess.parsePercent(line) {
                    context.report(percent / 100)
                } else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                    lastLine.set(line)
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            if case ChildProcess.Failure.exited(let status, let output) = error {
                throw ActionError.message("「\(name)」執行失敗（結束碼 \(status)）" + (output.isEmpty ? "" : "\n\n\(output)"))
            }
            throw error
        }
        _ = log

        let outputs = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        if outputs.isEmpty {
            try? FileManager.default.removeItem(at: folder)
            let message = lastLine.value
            context.notify(message.isEmpty ? "「\(name)」完成" : String(message.prefix(60)))
        }
        return outputs.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    // MARK: 讀腳本開頭的描述

    static func metadata(of script: URL) -> [String: String] {
        guard let handle = try? FileHandle(forReadingFrom: script),
              let data = try? handle.read(upToCount: 4096)
        else { return [:] }
        var result: [String: String] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n").prefix(30) {
            guard let range = line.range(of: "@tote.") else { continue }
            let rest = line[range.upperBound...]
            let parts = rest.split(separator: " ", maxSplits: 1)
            guard let key = parts.first else { continue }
            result[String(key)] = parts.count > 1 ? withoutTrailingComment(parts[1]) : ""
        }
        return result
    }

    /// 去掉行尾註解：值開頭就是 #，或 # 前面有空白，從那裡之後都不算
    private static func withoutTrailingComment(_ value: Substring) -> String {
        var end = value.endIndex
        var previous: Character = " "
        for index in value.indices {
            if value[index] == "#", previous.isWhitespace { end = index; break }
            previous = value[index]
        }
        return value[..<end].trimmingCharacters(in: .whitespaces)
    }

    static func types(from text: String?) -> [UTType] {
        guard let text, !text.isEmpty else { return [.item] }
        let types = text.split(separator: ",").compactMap { raw -> UTType? in
            let token = raw.trimmingCharacters(in: .whitespaces)
            return UTType(token) ?? UTType(filenameExtension: token)
        }
        return types.isEmpty ? [.item] : types
    }
}

/// Scripts 資料夾：裡面每個檔案就是一個插件
enum ScriptLibrary {
    static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Tote/Scripts", directoryHint: .isDirectory)
    }

    static func load(from folder: URL = folder) -> [ScriptAction] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? []
        return files
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .filter { !$0.lastPathComponent.hasSuffix(".md") && !$0.lastPathComponent.hasSuffix(".txt") }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map(ScriptAction.init(script:))
    }

    /// 放一個範例腳本，示範怎麼寫
    @discardableResult
    static func installExample(in folder: URL = folder) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "複製路徑.sh")
        let script = """
        #!/bin/zsh
        # @tote.name    複製檔案路徑
        # @tote.icon    doc.on.clipboard
        # @tote.types   public.item
        # @tote.summary 把選取檔案的完整路徑複製到剪貼簿，一行一個。
        #
        # Tote 腳本插件範例：
        # - 選取的檔案路徑以參數傳入（"$@"）
        # - 寫進 $TOTE_OUTPUT_DIR 的檔案會放回暫存框
        # - 沒產生檔案時，最後一行輸出會顯示在暫存框上
        # - 印出「42%」會更新進度條；結束碼不是 0 算失敗

        printf '%s\\n' "$@" | pbcopy
        echo "已複製 $# 個路徑"
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }
}

/// 在 @Sendable 回呼裡安全地存值
final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value { lock.lock(); defer { lock.unlock() }; return stored }
    func set(_ value: Value) { lock.lock(); stored = value; lock.unlock() }
    func mutate(_ body: (inout Value) -> Void) { lock.lock(); body(&stored); lock.unlock() }
}
