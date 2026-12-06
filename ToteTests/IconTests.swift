import AppKit
import Testing
@testable import Tote

struct IconTests {
    @Test("每個內建動作的圖示都在 Assets 裡，一般和粗體都有")
    func builtinIconsExist() {
        let names = ActionRegistry.builtin.map(\.icon) + ["gear", "stack", "wrench", "dots-three", "export", "cloud-arrow-up"]
        for name in names {
            #expect(NSImage(named: "Phosphor/\(name)") != nil, "缺少圖示 \(name)")
            #expect(NSImage(named: "Phosphor/\(name)-bold") != nil, "缺少粗體圖示 \(name)")
        }
    }

    @Test("找不到的名稱當系統圖示（使用者腳本用的）")
    func fallsBackToSystemSymbol() {
        #expect(ToteIcon.nsImage("doc.on.clipboard", size: 16) != nil)
    }
}
