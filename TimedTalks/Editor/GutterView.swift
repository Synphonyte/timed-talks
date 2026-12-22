import SwiftUI

/// The timestamp of a line or the button to add one.
struct GutterItemView: View {
    let item: GutterItem
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            label
                .offset(y: item.center - (item.minY + item.maxY) / 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // The gutter does not get wider with the text.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityLabel(item.accessibilityLabel)
        #if os(macOS)
        .help(item.conflict?.message ?? (item.timestamp == nil ? "Add Timestamp" : "Edit Timestamp"))
        #endif
    }

    @ViewBuilder
    private var label: some View {
        if let timestamp = item.timestamp {
            chip(timestamp)
        } else {
            Image(systemName: "plus.circle")
                .font(.body)
                .foregroundStyle(.tint)
        }
    }

    private func chip(_ timestamp: TalkTimestamp) -> some View {
        HStack(spacing: 2) {
            if item.conflict != nil {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            // Without the unit if there is no room for it.
            ViewThatFits(in: .horizontal) {
                Text(timestamp.label)
                Text(String(timestamp.minutes))
            }
        }
        .font(.caption2.monospacedDigit().weight(item.isFocused ? .semibold : .regular))
        .lineLimit(1)
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .foregroundStyle(chipColor)
        .background(chipColor.opacity(0.14), in: .rect(cornerRadius: 5))
        // Keeps wide chips away from the edge of the window.
        .padding(.horizontal, 3)
    }

    private var chipColor: Color {
        if item.conflict != nil { .red } else if item.isFocused { .accentColor } else { .secondary }
    }
}

/// Places the gutter items in the scrolling content of a text view, so that they move with the text.
@MainActor
final class EditorGutter {
    /// The space for the items.
    static let width: CGFloat = 48
    /// Where the text begins.
    static let textStart: CGFloat = 56

    private(set) var items: [GutterItem] = []
    private var views: [GutterItem.ID: GutterItemHost] = [:]

    func show(_ newItems: [GutterItem], in textView: EditorTextView, action: @escaping @MainActor (GutterItem.ID) -> Void) {
        guard newItems != items else { return }
        let old = Dictionary(items.map { ($0.id, $0) }) { first, _ in first }
        items = newItems

        let ids = Set(newItems.map(\.id))
        for (id, view) in views where !ids.contains(id) {
            view.removeFromSuperview()
            views[id] = nil
        }
        for item in newItems where item != old[item.id] {
            let content = GutterItemView(item: item) { action(item.id) }
            let frame = Self.frame(of: item)
            if let view = views[item.id] {
                view.show(content)
                view.frame = frame
            } else {
                let view = GutterItemHost(content)
                view.frame = frame
                textView.addSubview(view)
                views[item.id] = view
            }
        }
    }

    /// In content space.
    static func frame(of item: GutterItem) -> CGRect {
        CGRect(x: 0, y: item.minY, width: width, height: item.maxY - item.minY)
    }

    func contains(_ point: CGPoint) -> Bool {
        items.contains { Self.frame(of: $0).contains(point) }
    }
}

#if os(macOS)
private final class GutterItemHost: NSHostingView<GutterItemView> {
    init(_ content: GutterItemView) {
        super.init(rootView: content)
        sizingOptions = []
        safeAreaRegions = []
    }

    @available(*, unavailable)
    required init(rootView: GutterItemView) { fatalError() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ content: GutterItemView) { rootView = content }
}
#else
private final class GutterItemHost: UIView {
    private let contentView: UIView & UIContentView

    init(_ content: GutterItemView) {
        contentView = Self.configuration(content).makeContentView()
        super.init(frame: .zero)
        contentView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.frame = bounds
        addSubview(contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ content: GutterItemView) { contentView.configuration = Self.configuration(content) }

    private static func configuration(_ content: GutterItemView) -> some UIContentConfiguration {
        UIHostingConfiguration { content }
            .margins(.all, 0)
            .minSize(width: 0, height: 0)
    }
}
#endif
