import Testing
@testable import Tote

struct ShakeDetectorTests {
    /// 每隔 `step` 秒依序餵入 x 座標，回傳觸發次數
    private func triggers(_ xs: [Double], step: Double = 0.05, detector: ShakeDetector = ShakeDetector()) -> Int {
        var detector = detector
        var count = 0
        for (index, x) in xs.enumerated() where detector.feed(x: x, at: Double(index) * step) {
            count += 1
        }
        return count
    }

    /// 在 0 和 amplitude 之間來回 `swings` 次
    private func shake(swings: Int, amplitude: Double = 60) -> [Double] {
        (0...swings).map { $0.isMultiple(of: 2) ? 0 : amplitude }
    }

    @Test("快速左右搖三次會觸發")
    func quickShakeTriggers() {
        #expect(triggers(shake(swings: 4)) == 1)
    }

    @Test("單向拖曳不會觸發")
    func straightDragDoesNotTrigger() {
        #expect(triggers(Array(stride(from: 0, through: 600, by: 20))) == 0)
    }

    @Test("搖太慢不會觸發")
    func slowShakeDoesNotTrigger() {
        #expect(triggers(shake(swings: 8), step: 0.5) == 0)
    }

    @Test("擺幅太小（手抖）不會觸發")
    func tinyWiggleDoesNotTrigger() {
        #expect(triggers(shake(swings: 10, amplitude: 15)) == 0)
    }

    @Test("冷卻時間內持續搖只觸發一次")
    func cooldownPreventsRepeat() {
        // 0.05 秒一次擺動，9 次擺動約 0.45 秒，仍在 0.7 秒冷卻內
        #expect(triggers(shake(swings: 9)) == 1)
    }

    @Test("冷卻過後再搖可以開第二個框")
    func shakeAgainAfterCooldown() {
        let first = shake(swings: 4)
        let pause = Array(repeating: 0.0, count: 20)      // 停 1 秒
        let second = shake(swings: 4)
        #expect(triggers(first + pause + second) == 2)
    }
}
