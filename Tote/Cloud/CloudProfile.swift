import Foundation
import Security

/// 一組雲端儲存空間的設定（Cloudflare R2、AWS S3 或其他相容 S3 的服務）。
/// 可以有很多組，每組在「傳送檔案」裡變成一個「上傳到〇〇」。密鑰不存在這裡，存在鑰匙圈（`CloudSecrets`）。
struct CloudProfile: Codable, Identifiable, Hashable, Sendable {
    enum LinkMode: String, Codable, CaseIterable, Sendable {
        /// 公開網址：儲存桶綁了自己的網域或開了公開存取，連結永久有效
        case publicURL
        /// 臨時連結：儲存桶不公開也能分享，到期失效（最長 7 天）
        case presigned
    }

    var id = UUID()
    /// 哪一家（決定設定頁的提示文字）
    var provider = Preset.r2
    var name = "Cloudflare R2"
    /// 服務網址，例如 https://<帳號 ID>.r2.cloudflarestorage.com、https://s3.ap-northeast-1.amazonaws.com
    var endpoint = ""
    /// R2 填 auto；AWS 填儲存桶所在的區域，例如 ap-northeast-1
    var region = "auto"
    var bucket = ""
    var accessKeyID = ""
    /// 路徑式（服務網址/儲存桶/檔案）或虛擬主機式（儲存桶.服務網址/檔案）。R2、MinIO 用路徑式；AWS 新的儲存桶建議虛擬主機式
    var pathStyle = true
    /// 放在儲存桶裡的哪個資料夾，例如 "tote/"；空的就放最上層
    var prefix = ""
    var linkMode = LinkMode.presigned
    /// 公開網址模式用：例如 https://files.example.com 或 https://pub-xxxx.r2.dev
    var publicBaseURL = ""
    /// 臨時連結的有效時間（小時，1…168）
    var expiryHours = 24
    /// 鑰匙圈裡有沒有這組的密鑰（只記有沒有，不存密鑰本身）。
    /// 讀鑰匙圈很慢（第一次要好幾秒，App 更新後還可能跳出授權視窗），平常判斷能不能用就看這個，
    /// 真的要上傳、測試連線時才去讀密鑰
    var hasSecret = false

    init() {}

