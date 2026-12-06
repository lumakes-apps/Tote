import CryptoKit
import Foundation

/// S3 的請求簽名（AWS Signature Version 4）。Cloudflare R2、AWS S3、Backblaze B2、MinIO 都用這一套。
///
/// 用系統內建的 CryptoKit 算，不需要 AWS 的套件。規格：
/// https://docs.aws.amazon.com/AmazonS3/latest/API/sig-v4-authenticating-requests.html
struct S3Signer: Sendable {
    let accessKeyID: String
    let secretAccessKey: String
    let region: String
    let service = "s3"

    /// 不對內容算雜湊（S3 和 R2 走 HTTPS 時都接受），大檔案上傳不用先整個讀一遍
    static let unsignedPayload = "UNSIGNED-PAYLOAD"
    static let emptyPayloadHash = sha256Hex(Data())

    // MARK: 簽在 header 裡（上傳、刪除）

    /// 幫請求加上 x-amz-date、x-amz-content-sha256 和 Authorization。
    /// 請求裡已經有的 header（例如 Content-Type、Range）會一起簽進去
    func sign(_ request: inout URLRequest, payloadHash: String = unsignedPayload, date: Date = Date()) {
        guard let url = request.url else { return }
        let (amzDate, day) = Self.timestamps(date)
        request.setValue(amzDate, forHTTPHeaderField: "x-amz-date")
        request.setValue(payloadHash, forHTTPHeaderField: "x-amz-content-sha256")

        var headers: [String: String] = ["host": Self.hostHeader(url)]
        for (name, value) in request.allHTTPHeaderFields ?? [:] {
            headers[name.lowercased()] = value.trimmingCharacters(in: .whitespaces)
        }
        let signedHeaders = headers.keys.sorted()
        let canonical = [
            request.httpMethod ?? "GET",
            Self.canonicalPath(url),
            Self.canonicalQuery(url),
            signedHeaders.map { "\($0):\(headers[$0]!)\n" }.joined(),
            signedHeaders.joined(separator: ";"),
            payloadHash,
        ].joined(separator: "\n")

        let scope = "\(day)/\(region)/\(service)/aws4_request"
        let signature = self.signature(canonical: canonical, amzDate: amzDate, day: day, scope: scope)
        request.setValue(
            "AWS4-HMAC-SHA256 Credential=\(accessKeyID)/\(scope), SignedHeaders=\(signedHeaders.joined(separator: ";")), Signature=\(signature)",
            forHTTPHeaderField: "Authorization"
        )
    }

    // MARK: 簽在網址裡（臨時連結）

    /// 產生有時效的下載連結：拿到連結的人不用帳號就能下載，`expires` 秒後失效（S3 最長 7 天）
    func presignedURL(for url: URL, method: String = "GET", expires: Int, date: Date = Date()) -> URL {
        let (amzDate, day) = Self.timestamps(date)
        let scope = "\(day)/\(region)/\(service)/aws4_request"
        var items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        items += [
            URLQueryItem(name: "X-Amz-Algorithm", value: "AWS4-HMAC-SHA256"),
            URLQueryItem(name: "X-Amz-Credential", value: "\(accessKeyID)/\(scope)"),
            URLQueryItem(name: "X-Amz-Date", value: amzDate),
            URLQueryItem(name: "X-Amz-Expires", value: String(min(max(expires, 1), 604_800))),
            URLQueryItem(name: "X-Amz-SignedHeaders", value: "host"),
        ]
        let query = Self.encodeQuery(items)
        let canonical = [
            method,
            Self.canonicalPath(url),
            query,
            "host:\(Self.hostHeader(url))\n",
            "host",
            Self.unsignedPayload,
        ].joined(separator: "\n")
        let signature = self.signature(canonical: canonical, amzDate: amzDate, day: day, scope: scope)

        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.percentEncodedQuery = query + "&X-Amz-Signature=\(signature)"
        return components.url!
    }

    // MARK: 計算

    private func signature(canonical: String, amzDate: String, day: String, scope: String) -> String {
        let stringToSign = ["AWS4-HMAC-SHA256", amzDate, scope, Self.sha256Hex(Data(canonical.utf8))].joined(separator: "\n")
        var key = SymmetricKey(data: Data("AWS4\(secretAccessKey)".utf8))
        for part in [day, region, service, "aws4_request"] {
            key = SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: Data(part.utf8), using: key)))
        }
        let code = HMAC<SHA256>.authenticationCode(for: Data(stringToSign.utf8), using: key)
        return Data(code).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func timestamps(_ date: Date) -> (amzDate: String, day: String) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let amzDate = formatter.string(from: date)
        return (amzDate, String(amzDate.prefix(8)))
    }

    private static func hostHeader(_ url: URL) -> String {
        let host = url.host ?? ""
        guard let port = url.port, !(url.scheme == "https" && port == 443), !(url.scheme == "http" && port == 80) else {
            return host
        }
        return "\(host):\(port)"
    }

    /// 網址路徑本身就要用 `encode` 的規則編碼過（見 S3Client.objectURL），這裡照原樣使用
    private static func canonicalPath(_ url: URL) -> String {
        let path = url.path(percentEncoded: true)
        return path.isEmpty ? "/" : path
    }

    private static func canonicalQuery(_ url: URL) -> String {
        encodeQuery(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
    }

    private static func encodeQuery(_ items: [URLQueryItem]) -> String {
        let pairs: [(name: String, value: String)] = items.map { (encode($0.name), encode($0.value ?? "")) }
        let sorted = pairs.sorted { a, b in a.name == b.name ? a.value < b.value : a.name < b.name }
        return sorted.map { "\($0.name)=\($0.value)" }.joined(separator: "&")
    }

    /// AWS 的網址編碼：只有英數字和 - _ . ~ 不編碼，其他（包括中文、空白、/）都編成 %XX
    static func encode(_ string: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
        return string.addingPercentEncoding(withAllowedCharacters: unreserved) ?? string
    }

    /// 物件路徑的編碼：每一段各自編碼，保留中間的 /
    static func encodePath(_ key: String) -> String {
        key.split(separator: "/", omittingEmptySubsequences: false).map { encode(String($0)) }.joined(separator: "/")
    }
}
