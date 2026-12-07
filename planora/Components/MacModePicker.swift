#if os(macOS)
import SwiftUI
import AppKit

struct MacModePicker<Value: Hashable>: View {
    @Binding var selection: Value
    let values: [Value]
    let title: String
    let label: (Value) -> String
    let symbol: (Value) -> String
    var showsLabels = false

    var body: some View {
        if #available(macOS 27, *) {
            MacNativeModePicker(selection: $selection, values: values, title: title,
                label: label, symbol: symbol, showsLabels: showsLabels)
                .controlSize(.large)
                .frame(width: MacModePickerGeometry.totalWidth(labels: values.map(label), showsLabels: showsLabels), height: 38)
        } else {
            MacGlassModePicker(selection: $selection, values: values, title: title,
                label: label, symbol: symbol, showsLabels: showsLabels)
        }
    }
}

@available(macOS 27, *)
struct MacNativeModePicker<Value: Hashable>: NSViewRepresentable {
    @Binding var selection: Value
    let values: [Value]
    let title: String
    let label: (Value) -> String
    let symbol: (Value) -> String
    let showsLabels: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl()
        control.role = .tabs
        control.controlSize = .large
        control.borderShape = .capsule
        control.segmentStyle = .automatic
        control.trackingMode = .selectOne
        control.segmentDistribution = .fit
        control.target = context.coordinator
        control.action = #selector(Coordinator.selectionChanged(_:))
        configure(control)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        configure(control, coordinator: context.coordinator)
    }

    private func configure(_ control: NSSegmentedControl, coordinator: Coordinator? = nil) {
        let labels = values.map(label)
        let symbols = values.map(symbol)
        let nextKey = Coordinator.CacheKey(
            showsLabels: showsLabels,
            labels: labels,
            symbols: symbols,
            title: title
        )
        if coordinator?.lastKey != nextKey {
            if control.segmentCount != values.count { control.segmentCount = values.count }
            for index in values.indices {
                let caption = labels[index]
                control.setLabel(showsLabels ? caption : "", forSegment: index)
                control.setImage(
                    showsLabels ? nil : NSImage(systemSymbolName: symbols[index], accessibilityDescription: caption),
                    forSegment: index
                )
                control.setToolTip(caption, forSegment: index)
                control.setWidth(MacModePickerGeometry.segmentWidth(labels: [caption], showsLabels: showsLabels), forSegment: index)
            }
            control.setAccessibilityLabel(title)
            coordinator?.lastKey = nextKey
        }
        let index = values.firstIndex(of: selection) ?? -1
        // Leave native tracking and material transitions untouched on unrelated view updates.
        if control.selectedSegment != index { control.selectedSegment = index }
        if control.isEnabled != isEnabled { control.isEnabled = isEnabled }
    }

    @MainActor
    final class Coordinator: NSObject {
        struct CacheKey: Equatable {
            let showsLabels: Bool
            let labels: [String]
            let symbols: [String]
            let title: String
        }

        var parent: MacNativeModePicker
        var lastKey: CacheKey?
        init(_ parent: MacNativeModePicker) { self.parent = parent }

        @objc func selectionChanged(_ sender: NSSegmentedControl) {
            guard sender.isEnabled, parent.values.indices.contains(sender.selectedSegment) else { return }
            parent.selection = parent.values[sender.selectedSegment]
        }
    }
}

private struct MacGlassModePicker<Value: Hashable>: View {
    @Binding var selection: Value
    let values: [Value]
    let title: String
    let label: (Value) -> String
    let symbol: (Value) -> String
    var showsLabels = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pillNamespace
    @State private var visualSelection: Value
    @State private var pointerX: CGFloat?
    @State private var dragOffset: CGFloat = 0

    init(
        selection: Binding<Value>,
        values: [Value],
        title: String,
        label: @escaping (Value) -> String,
        symbol: @escaping (Value) -> String,
        showsLabels: Bool = false
    ) {
        _selection = selection
        self.values = values
        self.title = title
        self.label = label
        self.symbol = symbol
        self.showsLabels = showsLabels
        _visualSelection = State(initialValue: selection.wrappedValue)
    }

    private var width: CGFloat { CGFloat(values.count) * MacModePickerGeometry.segmentWidth(labels: values.map(label), showsLabels: showsLabels) }
    private var selectedIndex: Int { values.firstIndex(of: visualSelection) ?? values.firstIndex(of: selection) ?? 0 }

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            GeometryReader { geometry in
                let segmentWidth = geometry.size.width / CGFloat(max(1, values.count))
                let offset = lensOffset(segmentWidth: segmentWidth, width: geometry.size.width)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.quaternary.opacity(0.60))

