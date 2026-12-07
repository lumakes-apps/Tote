import SwiftUI

struct ShelfView: View {
    let shelf: Shelf
    let manager: ShelfManager
    let onSizeChange: (CGSize) -> Void

    @State private var appeared = false
    @State private var hovering = false
    @AppStorage(Preferences.shelfFrost) private var frost = ShelfFrost.standard.rawValue

    /// 開發時用 -ToteDebugMaterial 比較不同材質；正式版用 popover
    private static var debugMaterial: NSVisualEffectView.Material {
        #if DEBUG
        let raw = UserDefaults.standard.integer(forKey: "ToteDebugMaterial")
        if raw > 0, let material = NSVisualEffectView.Material(rawValue: raw) { return material }
        #endif
        return .popover
    }

    private static let columns = 4
    private static let cellWidth: CGFloat = 76
    /// ItemCell 的實際高度：上下 4 + 縮圖 56 + 間距 4 + 檔名 30
    private static let cellHeight: CGFloat = 98
    private static let gridSpacing: CGFloat = 8
    /// 最多顯示兩列半，露出一點第三列，提示可以往下捲
    private static let maxGridHeight: CGFloat = cellHeight * 2.5 + gridSpacing * 2
    private static let edgeInset: CGFloat = 18

    var body: some View {
        Group {
            if shelf.isExpanded { expanded } else { collapsed }
        }
        // 霧面背景：狀態固定，點進去、滑過都不會變（見 ShelfBackground）。
        // 上面再鋪一層半透明的視窗底色，霧面程度由設定決定
        .background {
            let level = ShelfFrost.current(frost)
            ZStack {
                ShelfBackground(material: Self.debugMaterial)
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(level.fill))
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.black.opacity(level.shade))
            }
        }
        // 視窗本身不畫系統陰影（見 ShelfPanel），改由這裡畫貼著圓角形狀的陰影；
        // 半徑 + 位移小於外圍留白 14，不會被視窗邊緣切掉
        .background {
            RoundedRectangle(cornerRadius: 24)
                .fill(.black.opacity(0.001))
                .shadow(color: .black.opacity(0.3), radius: 9, y: 3)
        }
        // 極細的外框，淺色背景上也看得出框的邊緣
        .overlay {
            RoundedRectangle(cornerRadius: 24).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5)
        }
        .overlay {
            if shelf.isTargeted {
                RoundedRectangle(cornerRadius: 24).strokeBorder(Brand.macaronDeep, lineWidth: 3)
            }
        }
        .overlay(alignment: .top) {
            if !shelf.isExpanded { TitleTab(number: shelf.number).offset(y: -11) }
        }
        // 只有收合時放大回饋；展開時不放大，動作列圖塊的位置才和拖放判斷一致
        .scaleEffect(shelf.isTargeted && !shelf.isExpanded ? 1.04 : 1)
        .padding(14)
        .fixedSize()
        .onHover { hovering = $0 }
        .scaleEffect(appeared ? 1 : 0.85)
        .opacity(appeared ? 1 : 0)
        .onAppear { withAnimation(.spring(duration: 0.25, bounce: 0.35)) { appeared = true } }
        .animation(.snappy(duration: 0.18), value: shelf.isTargeted)
        .animation(.snappy(duration: 0.22), value: shelf.isExpanded)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSizeChange($0) }
    }

    // MARK: ① ② 收合：空的虛線框，或疊成一疊

    private var collapsed: some View {
        Group {
            if shelf.items.isEmpty {
                VStack(spacing: 6) {
                    if shelf.pending > 0 {
                        ProgressView().controlSize(.small)
                        Text("存檔中…").font(.callout)
                    } else {
                        Image(systemName: "tray.and.arrow.down").font(.title2)
                        Text("放這裡").font(.callout)
                    }
                }
                .foregroundStyle(shelf.isTargeted ? AnyShapeStyle(Brand.accent) : AnyShapeStyle(.secondary))
                .frame(width: 96, height: 96)
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .foregroundStyle(.secondary)
                }
            } else {
                StackPreview(items: Array(shelf.items.suffix(3)))
                    .frame(width: 96, height: 96)
                    .overlay(alignment: .topTrailing) { CountBadge(count: shelf.items.count) }
                    .overlay(alignment: .bottomTrailing) {
                        if shelf.pending > 0 && shelf.jobs.isEmpty { ProgressView().controlSize(.small) }
                    }
                    .overlay {
                        DragSource(
                            urls: shelf.items.map(\.url),
                            onBegin: { manager.dragBegan(from: shelf, itemIDs: Set(shelf.items.map(\.id))) },
                            onEnd: { manager.dragEnded(operation: $0) },
                            onClick: { shelf.isExpanded = true },
                            menu: { manager.actionMenu(for: Set(shelf.items.map(\.id)), in: shelf) }
                        )
                        .help("點一下展開、直接拖出全部，或按右鍵處理全部檔案")
                    }
            }
        }
        .padding(14)
        .overlay(alignment: .bottom) {
            if let job = shelf.jobs.first {
                CompactJobView(job: job, more: shelf.jobs.count - 1).offset(y: 10)
            } else if let notice = shelf.notice {
                NoticeView(text: notice).offset(y: 10)
            }
        }
        .overlay(alignment: .topLeading) {
            if hovering { CloseButton(isDestructive: true) { manager.close(shelf) }.offset(x: -6, y: -6) }
        }
    }

    // MARK: ③ 展開：格狀列表

    private var expanded: some View {
        let rows = CGFloat(max((shelf.items.count + Self.columns - 1) / Self.columns, 1))
        let contentHeight = rows * Self.cellHeight + (rows - 1) * Self.gridSpacing
        let scrolls = contentHeight > Self.maxGridHeight
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                // 標題這一整條就是標題列：拖著它移動暫存框
                HStack(spacing: 8) {
                    Text("暫存 \(shelf.number)").font(.headline)
                    Text("\(shelf.items.count) 個檔案").font(.caption).foregroundStyle(.secondary)
                    if shelf.pending > 0 { ProgressView().controlSize(.small) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay { WindowDragHandle() }
                .help("拖曳移動暫存框")
                Button { shelf.isExpanded = false } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .frame(width: 22, height: 22)
                }
                .help("縮小")
                // 紅色：關掉就不保留這個暫存框
                Button { manager.close(shelf) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red)
                        .frame(width: 22, height: 22)
                }
                .help("關閉暫存框（裡面的項目不會保留）")
            }
            .buttonStyle(.borderless)

            ForEach(shelf.jobs) { JobRow(job: $0) }
            if let notice = shelf.notice {
                NoticeView(text: notice).frame(maxWidth: .infinity)
            }

            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(Self.cellWidth), spacing: 8), count: Self.columns),
                    spacing: Self.gridSpacing
                ) {
                    ForEach(shelf.items) { item in
                        ItemCell(item: item, shelf: shelf, manager: manager)
                    }
                }
            }
            .frame(height: min(contentHeight, Self.maxGridHeight))
            .scrollDisabled(!scrolls)
            .scrollIndicators(scrolls ? .automatic : .never)

            ActionBar(shelf: shelf, manager: manager)
                // 檔名只有一行時格子下方本來就留白，動作列往上靠一點
                .padding(.top, -4)
        }
        .padding(.horizontal, Self.edgeInset)
        .padding(.top, 14)
        .padding(.bottom, Self.edgeInset)
        .frame(width: CGFloat(Self.columns) * Self.cellWidth + CGFloat(Self.columns - 1) * Self.gridSpacing + Self.edgeInset * 2)
    }
}

