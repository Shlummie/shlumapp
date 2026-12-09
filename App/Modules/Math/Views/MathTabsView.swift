import MathCore
import SwiftUI

/// Home, Practice, Progress, Techniques, and Settings as tabs; focus mode covers them.
struct MathTabsView: View {
    @Bindable var model: MathModel

    var body: some View {
        TabView(selection: $model.tab) {
            MathHomeView(model: model)
                .tabItem { Label("Home", systemImage: "house") }
                .tag(MathModel.Tab.home)
            MathPracticeView(model: model)
                .tabItem { Label("Practice", systemImage: "infinity") }
                .tag(MathModel.Tab.practice)
            MathProgressView(model: model)
                .tabItem { Label("Progress", systemImage: "chart.xyaxis.line") }
                .tag(MathModel.Tab.progress)
            MathTechniquesView(model: model)
                .tabItem { Label("Techniques", systemImage: "lightbulb") }
                .tag(MathModel.Tab.techniques)
            MathSettingsView(model: model)
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(MathModel.Tab.settings)
        }
        .toolbarBackground(Blend.surface, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .fullScreenCover(item: $model.launch) { launch in
            MathFlowView(model: model, launch: launch)
        }
        .overlay(alignment: .bottom) { banners }
    }

    @ViewBuilder
    private var banners: some View {
        if let message = model.errorMessage {
            BlendBanner(kind: .error, message: message) { model.errorMessage = nil }
                .padding(.bottom, 60)
        } else if let message = model.noticeMessage {
            BlendBanner(kind: .success, message: message) { model.noticeMessage = nil }
                .padding(.bottom, 60)
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(4))
                    if model.noticeMessage == message { model.noticeMessage = nil }
                }
        }
    }
}

/// The toolbar every top-level Math screen shares: back to the folder on the leading side.
struct MathScreenToolbar: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            ModuleHomeButton()
        }
    }
}

extension View {
    /// Dark ground, inline-large title, and the folder button: the frame of each Math tab.
    func mathScreen(_ title: String) -> some View {
        blendScreen()
            .navigationTitle(title)
            .toolbar { MathScreenToolbar() }
            .toolbarBackground(Blend.ground, for: .navigationBar)
    }
}
