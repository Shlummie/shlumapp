import SwiftUI

struct RemoteRootView: View {
    @Bindable var controller: RemoteController
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Blend.ground.ignoresSafeArea()
            Group {
                if controller.isLoading {
                    NavigationStack {
                        BlendLoadingView(label: "Loading Remote")
                            .blendScreen()
                            .navigationTitle("Remote")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    ModuleHomeButton()
                                }
                            }
                    }
                } else if controller.pairedDevice == nil {
                    NavigationStack {
                        RemoteOnboardingView(controller: controller)
                            .blendScreen()
                            .navigationTitle("Remote")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    ModuleHomeButton()
                                }
                            }
                    }
                } else {
                    RemoteView(controller: controller)
                }
            }
            .transition(reduceMotion ? .identity : .opacity)
        }
        .safeAreaInset(edge: .top, spacing: 8) {
            if let error = controller.errorBanner {
                BlendBanner(kind: .error, message: error, dismiss: controller.dismissError)
                    .transition(reduceMotion ? .identity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 8) {
            if let status = controller.successStatus {
                BlendBanner(kind: .success, message: status, dismiss: controller.clearSuccessStatus)
                    .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: controller.isLoading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: controller.pairedDevice?.id)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: controller.errorBanner)
        .task {
            await controller.initialize()
        }
        .onDisappear {
            controller.suspend()
        }
        .onChange(of: scenePhase) { _, phase in
            Task { await controller.handleScenePhase(phase.remoteSceneActivity) }
        }
    }
}

private extension ScenePhase {
    var remoteSceneActivity: RemoteSceneActivity {
        switch self {
        case .active: .active
        case .inactive: .inactive
        case .background: .background
        @unknown default: .inactive
        }
    }
}