private struct ItemCell: View {
    let item: ShelfItem
    let shelf: Shelf
    let manager: ShelfManager
    @State private var hovering = false

    private var isSelected: Bool { shelf.selection.contains(item.id) }

    /// 和 Finder 圖像顯示方式一樣的選取外觀：縮圖後面淺灰圓角底、檔名變成重點色的標籤
    var body: some View {
        VStack(spacing: 4) {
            Thumbnail(url: item.url)
                .padding(4)
                .background(
                    isSelected ? AnyShapeStyle(Brand.wash) : AnyShapeStyle(.primary.opacity(hovering ? 0.06 : 0)),
                    in: .rect(cornerRadius: 8, style: .continuous)
                )
                .overlay {
                    // 和 Finder 一樣：從已選取的項目拖，帶走整個選取範圍（依框裡的順序）
                    let dragIDs = isSelected ? shelf.selection : [item.id]
                    DragSource(
                        urls: shelf.items.filter { dragIDs.contains($0.id) }.map(\.url),
                        onBegin: { manager.dragBegan(from: shelf, itemIDs: dragIDs) },
                        onEnd: { manager.dragEnded(operation: $0) },
                        onClick: {
                            let flags = NSEvent.modifierFlags
                            shelf.select(item.id, extending: flags.contains(.command), range: flags.contains(.shift))
                        },
                        // 和 Finder 一樣：在已選取的項目上按右鍵，處理整個選取範圍
                        menu: {
                            let ids = shelf.selection.contains(item.id) ? shelf.selection : [item.id]
                            return manager.actionMenu(for: ids, in: shelf)
                        }
                    )
                }
            Text(item.url.lastPathComponent)
                .font(.caption)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .foregroundStyle(isSelected ? AnyShapeStyle(Brand.ink) : AnyShapeStyle(.primary))
                .padding(.horizontal, isSelected ? 4 : 0)
                .padding(.vertical, isSelected ? 1 : 0)
                .background(isSelected ? AnyShapeStyle(Brand.fill) : AnyShapeStyle(.clear),
                            in: .rect(cornerRadius: 4, style: .continuous))
                .frame(maxWidth: 76)
                .frame(height: 30, alignment: .top)
        }
        .frame(width: 76)
        .overlay(alignment: .topTrailing) {
            if hovering {
                CloseButton {
                    shelf.items.removeAll { $0.id == item.id }
                    if shelf.items.isEmpty { manager.close(shelf) }
                }
                .help("從暫存框移除（原檔不受影響）")
            }
        }
        .onHover { hovering = $0 }
    }
}

