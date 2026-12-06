import Foundation
import Testing
@testable import Tote

struct CloudUploadTests {
    private func profile(pathStyle: Bool = true) -> CloudProfile {
        var p = CloudProfile.make(.r2)
        p.endpoint = "https://abc123.r2.cloudflarestorage.com"
        p.bucket = "my-files"
        p.accessKeyID = "AKID"
        p.pathStyle = pathStyle
        return p
    }

    private let links = [
        CloudUpload.Link(name: "報告.pdf", url: URL(string: "https://f.example.com/k/%E5%A0%B1%E5%91%8A.pdf")!, size: 2048),
        CloudUpload.Link(name: "a \"b\".png", url: URL(string: "https://f.example.com/k/a.png")!, size: 10),
    ]

    @Test("物件網址：路徑式和虛擬主機式；中文檔名照 S3 規則編碼")
    func objectURLs() {
        let path = S3Client(profile: profile(), secret: "s").objectURL("tote/k3/報告.pdf")
        #expect(path.absoluteString == "https://abc123.r2.cloudflarestorage.com/my-files/tote/k3/%E5%A0%B1%E5%91%8A.pdf")
        var aws = profile(pathStyle: false)
        aws.endpoint = "https://s3.ap-northeast-1.amazonaws.com/"
        let host = S3Client(profile: aws, secret: "s").objectURL("a b.png")
        #expect(host.absoluteString == "https://my-files.s3.ap-northeast-1.amazonaws.com/a%20b.png")
        // 服務網址多帶了儲存桶路徑也不會重複
        var pasted = profile()
        pasted.endpoint = "https://abc123.r2.cloudflarestorage.com/my-files"
        #expect(S3Client(profile: pasted, secret: "s").objectURL("a.png").absoluteString
                == "https://abc123.r2.cloudflarestorage.com/my-files/a.png")
    }

    @Test("分享連結：公開網址接在自訂網域後；臨時連結帶簽名和有效時間")
    func shareLinks() {
        var p = profile()
        p.linkMode = .publicURL
        p.publicBaseURL = "https://files.example.com/"
        #expect(S3Client(profile: p, secret: "s").shareLink("x/報告.pdf").absoluteString
                == "https://files.example.com/x/%E5%A0%B1%E5%91%8A.pdf")

        p.linkMode = .presigned
        p.expiryHours = 72
        let link = S3Client(profile: p, secret: "s").shareLink("x/a.png")
        let query = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(link.absoluteString.hasPrefix("https://abc123.r2.cloudflarestorage.com/my-files/x/a.png?"))
        #expect(query.first { $0.name == "X-Amz-Expires" }?.value == "259200")
        #expect(query.contains { $0.name == "X-Amz-Signature" })
    }

    @Test("物件路徑：前綴 + 8 碼隨機代碼 + 原檔名；前綴會整理成結尾一個 /")
    func objectKeys() {
        var p = profile()
        p.prefix = "/tote//"
        #expect(p.normalizedPrefix == "tote/")
        p.prefix = "  "
        #expect(p.normalizedPrefix == "")
        let key = CloudUpload.objectKey(for: "報告.pdf", prefix: "tote/")
        let parts = key.split(separator: "/")
        #expect(parts.count == 3 && parts[0] == "tote" && parts[1].count == 8 && parts[2] == "報告.pdf")
        #expect(CloudUpload.objectKey(for: "a", prefix: "") != CloudUpload.objectKey(for: "a", prefix: ""))
    }

    @Test("連結格式：一行一個、檔名＋連結、Markdown、表格（Tab 分隔）、CSV（引號跳脫）")
    func formats() {
        #expect(CloudUpload.render(links, format: .lines) == "https://f.example.com/k/%E5%A0%B1%E5%91%8A.pdf\nhttps://f.example.com/k/a.png")
        #expect(CloudUpload.render(links, format: .named).hasPrefix("報告.pdf：https://"))
        #expect(CloudUpload.render([links[0]], format: .markdown) == "[報告.pdf](https://f.example.com/k/%E5%A0%B1%E5%91%8A.pdf)")
        #expect(CloudUpload.render(links, format: .markdown).hasPrefix("- [報告.pdf]("))
        let table = CloudUpload.render(links, format: .table).components(separatedBy: "\n")
        #expect(table[0] == "檔名\t連結\t大小")
        #expect(table[1].components(separatedBy: "\t").count == 3)
        let csv = CloudUpload.csv(links)
        #expect(csv.hasPrefix("檔名,連結,大小\r\n\"報告.pdf\","))
        #expect(csv.contains("\"a \"\"b\"\".png\""))
    }

    @Test("多個檔案選壓縮：包成一個 ZIP；資料夾一律各自壓縮")
    func prepareZips() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "tote-cloud-\(UUID().uuidString)")
        let folder = dir.appending(path: "資料夾")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appending(path: "a.txt"), b = folder.appending(path: "b.txt")
        try Data("a".utf8).write(to: a)
        try Data("b".utf8).write(to: b)

        let zipped = try await CloudUpload.prepare([a, folder], multiple: .zip)
        defer { zipped.forEach { try? FileManager.default.removeItem(at: $0.deletingLastPathComponent()) } }
        #expect(zipped.count == 1 && zipped[0].pathExtension == "zip" && zipped[0].lastPathComponent.hasPrefix("Tote-"))

        let separate = try await CloudUpload.prepare([a, folder], multiple: .separate)
        defer { separate.dropFirst().forEach { try? FileManager.default.removeItem(at: $0.deletingLastPathComponent()) } }
        #expect(separate[0] == a)
        #expect(separate[1].lastPathComponent == "資料夾.zip")
        #expect(separate[1].fileSize > 0)
    }

    @Test("貼上帶空白、換行也能用；缺什麼會列出來")
    func pastedWhitespace() {
        var p = profile()
        p.endpoint = "  https://abc123.r2.cloudflarestorage.com\n"
        p.bucket = "my-files "
        p.accessKeyID = "\tAKID\n"
        #expect(p.isComplete)
        #expect(S3Client(profile: p, secret: " s \n").objectURL("a.png").absoluteString
                == "https://abc123.r2.cloudflarestorage.com/my-files/a.png")
        p.endpoint = "abc123.r2.cloudflarestorage.com"
        p.bucket = ""
        #expect(p.missingFields == ["服務網址（要是 https:// 開頭的完整網址）", "儲存桶"])
        p.endpoint = "https://abc123.r2.cloudflarestorage.com"
        p.bucket = "b"
        p.linkMode = .publicURL
        #expect(p.missingFields == ["公開網址（或把「連結」改成臨時連結）"])
    }

    @Test("舊版存的設定（少了後來加的欄位）照樣讀得進來")
    func decodesOlderProfiles() throws {
        let json = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"舊的","endpoint":"https://a.r2.cloudflarestorage.com","region":"auto","bucket":"b","accessKeyID":"k","pathStyle":true,"prefix":"","linkMode":"presigned","publicBaseURL":"","expiryHours":24}]"#
        let defaults = UserDefaults(suiteName: "tote-test-\(UUID().uuidString)")!
        defaults.set(Data(json.utf8), forKey: CloudProfileStore.key)
        let profiles = CloudProfileStore.load(defaults: defaults)
        #expect(profiles.map(\.name) == ["舊的"])
        #expect(profiles.first?.provider == .r2)
        #expect(profiles.first?.isReady == true)
    }

    @Test("設定完整度：公開網址模式要填公開網址")
    func completeness() {
        var p = profile()
        #expect(p.isComplete)
        p.linkMode = .publicURL
        #expect(!p.isComplete)
        p.publicBaseURL = "https://files.example.com"
        #expect(p.isComplete)
        p.endpoint = "https://<帳號 ID>.r2.cloudflarestorage.com"
        #expect(!p.isComplete)
    }
}
