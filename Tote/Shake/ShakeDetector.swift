import Foundation

/// 判斷拖曳中的左右搖晃：在 `window` 秒內換方向達 `reversalsNeeded` 次就觸發。
/// 純邏輯、不碰 AppKit，方便單元測試。
struct ShakeDetector {
    /// 每一次擺動至少要移動幾 pt，才算換方向（太小會把手抖當成搖晃）
    var swing: Double = 30
    var window: TimeInterval = 0.9
    var reversalsNeeded = 3
    /// 觸發後這段時間內不再觸發，避免一次搖太久開出好幾個框
    var cooldown: TimeInterval = 0.7

    private var startX: Double?
    private var direction = 0
    private var extreme = 0.0
    private var reversals: [TimeInterval] = []
    private var lastTrigger: TimeInterval = -.infinity

    mutating func reset() {
        startX = nil
        direction = 0
        reversals = []
        lastTrigger = -.infinity
    }

    /// 餵入游標的 x 座標與時間；回傳 true 代表這次移動觸發了搖晃。
    mutating func feed(x: Double, at time: TimeInterval) -> Bool {
        guard let start = startX else {
            startX = x
            extreme = x
            return false
        }
        switch direction {
        case 0:
            if x - start > swing { direction = 1; extreme = x }
            else if start - x > swing { direction = -1; extreme = x }
        case 1:
            if x > extreme { extreme = x }
            else if extreme - x > swing { reversals.append(time); direction = -1; extreme = x }
        default:
            if x < extreme { extreme = x }
            else if x - extreme > swing { reversals.append(time); direction = 1; extreme = x }
        }
        reversals.removeAll { time - $0 >= window }
        guard reversals.count >= reversalsNeeded, time - lastTrigger > cooldown else { return false }
        reversals.removeAll()
        lastTrigger = time
        return true
    }
}
