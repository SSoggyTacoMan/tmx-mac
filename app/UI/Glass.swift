import SwiftUI

/// Liquid Glass where macOS has it, and the closest thing before that.
extension View {
    @ViewBuilder func glass(_ shape: some InsettableShape) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { glassEffect(.regular, in: shape) } else { frosted(shape) }
        #else
        frosted(shape)
        #endif
    }

    private func frosted(_ shape: some InsettableShape) -> some View {
        background(.regularMaterial, in: shape).overlay { shape.strokeBorder(.primary.opacity(0.08)) }
    }

    /// A panel that floats over the page.
    func glassCard(_ radius: CGFloat = 24) -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading).glass(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// For buttons that lie on the page itself. On a card, ordinary buttons are right: glass on glass gets muddy.
    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            if prominent { buttonStyle(.glassProminent).buttonBorderShape(.capsule) } else { buttonStyle(.glass).buttonBorderShape(.capsule) }
        } else {
            plainButton(prominent)
        }
        #else
        plainButton(prominent)
        #endif
    }

    @ViewBuilder private func plainButton(_ prominent: Bool) -> some View {
        if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
    }

    /// Lets the page run up to the top of the window, without a band or a line under the title.
    @ViewBuilder func clearTitleBar() -> some View {
        if #available(macOS 15, *) {
            toolbarBackgroundVisibility(.hidden, for: .windowToolbar).background(NoSeparator())
        } else {
            toolbarBackground(.hidden, for: .windowToolbar).background(NoSeparator())
        }
    }

    @ViewBuilder func unclipped() -> some View {
        if #available(macOS 14, *) { scrollClipDisabled() } else { self }
    }

    @ViewBuilder func capsuleButtons() -> some View {
        if #available(macOS 14, *) { buttonStyle(.bordered).buttonBorderShape(.capsule) } else { buttonStyle(.bordered) }
    }
}

private struct NoSeparator: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            clear()
        }

        func clear() {
            window?.titlebarSeparatorStyle = .none
            // Since macOS 26, what scrolls underneath is softened by the system. Before that, the title needs its band.
            if #available(macOS 26, *) { window?.titlebarAppearsTransparent = true }
        }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.clear() }
}

/// Pieces of glass that belong together share their light.
struct GlassGroup<Content: View>: View {
    var spacing = 14.0
    @ViewBuilder var content: Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { GlassEffectContainer(spacing: spacing) { content } } else { content }
        #else
        content
        #endif
    }
}

/// Behind everything: soft light, and the colours of the game that is played. Glass needs something to bend.
struct Backdrop: View {
    var game: GameEntry?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if let id = game?.steam {
                BlurredArt(id: id).opacity(dark ? 0.45 : 0.30).id(id)
            } else {
                LinearGradient(colors: [.accentColor.opacity(dark ? 0.22 : 0.16), .accentColor.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            RadialGradient(colors: [.white.opacity(dark ? 0.16 : 0.85), .white.opacity(0)], center: .init(x: 0.42, y: 0.45), startRadius: 60, endRadius: 520)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct BlurredArt: View {
    let id: Int
    @StateObject private var loader = ArtLoader()

    var body: some View {
        Color.clear
            .overlay { if let image = Artwork.blurred(id) { Image(nsImage: image).resizable().interpolation(.high).scaledToFill() } }
            .clipped()
            .task(id: id) { await loader.load(id, .hero) } // draws again when it arrives
    }
}

/// How far something is pressed or turned, as the system draws it.
struct Dial<Middle: View>: View {
    let name: String
    var value: Double
    @ViewBuilder var middle: Middle

    var body: some View {
        Gauge(value: min(max(value, 0), 1)) { Text(name) } currentValueLabel: { middle }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(.accentColor)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}

/// Apple's symbol for a wheel that turns by itself. It came with macOS 15.
let motorSymbol: String = {
    let turning = "steeringwheel.arrow.trianglehead.counterclockwise.and.clockwise"
    return NSImage(systemSymbolName: turning, accessibilityDescription: nil) == nil ? "steeringwheel" : turning
}()

/// Whether the pointer is over something. An object and not @State, which newer SDKs can only build with full Xcode.
@MainActor
final class Hover: ObservableObject { @Published var isOver = false }
