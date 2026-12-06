import AppKit

/// 偵測「正在拖曳能收的東西，而且在左右搖」。
///
/// 滑鼠按下後以 60Hz 取樣游標位置，不依賴拖曳期間的事件能不能送到我們這裡
/// （別的 App 拖曳時，系統跑的是它自己的追蹤迴圈）。拖曳專用剪貼簿換了內容、
/// 而且裡面有能收的東西（檔案、瀏覽器的圖片、網址），才開始判斷搖晃。只監聽滑鼠事件，不需要輔助使用權限。
@MainActor
final class DragShakeMonitor {
    private let onShake: (NSPoint) -> Void
    private let onDragEnded: () -> Void
    /// 這次拖曳有沒有搖出框
    private var didShake = false
    private let dragPasteboard = NSPasteboard(name: .drag)
    private var detector = ShakeDetector()
    private var monitors: [Any] = []
    private var timer: Timer?
    private var changeCountAtMouseDown = 0
    private var isDroppableDrag = false

    init(onShake: @escaping (NSPoint) -> Void, onDragEnded: @escaping () -> Void = {}) {
        self.onShake = onShake
        self.onDragEnded = onDragEnded
    }

    func start() {
        // 別的 App 的點擊走全域監聽；自己暫存框上的點擊（從框裡拖出再搖）走本地監聽
        let global = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseDown() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated { self?.mouseDown() }
            return event
        }
        monitors = [global, local].compactMap { $0 }
    }

    private func mouseDown() {
        // 設定裡關掉搖晃就完全不取樣
        guard UserDefaults.standard.bool(forKey: Preferences.shakeEnabled) else { return }
        detector.reset()
        didShake = false
        ShakeSensitivity.current.configure(&detector)
        isDroppableDrag = false
        changeCountAtMouseDown = dragPasteboard.changeCount
        timer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // .common 包含拖曳時的 event tracking 模式，自己發起的拖曳期間也會繼續取樣
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            timer?.invalidate()
            timer = nil
            if didShake {
                didShake = false
                onDragEnded()
            }
            return
        }
        if !isDroppableDrag {
            guard dragPasteboard.changeCount != changeCountAtMouseDown else { return }
            changeCountAtMouseDown = dragPasteboard.changeCount
            // 檔案、瀏覽器的圖片（檔案承諾或圖片資料）、網址都算
            isDroppableDrag = DropPayload.canAccept(dragPasteboard)
            guard isDroppableDrag else { return }
        }
        let point = NSEvent.mouseLocation
        if detector.feed(x: point.x, at: ProcessInfo.processInfo.systemUptime) {
            didShake = true
            onShake(point)
        }
    }
}
