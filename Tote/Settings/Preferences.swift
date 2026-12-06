import Foundation

/// App 層級的設定鍵與預設值（插件自己的設定在 ActionSettingsStore）
enum Preferences {
    static let shakeEnabled = "shake.enabled"
    static let shakeSensitivity = "shake.sensitivity"
    /// Inbox 檔案保留天數；0 表示永不自動清理
    static let inboxRetentionDays = "inbox.retentionDays"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            shakeEnabled: true,
            shakeSensitivity: ShakeSensitivity.standard.rawValue,
            inboxRetentionDays: 7,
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