private struct StackPreview: View {
    let items: [ShelfItem]
    private static let tilts: [Double] = [8, -7, 0]

    var body: some View {
        ZStack {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let fromTop = items.count - 1 - index
                Thumbnail(url: item.url)
                    .rotationEffect(.degrees(Self.tilts[2 - fromTop]))
                    .offset(x: fromTop == 2 ? 6 : fromTop == 1 ? -5 : 0, y: CGFloat(fromTop) * 2)
            }
        }
    }
}

private struct CountBadge: View {
    let count: Int
    var body: some View {
        Text("\(count)")
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(Brand.fill, in: .capsule)
    }
}

/// 小圓形叉叉。`isDestructive` 是關掉整個暫存框（紅色）；否則只是從框裡移除項目（灰色）
private struct CloseButton: View {
    var isDestructive = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(isDestructive ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: 20, height: 20)
                .background(isDestructive ? AnyShapeStyle(.red) : AnyShapeStyle(.regularMaterial), in: .circle)
                .shadow(radius: 1.5, y: 1)
        }
        .buttonStyle(.plain)
    }
}

/// 收合時框頂端的名牌：同時是標題列，拖著它移動整個框
private struct TitleTab: View {
    let number: Int
    @State private var hovering = false
    var body: some View {
        Text("暫存 \(number)")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(.regularMaterial, in: .capsule)
            .shadow(color: .black.opacity(hovering ? 0.25 : 0.12), radius: hovering ? 3 : 1.5, y: 1)
            .scaleEffect(hovering ? 1.06 : 1)
            .overlay { WindowDragHandle() }
            .onHover { hovering = $0 }
            .animation(.snappy(duration: 0.15), value: hovering)
            .help("拖曳移動暫存框")
    }
}

// MARK: - 執行中的動作

/// 展開時：每個動作一列，有名稱、進度條、取消
private struct JobRow: View {
    let job: ShelfJob

    var body: some View {
        HStack(spacing: 8) {
            ToteIcon.image(job.icon, size: 16).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(job.title).font(.caption)
                    Spacer()
                    if let fraction = job.fraction {
                        Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                ProgressView(value: job.fraction).controlSize(.small)
            }
            CancelJobButton(job: job)
        }
        .padding(8)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 10))
    }
}

/// 收合時：疊圖下方的小膠囊
private struct CompactJobView: View {
    let job: ShelfJob
    let more: Int

