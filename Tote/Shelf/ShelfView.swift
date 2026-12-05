import SwiftUI

struct ShelfView: View {
    let shelf: Shelf
    let manager: ShelfManager
    let onSizeChange: (CGSize) -> Void

    @State private var appeared = false
    @State private var hovering = false

    private static let columns = 4
    private static let cellWidth: CGFloat = 76

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if shelf.isExpanded { expanded } else { collapsed }
            }
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .overlay {
                if shelf.isTargeted {
                    RoundedRectangle(cornerRadius: 24).strokeBorder(.tint, lineWidth: 3)
                }
            }
            .overlay(alignment: .top) {
                if manager.showsNumbers && !shelf.isExpanded {
                    Text("暫存 \(shelf.number)")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.regularMaterial, in: .capsule)
                        .offset(y: -9)
                }
            }
            .scaleEffect(shelf.isTargeted ? 1.04 : 1)
            .dropDestination(for: URL.self) { urls, _ in
                manager.drop(urls, into: shelf)
            } isTargeted: { shelf.isTargeted = $0 }

            Grip()
        }
        .padding(12)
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
                    Image(systemName: "tray.and.arrow.down").font(.title2)
                    Text("放這裡").font(.callout)
                }
                .foregroundStyle(shelf.isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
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
                    .overlay {
                        DragSource(
                            urls: shelf.items.map(\.url),
                            onBegin: { manager.dragBegan(from: shelf, itemIDs: Set(shelf.items.map(\.id))) },
                            onEnd: { manager.dragEnded(operation: $0) },
                            onClick: { shelf.isExpanded = true }
                        )
                        .help("點一下展開，或直接拖出全部")
                    }
            }
        }
        .padding(14)
        .overlay(alignment: .topLeading) {
            if hovering { CloseButton { manager.close(shelf) }.offset(x: -6, y: -6) }
        }
    }

    // MARK: ③ 展開：格狀列表

    private var expanded: some View {
        let rows = (shelf.items.count + Self.columns - 1) / Self.columns
        let gridHeight = min(CGFloat(max(rows, 1)) * 96, 220)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("暫存 \(shelf.number)").font(.headline)
                Text("\(shelf.items.count) 個檔案").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { shelf.isExpanded = false } label: { Image(systemName: "chevron.up") }
                    .help("收合")
                Button { manager.close(shelf) } label: { Image(systemName: "xmark") }
                    .help("關閉暫存框")
            }
            .buttonStyle(.borderless)

            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(Self.cellWidth), spacing: 8), count: Self.columns),
                    spacing: 8
                ) {
                    ForEach(shelf.items) { item in
                        ItemCell(item: item, shelf: shelf, manager: manager)
                    }
                }
            }
            .frame(height: gridHeight)
        }
        .padding(12)
        .frame(width: CGFloat(Self.columns) * Self.cellWidth + CGFloat(Self.columns - 1) * 8 + 24)
    }
}

private struct ItemCell: View {
    let item: ShelfItem
    let shelf: Shelf
    let manager: ShelfManager
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            Thumbnail(url: item.url)
                .overlay {
                    DragSource(
                        urls: [item.url],
                        onBegin: { manager.dragBegan(from: shelf, itemIDs: [item.id]) },
                        onEnd: { manager.dragEnded(operation: $0) }
                    )
                }
            Text(item.url.lastPathComponent)
                .font(.caption)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(height: 30, alignment: .top)
        }
        .frame(width: 76)
        .padding(.vertical, 4)
        .background(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10))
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
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(.tint, in: .capsule)
    }
}

private struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .frame(width: 20, height: 20)
                .background(.regularMaterial, in: .circle)
                .shadow(radius: 1.5, y: 1)
        }
        .buttonStyle(.plain)
    }
}

/// 框底下的灰色把手：拖著它移動整個框
private struct Grip: View {
    @State private var hovering = false
    var body: some View {
        Capsule()
            .fill(.white.opacity(hovering ? 0.95 : 0.7))
            .frame(width: hovering ? 50 : 38, height: 5)
            .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
            .frame(width: 72, height: 18)
            .overlay { WindowDragHandle() }
            .onHover { hovering = $0 }
            .animation(.snappy(duration: 0.15), value: hovering)
            .help("拖曳移動暫存框")
    }
}