    /// 舊版存的設定少了某些欄位也讀得進來，缺的用預設值
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CloudProfile()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? d.id
        provider = try c.decodeIfPresent(Preset.self, forKey: .provider) ?? d.provider
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? d.name
        endpoint = try c.decodeIfPresent(String.self, forKey: .endpoint) ?? d.endpoint
        region = try c.decodeIfPresent(String.self, forKey: .region) ?? d.region
        bucket = try c.decodeIfPresent(String.self, forKey: .bucket) ?? d.bucket
        accessKeyID = try c.decodeIfPresent(String.self, forKey: .accessKeyID) ?? d.accessKeyID
        pathStyle = try c.decodeIfPresent(Bool.self, forKey: .pathStyle) ?? d.pathStyle
        prefix = try c.decodeIfPresent(String.self, forKey: .prefix) ?? d.prefix
        linkMode = try c.decodeIfPresent(LinkMode.self, forKey: .linkMode) ?? d.linkMode
        publicBaseURL = try c.decodeIfPresent(String.self, forKey: .publicBaseURL) ?? d.publicBaseURL
        expiryHours = try c.decodeIfPresent(Int.self, forKey: .expiryHours) ?? d.expiryHours
        // 舊版沒有這個欄位：先當作有，真的上傳時讀不到密鑰會提示
        hasSecret = try c.decodeIfPresent(Bool.self, forKey: .hasSecret) ?? true
    }

    /// 欄位都填了（密鑰另外檢查）
    var isComplete: Bool { missingFields.isEmpty }

    /// 還沒填好的欄位，設定頁用來提示「還缺什麼」
    var missingFields: [String] {
        let p = cleaned()
        var missing: [String] = []
        if p.endpoint.isEmpty {
            missing.append("服務網址")
        } else if !Self.isWebAddress(p.endpoint) {
            missing.append("服務網址（要是 https:// 開頭的完整網址）")
        }
        if p.region.isEmpty { missing.append("區域") }
        if p.bucket.isEmpty { missing.append("儲存桶") }
        if p.accessKeyID.isEmpty { missing.append("存取金鑰 ID") }
        if p.linkMode == .publicURL {
            if p.publicBaseURL.isEmpty {
                missing.append("公開網址（或把「連結」改成臨時連結）")
            } else if !Self.isWebAddress(p.publicBaseURL) {
                missing.append("公開網址（要是 https:// 開頭的完整網址）")
            }
        }
        return missing
    }

    private static func isWebAddress(_ text: String) -> Bool {
        guard let url = URL(string: text), let scheme = url.scheme, url.host?.isEmpty == false else { return false }
        return scheme == "https" || scheme == "http"
    }

    /// 去掉貼上時常帶到的前後空白、換行（從網頁複製金鑰、網址很常發生）
    func cleaned() -> CloudProfile {
        var p = self
        let trim = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        p.endpoint = trim(endpoint)
        p.region = trim(region)
        p.bucket = trim(bucket)
        p.accessKeyID = trim(accessKeyID)
        p.publicBaseURL = trim(publicBaseURL)
        p.prefix = trim(prefix)
        return p
    }

    /// 設定好、也存過密鑰，可以上傳（不讀鑰匙圈）
    var isReady: Bool { isComplete && hasSecret }

    /// 正規化後的路徑前綴：去掉開頭的 /，非空的話結尾補 /
    var normalizedPrefix: String {
        let trimmed = prefix.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        return trimmed.isEmpty ? "" : trimmed + "/"
    }

    // MARK: 範本

    enum Preset: String, Codable, CaseIterable, Identifiable, Sendable {
        case r2, aws, other
        var id: String { rawValue }
        /// 服務網址欄位的灰字範例
        var endpointExample: String {
            switch self {
            case .r2: "https://<帳號 ID>.r2.cloudflarestorage.com"
            case .aws: "https://s3.ap-northeast-1.amazonaws.com"
            case .other: "https://s3.example.com"
            }
        }

        var title: String {
            switch self {
            case .r2: "Cloudflare R2"
            case .aws: "Amazon S3"
            case .other: "其他相容 S3 的服務"
            }
        }
    }

    static func make(_ preset: Preset) -> CloudProfile {
        var profile = CloudProfile()
        profile.provider = preset
        switch preset {
        case .r2:
            // 服務網址含帳號 ID，留空讓使用者貼上（設定頁的灰字會示範格式）
            profile.name = "Cloudflare R2"
            profile.endpoint = ""
            profile.region = "auto"
            profile.pathStyle = true
        case .aws:
            profile.name = "Amazon S3"
            profile.endpoint = "https://s3.ap-northeast-1.amazonaws.com"
            profile.region = "ap-northeast-1"
            profile.pathStyle = false
        case .other:
            profile.name = "S3"
            profile.endpoint = ""
            profile.region = "us-east-1"
            profile.pathStyle = true
        }
        return profile
    }
}

/// 所有雲端設定，存在 UserDefaults（不含密鑰）
enum CloudProfileStore {
    static let key = "cloud.profiles"

    static func load(defaults: UserDefaults = .standard) -> [CloudProfile] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([CloudProfile].self, from: data)) ?? []
    }

    static func save(_ profiles: [CloudProfile], defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(profiles), forKey: key)
    }
}

/// 雲端密鑰存在 macOS 鑰匙圈，每組設定一筆
enum CloudSecrets {
    static let service = "com.lumakes.tote.cloud"

    private static func query(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: id.uuidString]
    }

    static func read(for id: UUID) -> String? {
        var q = query(id)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        let secret = String(data: data, encoding: .utf8)
        return secret?.isEmpty == false ? secret : nil
    }

    @discardableResult
    static func save(_ secret: String, for id: UUID) -> Bool {
        delete(for: id)
        guard !secret.isEmpty else { return true }
        var q = query(id)
        q[kSecValueData as String] = Data(secret.utf8)
        q[kSecAttrLabel as String] = "Tote 雲端上傳"
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete(for id: UUID) {
        SecItemDelete(query(id) as CFDictionary)
    }
}
