import Foundation
import UniformTypeIdentifiers

/// 一個可以對暫存框裡的檔案執行的動作（插件）。
///
/// 原則：
/// - 不動原檔，結果寫成新檔案放進 Inbox，再放回暫存框、排在原檔後面
/// - 用 `acceptedTypes` 宣告吃哪些檔案類型，比對時照 UTType 的層級
///   （宣告 `.image` 就涵蓋 PNG、JPEG、HEIC…），不另外維護分類表
/// - 設定項目用宣告的方式列出，設定頁面之後依此自動產生
protocol ToteAction: Sendable {
    /// 穩定的識別碼，也是設定值的前綴，例如 "image.convert"
    var id: String { get }
    var name: String { get }
    /// 動作列圖塊上的短名稱（兩三個字），沒給就用 name
    var shortName: String { get }
    /// 設定頁上的一句話說明
    var summary: String { get }
    /// 圖示名稱：Phosphor 的檔名（見 ToteIcon），或系統圖示名稱
    var icon: String { get }
    var acceptedTypes: [UTType] { get }
    var settings: [ActionSetting] { get }
    /// 處理檔案的動作，還是把檔案送出去的動作（動作列上會收在同一個分享按鈕裡）
    var group: ActionGroup { get }
    /// 執行完把這次處理的檔案設成選取（例如打開網頁後，方便一次拖進去）
    var selectsInputsAfterRun: Bool { get }

    /// 需要外部工具的插件，找不到工具時回傳 false，就不會出現在選單
    var isAvailable: Bool { get }
    /// 設定頁上顯示的狀態（例如「已找到 Upscayl 2.15」）
    var statusMessage: String? { get }

    /// 執行前讓使用者挑的選項（例如目標格式），選單上顯示成子選單。空陣列表示直接執行。
    func choices(for inputs: [URL]) -> [ActionChoice]

    /// 這些檔案能不能用這個動作。預設是「全部都屬於 acceptedTypes」；
    /// 有額外條件的插件（例如合併至少要兩個檔案）可以自己實作
    func accepts(_ urls: [URL]) -> Bool

    /// 在背景執行，回傳產生的新檔案。要定期檢查取消（`Task.checkCancellation()`），
    /// 並用 `context.report` 回報進度
    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL]
}

/// 執行時交給插件的東西：設定值，以及回報進度的方法
struct ActionContext: Sendable {
    var options: ActionOptions
    /// 0...1 的整體進度
    var report: @Sendable (Double) -> Void = { _ in }
    /// 在暫存框上短暫顯示一句話（例如「已複製 120 字」），給不產生檔案的動作用
    var notify: @Sendable (String) -> Void = { _ in }

    /// 一次處理多個檔案時，換算成整體進度：第 `index` 個檔案做到 `fraction`
    func report(file index: Int, of count: Int, fraction: Double) {
        guard count > 0 else { return }
        report((Double(index) + min(max(fraction, 0), 1)) / Double(count))
    }
}

extension ToteAction {
    var shortName: String { name }
    var summary: String { "" }
    var settings: [ActionSetting] { [] }
    var isAvailable: Bool { true }
    var statusMessage: String? { nil }
    var group: ActionGroup { .process }
    var selectsInputsAfterRun: Bool { false }
    func choices(for inputs: [URL]) -> [ActionChoice] { [] }

    func accepts(_ urls: [URL]) -> Bool {
        allConform(urls)
    }

    /// 所有檔案都屬於宣告的類型
    func allConform(_ urls: [URL]) -> Bool {
        !urls.isEmpty && urls.allSatisfy { url in
            guard let type = url.contentType else { return false }
            return acceptedTypes.contains { type.conforms(to: $0) }
        }
    }
}

enum ActionGroup: Sendable {
    case process
    case share
}

struct ActionChoice: Sendable, Hashable, Identifiable {
    let id: String
    let title: String
}

// MARK: - 設定

enum SettingValue: Sendable, Hashable {
    case bool(Bool)
    case number(Double)
    case string(String)
}

/// 插件宣告的一個設定項目
struct ActionSetting: Sendable {
    enum Kind: Sendable {
        case toggle
        /// `percent` 為 true 時，數值以百分比顯示（0.85 → 85%）
        case slider(ClosedRange<Double>, step: Double, percent: Bool = false)
        case picker([ActionChoice])
    }

    let key: String
    let title: String
    let kind: Kind
    let defaultValue: SettingValue
    /// 設定頁上的分組標題（例如「JPEG」「PNG」）；沒給就放在「設定」
    var section: String? = nil
    /// 控制項下方的小字說明（例如「沒有安裝 Blip」）
    var note: String? = nil
    /// 不能用（例如對應的 App 沒裝）：開關顯示關閉、變灰
    var isDisabled = false
}

/// 執行時交給插件的設定值（已套用預設值）
struct ActionOptions: Sendable {
    var values: [String: SettingValue] = [:]

    func bool(_ key: String) -> Bool? {
        if case .bool(let v) = values[key] { v } else { nil }
    }

    func number(_ key: String) -> Double? {
        if case .number(let v) = values[key] { v } else { nil }
    }

    func string(_ key: String) -> String? {
        if case .string(let v) = values[key] { v } else { nil }
    }
}

