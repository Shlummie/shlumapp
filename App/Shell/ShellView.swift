import SwiftUI

/// The folder, plus the open tool presented over it full screen. On iOS 18 and later the tool
/// zooms out of its folder icon and back into it, like opening an app from a folder.
struct ShellView: View {
    @Bindable var registry: ModuleRegistry
    @Namespace private var folderZoom
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        FolderHomeView(registry: registry, zoomNamespace: folderZoom)
            .fullScreenCover(item: $registry.openModule) { id in
                ModuleHost(id: id, module: registry.module(for: id), zoomNamespace: folderZoom) { [registry] in
                    registry.openModule = nil
                }
            }
            .task {
                await registry.sceneDidBecomeActive()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await registry.sceneDidBecomeActive() }
            }
    }
}

private struct ModuleHost: View {
    let id: ShlumAppID
    let module: any ShlumModule
    let zoomNamespace: Namespace.ID
    let close: @MainActor @Sendable () -> Void

    var body: some View {
        module.makeRootView()
            .environment(\.moduleAccent, id.accent)
            .environment(\.closeModule, CloseModuleAction(action: close))
            .tint(id.accent)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("module.\(id.rawValue)")
            .folderZoomDestination(id: id, in: zoomNamespace)
    }
}

extension View {
    @ViewBuilder
    func folderZoomSource(id: ShlumAppID, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func folderZoomDestination(id: ShlumAppID, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}
