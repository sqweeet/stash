import AppKit
import SwiftUI

// MARK: - Root

struct ShelfRootView: View {
    let shelf: Shelf
    let controller: ShelfController
    @Namespace private var ns

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Layout.cornerRadius, style: .continuous)
    }

    var body: some View {
        let size = shelf.cardSize
        ZStack {
            CardShadow(cornerRadius: Layout.cornerRadius)
            CardContent(shelf: shelf, controller: controller, ns: ns)
                .frame(width: size.width, height: size.height)
                .background(WindowDragArea { controller.backgroundMouseDown() })
                .clipShape(shape)
                .shelfGlass(shape)
                .overlay(TargetRing(active: shelf.isTargeted, shape: shape))
        }
        .frame(width: size.width, height: size.height)
        .keyframeAnimator(initialValue: 1.0, trigger: shelf.dropPulse) { content, scale in
            content.scaleEffect(scale)
        } keyframes: { _ in
            CubicKeyframe(0.94, duration: 0.08)
            SpringKeyframe(1.0, duration: 0.5, spring: .bouncy(duration: 0.4, extraBounce: 0.15))
        }
        .scaleEffect(shelf.appeared ? (shelf.isTargeted ? 1.045 : 1) : 0.45)
        .offset(y: shelf.appeared ? 0 : 10)
        .opacity(shelf.appeared ? 1 : 0)
        .blur(radius: shelf.appeared ? 0 : 14)
        .padding(Layout.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

extension View {
    @ViewBuilder
    func shelfGlass(_ shape: RoundedRectangle) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(VisualEffectBackground().clipShape(shape))
                .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        }
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Soft drop shadow that only exists *outside* the card, so translucent glass
/// does not get darkened from behind.
struct CardShadow: View {
    let cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.black)
            .padding(2)
            .shadow(color: .black.opacity(0.32), radius: 18, x: 0, y: 10)
            .mask(OutsideMask(cornerRadius: cornerRadius).fill(style: FillStyle(eoFill: true)))
            .allowsHitTesting(false)
    }

    private struct OutsideMask: Shape {
        let cornerRadius: CGFloat
        func path(in rect: CGRect) -> Path {
            var p = Path(rect.insetBy(dx: -90, dy: -90))
            p.addRoundedRect(in: rect, cornerSize: CGSize(width: cornerRadius, height: cornerRadius), style: .continuous)
            return p
        }
    }
}

struct TargetRing: View {
    let active: Bool
    let shape: RoundedRectangle

    var body: some View {
        shape
            .fill(Color.accentColor.opacity(active ? 0.12 : 0))
            .overlay(shape.strokeBorder(Color.accentColor.opacity(active ? 0.95 : 0), lineWidth: 2.5))
            .allowsHitTesting(false)
    }
}

// MARK: - Card

struct CardContent: View {
    let shelf: Shelf
    let controller: ShelfController
    let ns: Namespace.ID

    var body: some View {
        let shown = shelf.revealed
        VStack(spacing: 0) {
            HeaderBar(shelf: shelf, controller: controller)
                .frame(height: Layout.header)
                .opacity(shown ? 1 : 0)
                .scaleEffect(shown ? 1 : 0.7, anchor: .top)
                .animation(.spring(response: 0.45, dampingFraction: 0.7).delay(0.06), value: shown)
            ZStack {
                if shelf.isExpanded {
                    ExpandedGrid(shelf: shelf, controller: controller, ns: ns)
                        .transition(.opacity)
                } else {
                    CollapsedBody(shelf: shelf, controller: controller, ns: ns)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : 0.6)
            .rotationEffect(.degrees(shown ? 0 : -6))
            .animation(.spring(response: 0.5, dampingFraction: 0.58).delay(0.1), value: shown)
            FooterPill(shelf: shelf, controller: controller)
                .frame(height: Layout.footer)
                .opacity(shown ? 1 : 0)
                .offset(y: shown ? 0 : 18)
                .animation(.spring(response: 0.5, dampingFraction: 0.72).delay(0.16), value: shown)
        }
    }
}

struct HeaderBar: View {
    let shelf: Shelf
    let controller: ShelfController

    var body: some View {
        ZStack(alignment: .top) {
            Capsule()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 36, height: 5)
                .padding(.top, 7)
                .allowsHitTesting(false)

            HStack(spacing: 8) {
                CircleButton(symbol: "xmark") { controller.close() }
                Spacer(minLength: 0)
                if shelf.isExpanded {
                    Text(shelf.summary)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        .allowsHitTesting(false)
                }
                Spacer(minLength: 0)
                MenuCircleButton(symbol: "chevron.down") { controller.actionsMenu() }
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
        }
    }
}

struct CircleButton: View {
    let symbol: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            CircleGlyph(symbol: symbol, hover: hover)
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

struct MenuCircleButton: View {
    let symbol: String
    let menu: () -> NSMenu
    @State private var hover = false

