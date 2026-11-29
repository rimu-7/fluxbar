import SwiftUI
import NetCore

public struct SpeedMeterMenuBarLabel: View {
    @ObservedObject var viewModel: SpeedMeterViewModel
    public init(viewModel: SpeedMeterViewModel) { self.viewModel = viewModel }
    public var body: some View {
        let state = FluxSpeedMenuBarRenderer.format(uploadBytes: Double(viewModel.currentSpeed.bytesOutPerSec),
            downloadBytes: Double(viewModel.currentSpeed.bytesInPerSec), useBits: ClipBarViewModel.shared.settings.networkUseBits)
        Image(nsImage: FluxSpeedMenuBarRenderer.renderImage(for: state))
            .frame(width: FluxSpeedMenuBarRenderer.canvasSize.width, height: FluxSpeedMenuBarRenderer.canvasSize.height)
            .accessibilityLabel("Upload \(state.uploadValue) \(state.uploadUnit), download \(state.downloadValue) \(state.downloadUnit)")
    }
}
