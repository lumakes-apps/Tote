import AppKit
import SwiftUI

/// 暫存框的背景：系統的霧面材質，但狀態固定，不跟著視窗是否作用中改變。
///
/// 不用 SwiftUI 的 glassEffect：Liquid Glass 會跟著視窗作用中／非作用中換外觀
/// （點進去後變得又白又亮），SwiftUI 沒有辦法關掉。NSVisualEffectView 可以把 state 固定。
struct ShelfBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var cornerRadius: CGFloat = 24

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        // 固定為作用中的霧面效果：不管視窗是不是作用中，模糊和透明度都一樣
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.layer?.cornerRadius = cornerRadius
    }
}