    var body: some View {
        CircleGlyph(symbol: symbol, hover: hover)
            .overlay(InteractiveRegion(
                onHover: { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } },
                menu: { menu() },
                menuOnClick: true
            ))
    }
}

struct CircleGlyph: View {
    let symbol: String
    let hover: Bool

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Color.primary.opacity(hover ? 0.95 : 0.75))
            .frame(width: 30, height: 30)
            .background(Circle().fill(Color.primary.opacity(hover ? 0.17 : 0.09)))
            .contentShape(Circle())
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - Collapsed

struct CollapsedBody: View {
    let shelf: Shelf
    let controller: ShelfController
    let ns: Namespace.ID

    var body: some View {
        ZStack {
            if shelf.items.isEmpty {
                EmptyDropZone(shelf: shelf)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            } else {
                StackView(shelf: shelf, ns: ns)
                    .overlay(InteractiveRegion(
                        shelfID: shelf.id,
                        onHover: { h in
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.62)) { shelf.hoveringStack = h }
                        },
                        onClick: { _ in controller.stackClicked() },
                        onDoubleClick: { controller.stackDoubleClicked() },
                        dragItems: { controller.payload(for: shelf.items.reversed().map(\.id), maxSide: 96) },
                        onDragBegan: { controller.dragBegan($0) },
                        onDragEnded: { controller.dragEnded($0, operation: $1) },
                        menu: { controller.actionsMenu(for: shelf.items.map(\.id)) }
                    ))
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
    }
}

struct StackView: View {
    let shelf: Shelf
    let ns: Namespace.ID

    private static let angles: [Double] = [0, 8, -9]
    private static let offsets: [CGSize] = [.zero, CGSize(width: 16, height: -3), CGSize(width: -16, height: -5)]

    var body: some View {
        let visible = Array(shelf.items.suffix(3))
        let spread: CGFloat = shelf.hoveringStack ? 1.8 : 1
        ZStack {
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                let depth = visible.count - 1 - index
                ThumbView(item: item, maxSide: 88)
                    .matchedGeometryEffect(id: item.id, in: ns)
                    .scaleEffect(depth == 0 ? (shelf.hoveringStack ? 1.04 : 1) : 0.93)
                    .rotationEffect(.degrees(Self.angles[depth] * spread))
                    .offset(x: Self.offsets[depth].width * spread, y: Self.offsets[depth].height * spread)
                    .opacity(shelf.draggingOut.contains(item.id) ? 0.25 : 1)
                    .zIndex(Double(index))
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.3).combined(with: .opacity).combined(with: .offset(y: -24)),
                        removal: .scale(scale: 0.6).combined(with: .opacity)
                    ))
            }
        }
        .frame(width: 150, height: 108)
        .overlay(alignment: .topTrailing) {
            if shelf.items.count > 1 {
                CountBadge(count: shelf.items.count)
                    .offset(x: shelf.hoveringStack ? 2 : -4, y: -2)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .contentShape(Rectangle())
    }
}

struct ThumbView: View {
    let item: ShelfItem
    let maxSide: CGFloat

    var body: some View {
        let image = item.displayImage
        if item.hasContentThumbnail {
            let s = image.size
            let k = min(maxSide / max(s.width, 1), maxSide / max(s.height, 1))
            let shape = RoundedRectangle(cornerRadius: maxSide * 0.09, style: .continuous)
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: s.width * k, height: s.height * k)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                .shadow(color: .black.opacity(0.28), radius: 6, y: 3)
        } else {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: maxSide, height: maxSide)
                .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
        }
    }
}

struct CountBadge: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .contentTransition(.numericText(value: Double(count)))
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(Capsule().fill(Color.accentColor))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: count)
            .allowsHitTesting(false)
    }
}

struct EmptyDropZone: View {
    let shelf: Shelf
    @State private var phase: CGFloat = 0

    var body: some View {
        let tint = shelf.isTargeted ? Color.accentColor : Color.primary.opacity(0.28)
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(tint, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [6, 5], dashPhase: phase))
            if shelf.pending > 0 {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: shelf.isTargeted ? "arrow.down.circle.fill" : "arrow.down.to.line")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(shelf.isTargeted ? Color.accentColor : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: shelf.bounce)
            }
        }
        .frame(width: 128, height: 100)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { phase = -11 }
        }
    }
}

// MARK: - Footer

