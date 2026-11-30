import SwiftUI

/// Colours and shared building blocks, taken from the app icon: deep teal, warm orange.
/// On macOS 26 and later the surfaces use Liquid Glass. Older systems get frosted material.
enum Theme {
    static let bgTop = Color(red: 0.043, green: 0.122, blue: 0.149)
    static let bgBottom = Color(red: 0.027, green: 0.075, blue: 0.094)
    static let teal = Color(red: 0.118, green: 0.604, blue: 0.627)
    static let orange = Color(red: 1.0, green: 0.541, blue: 0.239)
    static let coral = Color(red: 0.894, green: 0.341, blue: 0.18)
    static let cream = Color(red: 1.0, green: 0.914, blue: 0.78)
    static let ink = Color(red: 0.1, green: 0.07, blue: 0.05)
    static let nsBackground = NSColor(red: 0.027, green: 0.075, blue: 0.094, alpha: 1)

    static var background: LinearGradient {
        LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
    }
    static var accent: LinearGradient {
        LinearGradient(colors: [orange, coral], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension Theme {
    static let text = Color.white.opacity(0.94)
    static let text2 = Color.white.opacity(0.62)
    static let text3 = Color.white.opacity(0.42)
}

/// Type: a serif for titles, the system font for everything you read or tap,
/// and small spaced capitals for labels.
enum Typo {
    // One place to change the look of every heading.
    static let headingDesign = Font.Design.default
    static let display = Font.system(size: 34, weight: .bold, design: headingDesign)
    static let title = Font.system(size: 21, weight: .semibold, design: headingDesign)
    static let cardTitle = Font.system(size: 18, weight: .semibold, design: headingDesign)
    static let stat = Font.system(size: 25, weight: .semibold, design: headingDesign)
    static let body = Font.system(size: 14, weight: .regular)
    static let bodyStrong = Font.system(size: 14, weight: .medium)
    static let small = Font.system(size: 12.5, weight: .regular)
    static let label = Font.system(size: 11, weight: .semibold)
}

// MARK: - Liquid Glass

#if compiler(>=6.2)
@available(macOS 26.0, *)
private func makeGlass(tint: Color?, interactive: Bool) -> Glass {
    var glass = Glass.regular
    if let tint { glass = glass.tint(tint) }
    if interactive { glass = glass.interactive() }
    return glass
}
#endif

extension View {
    /// Liquid Glass on macOS 26+, frosted material before that.
    @ViewBuilder
    func glass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.glassEffect(makeGlass(tint: tint, interactive: interactive), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.1)))
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
            .overlay(shape.stroke(Color.white.opacity(0.1)))
        #endif
    }

    func card(padding: CGFloat = 18) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Whether Driftwall is on screen and in front. Animations stop when it is not, so a window left
/// behind other apps costs no CPU or GPU.
@MainActor
final class AppActivity: ObservableObject {
    static let shared = AppActivity()
    @Published private(set) var visible = true

    private init() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
            NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification,
            NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
        ]
        for name in names {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // Closing windows are still "visible" for a moment: check again just after.
                Task { @MainActor in
                    self?.refresh()
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    self?.refresh()
                }
            }
        }
        refresh()
    }

    private func refresh() {
        let seen = NSApp?.isActive == true && NSApp.windows.contains {
            $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) && $0.contentViewController != nil
        }
        if seen != visible { visible = seen }
    }
}

/// Slow drifting colour behind everything, so the glass has something to refract.
struct FluidBackground: View {
    @ObservedObject private var activity = AppActivity.shared

