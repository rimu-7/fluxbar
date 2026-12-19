import SwiftUI
import AppKit
import ClipCore

/// Full-height ClipBar workspace; the menu HUD uses its own five-item quick feed.
public struct PopoverRootView: View {
    @ObservedObject public var viewModel: ClipBarViewModel
    @State private var keyMonitor: Any?
    @State private var windowReference = ClipWindowReference()
    @State private var confirmDelete = false
    @State private var confirmClear = false
    @State private var customSelection = false
    @State private var customThreshold = 1.0
    @State private var thresholdUnit = 1_000_000.0
    @State private var previewID: Int64?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public init(viewModel: ClipBarViewModel) { self.viewModel = viewModel }
    private var focused: ClipListSummary? {
        viewModel.clips.indices.contains(viewModel.selectedIndex) ? viewModel.clips[viewModel.selectedIndex] : nil
    }
    public var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 14) {
                toolbar
                if !viewModel.settings.isClipboardEnabled {
                    HStack {
                        Label("Clipboard history is turned off.", systemImage: "pause.circle")
                            .font(.caption)
                        Spacer()
                        Button("Enable") {
                            var updated = viewModel.settings
                            updated.isClipboardEnabled = true
                            updated.isPaused = false
                            viewModel.updateSettings(updated)
                            PasteboardService.shared.checkForChanges()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .fluxGlass(tint: FluxPalette.amber)
                } else if viewModel.settings.isPaused {
                    HStack {
                        Label("Clipboard recording is paused.", systemImage: "pause.circle")
                            .font(.caption)
                        Spacer()
                        Button("Resume") {
                            viewModel.togglePause()
                            PasteboardService.shared.checkForChanges()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .fluxGlass(tint: FluxPalette.amber)
                }
                if let message = viewModel.errorMessage {
                    HStack { Label(message, systemImage: "info.circle").font(.caption); Spacer(); Button("Dismiss") { viewModel.errorMessage = nil }.buttonStyle(.borderless) }.padding(10).fluxGlass(tint: FluxPalette.amber)
                }
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 0) {
                        if viewModel.clips.isEmpty { emptyState }
                        else { clipList }
                        footer
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.primary.opacity(0.018), in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.055)))
                    ClipInspectorView(item: focused, onCopy: { if let focused { viewModel.copyClip(focused) } })
                        .frame(width: min(360, max(260, (geometry.size.width - 52) * 0.34)))
                }.frame(maxHeight: .infinity)
            }.padding(.horizontal, 26).padding(.bottom, 20)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !viewModel.selectedIDs.isEmpty {
                        FluxGlassGroup { bulkBar }.padding(.horizontal, 26).padding(.bottom, 16)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: viewModel.selectedIDs.isEmpty)
                .background(ClipWindowProbe { window in windowReference.window = window })
                .onAppear { setupKeyboard() }
                .onDisappear { if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }; keyMonitor = nil }
                .confirmationDialog("Delete \(viewModel.selectedIDs.count) clips (\(ClipFormatting.bytes(viewModel.selectedBytes)))?", isPresented: $confirmDelete) {
                    Button("Delete selected", role: .destructive, action: viewModel.bulkDelete)
                } message: { Text("This permanently removes selected history, including pinned clips in this selection.") }
                .confirmationDialog("Clear all unpinned clipboard history?", isPresented: $confirmClear) {
                    Button("Clear unpinned history", role: .destructive, action: viewModel.clearUnpinned)
                }
                .sheet(isPresented: Binding(get: { previewID != nil }, set: { if !$0 { previewID = nil } })) {
                    VStack(spacing: 12) {
                        HStack { Text("Clip preview").font(.headline); Spacer(); Button("Done") { previewID = nil }.keyboardShortcut(.cancelAction) }
                        ClipInspectorView(item: viewModel.clips.first { $0.id == previewID }, onCopy: {
                            if let item = viewModel.clips.first(where: { $0.id == previewID }) { viewModel.copyClip(item) }
                        })
                    }.padding(20).frame(width: 620, height: 530).background(FluxGlassBackground())
                }
        }
    }
    private var toolbar: some View {
        FluxGlassGroup(spacing: 10) {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
                        NoAutoFillSearchField(placeholder: "Search your clipboard…", text: $viewModel.searchQuery,
                            onSubmit: viewModel.pasteSelected, onArrowDown: viewModel.selectNext, onArrowUp: viewModel.selectPrevious,
                            onEscape: { viewModel.searchQuery = "" }).frame(height: 22)
                        if !viewModel.searchQuery.isEmpty { Button { viewModel.searchQuery = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).help("Clear search") }
                    }.padding(.horizontal, 12).padding(.vertical, 8).fluxGlass(radius: 22, interactive: true)
                    HStack(spacing: 5) {
                        historyPill("Recent", count: viewModel.tabCount(pinned: false), mode: .all, symbol: "clock")
                        historyPill("Pinned", count: viewModel.tabCount(pinned: true), mode: .pinned, symbol: "pin")
                    }
                }
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            typePill("All", type: nil)
                            ForEach(ClipType.allCases) { type in typePill("\(type.title) \(viewModel.typeCount(type))", type: type) }
                        }.padding(.vertical, 2)
                    }
                    Menu {
                        ForEach(ClipSizeFilter.allCases) { size in Button(size.rawValue) { viewModel.sizeFilter = size } }
                    } label: { Label(viewModel.sizeFilter.rawValue, systemImage: "internaldrive").font(.system(size: 10.5)) }
                        .menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 9).padding(.vertical, 7).fluxGlass(radius: 18, interactive: true)
                    selectionMenu
                }
            }
        }
    }
    private func historyPill(_ title: String, count: Int, mode: FilterMode, symbol: String) -> some View {
        Button { withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.9)) { viewModel.filterMode = mode } } label: {
            HStack(spacing: 5) { Image(systemName: symbol); Text(title); Text("\(count)").font(.system(size: 9.5, weight: .medium)).fluxNumeric().foregroundStyle(.secondary) }
                .font(.system(size: 10.5, weight: viewModel.filterMode == mode ? .semibold : .medium))
                .padding(.horizontal, 10).padding(.vertical, 9)
                .fluxGlass(tint: viewModel.filterMode == mode ? FluxPalette.crystal : nil, radius: 20, interactive: true)
        }.buttonStyle(.plain).accessibilityAddTraits(viewModel.filterMode == mode ? .isSelected : [])
    }
    private func typePill(_ title: String, type: ClipType?) -> some View {
        let tint = type?.tint ?? FluxPalette.crystal
        return Button { viewModel.typeFilter = type } label: {
            HStack(spacing: 4) { if let type { Image(systemName: type.symbol).foregroundStyle(tint) }; Text(title).fluxNumeric() }
                .font(.system(size: 10, weight: .medium)).lineLimit(1).padding(.horizontal, 8).padding(.vertical, 7)
                .background(viewModel.typeFilter == type ? tint.opacity(0.13) : Color.primary.opacity(0.025), in: Capsule())
                .overlay(Capsule().strokeBorder(viewModel.typeFilter == type ? tint.opacity(0.28) : Color.primary.opacity(0.06)))
        }.buttonStyle(.plain).accessibilityAddTraits(viewModel.typeFilter == type ? .isSelected : [])
    }
    private var selectionMenu: some View {
        Menu {
            Button(viewModel.selectionMode ? "Exit selection mode" : "Enter selection mode") { viewModel.selectionMode.toggle(); viewModel.selectedClips = [:] }
            Button("Select all matching clips") { viewModel.selectMatching() }
            Divider()
            Button("Larger than 1 MB") { viewModel.selectMatching(largerThan: 1_000_000) }
            Button("Larger than 5 MB") { viewModel.selectMatching(largerThan: 5_000_000) }
            Button("Largest 10 items") { viewModel.selectMatching(largest: 10) }
            Menu("By content type") { ForEach(ClipType.allCases) { type in Button(type.title) { viewModel.selectMatching(type: type) } } }
            Button("Custom size…") { customSelection = true }
        } label: { Label("Select", systemImage: "checkmark.circle").font(.system(size: 10.5)) }
            .menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 9).padding(.vertical, 7).fluxGlass(tint: viewModel.selectionMode ? FluxPalette.crystal : nil, radius: 18, interactive: true)
            .popover(isPresented: $customSelection) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Select by size").font(.headline)
                    HStack {
                        TextField("Threshold", value: $customThreshold, format: .number).textFieldStyle(.roundedBorder).frame(width: 90)
                        Picker("Unit", selection: $thresholdUnit) { Text("KB").tag(1_000.0); Text("MB").tag(1_000_000.0) }.labelsHidden().frame(width: 70)
                    }
                    Button("Select larger clips") {
                        guard customThreshold.isFinite, customThreshold >= 0, customThreshold * thresholdUnit < Double(Int64.max) else { return }
                        viewModel.selectMatching(largerThan: Int64(customThreshold * thresholdUnit)); customSelection = false
                    }.buttonStyle(FluxActionStyle(prominent: true))
                }.padding(18)
            }
    }
    private var clipList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(Array(viewModel.clips.enumerated()), id: \.element.stableId) { index, item in
                        ClipRowView(item: item,
                            isSelected: viewModel.selectedIDs.contains(item.stableId) || viewModel.selectedIndex == index,
                            quickIndex: index < 9 ? index + 1 : nil, isCopied: viewModel.copiedClipId == item.id,
                            onSelect: { viewModel.click(item, index: index, modifiers: NSEvent.modifierFlags) },
                            onCopy: { viewModel.copyClip(item) }, onTogglePin: { viewModel.togglePin(item) }, onDelete: { viewModel.deleteClip(item) },
                            selectionMode: viewModel.selectionMode || !viewModel.selectedIDs.isEmpty,
                            isChecked: viewModel.selectedIDs.contains(item.stableId), onCheck: { viewModel.click(item, index: index, modifiers: .command) })
                            .id(item.stableId).onAppear { if index >= viewModel.clips.count - 4 { viewModel.fetchNextPageIfNeeded() } }
                    }
                }.padding(7)
            }.onChange(of: viewModel.selectedIndex) { index in
                if viewModel.clips.indices.contains(index) { proxy.scrollTo(viewModel.clips[index].stableId, anchor: .center) }
            }
        }
    }
    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            FluxIconBadge(symbol: viewModel.searchQuery.isEmpty ? "doc.on.clipboard" : "magnifyingglass", tint: FluxPalette.clipboard, size: 50)
            Text(viewModel.searchQuery.isEmpty ? "A little space for your ideas" : "No matching clips").font(.headline)
            Text("Copy something, or adjust your filters.").font(.caption).foregroundStyle(.secondary)
            Spacer()
        }.frame(maxWidth: .infinity)
    }
    private var footer: some View {
        HStack {
            Text("↑↓ Move  ·  ↵ Paste  ·  Space Preview").font(.system(size: 9)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Menu {
                Button("Clear unpinned history…") { confirmClear = true }
                Button("Optimize storage", action: viewModel.optimizeStorage)
            } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize().help("History cleanup")
            Button(viewModel.settings.isPaused ? "Resume" : "Pause", action: viewModel.togglePause).buttonStyle(.borderless).font(.system(size: 10))
        }.padding(.horizontal, 12).padding(.vertical, 10)
    }
    private var bulkBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(FluxPalette.crystal)
            Text("\(viewModel.selectedIDs.count) selected").font(.system(size: 12, weight: .semibold)).fluxNumeric()
            Text(ClipFormatting.bytes(viewModel.selectedBytes)).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).fluxNumeric()
            Spacer(minLength: 0)
            Button(viewModel.filterMode == .pinned ? "Unpin" : "Pin", action: viewModel.bulkPin).buttonStyle(FluxActionStyle(tint: FluxPalette.amber))
            Button("Delete", role: .destructive, action: requestDelete).buttonStyle(FluxActionStyle(tint: .red, prominent: true))
            Button { viewModel.selectedClips = [:] } label: { Image(systemName: "xmark") }.buttonStyle(.plain).help("Clear selection")
        }.padding(12).fluxGlass(tint: FluxPalette.crystal, radius: 18, interactive: true)
    }
    private func requestDelete() {
        if viewModel.filterMode == .pinned || viewModel.selectedIDs.count >= 10 || viewModel.selectedBytes >= 5_000_000 { confirmDelete = true }
        else { viewModel.bulkDelete() }
    }
    private func showPreview() { previewID = focused?.id }
    private func setupKeyboard() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let hostingWindow = windowReference.window, event.window === hostingWindow else { return event }
            let editing = event.window?.firstResponder is NSTextView
            let command = event.modifierFlags.contains(.command)
            if command && event.charactersIgnoringModifiers?.lowercased() == "a" && !editing { viewModel.selectMatching(); return nil }
            if event.keyCode == 53 && (viewModel.selectionMode || !viewModel.selectedIDs.isEmpty) { viewModel.selectedClips = [:]; viewModel.selectionMode = false; return nil }
            if editing { return event }
            switch event.keyCode {
            case 125: viewModel.selectNext(); return nil
            case 126: viewModel.selectPrevious(); return nil
            case 36: viewModel.pasteSelected(); return nil
            case 49: showPreview(); return nil
            case 51 where command, 117 where command:
                if viewModel.selectedIDs.isEmpty { viewModel.deleteSelected() } else { requestDelete() }; return nil
            default: break
            }
            if command && event.charactersIgnoringModifiers?.lowercased() == "p" { viewModel.togglePinSelected(); return nil }
            if command, let digit = event.charactersIgnoringModifiers?.first?.wholeNumberValue, (1...9).contains(digit) { viewModel.copyQuick(index: digit - 1); return nil }
            return event
        }
    }
}

private final class ClipWindowReference {
    weak var window: NSWindow?
}

private struct ClipWindowProbe: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void
    func makeNSView(context: Context) -> Probe { let view = Probe(); view.onWindow = onWindow; return view }
    func updateNSView(_ view: Probe, context: Context) { view.onWindow = onWindow }
    final class Probe: NSView {
        var onWindow: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow(); let current = window
            DispatchQueue.main.async { [weak self] in self?.onWindow?(current) }
        }
    }
}
