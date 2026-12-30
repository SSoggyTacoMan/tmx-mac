import SwiftUI

extension Page {
    var symbol: String {
        switch self {
        case .wheel: return "steeringwheel"
        case .games: return "gamecontroller"
        case .forces: return "waveform.path"
        case .buttons: return "circle.grid.cross"
        }
    }
}

struct MainView: View {
    @ObservedObject var model: Model

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<Page?>(get: { model.page }, set: { if let new = $0 { model.page = new } })) {
                WheelRow(model: model).tag(Page.wheel)
                Section {
                    ForEach(Page.allCases.filter { $0 != .wheel }) { page in
                        Label { Text(page.rawValue).padding(.leading, 5) } icon: { Image(systemName: page.symbol) }.frame(height: 32).tag(page)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 232, max: 280)
        } detail: {
            switch model.page {
            case .wheel: WheelPage(model: model)
            case .games: GamesPage(model: model)
            case .forces: ForcesPage(model: model)
            case .buttons: ButtonsPage(model: model)
            }
        }
        .frame(minWidth: 860, minHeight: 560)
        .alert("TMX Control Panel", isPresented: Binding(get: { model.message != nil && model.setup == nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
        .sheet(isPresented: Binding(get: { model.setup != nil }, set: { if !$0 { model.endSetup() } })) { SetupAssistant(model: model).interactiveDismissDisabled() }
        .sheet(isPresented: $model.showsCalibration, onDismiss: { model.stopCalibration() }) { CalibrationSheet(model: model).interactiveDismissDisabled() }
        .alert("The Wheel Will Move by Itself", isPresented: Binding(get: { model.askingToTest != nil }, set: { if !$0 { model.askingToTest = nil } }),
               presenting: model.askingToTest) { test in
            Button("Start Test") { model.warnedAboutMoving = true; model.test(test) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Put it on a stable surface. Keep fingers, hair and cables away from the spokes. To stop it at any time, disconnect it.")
        }
    }
}

/// The wheel itself, at the top of the sidebar like the account in System Settings. Filled blue while it is connected, like a device in Control Center.
private struct WheelRow: View {
    @ObservedObject var model: Model

    var body: some View {
        let isConnected = model.mode == .joystick
        HStack(spacing: 11) {
            ZStack {
                Circle().fill(isConnected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.14)))
                if model.busy != nil {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: model.menuSymbol).font(.system(size: 18, weight: .medium)).foregroundStyle(isConnected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                }
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.wheelTitle).fontWeight(.semibold)
                Text(model.statusTitle).font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .padding(.vertical, 7)
        .help(model.statusDetail)
        .accessibilityElement(children: .combine)
    }
}
