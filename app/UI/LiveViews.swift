import Combine
import SceneKit
import SwiftUI

/// What moves with the wheel. These views listen to it themselves: going through SwiftUI, every movement would lay out the whole window again.

/// The 3D models. Each takes a moment to make and a lot of memory, so all views share one, and it goes when the last of them lets go of it.
@MainActor
enum Models {
    enum Name: Hashable {
        case wheel(WheelKind), pedals(PedalModel.Part)

        fileprivate func make() -> ModelKit {
            switch self {
            case .wheel(let kind): return WheelModel(kind)
            case .pedals(let part): return PedalModel(part)
            }
        }
    }

    private struct Weak { weak var model: ModelKit? }
    private static var made: [Name: Weak] = [:], making: [Name: Task<ModelKit, Never>] = [:]

    static func get(_ name: Name) async -> ModelKit {
        if let model = made[name]?.model { return model }
        let task = making[name] ?? Task.detached(priority: .userInitiated) { name.make() }
        making[name] = task
        let model = await task.value
        (made[name], making[name]) = (Weak(model: model), nil)
        return model
    }
}

/// Shows a model. Draws only while it can be seen and something changes, and frees the model when it has been out of sight for a while.
final class ModelNSView: NSView {
    private let live: LiveInput
    private var name: Models.Name?, loading: Models.Name?
    private var model: ModelKit?, scene: SCNView?
    private var draw: ((ModelKit, WheelInput?) -> Void)?
    private var listener: AnyCancellable?, watcher: NSObjectProtocol?, farewell: DispatchWorkItem?
    private var last = CGPoint.zero

    static let patience = 20.0 // seconds

    init(label: String, live: LiveInput) {
        self.live = live
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(label)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        listener = live.moves.sink { [weak self] input in self?.update(input) }
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        farewell?.cancel()
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
    }

    /// `draw` is nil while another view moves the model.
    func show(_ name: Models.Name, draw: ((ModelKit, WheelInput?) -> Void)?) {
        if name != self.name { (self.name, model) = (name, nil) }
        self.draw = draw
        look()
    }

    private var isSeen: Bool { window?.occlusionState.contains(.visible) ?? false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        watcher = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            }
        }
        look()
    }

    /// Something other than the wheel changed: what to show, or whether anybody can see it.
    private func look() {
        guard isSeen else {
            guard farewell == nil, scene != nil else { return }
            let work = DispatchWorkItem { [weak self] in self?.letGo() }
            farewell = work
            return DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience, execute: work)
        }
        farewell?.cancel()
        farewell = nil
        if model == nil { load() } else { update(live.input) }
    }

    private func letGo() {
        scene?.removeFromSuperview()
        (scene, model, farewell) = (nil, nil, nil)
    }

    private func load() {
        guard let name, name != loading else { return }
        loading = name
        Task { @MainActor [weak self] in
            let model = await Models.get(name)
            guard let scene = self?.sceneView() else { return }
            await Self.prepare(scene, for: model)
            guard let self, self.loading == name else { return }
            self.loading = nil
            guard self.name == name, self.scene === scene else { return self.look() }
            self.model = model
            self.update(self.live.input)
            (scene.scene, scene.pointOfView) = (model.scene, model.camera)
            self.look()
        }
    }

    /// One after the other: when several models are drawn for the first time at once, SceneKit now and then leaves out a part of their light.
    private static func prepare(_ view: SCNView, for model: ModelKit) async {
        let before = preparing
        let task = Task { @MainActor in
            await before?.value
            _ = await view.prepare([model.scene])
        }
        preparing = task
        await task.value
    }
    private static var preparing: Task<Void, Never>?

    private func sceneView() -> SCNView { scene ?? makeScene() }

    private func makeScene() -> SCNView {
        let view = SCNView(frame: bounds, options: WheelTextures.device.map { [SCNView.Option.preferredDevice.rawValue: $0] })
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously = false
        view.autoresizingMask = [.width, .height]
        view.setAccessibilityElement(false)
        addSubview(view)
        scene = view
        return view
    }

    private func update(_ input: WheelInput?) {
        let opacity = input == nil ? 0.45 : 1
        if alphaValue != opacity { alphaValue = opacity }
        guard isSeen, let model else { return }
        draw?(model, input)
    }

    /// For photographs: whether there is something to see, drawn once more.
    func redraw() -> Bool {
        guard let scene else { return false }
        scene.needsDisplay = true
        _ = scene.snapshot()
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        turn(to: CGPoint(x: min(max(p.x / bounds.width * 2 - 1, -1), 1), y: min(max(p.y / bounds.height * 2 - 1, -1), 1)))
    }

    override func mouseExited(with event: NSEvent) { turn(to: .zero) }

    private func turn(to p: CGPoint) {
        guard hypot(p.x - last.x, p.y - last.y) > 0.03 || p == .zero, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        last = p
        model?.look(p)
    }
}

struct WheelView: NSViewRepresentable {
    let wheel: LiveInput
    var rotation: Int
    var calibration = Calibration()
    var asked: ButtonPlace?
    /// There is one model for all views, so only the one in front may move it.
    var isPaused = false

    func makeNSView(context: Context) -> ModelNSView { ModelNSView(label: "Steering wheel", live: wheel) }

    /// Shows the wheel that is connected, or was last.
    func updateNSView(_ view: ModelNSView, context: Context) {
        view.show(.wheel(calibration.kind ?? .tmx), draw: isPaused ? nil : { model, input in
            (model as? WheelModel)?.show(degrees: input?.degrees(rotation) ?? 0, input: input, calibration: calibration, asked: asked)
        })
    }
}

struct PedalView: NSViewRepresentable {
    let wheel: LiveInput
    var part = PedalModel.Part.both
    /// The step of the calibration that asks for a pedal.
    var asked: Calibrator.Step?

    func makeNSView(context: Context) -> ModelNSView { ModelNSView(label: "Pedals", live: wheel) }

    func updateNSView(_ view: ModelNSView, context: Context) {
        view.show(.pedals(part)) { model, input in (model as? PedalModel)?.show(brake: input?.brake ?? 0, gas: input?.gas ?? 0, asked: asked) }
    }
}

/// A number that follows the wheel. Give it a frame: it never asks for another size.
struct LiveNumber: NSViewRepresentable {
    let wheel: LiveInput
    let label: String
    var style = NSFont.TextStyle.title3
    var alignment = NSTextAlignment.center
    let text: (WheelInput) -> String

    final class Field: NSTextField {
        var listener: AnyCancellable?
        var text: ((WheelInput) -> String)?
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
        override func invalidateIntrinsicContentSize() {}

        func show(_ input: WheelInput?) {
            guard let new = text?(input ?? WheelInput()), new != stringValue else { return }
            stringValue = new
        }
    }

    func makeNSView(context: Context) -> Field {
        let field = Field(labelWithString: "")
        let size = NSFont.preferredFont(forTextStyle: style).pointSize, plain = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        field.font = plain.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? plain
        field.alignment = alignment
        field.setAccessibilityLabel(label)
        // Nobody can read faster than this, and every new text has to be drawn.
        field.listener = wheel.moves.throttle(for: .milliseconds(66), scheduler: DispatchQueue.main, latest: true).sink { [weak field] in field?.show($0) }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        field.text = text
        field.show(wheel.input)
    }
}

extension WheelInput {
    func degrees(_ rotation: Int) -> Double { steering * Double(rotation) / 2 }
}
