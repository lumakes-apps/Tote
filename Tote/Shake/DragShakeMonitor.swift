import AppKit

/// 偵測「正在拖曳檔案，而且在左右搖」。
///
/// 滑鼠按下後以 60Hz 取樣游標位置，不依賴拖曳期間的事件能不能送到我們這裡
/// （別的 App 拖曳時，系統跑的是它自己的追蹤迴圈）。拖曳專用剪貼簿換了內容、
/// 而且裡面有檔案，才開始判斷搖晃。只監聽滑鼠事件，不需要輔助使用權限。
@MainActor
final class DragShakeMonitor {
    private let onShake: (NSPoint) -> Void
    private let dragPasteboard = NSPasteboard(name: .drag)
    private var detector = ShakeDetector()
    private var monitors: [Any] = []
    private var timer: Timer?
    private var changeCountAtMouseDown = 0
    private var isFileDrag = false

    init(onShake: @escaping (NSPoint) -> Void) {
        self.onShake = onShake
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
        detector.reset()
        isFileDrag = false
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
            return
        }
        if !isFileDrag {
            guard dragPasteboard.changeCount != changeCountAtMouseDown else { return }
            changeCountAtMouseDown = dragPasteboard.changeCount
            isFileDrag = dragPasteboard.canReadObject(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]
            )
            guard isFileDrag else { return }
        }
        let point = NSEvent.mouseLocation
        if detector.feed(x: point.x, at: ProcessInfo.processInfo.systemUptime) {
            onShake(point)
        }
    }
}
