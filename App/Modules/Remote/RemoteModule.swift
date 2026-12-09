import SwiftUI

/// The Remote tool: the VizioControl iPhone client for the paired Vizio SmartCast TV.
@MainActor
@Observable
final class RemoteModule: ShlumModule {
    let id = ShlumAppID.remote

    /// The one controller, created on first use so `init()` does no I/O.
    /// UI-test launches seed their storage while creating it.
    private var storedController: RemoteController?

    init() {}

    /// The paired TV's name, or "Not paired". Nothing until the saved pairing has been read.
    var glance: String? {
        guard let controller = storedController else { return nil }
        if controller.hasLoadedState {
            return controller.pairedDevice?.name ?? "Not paired"
        }
        if controller.hasLoadedSavedPairing {
            return controller.savedPairingName ?? "Not paired"
        }
        return nil
    }

    func makeRootView() -> AnyView {
        AnyView(RemoteRootView(controller: controller))
    }

    /// Reads the saved pairing once for the folder glance. Cheap and safe to repeat; it never
    /// touches the network or the Keychain.
    func sceneDidBecomeActive() async {
        await controller.loadSavedPairingForGlance()
    }

    private var controller: RemoteController {
        if let storedController { return storedController }
        let controller = Self.makeController()
        storedController = controller
        return controller
    }

    private static func makeController() -> RemoteController {
        #if DEBUG
        return RemoteUITestSupport.makeControllerIfRequested() ?? RemoteController()
        #else
        return RemoteController()
        #endif
    }
}
