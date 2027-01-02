import Flutter
import UIKit
#if canImport(WidgetKit)
import WidgetKit
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  static let appGroup = "group.com.pulse.music.pulse"
  static let artFileName = "zylo_widget_art.jpg"
  static var widgetChannel: FlutterMethodChannel?
  static var pendingWidgetAction: String?
  private static var lastArtSource: String = ""

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if AppDelegate.handleWidgetURL(url) {
      return true
    }
    return super.application(app, open: url, options: options)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "com.zylo.music/widget",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    AppDelegate.widgetChannel = channel
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "updateWidget":
        if let args = call.arguments as? [String: Any] {
          AppDelegate.saveWidgetPayload(args)
        }
        result(true)
      case "getPendingAction":
        let pending = AppDelegate.pendingWidgetAction
        AppDelegate.pendingWidgetAction = nil
        result(pending)
      case "openExternalUrl":
        if let args = call.arguments as? [String: Any],
           let urlStr = args["url"] as? String,
           let url = URL(string: urlStr) {
          DispatchQueue.main.async {
            UIApplication.shared.open(url, options: [:]) { ok in
              result(ok)
            }
          }
        } else {
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  static func handleWidgetURL(_ url: URL) -> Bool {
    guard url.scheme == "zylo", url.host == "widget" else { return false }
    guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let action = comps.queryItems?.first(where: { $0.name == "action" })?.value,
          !action.isEmpty else {
      return false
    }
    if let channel = widgetChannel {
      DispatchQueue.main.async {
        channel.invokeMethod("widgetAction", arguments: action)
      }
    } else {
      pendingWidgetAction = action
    }
    return true
  }

  static func saveWidgetPayload(_ args: [String: Any]) {
    let defaults = UserDefaults(suiteName: appGroup) ?? UserDefaults.standard
    let title = (args["title"] as? String) ?? ""
    let artist = (args["artist"] as? String) ?? ""
    let album = (args["album"] as? String) ?? ""
    let artUrl = (args["artUrl"] as? String) ?? ""
    let artFilePath = (args["artFilePath"] as? String) ?? ""
    let isPlaying = (args["isPlaying"] as? Bool) ?? false
    let positionMs = (args["positionMs"] as? NSNumber)?.intValue ?? 0
    let durationMs = (args["durationMs"] as? NSNumber)?.intValue ?? 0

    defaults.set(title, forKey: "title")
    defaults.set(artist, forKey: "artist")
    defaults.set(album, forKey: "album")
    defaults.set(isPlaying, forKey: "isPlaying")
    defaults.set(positionMs, forKey: "positionMs")
    defaults.set(durationMs, forKey: "durationMs")

    reloadTimelines()

    let nextSource = artFilePath.isEmpty ? artUrl : "file:\(artFilePath)"
    guard nextSource != lastArtSource else { return }
    lastArtSource = nextSource

    guard let container = FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: appGroup
    ) else {
      return
    }
    let dest = container.appendingPathComponent(artFileName)

    if nextSource.isEmpty {
      try? FileManager.default.removeItem(at: dest)
      reloadTimelines()
      return
    }

    if !artFilePath.isEmpty {
      let src = URL(fileURLWithPath: artFilePath)
      if let data = try? Data(contentsOf: src), data.count > 128 {
        try? data.write(to: dest, options: .atomic)
        reloadTimelines()
        return
      }
    }

    guard let url = URL(string: artUrl), url.scheme == "https" || url.scheme == "http" else {
      return
    }
    URLSession.shared.dataTask(with: url) { data, _, _ in
      guard let data = data, data.count > 128 else { return }
      try? data.write(to: dest, options: .atomic)
      reloadTimelines()
    }.resume()
  }

  private static func reloadTimelines() {
    #if canImport(WidgetKit)
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
    }
    #endif
  }
}
