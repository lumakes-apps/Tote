import AppKit
import Foundation
import Testing
@testable import Tote

/// 連到真的 S3 相容伺服器跑完整流程。平常不跑；要跑時用環境變數給伺服器：
///
///     rclone serve s3 --auth-key ak,secret --addr 127.0.0.1:9123 <資料夾>   # 資料夾裡的子資料夾就是儲存桶
///     TEST_RUNNER_TOTE_S3_ENDPOINT=http://127.0.0.1:9123 TEST_RUNNER_TOTE_S3_BUCKET=tote-test \
///     TEST_RUNNER_TOTE_S3_KEY=ak TEST_RUNNER_TOTE_S3_SECRET=secret xcodebuild test …
@Suite(.enabled(if: ProcessInfo.processInfo.environment["TOTE_S3_ENDPOINT"] != nil), .serialized)
struct CloudIntegrationTests {
    private let env = ProcessInfo.processInfo.environment

    private var profile: CloudProfile {
        var p = CloudProfile.make(.other)
        p.name = "測試伺服器"
        p.endpoint = env["TOTE_S3_ENDPOINT"] ?? ""
        p.bucket = env["TOTE_S3_BUCKET"] ?? ""
        p.accessKeyID = env["TOTE_S3_KEY"] ?? ""
        p.region = "us-east-1"
        p.prefix = "integration/"
        p.linkMode = .presigned
        p.expiryHours = 1
        return p
    }

    private var secret: String { env["TOTE_S3_SECRET"] ?? "" }

    private func download(_ url: URL) async throws -> (Int, Data) {
        let (data, response) = try await URLSession.shared.data(from: url)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    @Test("上傳中文檔名 → 用臨時連結下載內容一致 → 刪除後連結失效")
    func uploadDownloadDelete() async throws {
        let client = S3Client(profile: profile, secret: secret)
        let dir = FileManager.default.temporaryDirectory.appending(path: "tote-int-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "報告 v2 (final).txt")
        let content = Data("Tote 上傳測試 \(UUID().uuidString)".utf8)
        try content.write(to: file)

        let key = CloudUpload.objectKey(for: file.lastPathComponent, prefix: profile.normalizedPrefix)
        let fractions = Locked<[Double]>([])
        try await client.upload(file, key: key) { f in fractions.mutate { $0.append(f) } }

        let (status, data) = try await download(client.shareLink(key))
        #expect(status == 200)
        #expect(data == content)
        #expect(fractions.value.last == 1)

        try await client.delete(key)
        let (after, _) = try await download(client.shareLink(key))
        #expect(after == 404)
    }

    @Test("密鑰錯了：上傳失敗，錯誤訊息是看得懂的中文")
    func wrongSecret() async throws {
        let client = S3Client(profile: profile, secret: "wrong-secret")
        do {
            try await client.upload(Data("x".utf8), key: "integration/wrong.txt")
            Issue.record("密鑰錯了應該要失敗")
        } catch {
            #expect(error.localizedDescription.hasPrefix("上傳失敗："))
        }
    }

    @Test("測試連線成功")
    func connectionTest() async throws {
        try await S3Client(profile: profile, secret: secret).testConnection()
    }

    @Test("完整流程：兩個檔案壓成 ZIP 上傳，表格格式的連結複製到剪貼簿，連結下載得到 ZIP")
    @MainActor
    func fullFlowZip() async throws {
        let p = profile
        CloudSecrets.save(secret, for: p.id)
        defer { CloudSecrets.delete(for: p.id) }
        // 測試會用剪貼簿，結束後還原使用者原本的內容
        let saved = NSPasteboard.general.string(forType: .string)
        defer {
            NSPasteboard.general.clearContents()
            if let saved { NSPasteboard.general.setString(saved, forType: .string) }
        }

        let dir = FileManager.default.temporaryDirectory.appending(path: "tote-int-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appending(path: "一.txt"), b = dir.appending(path: "two.txt")
        try Data("one".utf8).write(to: a)
        try Data("two".utf8).write(to: b)

        let notices = Locked<[String]>([])
        let context = ActionContext(options: ActionOptions(), report: { _ in },
                                    notify: { text in notices.mutate { $0.append(text) } })
        let produced = try await CloudUpload.run([a, b], profile: p, multiple: .zip, format: .table, context: context)
        #expect(produced.isEmpty)
        #expect(notices.value == ["已複製連結"])

        let rows = try #require(NSPasteboard.general.string(forType: .string)).components(separatedBy: "\n")
        #expect(rows.count == 2)
        let columns = rows[1].components(separatedBy: "\t")
        #expect(columns[0].hasPrefix("Tote-") && columns[0].hasSuffix(".zip"))
        let (status, data) = try await download(try #require(URL(string: columns[1])))
        #expect(status == 200)
        #expect(data.prefix(2) == Data("PK".utf8))
    }

    @Test("完整流程：CSV 格式產生連結表放進暫存框")
    @MainActor
    func fullFlowCSV() async throws {
        let p = profile
        CloudSecrets.save(secret, for: p.id)
        defer { CloudSecrets.delete(for: p.id) }
        let dir = FileManager.default.temporaryDirectory.appending(path: "tote-int-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appending(path: "a.txt")
        try Data("a".utf8).write(to: a)

        let produced = try await CloudUpload.run([a], profile: p, multiple: .separate, format: .csv,
                                                 context: ActionContext(options: ActionOptions()))
        let csv = try #require(produced.first)
        defer { try? FileManager.default.removeItem(at: csv.deletingLastPathComponent()) }
        let text = try String(contentsOf: csv, encoding: .utf8)
        #expect(text.contains("\"a.txt\",\"http"))
    }
}
