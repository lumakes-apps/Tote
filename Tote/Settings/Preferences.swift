import Foundation

/// App 層級的設定鍵與預設值（插件自己的設定在 ActionSettingsStore）
enum Preferences {
    static let shakeEnabled = "shake.enabled"
    static let shakeSensitivity = "shake.sensitivity"
    /// Inbox 檔案保留天數；0 表示永不自動清理
    static let inboxRetentionDays = "inbox.retentionDays"
    static let shelfFrost = "shelf.frost"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            shakeEnabled: true,
            shakeSensitivity: ShakeSensitivity.standard.rawValue,
            inboxRetentionDays: 7,
            shelfFrost: ShelfFrost.standard.rawValue,
        ])
    }

    static var retentionChoices: [(days: Int, title: String)] {
        [(1, "1 天"), (7, "7 天"), (30, "30 天"), (0, "永不")]
    }
}

/// 搖晃靈敏度：換算成 ShakeDetector 的擺幅與次數
enum ShakeSensitivity: String, CaseIterable, Identifiable {
    case sensitive, standard, relaxed

    var id: String { rawValue }

    /// 選項名稱直接寫出要搖幾下，選的時候就能比較，不用另外看說明
    var title: String {
        switch self {
        case .sensitive: "靈敏（小幅搖 2 下）"
        case .standard: "標準（搖 3 下）"
        case .relaxed: "不易觸發（大幅搖 4 下）"
        }
    }

    static var current: ShakeSensitivity {
        UserDefaults.standard.string(forKey: Preferences.shakeSensitivity).flatMap(Self.init) ?? .standard
    }

    func configure(_ detector: inout ShakeDetector) {
        switch self {
        case .sensitive: detector.swing = 22; detector.reversalsNeeded = 2; detector.window = 0.8
        case .standard: detector.swing = 30; detector.reversalsNeeded = 3; detector.window = 0.9
        case .relaxed: detector.swing = 45; detector.reversalsNeeded = 4; detector.window = 1.1
        }
    }
}

/// 暫存框背景的霧面程度。背景是狀態固定的系統霧面材質，上面再疊：
/// - 一層很淡的黑：調成淺灰色調（和原本 Liquid Glass 沒點進去時一樣，實測約 234 灰）
/// - 霧面時再加一層視窗底色，背景透出來的更少
enum ShelfFrost: String, CaseIterable, Identifiable {
    case standard, frosted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "標準（淡灰霧面）"
        case .frosted: "霧面（背後透出更少，字最清楚）"
        }
    }

    /// 舊版存過的「通透」等值，一律當成標準
    static func current(_ raw: String) -> ShelfFrost {
        ShelfFrost(rawValue: raw) ?? .standard
    }

    /// 調灰色調的黑色疊層
    var shade: Double { 0.05 }

    /// 額外鋪的視窗底色
    var fill: Double {
        switch self {
        case .standard: 0
        case .frosted: 0.5
        }
    }
}
