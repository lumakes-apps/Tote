import AppKit
import Quartz

/// 給系統「快速查看」面板的資料來源：要預覽哪些檔案
@MainActor
final class QuickLookSource: NSObject, @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    var urls: [URL] = []

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        urls[index] as NSURL
    }

    /// 和 Finder 一樣，預覽中再按一次空白鍵就關掉
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown, event.keyCode == KeyCode.space else { return false }
        panel.orderOut(nil)
        return true
    }
}

enum KeyCode {
    static let space: UInt16 = 49
}
