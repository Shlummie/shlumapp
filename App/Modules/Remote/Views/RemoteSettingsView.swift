import SwiftUI
import UIKit

struct RemoteSettingsView: View {
    @Bindable var controller: RemoteController
    @Environment(\.dismiss) private var dismiss
    @State private var manualAddress: String
    @State private var wakeMAC: String
    @State private var confirmForget = false

    init(controller: RemoteController) {
        self.controller = controller
        _manualAddress = State(initialValue: controller.settings.manualAddress)
        _wakeMAC = State(initialValue: controller.settings.manualMACAddress)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    identityPanel
                    networkPanel
                    troubleshootingPanel
                    forgetPanel
                }
                .padding(16)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Blend.ground.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 8) {
            if let error = controller.errorBanner {
                BlendBanner(kind: .error, message: error, dismiss: controller.dismissError)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 8) {
            if let status = controller.successStatus {
                BlendBanner(kind: .success, message: status, dismiss: controller.clearSuccessStatus)
            }
        }
        .confirmationDialog(
            "Forget this TV?",
            isPresented: $confirmForget,
            titleVisibility: .visible
        ) {
            Button("Forget TV and Erase Pairing Token", role: .destructive) {
                Task { @MainActor in
                    do {
                        try await controller.forgetDevice()
                        dismiss()
                    } catch { }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The paired TV metadata and protected Keychain token will be erased. Saved macros remain on this iPhone.")
        }
    }

    private var identityPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            BlendSectionHeading(
                title: "Paired TV",
                detail: "The certificate and TV identity are verified before a changed address is trusted."
            )
            BlendInfoRow(label: "Name", value: controller.pairedDevice?.name ?? "Unavailable")
            if let model = controller.pairedDevice?.model, !model.isEmpty {
                BlendInfoRow(label: "Model", value: model)
            }
            if let serial = controller.pairedDevice?.serial, !serial.isEmpty {
                BlendInfoRow(label: "Serial", value: serial)
            }
            BlendInfoRow(
                label: "Current endpoint",
                value: controller.tvState.endpoint?.host ?? controller.pairedDevice?.endpoint.host ?? "Unavailable"
            )
            BlendInfoRow(label: "Connection", value: controller.tvState.connected ? "Connected" : "Offline")
            RemoteAsyncButton(
                title: "Refresh and Verify",
                systemImage: "arrow.clockwise",
                kind: .primary,
                accessibilityHint: "Checks state and verifies identity before accepting a changed address",
                action: { _ = await controller.refreshTVState() }
            )
        }
        .blendCard()
    }

    private var networkPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            BlendSectionHeading(
                title: "Network fallbacks",
                detail: "These values stay on this iPhone. A manual endpoint is only a rediscovery hint; Refresh still verifies the paired TV."
            )

            VStack(alignment: .leading, spacing: 8) {
                Text("Manual hostname or IP")
                    .font(.subheadline.weight(.semibold))
                TextField("Private LAN hostname or IP", text: $manualAddress)
                    .blendField()
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(saveManualAddress)
                    .accessibilityHint("Used only as a verified rediscovery hint")
                RemoteAsyncButton(
                    title: "Save Address Hint",
                    systemImage: "network",
                    kind: .quiet,
                    action: {
                        try await controller.saveManualEndpoint(manualAddress)
                        manualAddress = controller.settings.manualAddress
                    }
                )
            }

            Divider().overlay(Blend.line)

            VStack(alignment: .leading, spacing: 8) {
                Text("Wake MAC address")
                    .font(.subheadline.weight(.semibold))
                TextField("AA:BB:CC:DD:EE:FF", text: $wakeMAC)
                    .blendField()
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(saveWakeMAC)
                    .accessibilityHint("A unicast TV address used only for Wake-on-LAN")
                Text("Saving a nonempty value immediately replaces the paired wake address. Clearing it disables Wake until discovery or a later entry restores one.")
                    .font(.footnote)
                    .foregroundStyle(Blend.muted)
                    .fixedSize(horizontal: false, vertical: true)
                RemoteAsyncButton(
                    title: wakeMAC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Clear Wake Address" : "Save Wake Address",
                    systemImage: "wake",
                    kind: .quiet,
                    action: {
                        try await controller.saveWakeMAC(wakeMAC)
                        wakeMAC = controller.settings.manualMACAddress
                    }
                )
            }
        }
        .blendCard()
    }

    private var troubleshootingPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            BlendSectionHeading(title: "Local Network troubleshooting")
            Text("Keep iPhone and TV on the same private Wi-Fi network. If discovery was denied, allow Local Network access in iOS Settings. Client isolation, guest Wi-Fi, or a VPN can also block direct TV traffic.")
                .font(.subheadline)
                .foregroundStyle(Blend.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            } label: {
                Label("Open iOS Settings", systemImage: "gear")
            }
            .buttonStyle(.blendQuiet)
            .accessibilityHint("Opens shlumapp’s iOS settings")
        }
        .blendCard()
    }

    private var forgetPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            BlendSectionHeading(
                title: "Forget TV",
                detail: "This erases paired TV metadata and its protected local token. Saved macro cards remain."
            )
            Button {
                confirmForget = true
            } label: {
                Label("Forget TV and erase the local pairing token", systemImage: "trash")
            }
            .buttonStyle(.blendDanger)
            .accessibilityHint("Shows a destructive confirmation before erasing pairing")
        }
        .blendCard()
    }

    private func saveManualAddress() {
        Task { @MainActor in
            do {
                try await controller.saveManualEndpoint(manualAddress)
                manualAddress = controller.settings.manualAddress
            } catch { }
        }
    }

    private func saveWakeMAC() {
        Task { @MainActor in
            do {
                try await controller.saveWakeMAC(wakeMAC)
                wakeMAC = controller.settings.manualMACAddress
            } catch { }
        }
    }
}