                    if !values.isEmpty {
                        Capsule()
                            .fill(.clear)
                            .frame(width: max(0, segmentWidth - 6), height: 32)
                            .glassEffect(.regular.interactive(), in: Capsule())
                            .glassEffectID("activeSegment", in: pillNamespace)
                            .offset(x: offset)
                            .accessibilityHidden(true)
                    }

                    HStack(spacing: 0) {
                        ForEach(Array(values.enumerated()), id: \.element) { index, value in
                            Button { select(index) } label: {
                                modeLabel(value)
                                    .foregroundStyle(index == selectedIndex ? .primary : .secondary)
                                    .frame(width: segmentWidth, height: 38)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(label(value))
                            .accessibilityLabel(label(value))
                            .accessibilityAddTraits(index == selectedIndex ? .isSelected : [])
                        }
                    }
                }
                .contentShape(Capsule())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { value in
                            guard isEnabled else { return }
                            if pointerX == nil {
                                let startIndex = MacModePickerGeometry.index(
                                    at: value.startLocation.x,
                                    width: geometry.size.width,
                                    count: values.count
                                )
                                dragOffset = startIndex == selectedIndex
                                    ? (CGFloat(selectedIndex) + 0.5) * segmentWidth - value.startLocation.x
                                    : 0
                            }
                            pointerX = value.location.x + dragOffset
                        }
                        .onEnded { value in
                            guard isEnabled else {
                                pointerX = nil
                                return
                            }
                            withAnimation(reduceMotion ? nil : .snappy(duration: 0.28, extraBounce: 0.04)) {
                                if let index = MacModePickerGeometry.index(
                                    at: value.location.x + dragOffset,
                                    width: geometry.size.width,
                                    count: values.count
                                ) {
                                    let chosen = values[index]
                                    visualSelection = chosen
                                    var t = Transaction()
                                    t.animation = nil
                                    withTransaction(t) {
                                        selection = chosen
                                    }
                                }
                                pointerX = nil
                            }
                        }
                )
                .animation(
                    reduceMotion ? nil : .snappy(duration: 0.28, extraBounce: 0.04),
                    value: selectedIndex
                )
                .onChange(of: selection) { _, updated in
                    if visualSelection != updated {
                        visualSelection = updated
                    }
                }
            }
        }
        .frame(width: width, height: 38)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityValue(label(selection))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: select(selectedIndex + 1)
            case .decrement: select(selectedIndex - 1)
            @unknown default: break
            }
        }
        .focusable()
        .onKeyPress(.leftArrow) { select(selectedIndex - 1); return .handled }
        .onKeyPress(.rightArrow) { select(selectedIndex + 1); return .handled }
    }

    @ViewBuilder
    private func modeLabel(_ value: Value) -> some View {
        if showsLabels {
            Text(label(value)).font(.system(size: 13, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.65)
        } else {
            Image(systemName: symbol(value)).font(.system(size: 17, weight: .medium))
        }
    }

    private func lensOffset(segmentWidth: CGFloat, width: CGFloat) -> CGFloat {
        guard let pointerX else { return CGFloat(selectedIndex) * segmentWidth + 3 }
        return min(max(3, pointerX - segmentWidth / 2 + 3), max(3, width - segmentWidth + 3))
    }

    private func select(_ index: Int) {
        guard isEnabled, values.indices.contains(index) else { return }
        let chosen = values[index]
        guard selection != chosen || visualSelection != chosen else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28, extraBounce: 0.04)) {
            visualSelection = chosen
        }
        var t = Transaction()
        t.animation = nil
        withTransaction(t) {
            selection = chosen
        }
    }
}

enum MacModePickerGeometry {
    static func totalWidth(labels: [String], showsLabels: Bool) -> CGFloat {
        labels.reduce(0) { $0 + segmentWidth(labels: [$1], showsLabels: showsLabels) }
    }

    static func segmentWidth(labels: [String], showsLabels: Bool) -> CGFloat {
        guard showsLabels else { return 52 }
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .large), weight: .semibold)
        let widest = labels.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return max(82, ceil(widest) + 32)
    }

    static func index(at x: CGFloat, width: CGFloat, count: Int) -> Int? {
        guard count > 0, width > 0, width.isFinite, x.isFinite else { return nil }
        let boundedX = min(max(0, x), width)
        return min(count - 1, Int(boundedX / width * CGFloat(count)))
    }
}
#endif