struct FooterPill: View {
    let shelf: Shelf
    let controller: ShelfController
    @State private var hover = false

    var body: some View {
        ZStack {
            if let toast = shelf.toast {
                PillShape(hover: false) {
                    Label(toast.text, systemImage: toast.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .symbolRenderingMode(.hierarchical)
                }
                .id(toast.id)
                .transition(.blurReplace)
            } else if shelf.items.isEmpty {
                PillShape(hover: false) {
                    Text(shelf.pending > 0 ? "Receiving files…" : "Drop files here")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .transition(.blurReplace)
            } else {
                Button { controller.toggleExpanded() } label: {
                    PillShape(hover: hover) {
                        HStack(spacing: 6) {
                            if shelf.pending > 0 { ProgressView().controlSize(.mini) }
                            if shelf.isExpanded {
                                Text("Collapse").font(.system(size: 12, weight: .medium))
                            } else {
                                MarqueeText(text: shelf.summary, active: hover, width: 128)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(shelf.isExpanded ? -90 : 0))
                        }
                    }
                }
                .buttonStyle(PressableStyle())
                .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
                .transition(.blurReplace)
            }
        }
        .padding(.bottom, 12)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}

struct PillShape<Content: View>: View {
    let hover: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Capsule().fill(Color.primary.opacity(hover ? 0.15 : 0.08)))
            .contentShape(Capsule())
    }
}

/// Middle-truncated at rest; scrolls the full name back and forth on hover.
struct MarqueeText: View {
    let text: String
    let active: Bool
    let width: CGFloat
    @State private var offset: CGFloat = 0

    private static let nsFont = NSFont.systemFont(ofSize: 12, weight: .medium)

    private var textWidth: CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: Self.nsFont]).width)
    }

    var body: some View {
        let overflow = textWidth - width
        Group {
            if overflow > 0 && active {
                Text(text)
                    .fixedSize()
                    .offset(x: offset)
                    .frame(width: width, alignment: .leading)
                    .clipped()
                    .mask(
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0), .init(color: .black, location: 0.07),
                            .init(color: .black, location: 0.93), .init(color: .clear, location: 1),
                        ], startPoint: .leading, endPoint: .trailing)
                    )
                    .onAppear {
                        offset = 0
                        withAnimation(.linear(duration: Double(overflow) / 34).delay(0.5).repeatForever(autoreverses: true)) {
                            offset = -overflow
                        }
                    }
                    .onDisappear { offset = 0 }
            } else {
                Text(text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: width)
            }
        }
        .font(.system(size: 12, weight: .medium))
    }
}

// MARK: - Expanded

struct ExpandedGrid: View {
    let shelf: Shelf
    let controller: ShelfController
    let ns: Namespace.ID

    var body: some View {
        let columns = Array(repeating: GridItem(.fixed(Layout.tile.width), spacing: Layout.gridSpacing), count: Layout.columns)
        ScrollView(.vertical) {
            LazyVGrid(columns: columns, spacing: Layout.gridSpacing) {
                ForEach(Array(shelf.items.reversed())) { item in
                    TileView(item: item, shelf: shelf, controller: controller, ns: ns)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .padding(Layout.gridPadding)
        }
        .scrollIndicators(.never)
    }
}

struct TileView: View {
    let item: ShelfItem
    let shelf: Shelf
    let controller: ShelfController
    let ns: Namespace.ID
    @State private var hover = false

    var body: some View {
        let selected = shelf.selection.contains(item.id)
        VStack(spacing: 5) {
            ThumbView(item: item, maxSide: 56)
                .matchedGeometryEffect(id: item.id, in: ns)
                .frame(height: 60)
            Text(item.name)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.82))
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .top)
        }
        .padding(.horizontal, 5)
        .padding(.top, 7)
        .frame(width: Layout.tile.width, height: Layout.tile.height, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.32) : Color.primary.opacity(hover ? 0.08 : 0))
        )
        .opacity(shelf.draggingOut.contains(item.id) ? 0.3 : 1)
        .overlay(InteractiveRegion(
            shelfID: shelf.id,
            onHover: { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } },
            onClick: { controller.tileClicked(item.id, event: $0) },
            onDoubleClick: { controller.tileDoubleClicked(item.id) },
            dragItems: { controller.payload(for: controller.dragIDs(from: item.id), maxSide: 72) },
            onDragBegan: { controller.dragBegan($0) },
            onDragEnded: { controller.dragEnded($0, operation: $1) },
            menu: { controller.itemMenu(for: item.id) }
        ))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button { controller.remove([item.id]) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, Color.black.opacity(0.55))
                }
                .buttonStyle(PressableStyle())
                .padding(4)
                .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
    }
}
