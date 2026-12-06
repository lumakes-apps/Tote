import AppKit
import SwiftUI

/// Tote 的圖示：用 Phosphor 圖示庫（MIT，檔案在 Assets.xcassets/Phosphor，授權在 Licenses/）。
///
/// 系統圖示是對齊文字底線、每個寬高都不一樣，放進列表會上下偏、大小不一；
/// Phosphor 每個都畫在同樣的 256×256 格子裡、線條一樣粗，縮成固定大小就會置中、一致。
///
/// 名稱用 Phosphor 的檔名（例如 "swap"）；"tote-" 開頭的是照 Phosphor 格子和線寬自己畫的（壓縮、放大）。找不到就當系統圖示名稱，
/// 使用者腳本寫的 `@tote.icon` 是系統圖示名稱，照樣能用。
enum ToteIcon {
    enum Weight {
        /// 一般大小（側邊欄、選單）：線條和系統文字差不多粗
        case regular
        /// 小尺寸（暫存框的動作圖塊）：粗一點才不會顯得單薄
        case bold
    }

    /// 固定大小的 template 圖片，顏色跟著文字顏色走
    static func nsImage(_ name: String, size: CGFloat, weight: Weight = .regular) -> NSImage? {
        let asset = weight == .bold ? "Phosphor/\(name)-bold" : "Phosphor/\(name)"
        if let image = NSImage(named: asset)?.copy() as? NSImage {
            image.size = NSSize(width: size, height: size)
            image.isTemplate = true
            return image
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    /// SwiftUI 用：Phosphor 圖示固定成 size×size；系統圖示（腳本用的）照字級
    static func image(_ name: String, size: CGFloat, weight: Weight = .regular) -> Image {
        if let image = nsImage(name, size: size, weight: weight), NSImage(named: "Phosphor/\(name)") != nil {
            return Image(nsImage: image).renderingMode(.template)
        }
        return Image(systemName: name)
    }
}