    var body: some View {
        HStack(spacing: 5) {
            ProgressView(value: job.fraction)
                .controlSize(.mini)
                .frame(width: 54)
            if more > 0 {
                Text("+\(more)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            CancelJobButton(job: job)
        }
        .padding(.leading, 8).padding(.trailing, 3).padding(.vertical, 3)
        .background(.regularMaterial, in: .capsule)
        .help(job.title)
    }
}

private struct CancelJobButton: View {
    let job: ShelfJob

    var body: some View {
        Button { job.cancel() } label: {
            Image(systemName: "xmark.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("取消")
    }
}

/// 動作完成的短暫提示
private struct NoticeView: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(.regularMaterial, in: .capsule)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }
}

// MARK: - 動作列

/// 展開時底部的動作列：對選取的項目（沒選就是全部）列出適用的動作。
/// 每個動作是「圖示＋短名稱」的圖塊（參考 Dropzone、Finder 快速動作），一眼看得出用途；
/// 放不下的收進「更多」，傳送類固定收在最後的「傳送」。
private struct ActionBar: View {
    let shelf: Shelf
    let manager: ShelfManager

    /// 一列最多幾個圖塊
    private static let slots = 6

    var body: some View {
        let ids = shelf.targetIDs
        let urls = shelf.items.filter { ids.contains($0.id) }.map(\.url)
        let all = ActionRegistry.candidates(for: urls)
        // 缺工具的動作還是列出來但變淡，排在能用的後面（放不下時先收進「更多」）
        let available = Set(all.filter(\.isAvailable).map(\.id))
        let process = all.filter { $0.group == .process }
        let actions = process.filter { available.contains($0.id) } + process.filter { !available.contains($0.id) }
        let shares = all.filter { $0.group == .share }
        let room = Self.slots - (shares.isEmpty ? 0 : 1)
        let visible = actions.count <= room ? actions : Array(actions.prefix(room - 1))
        let overflow = Array(actions.dropFirst(visible.count))

        VStack(alignment: .leading, spacing: 6) {
            Text(shelf.selection.isEmpty ? "全部 \(urls.count) 個" : "已選 \(urls.count) 個")
                .font(.caption)
                .foregroundStyle(.secondary)
            if all.isEmpty {
                Text("沒有適用的動作").font(.caption).foregroundStyle(.tertiary)
            } else {
                HStack(spacing: 6) {
                    ForEach(visible, id: \.id) { action in
                        Group {
                            if available.contains(action.id) {
                                ActionTileButton(action: action, urls: urls, isDropTarget: shelf.dropTile == action.id) { choice in
                                    manager.run(action, choice: choice, on: ids, in: shelf)
                                }
                            } else {
                                Button { manager.showTools() } label: {
                                    ActionTile(symbol: action.icon, title: action.shortName,
                                               isDropTarget: shelf.dropTile == action.id, isDimmed: true)
                                }
                                .buttonStyle(.plain)
                                .help("\(action.name)：\(ExternalTools.unavailableReason(for: action))。點一下看怎麼安裝")
                            }
                        }
                        .tileDropTarget(action.id, actions: [action.id], in: shelf)
                    }
                    if !overflow.isEmpty {
                        Menu {
                            ForEach(overflow, id: \.id) { action in
                                ActionMenuEntry(action: action, urls: urls, isAvailable: available.contains(action.id),
                                                showTools: manager.showTools) { choice in
                                    manager.run(action, choice: choice, on: ids, in: shelf)
                                }
                            }
                        } label: {
                            ActionTile(symbol: "dots-three", title: "更多", isDropTarget: shelf.dropTile == "more")
                        }
                        .tileMenuStyle()
                        .help(overflow.map(\.name).joined(separator: "、"))
                        .tileDropTarget("more", actions: overflow.map(\.id), in: shelf)
                    }
                    if shares.count == 1, let send = shares.first, available.contains(send.id) {
                        // 只有「傳送檔案」一個：直接用它的選項（AirDrop、Blip…），不用再多一層選單
                        ActionTileButton(action: send, urls: urls, isDropTarget: shelf.dropTile == "share") { choice in
                            manager.run(send, choice: choice, on: ids, in: shelf)
                        }
                        .tileDropTarget("share", actions: [send.id], in: shelf)
                    } else if !shares.isEmpty {
                        // 還有使用者腳本歸在「傳送」：收成一個選單
                        Menu {
                            ForEach(shares, id: \.id) { action in
                                ActionMenuEntry(action: action, urls: urls, isAvailable: available.contains(action.id),
                                                showTools: manager.showTools) { choice in
                                    manager.run(action, choice: choice, on: ids, in: shelf)
                                }
                            }
                        } label: {
                            ActionTile(symbol: "export", title: "傳送", isDropTarget: shelf.dropTile == "share")
                        }
                        .tileMenuStyle()
                        .help(shares.map(\.name).joined(separator: "、"))
                        .tileDropTarget("share", actions: shares.map(\.id), in: shelf)
                    }
                }
            }
        }
        .padding(.top, 2)
        // 收合或關掉時，圖塊就不在畫面上了
        .onDisappear { shelf.tileTargets.removeAll() }
    }
}

/// 一個動作的圖塊：沒有選項直接執行；有選項（例如目標格式）點了跳出選單
private struct ActionTileButton: View {
    let action: any ToteAction
    let urls: [URL]
    var isDropTarget = false
    let run: (ActionChoice?) -> Void

    var body: some View {
        let choices = action.choices(for: urls)
        Group {
            if choices.isEmpty {
                Button { run(nil) } label: {
                    ActionTile(symbol: action.icon, title: action.shortName, isDropTarget: isDropTarget)
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    ForEach(choices) { choice in
                        Button(choice.title) { run(choice) }
                    }
                } label: {
                    ActionTile(symbol: action.icon, title: action.shortName, isDropTarget: isDropTarget)
                }
                .tileMenuStyle()
            }
        }
        .help(action.summary.isEmpty ? action.name : "\(action.name)：\(action.summary)")
    }
}

/// 「更多」「傳送」選單裡的一項：圖示＋完整名稱，有選項的變成子選單
private struct ActionMenuEntry: View {
    let action: any ToteAction
    let urls: [URL]
    var isAvailable = true
    var showTools: () -> Void = {}
    let run: (ActionChoice?) -> Void

    var body: some View {
        let choices = action.choices(for: urls)
        if !isAvailable {
            // 缺工具：點了打開設定的「外部工具」
            Button(action: showTools) {
                Label { Text("\(action.name)（\(ExternalTools.unavailableReason(for: action))）") } icon: { ToteIcon.image(action.icon, size: 16) }
            }
        } else if choices.isEmpty {
            Button { run(nil) } label: { Label { Text(action.name) } icon: { ToteIcon.image(action.icon, size: 16) } }
        } else {
            Menu {
                ForEach(choices) { choice in
                    Button(choice.title) { run(choice) }
                }
            } label: {
                Label { Text(action.name) } icon: { ToteIcon.image(action.icon, size: 16) }
            }
        }
    }
}

/// 圖示在上、短名稱在下的圖塊
private struct ActionTile: View {
    let symbol: String
    let title: String
    /// 檔案正被拖到這個圖塊上
    var isDropTarget = false
    /// 缺工具暫時不能用
    var isDimmed = false
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 3) {
            ToteIcon.image(symbol, size: 19, weight: .bold)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 20, height: 20)
            Text(title)
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .opacity(isDimmed && !isDropTarget ? 0.4 : 1)
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .foregroundStyle(isDropTarget ? AnyShapeStyle(Brand.ink) : AnyShapeStyle(.primary))
        .background(
            isDropTarget ? AnyShapeStyle(Brand.fill)
                : hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.quinary),
            in: .rect(cornerRadius: 9)
        )
        .scaleEffect(isDropTarget ? 1.08 : 1)
        .animation(.snappy(duration: 0.15), value: isDropTarget)
        .contentShape(.rect)
        .onHover { hovering = $0 }
    }
}

private extension View {
    /// 回報圖塊的位置與代表的動作，讓拖曳放下時知道落在哪個圖塊
    func tileDropTarget(_ id: String, actions: [String], in shelf: Shelf) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            shelf.tileTargets[id, default: TileTarget()].frame = frame
        }
        .onChange(of: actions, initial: true) { _, ids in
            shelf.tileTargets[id, default: TileTarget()].actionIDs = ids
        }
        .onDisappear { shelf.tileTargets[id] = nil }
    }

    /// 讓 Menu 看起來和圖塊按鈕一樣（不顯示箭頭、不加系統按鈕外框）
    func tileMenuStyle() -> some View {
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }
}