    var body: some View {
        // Frozen (no drawing at all) whenever Driftwall is not the app you are looking at.
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !activity.visible)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                ZStack {
                    Theme.background
                    blob(Theme.teal, size: 560, opacity: 0.42, geo: geo,
                         x: 0.28 + 0.12 * sin(t / 9), y: 0.30 + 0.10 * cos(t / 11))
                    blob(Theme.orange, size: 440, opacity: 0.26, geo: geo,
                         x: 0.82 + 0.09 * cos(t / 8), y: 0.22 + 0.12 * sin(t / 10))
                    blob(Theme.coral, size: 400, opacity: 0.2, geo: geo,
                         x: 0.58 + 0.14 * sin(t / 12), y: 0.88 + 0.06 * cos(t / 7))
                }
                .drawingGroup()
            }
        }
        .ignoresSafeArea()
    }

    private func blob(_ color: Color, size: CGFloat, opacity: Double, geo: GeometryProxy, x: Double, y: Double) -> some View {
        Circle()
            .fill(color.opacity(opacity))
            .frame(width: size, height: size)
            .blur(radius: 110)
            .position(x: geo.size.width * x, y: geo.size.height * y)
    }
}

/// The same teal, orange and coral glow as the main window, drawn once and still, for the small menu bar panel.
struct PanelBackground: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Theme.background
                glow(Theme.teal, size: 300, opacity: 0.42, geo: geo, x: 0.22, y: 0.25)
                glow(Theme.orange, size: 240, opacity: 0.26, geo: geo, x: 0.88, y: 0.18)
                glow(Theme.coral, size: 240, opacity: 0.2, geo: geo, x: 0.62, y: 0.92)
            }
            .drawingGroup()
        }
    }

    private func glow(_ color: Color, size: CGFloat, opacity: Double, geo: GeometryProxy, x: Double, y: Double) -> some View {
        Circle()
            .fill(color.opacity(opacity))
            .frame(width: size, height: size)
            .blur(radius: 60)
            .position(x: geo.size.width * x, y: geo.size.height * y)
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        PrimaryBody(configuration: configuration, compact: compact)
    }

    private struct PrimaryBody: View {
        let configuration: ButtonStyleConfiguration
        let compact: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var hover = false

        var body: some View {
            configuration.label
                .font(.system(size: compact ? 12.5 : 14, weight: .semibold))
                .tracking(0.2)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundColor(isEnabled ? Theme.ink : Color.white.opacity(0.35))
                .padding(.horizontal, compact ? 13 : 20)
                .padding(.vertical, compact ? 6 : 10)
                .contentShape(Capsule())
                .background(isEnabled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.1)), in: Capsule())
                .overlay(Capsule().fill(Color.white.opacity(hover && isEnabled ? 0.14 : 0)))
                .shadow(color: Theme.orange.opacity(isEnabled ? (hover ? 0.45 : 0.22) : 0), radius: hover ? 14 : 8, y: 3)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.18), value: hover)
                .onHover { hover = $0 }
        }
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GhostBody(configuration: configuration)
    }

    private struct GhostBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @State private var hover = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .tracking(0.1)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundColor(Theme.text)
                .padding(.horizontal, 15)
                .padding(.vertical, 8)
                .glass(Capsule())
                .overlay(Capsule().fill(Color.white.opacity(hover && isEnabled ? 0.08 : 0)))
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.18), value: hover)
                .onHover { hover = $0 }
        }
    }
}

struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        IconBody(configuration: configuration)
    }

    private struct IconBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hover = false

        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 38, height: 38)
                .glass(Circle())
                .overlay(Circle().fill(Color.white.opacity(hover ? 0.1 : 0)))
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.92 : (hover ? 1.06 : 1))
                .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hover)
                .onHover { hover = $0 }
        }
    }
}

// MARK: - Controls

struct GlassTextField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.12)))
    }
}

/// Minus, value, plus in one glass pill.
struct ValueStepper: View {
    let text: String
    let onMinus: () -> Void
    let onPlus: () -> Void
    var minusTip = "Less"
    var plusTip = "More"

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onMinus) {
                Image(systemName: "minus").frame(width: 28, height: 28).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .tip(minusTip)
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .frame(minWidth: 62)
            Button(action: onPlus) {
                Image(systemName: "plus").frame(width: 28, height: 28).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .tip(plusTip)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .glass(Capsule())
    }
}