/// 設定值存在 UserDefaults，鍵是 "action.<插件 id>.<設定 key>"
enum ActionSettingsStore {
    static func key(_ action: any ToteAction, _ setting: ActionSetting) -> String {
        "action.\(action.id).\(setting.key)"
    }

    static func enabledKey(_ action: any ToteAction) -> String {
        "action.\(action.id).enabled"
    }

    /// 插件預設開啟，在設定裡關掉後就不會出現在右鍵選單
    static func isEnabled(_ action: any ToteAction, defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey(action)) as? Bool ?? true
    }

    /// 清掉這個插件存過的設定值（開關狀態保留）
    static func reset(_ action: any ToteAction, defaults: UserDefaults = .standard) {
        action.settings.forEach { defaults.removeObject(forKey: key(action, $0)) }
    }

    static func options(for action: any ToteAction, defaults: UserDefaults = .standard) -> ActionOptions {
        var options = ActionOptions()
        for setting in action.settings {
            let stored = defaults.object(forKey: key(action, setting))
            options.values[setting.key] = switch (setting.defaultValue, stored) {
            case (.bool, let v as Bool): .bool(v)
            case (.number, let v as Double): .number(v)
            case (.string, let v as String): .string(v)
            default: setting.defaultValue
            }
        }
        return options
    }
}

// MARK: - 註冊表

enum ActionRegistry {
    /// 內建插件加上 Scripts 資料夾裡的腳本（每次讀取，新增腳本不用重開），依使用者排的順序
    static var all: [any ToteAction] { all(defaults: .standard) }

    static func all(defaults: UserDefaults) -> [any ToteAction] {
        sorted(builtin + ScriptLibrary.load(), by: order(defaults: defaults))
    }

    // MARK: 順序

    /// 使用者在設定裡拖曳排好的順序：插件 id 用換行串起來（字串才能直接給 @AppStorage 用）
    static let orderKey = "actions.order"

    static func order(defaults: UserDefaults = .standard) -> [String] {
        (defaults.string(forKey: orderKey) ?? "").split(separator: "\n").map(String.init)
    }

    static func setOrder(_ ids: [String], defaults: UserDefaults = .standard) {
        defaults.set(ids.joined(separator: "\n"), forKey: orderKey)
    }

    /// 排過的照排好的順序；沒排過的（新加的腳本、新版多出的插件）接在後面，維持原本的順序
    static func sorted(_ actions: [any ToteAction], by order: [String]) -> [any ToteAction] {
        var rank: [String: Int] = [:]
        for (index, id) in order.enumerated() where rank[id] == nil { rank[id] = index }
        return actions.enumerated().sorted { a, b in
            switch (rank[a.element.id], rank[b.element.id]) {
            case let (x?, y?): x < y
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): a.offset < b.offset
            }
        }.map(\.element)
    }

    /// 在同一組（內建／腳本）裡拖曳移動後，存下所有插件的新順序
    static func move(in group: [any ToteAction], from source: IndexSet, to destination: Int,
                     defaults: UserDefaults = .standard) {
        var moved = group.map(\.id)
        moved.move(fromOffsets: source, toOffset: destination)
        let groupIDs = Set(moved)
        var remaining = all(defaults: defaults).map(\.id).filter { !groupIDs.contains($0) }.makeIterator()
        var movedIterator = moved.makeIterator()
        // 這一組的位置不變、組內換成新順序，其他插件原地不動
        let ids = all(defaults: defaults).map { groupIDs.contains($0.id) ? movedIterator.next()! : remaining.next()! }
        setOrder(ids, defaults: defaults)
    }

    static let builtin: [any ToteAction] = [
        ConvertImageAction(),
        CompressImageAction(),
        UpscaleImageAction(),
        RemoveBackgroundAction(),
        RecognizeTextAction(),
        EditImageAction(),
        MergePDFAction(),
        PDFToImagesAction(),
        BentoPDFAction(),
        // 通用：任何檔案都能用
        ZipAction(),
        // 通用：任何檔案都能用的傳送
        SendFilesAction(),
    ]

    /// 對這些檔案全部適用、而且沒被關掉的動作
    static func actions(for urls: [URL], defaults: UserDefaults = .standard) -> [any ToteAction] {
        candidates(for: urls, defaults: defaults).filter(\.isAvailable)
    }

    /// 沒被關掉、檔案也適用的動作，包含缺工具暫時不能用的（動作列上會變淡）
    static func candidates(for urls: [URL], defaults: UserDefaults = .standard) -> [any ToteAction] {
        all(defaults: defaults).filter { ActionSettingsStore.isEnabled($0, defaults: defaults) && $0.accepts(urls) }
    }
}

enum ActionError: LocalizedError {
    case failed(URL)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .failed(let url): "無法處理「\(url.lastPathComponent)」"
        case .message(let text): text
        }
    }
}

extension URL {
    /// 檔案的 UTType：先問檔案系統，讀不到再看副檔名
    /// 捷徑（符號連結）看的是指向的那個檔案，不然會被當成「連結」而不是圖片
    var contentType: UTType? {
        (try? resolvingSymlinksInPath().resourceValues(forKeys: [.contentTypeKey]).contentType)
            ?? UTType(filenameExtension: pathExtension)
    }
}
