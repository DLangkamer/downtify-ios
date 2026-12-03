import UIKit
import CarPlay

/// Entrega as cenas: janela normal do iPhone e, quando o carro conecta, a cena do CarPlay.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        DownloadService.shared.backgroundCompletion = completionHandler
        DownloadService.shared.restore { _ in }   // acorda a sessão para entregar os eventos pendentes
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if connectingSceneSession.role == .carTemplateApplication {
            let config = UISceneConfiguration(name: "CarPlay", sessionRole: connectingSceneSession.role)
            config.sceneClass = CPTemplateApplicationScene.self
            config.delegateClass = CarPlaySceneDelegate.self
            return config
        }
        // Cena do iPhone: o SwiftUI continua cuidando da janela (delegateClass padrão).
        return UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
    }
}