/// A drop-down in a glass pill, in place of the system pop-up.
struct GlassMenu<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var width: CGFloat = 150

    var body: some View {
        Menu {
            ForEach(options.indices, id: \.self) { index in
                Button(options[index].label) { selection = options[index].value }
            }
        } label: {
            HStack(spacing: 8) {
                Text(options.first { $0.value == selection }?.label ?? "")
                    .font(Typo.bodyStrong)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(Theme.text2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(width: width)
            .glass(Capsule(), interactive: true)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct FilterChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                }
                Text(title)
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(selected ? Theme.ink : Theme.text2)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.07)), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(selected ? 0 : 0.1)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.2), value: selected)
    }
}

/// Wraps its children onto new lines, like text.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > width && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Layout pieces

/// Every page uses this, so every page has the same width and padding.
struct ScrollMetrics: Equatable {
    var minY: CGFloat = 0
    var height: CGFloat = 0
}

struct ScrollMetricsKey: PreferenceKey {
    static var defaultValue = ScrollMetrics()
    static func reduce(value: inout ScrollMetrics, nextValue: () -> ScrollMetrics) { value = nextValue() }
}

/// A scrolling page with a thin bar that appears while you scroll and fades away after.
/// It is drawn here, so it behaves the same with a mouse or a trackpad and when pages change.
struct PageScaffold<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var offset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var viewport: CGFloat = 0
    @State private var barVisible = false
    @State private var hideWork: DispatchWorkItem?

    var body: some View {
        GeometryReader { outer in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) { content }
                    .padding(.horizontal, 32)
                    .padding(.top, 30)
                    .padding(.bottom, 44)
                    .frame(maxWidth: 980, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .background(
                        GeometryReader { inner in
                            Color.clear.preference(
                                key: ScrollMetricsKey.self,
                                value: ScrollMetrics(minY: inner.frame(in: .named("pageScroll")).minY, height: inner.size.height))
                        }
                    )
            }
            .coordinateSpace(name: "pageScroll")
            .onPreferenceChange(ScrollMetricsKey.self) { metrics in
                let newOffset = -metrics.minY
                let moved = abs(newOffset - offset) > 0.5
                contentHeight = metrics.height
                offset = newOffset
                if moved { flash() }
            }
            .overlay(alignment: .topTrailing) { indicator }
            .onAppear { viewport = outer.size.height }
            .onChange(of: outer.size.height) { viewport = $0 }
        }
    }

    @ViewBuilder
    private var indicator: some View {
        if contentHeight > viewport + 1, viewport > 0 {
            let barHeight = max(40, viewport * viewport / contentHeight)
            let travel = max(0, viewport - barHeight - 16)
            let progress = min(1, max(0, offset / max(1, contentHeight - viewport)))
            Capsule()
                .fill(Color.white.opacity(0.4))
                .frame(width: 4, height: barHeight)
                .offset(y: 8 + travel * progress)
                .padding(.trailing, 6)
                .opacity(barVisible ? 1 : 0)
                .animation(.easeInOut(duration: 0.3), value: barVisible)
                .allowsHitTesting(false)
        }
    }

    private func flash() {
        barVisible = true
        hideWork?.cancel()
        let work = DispatchWorkItem { barVisible = false }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Typo.display).tracking(-0.4)
            Text(subtitle).font(Typo.body).foregroundColor(Theme.text2)
        }
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(Typo.title).tracking(-0.1)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Theme.accent)
            Text(title).font(Typo.cardTitle)
            Text(detail)
                .font(Typo.body)
                .foregroundColor(Theme.text2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .card()
    }
}

/// Soft pulsing placeholders while previews load.
struct SkeletonRow: View {
    @State private var on = false

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<4, id: \.self) { _ in
                Color.white.opacity(on ? 0.14 : 0.05)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { on = true }
        }
    }
}

