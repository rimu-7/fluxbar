import SwiftUI
import ClipCore

public struct SettingsView: View {
    @ObservedObject public var viewModel: ClipBarViewModel
    public init(viewModel: ClipBarViewModel) { self.viewModel = viewModel }
    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { viewModel.showingSettings = false } label: { Label("Back", systemImage: "chevron.left") }
                Spacer()
                Button("Open Control Center") { ControlCenterController.shared.show() }
            }.padding(12)
            TabView {
                SystemSettingsView().tabItem { Text("System") }
                ModuleSettingsView().tabItem { Text("Modules") }
            }
        }
    }
}
