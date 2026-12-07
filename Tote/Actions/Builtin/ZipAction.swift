import Foundation
import UniformTypeIdentifiers

/// 把選取的檔案和資料夾壓縮成一個 ZIP，和 Finder 的「壓縮」一樣。
/// 一個項目就叫「<名稱>.zip」；多個項目叫「封存.zip」，檔案直接放在 ZIP 的最上層。
struct ZipAction: ToteAction {
    let id = "file.zip"
    let name = "壓縮成 ZIP"
    let shortName = "壓縮 ZIP"
    let summary = "把選取的檔案和資料夾壓縮成一個 ZIP。"
    let icon = "file-zip"
    let acceptedTypes: [UTType] = [.item]

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let folder = try Inbox.newFolder()
        do {
            if inputs.count == 1 {
                let output = folder.appending(path: "\(inputs[0].lastPathComponent).zip")
                try await Self.ditto(inputs[0], to: output, keepParent: true)
                return [output]
            }
            // 多個項目可能在不同資料夾：先複製到同一個暫存資料夾（APFS 上是副本參照，不會真的多佔空間）
            let staging = folder.appending(path: "staging")
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            for input in inputs {
                try Task.checkCancellation()
                let target = staging.appending(path: input.lastPathComponent)
                guard !FileManager.default.fileExists(atPath: target.path) else {
                    throw ActionError.message("有兩個項目都叫「\(input.lastPathComponent)」，無法放進同一個 ZIP。")
                }
                try FileManager.default.copyItem(at: input, to: target)
            }
            let output = folder.appending(path: "封存.zip")
            try await Self.ditto(staging, to: output, keepParent: false)
            try? FileManager.default.removeItem(at: staging)
            return [output]
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// 用系統的 ditto 壓縮（中文檔名不會亂碼）。ZIP 多半是要傳給別人的，不帶 macOS 專屬的資源和延伸屬性，
    /// Windows 解開才不會多出一堆 __MACOSX/._ 檔案（Finder 的「壓縮」會帶）
    private static func ditto(_ item: URL, to output: URL, keepParent: Bool) async throws {
        try await ChildProcess.run(URL(fileURLWithPath: "/usr/bin/ditto"),
                                   arguments: ["-c", "-k", "--norsrc", "--noextattr", "--noacl"] + (keepParent ? ["--keepParent"] : [])
                                       + [item.path, output.path])
    }
}
