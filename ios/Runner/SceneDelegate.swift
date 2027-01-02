import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    var handled = false
    for context in URLContexts {
      if AppDelegate.handleWidgetURL(context.url) {
        handled = true
      }
    }
    if !handled {
      super.scene(scene, openURLContexts: URLContexts)
    }
  }

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    for context in connectionOptions.urlContexts {
      _ = AppDelegate.handleWidgetURL(context.url)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    ensureWidgetChannel()
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    ensureWidgetChannel()
  }

  private func ensureWidgetChannel() {
    guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
          let vc = windowScene.windows.first?.rootViewController as? FlutterViewController else {
      return
    }
    AppDelegate.registerWidgetChannel(with: vc.binaryMessenger)
  }
}
