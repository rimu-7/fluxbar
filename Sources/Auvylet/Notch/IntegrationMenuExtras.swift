import AppKit
import SwiftUI
import ApplicationServices

struct NotchMenuExtra: Identifiable {
    let id: String
    let title: String
    let app: String
    let element: AXUIElement
}

@MainActor
final class NotchMenuExtrasStore: ObservableObject {
    static let shared = NotchMenuExtrasStore()
    @Published private(set) var items: [NotchMenuExtra] = []
    @Published private(set) var trusted = false
    @Published private(set) var error: String?
    @Published private(set) var loading = false
    func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        trusted = AXIsProcessTrustedWithOptions(options)
        refresh()
    }
    func refresh() {
        trusted = AXIsProcessTrusted()
        guard trusted, !loading else { return }
        loading = true; error = nil
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier != Bundle.main.bundleIdentifier }.map { ($0.processIdentifier, $0.localizedName ?? "App") }
        // AX calls may wait on another process; keep them off the UI thread.
        DispatchQueue.global(qos: .userInitiated).async {
            var result: [NotchMenuExtra] = []
            for (pid, name) in apps {
                let application = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(application, 0.15)
                for attribute in ["AXExtrasMenuBar", kAXMenuBarAttribute as String] {
                    var bar: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(application, attribute as CFString, &bar) == .success,
                          let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { continue }
                    let menuBar = unsafeBitCast(bar, to: AXUIElement.self)
                    var children: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &children) == .success,
                          let elements = children as? [AXUIElement] else { continue }
                    for (index, element) in elements.enumerated() {
                        AXUIElementSetMessagingTimeout(element, 0.15)
                        var title: CFTypeRef?; var description: CFTypeRef?
                        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title)
                        AXUIElementCopyAttributeValue(element, kAXDescriptionAttribute as CFString, &description)
                        let label = [title as? String, description as? String].compactMap { $0 }.first { !$0.isEmpty } ?? name
                        // The primary menu bar contains File/Edit/etc. Only extras belong here.
                        if attribute == "AXExtrasMenuBar" || name == "SystemUIServer" || name == "Control Center" {
                            result.append(NotchMenuExtra(id: "\(pid):\(attribute):\(index)", title: label, app: name, element: element))
                        }
                    }
                }
            }
            DispatchQueue.main.async { self.items = result; self.loading = false }
        }
    }
    func press(_ item: NotchMenuExtra) {
        let result = AXUIElementPerformAction(item.element, kAXPressAction as CFString)
        if result != .success { error = "\(item.title) could not be opened. Some apps do not expose menu icons to Accessibility. Try Refresh." }
    }
}

struct NotchMenuExtrasView: View {
    @ObservedObject private var store = NotchMenuExtrasStore.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Label("Menu bar icons", systemImage: "menubar.rectangle").font(.headline); Spacer(); if store.loading { ProgressView().controlSize(.small) }; Button("Refresh", action: store.refresh) }
            if !store.trusted {
                Text("Allow Accessibility to find and click menu bar icons, including icons hidden behind the notch.").foregroundStyle(.secondary)
                Button("Enable Accessibility…", action: store.requestPermission)
            }
            if let error = store.error { Text(error).foregroundStyle(.orange).font(.callout) }
            if store.items.isEmpty {
                Text(store.trusted ? "No accessible menu bar extras were found. Open the app’s own menu bar icon, then refresh." : "Your menu bar icons will appear here after access is granted.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 100)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)], spacing: 10) {
                        ForEach(store.items) { item in
                            Button { store.press(item) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(item.title, systemImage: "menubar.arrow.up.rectangle").lineLimit(1)
                                    Text(item.app).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                            }.buttonStyle(.plain).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
            Text("Only icons exposed through macOS Accessibility can be listed. Some hidden icons may refuse clicks; Auvylet reports that instead of moving other apps’ icons.").font(.caption).foregroundStyle(.secondary)
        }.padding(18).onAppear { store.refresh() }
    }
}
