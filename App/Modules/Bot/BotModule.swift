import SwiftUI

/// The Bot tool shows the prediction-market bot's dashboard page. The dashboard is read-only and
/// served by your own host, so the tool starts empty until you give it a web address.
@MainActor
@Observable
final class BotModule: ShlumModule {
    let id = ShlumAppID.bot
    private(set) var address: BotDashboardAddress?
    private(set) var storageError: String?
    @ObservationIgnored private var store: (any BotAddressStoring)?
    @ObservationIgnored private var didLoad = false

    var glance: String? {
        address?.displayHost ?? "Not set up"
    }

    func makeRootView() -> AnyView {
        loadIfNeeded()
        return AnyView(BotRootView(module: self))
    }

    func sceneDidBecomeActive() async {
        loadIfNeeded()
    }

    func setAddress(_ newAddress: BotDashboardAddress) {
        do {
            try addressStore.save(newAddress.url)
            address = newAddress
            storageError = nil
        } catch {
            storageError = "Could not save the address: \(error)"
        }
    }

    func clearAddress() {
        do {
            try addressStore.clear()
            address = nil
            storageError = nil
        } catch {
            storageError = "Could not remove the address: \(error)"
        }
    }

    func dismissStorageError() {
        storageError = nil
    }

    private var addressStore: any BotAddressStoring {
        if let store { return store }
        let made: any BotAddressStoring = ShlumLaunch.isUITesting ? BotMemoryAddressStore() : BotKeychainAddressStore()
        store = made
        return made
    }

    private func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        do {
            if let url = try addressStore.load(), case .success(let parsed) = BotDashboardAddress.parse(url.absoluteString) {
                address = parsed
            }
        } catch {
            storageError = "Could not read the saved address: \(error)"
        }
    }
}

private struct BotRootView: View {
    let module: BotModule
    @State private var pageState: BotPageState = .loading
    @State private var reloadToken = 0
    @State private var showsSettings = false

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .blendScreen()
                .navigationTitle("Bot")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Blend.ground, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        ModuleHomeButton()
                    }
                    if module.address != nil {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                reloadToken += 1
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .minimumControlSize()
                            }
                            .accessibilityLabel("Reload dashboard")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showsSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                                .minimumControlSize()
                        }
                        .accessibilityLabel("Dashboard address")
                    }
                }
                .sheet(isPresented: $showsSettings) {
                    BotAddressSheet(module: module)
                }
                .safeAreaInset(edge: .top, spacing: 8) {
                    if let error = module.storageError {
                        BlendBanner(kind: .error, message: error, dismiss: module.dismissStorageError)
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let address = module.address {
            ZStack {
                BotWebView(url: address.url, reloadToken: reloadToken, state: $pageState)
                    .ignoresSafeArea(edges: .bottom)
                    .opacity(pageState == .loaded ? 1 : 0)
                switch pageState {
                case .loading:
                    BlendLoadingView(label: "Opening \(address.displayHost)")
                case .failed(let message):
                    BlendEmptyState(
                        symbol: "wifi.exclamationmark",
                        title: "The dashboard did not load",
                        message: message
                    ) {
                        HStack(spacing: 10) {
                            Button("Try again") { reloadToken += 1 }
                                .buttonStyle(.blendPrimary)
                            Button("Change address") { showsSettings = true }
                                .buttonStyle(.blendControl)
                        }
                    }
                case .loaded:
                    EmptyView()
                }
            }
        } else {
            BlendEmptyState(
                symbol: "chart.line.uptrend.xyaxis",
                title: "No dashboard address yet",
                message: "Add the web address of your bot dashboard and it opens in this tool."
            ) {
                Button("Add address") { showsSettings = true }
                    .buttonStyle(.blendPrimary)
                    .frame(maxWidth: 280)
            }
        }
    }
}

private struct BotAddressSheet: View {
    let module: BotModule
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var problem: BotDashboardAddress.Problem?

    init(module: BotModule) {
        self.module = module
        _text = State(initialValue: module.address?.url.absoluteString ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(text: $text, prompt: Text(verbatim: "https://example.com/dashboard")) {
                        Text("Dashboard web address")
                    }
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(save)
                } header: {
                    Text("Web address")
                } footer: {
                    if let problem {
                        Text(problem.message)
                            .foregroundStyle(Blend.loss)
                    } else {
                        Text("Read-only page. The address is kept in this iPhone's Keychain.")
                    }
                }
                .listRowBackground(Blend.surface)

                if module.address != nil {
                    Section {
                        Button("Remove address", role: .destructive) {
                            module.clearAddress()
                            dismiss()
                        }
                    }
                    .listRowBackground(Blend.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Blend.ground.ignoresSafeArea())
            .navigationTitle("Dashboard address")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        switch BotDashboardAddress.parse(text) {
        case .success(let address):
            module.setAddress(address)
            dismiss()
        case .failure(let problem):
            self.problem = problem
        }
    }
}