func intervalLabel(_ minutes: Int) -> String {
    if minutes < 60 { return "\(minutes) minutes" }
    if minutes == 60 { return "hour" }
    if minutes == 1440 { return "day" }
    return "\(minutes / 60) hours"
}


// MARK: - Frame tracking and hover tips

/// Name of the coordinate space that covers the whole main window.
let appSpace = "driftwall.app"

/// Knows where a view sits, but only works it out when asked (a hover, a click).
/// Following every view's position during scrolling made pages stutter.
final class FrameBox {
    /// The main window's content area. Every other frame is measured from it.
    static let root = FrameBox()
    weak var view: NSView?

    private func windowRect() -> CGRect? {
        guard let view, view.window != nil else { return nil }
        return view.convert(view.bounds, to: nil)
    }

    /// Position inside the main window, from its top left corner.
    var frame: CGRect {
        guard let mine = windowRect(), let base = FrameBox.root.windowRect() else { return .zero }
        return CGRect(x: mine.minX - base.minX, y: base.maxY - mine.maxY, width: mine.width, height: mine.height)
    }
}

private final class ProbeView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // never takes clicks
}

struct LiveFrame: NSViewRepresentable {
    let box: FrameBox
    func makeNSView(context: Context) -> NSView {
        let view = ProbeView()
        box.view = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { box.view = view }
}

extension View {
    /// Lets `box.frame` say where this view is, whenever it is asked.
    func liveFrame(_ box: FrameBox) -> some View { background(LiveFrame(box: box)) }
}

/// Holds the tip that is showing. It is drawn once, above everything, so nothing can clip it.
final class TipCenter: ObservableObject {
    static let shared = TipCenter()
    @Published var text: String?
    @Published var rect: CGRect = .zero
    @Published var below = false
    private var owner: UUID?

    func show(_ text: String, rect: CGRect, below: Bool, owner: UUID) {
        // A view that is already gone has no position: showing its tip would pin it to the corner.
        guard rect.width > 0, rect.height > 0 else { return }
        self.owner = owner
        self.rect = rect
        self.below = below
        self.text = text
    }

    /// Clears whatever tip is showing (used when the thing it described is removed).
    func hideAll() {
        owner = nil
        text = nil
    }

    func hide(owner: UUID) {
        guard self.owner == owner else { return }
        self.owner = nil
        text = nil
    }
}

struct TipModifier: ViewModifier {
    let text: String
    let below: Bool
    @State private var box = FrameBox()
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .liveFrame(box)
            .onHover { inside in
                if inside {
                    TipCenter.shared.show(text, rect: box.frame, below: below, owner: id)
                } else {
                    TipCenter.shared.hide(owner: id)
                }
            }
            .onDisappear { TipCenter.shared.hide(owner: id) }
    }
}

extension View {
    /// A label that appears while the pointer is over this control and goes away when it leaves.
    func tip(_ text: String, below: Bool = false) -> some View {
        modifier(TipModifier(text: text, below: below))
    }
}

struct TipOverlay: View {
    @ObservedObject private var tips = TipCenter.shared

    var body: some View {
        GeometryReader { geo in
            if let text = tips.text {
                let space = geo.frame(in: .named(appSpace))
                let rect = tips.rect.offsetBy(dx: -space.minX, dy: -space.minY)
                let width = CGFloat(text.count) * 6.3 + 30
                let flip = tips.below || rect.minY < 52
                let x = min(max(rect.midX, width / 2 + 8), max(width / 2 + 8, geo.size.width - width / 2 - 8))
                let y = flip ? rect.maxY + 22 : rect.minY - 22
                Text(text)
                    .font(.system(size: 11.5, weight: .medium))
                    .tracking(0.2)
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Color(red: 0.03, green: 0.09, blue: 0.11).opacity(0.94), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.14)))
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
                    .fixedSize()
                    .position(x: x, y: y)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.15), value: tips.text)
    }
}
