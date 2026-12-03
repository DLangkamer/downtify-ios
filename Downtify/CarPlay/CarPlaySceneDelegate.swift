import UIKit
import CarPlay

/// Recebe a conexão do CarPlay e entrega a interface ao CarPlayController.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var controller: CarPlayController?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        Task { @MainActor in
            let c = CarPlayController(app: AppState.shared, interface: interfaceController)
            self.controller = c
            c.start()
        }
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        Task { @MainActor in
            self.controller?.stop()
            self.controller = nil
        }
    }
}
