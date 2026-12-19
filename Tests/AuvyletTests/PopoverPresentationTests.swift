import AppKit
import SwiftUI
import Testing
@testable import Auvylet

struct PopoverPresentationTests {
    @Test @MainActor func openingMeasuresContentInsteadOfUsingStaleHeight() {
        let popover = NSPopover()
        popover.contentViewController = NSViewController()
        popover.contentSize = NSSize(width: 360, height: 640)

        MenuBarPresentation.setPopoverContent(Color.clear.frame(width: 360, height: 450), in: popover)

        #expect(popover.contentSize == NSSize(width: 360, height: 450))
    }

    @Test @MainActor func reopeningMeasuresTheNewHierarchyAfterCleanup() {
        let popover = NSPopover()
        MenuBarPresentation.setPopoverContent(Color.clear.frame(width: 360, height: 590), in: popover)
        // Closing the overview discards its hosting controller to free resources.
        popover.contentViewController = NSViewController()

        MenuBarPresentation.setPopoverContent(Color.clear.frame(width: 360, height: 450), in: popover)
        #expect(popover.contentSize == NSSize(width: 360, height: 450))

        popover.contentViewController = NSViewController()
        MenuBarPresentation.setPopoverContent(Color.clear.frame(width: 360, height: 590), in: popover)
        #expect(popover.contentSize == NSSize(width: 360, height: 590))
    }

    @Test @MainActor func preferredSizeTracksContentChanges() {
        let popover = NSPopover()
        let model = ContentSizeModel()
        MenuBarPresentation.setPopoverContent(ResizableContent(model: model), in: popover)
        let controller = popover.contentViewController!
        controller.view.layoutSubtreeIfNeeded()
        #expect(controller.preferredContentSize == NSSize(width: 360, height: 450))

        model.height = 590
        controller.view.layoutSubtreeIfNeeded()
        #expect(controller.preferredContentSize == NSSize(width: 360, height: 590))

        model.height = 370
        controller.view.layoutSubtreeIfNeeded()
        #expect(controller.preferredContentSize == NSSize(width: 360, height: 370))
    }
}

@MainActor private final class ContentSizeModel: ObservableObject {
    @Published var height: CGFloat = 450
}

private struct ResizableContent: View {
    @ObservedObject var model: ContentSizeModel
    var body: some View { Color.clear.frame(width: 360, height: model.height) }
}
