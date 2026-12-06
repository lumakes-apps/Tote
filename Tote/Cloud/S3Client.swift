import Foundation
import UniformTypeIdentifiers

/// 對一組雲端設定上傳、刪除檔案，產生分享連結
struct S3Client: Sendable {
    let profile: CloudProfile
    let signer: S3Signer

    init(profile: CloudProfile, secret: String) {
        let profile = profile.cleaned()
        self.profile = profile
        signer = S3Signer(accessKeyID: profile.accessKeyID,
                          secretAccessKey: secret.trimmingCharacters(in: .whitespacesAndNewlines),
                          region: profile.region)
    }

    /// 讀鑰匙圈裡的密鑰建立；設定不完整或沒有密鑰就丟錯
    static func make(for profile: CloudProfile) throws -> S3Client {
        guard profile.isComplete else { throw ActionError.message("「\(profile.name)」的設定還沒填完整。") }
        guard let secret = CloudSecrets.read(for: profile.id) else {
            throw ActionError.message("「\(profile.name)」沒有密鑰，請到設定的「雲端上傳」填寫。")
        }
        return S3Client(profile: profile, secret: secret)
    }

    /// 物件的網址（上傳、刪除用；路徑已照 S3 的規則編碼）
    func objectURL(_ key: String) -> URL {
        let endpoint = URL(string: profile.endpoint.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")))!
        let path = S3Signer.encodePath(key)
        // 只用服務網址的通訊協定、主機和連接埠；貼上時多帶的路徑（例如儲存桶名稱）不算
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.query = nil
        if profile.pathStyle {
            components.percentEncodedPath = "/\(S3Signer.encode(profile.bucket))/\(path)"
        } else {
            components.host = "\(profile.bucket).\(components.host ?? "")"
            components.percentEncodedPath = "/\(path)"
        }
        return components.url!
    }

    /// 給別人點的連結：公開網址或臨時連結
    func shareLink(_ key: String) -> URL {
        switch profile.linkMode {
        case .publicURL:
            let base = profile.publicBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            return URL(string: "\(base)/\(S3Signer.encodePath(key))")!
        case .presigned:
            return signer.presignedURL(for: objectURL(key), expires: min(max(profile.expiryHours, 1), 168) * 3600)
        }
    }

    // MARK: 請求

    /// 上傳一個檔案。`progress` 回報 0…1
    func upload(_ file: URL, key: String, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        var request = URLRequest(url: objectURL(key))
        request.httpMethod = "PUT"
        let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        signer.sign(&request)
        let delegate = UploadProgress(handler: progress)
        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: file, delegate: delegate)
        try Self.check(response, data: data)
    }

    func upload(_ data: Data, key: String) async throws {
        var request = URLRequest(url: objectURL(key))
        request.httpMethod = "PUT"
        request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        signer.sign(&request, payloadHash: S3Signer.sha256Hex(data))
        let (body, response) = try await URLSession.shared.upload(for: request, from: data)
        try Self.check(response, data: body)
    }

    func delete(_ key: String) async throws {
        var request = URLRequest(url: objectURL(key))
        request.httpMethod = "DELETE"
        signer.sign(&request, payloadHash: S3Signer.emptyPayloadHash)
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.check(response, data: data)
    }

    /// 測試連線：上傳一個小檔案再刪掉，回傳它的分享連結（確認連結能不能開）
    func testConnection() async throws {
        let key = profile.normalizedPrefix + "tote-connection-test-\(UUID().uuidString.prefix(8)).txt"
        try await upload(Data("Tote connection test".utf8), key: key)
        // 金鑰可能只有寫入、沒有刪除權限（上傳本來就不需要），刪不掉也算成功
        try? await delete(key)
    }

    /// 不是 2xx 就把 S3 回的錯誤代碼翻成看得懂的話
    private static func check(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw ActionError.message("伺服器沒有回應。") }
        guard !(200..<300).contains(http.statusCode) else { return }
        let body = String(data: data, encoding: .utf8) ?? ""
        let code = body.firstMatch(of: /<Code>([^<]+)<\/Code>/).map { String($0.1) }
        let message = body.firstMatch(of: /<Message>([^<]+)<\/Message>/).map { String($0.1) }
        let hint: String = switch code {
        case "SignatureDoesNotMatch": "密鑰不對，或區域填錯了"
        case "InvalidAccessKeyId": "存取金鑰 ID 不對"
        case "NoSuchBucket": "找不到這個儲存桶"
        case "AccessDenied": "這組金鑰沒有寫入這個儲存桶的權限"
        case "AuthorizationHeaderMalformed", "InvalidRegion": "區域填錯了"
        case "PermanentRedirect": "網址樣式或區域不對（AWS 試試虛擬主機式，並填正確的區域）"
        default: "HTTP \(http.statusCode)"
        }
        let detail = [code, message].compactMap { $0 }.joined(separator: "：")
        throw ActionError.message(detail.isEmpty ? "上傳失敗：\(hint)" : "上傳失敗：\(hint)（\(detail)）")
    }
}

/// 把 URLSession 的上傳進度轉給呼叫端
private final class UploadProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let handler: @Sendable (Double) -> Void
    init(handler: @escaping @Sendable (Double) -> Void) { self.handler = handler }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        handler(Double(totalBytesSent) / Double(totalBytesExpectedToSend))
    }
}
