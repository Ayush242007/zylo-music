import Flutter
import UIKit
#if canImport(WidgetKit)
import WidgetKit
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  static let artFileName = "zylo_widget_art.jpg"
  static let stateFileName = "zylo_widget_state.json"
  static var widgetChannel: FlutterMethodChannel?
  static var pendingWidgetAction: String?
  private static var lastArtSource: String = ""
  private static var registeredMessengers = Set<ObjectIdentifier>()

  /// Resolves all candidate App Group IDs dynamically so syncing works across
  /// Xcode, AltStore, SideStore, TrollStore, and renamed/prefixed bundle IDs.
  static var appGroupCandidates: [String] {
    var list: [String] = []
    if let raw = Bundle.main.bundleIdentifier, !raw.isEmpty {
      let base = raw.hasSuffix(".ZyloWidget")
        ? String(raw.dropLast(".ZyloWidget".count))
        : raw
      list.append("group.\(base)")
    }
    if let plistGroup = Bundle.main.object(forInfoDictionaryKey: "ZyloAppGroup") as? String,
       !plistGroup.isEmpty {
      list.append(plistGroup)
    }
    list.append("group.com.pulse.music.pulse")
    list.append("group.com.zylo.music")

    var seen = Set<String>()
    return list.filter { seen.insert($0).inserted }
  }

  static func registerWidgetChannel(with messenger: FlutterBinaryMessenger) {
    let key = ObjectIdentifier(messenger as AnyObject)
    if registeredMessengers.contains(key) { return }
    registeredMessengers.insert(key)

    let channel = FlutterMethodChannel(
      name: "com.zylo.music/widget",
      binaryMessenger: messenger
    )
    widgetChannel = channel
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "updateWidget":
        if let args = call.arguments as? [String: Any] {
          saveWidgetPayload(args)
        }
        result(true)
      case "getPendingAction":
        let pending = pendingWidgetAction
        pendingWidgetAction = nil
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
    AppDelegate.registerWidgetChannel(with: engineBridge.applicationRegistrar.messenger())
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
    let title = (args["title"] as? String) ?? ""
    let artist = (args["artist"] as? String) ?? ""
    let album = (args["album"] as? String) ?? ""
    let artUrl = (args["artUrl"] as? String) ?? ""
    let artFilePath = (args["artFilePath"] as? String) ?? ""
    let isPlaying = (args["isPlaying"] as? Bool) ?? false
    let positionMs = (args["positionMs"] as? NSNumber)?.intValue ?? 0
    let durationMs = (args["durationMs"] as? NSNumber)?.intValue ?? 0
    let updatedAtMs = (args["updatedAtMs"] as? NSNumber)?.int64Value
      ?? Int64(Date().timeIntervalSince1970 * 1000)

    let stateDict: [String: Any] = [
      "title": title,
      "artist": artist,
      "album": album,
      "artUrl": artUrl,
      "isPlaying": isPlaying,
      "positionMs": positionMs,
      "durationMs": durationMs,
      "updatedAtMs": updatedAtMs,
    ]
    let jsonData = try? JSONSerialization.data(withJSONObject: stateDict, options: [])

    // Write to ALL valid App Group suites + JSON state file for rock-solid IPC.
    var validContainers: [URL] = []
    for group in appGroupCandidates {
      if let defaults = UserDefaults(suiteName: group) {
        defaults.set(title, forKey: "title")
        defaults.set(artist, forKey: "artist")
        defaults.set(album, forKey: "album")
        defaults.set(artUrl, forKey: "artUrl")
        defaults.set(isPlaying, forKey: "isPlaying")
        defaults.set(positionMs, forKey: "positionMs")
        defaults.set(durationMs, forKey: "durationMs")
        defaults.set(Double(updatedAtMs), forKey: "updatedAtMs")
        defaults.synchronize()
      }
      if let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: group
      ) {
        validContainers.append(container)
        if let jsonData = jsonData {
          let stateFile = container.appendingPathComponent(stateFileName)
          try? jsonData.write(to: stateFile, options: .atomic)
        }
      }
    }

    // Fallback backup inside standard defaults.
    let std = UserDefaults.standard
    std.set(title, forKey: "title")
    std.set(artist, forKey: "artist")
    std.set(album, forKey: "album")
    std.set(artUrl, forKey: "artUrl")
    std.set(isPlaying, forKey: "isPlaying")
    std.set(positionMs, forKey: "positionMs")
    std.set(durationMs, forKey: "durationMs")
    std.set(Double(updatedAtMs), forKey: "updatedAtMs")

    reloadTimelines()

    let nextSource = artFilePath.isEmpty ? artUrl : "file:\(artFilePath)"
    guard nextSource != lastArtSource else { return }
    lastArtSource = nextSource

    if validContainers.isEmpty { return }

    if nextSource.isEmpty {
      for c in validContainers {
        try? FileManager.default.removeItem(at: c.appendingPathComponent(artFileName))
      }
      reloadTimelines()
      return
    }

    if !artFilePath.isEmpty {
      let src = URL(fileURLWithPath: artFilePath)
      if let data = try? Data(contentsOf: src), data.count > 128 {
        for c in validContainers {
          try? data.write(to: c.appendingPathComponent(artFileName), options: .atomic)
        }
        reloadTimelines()
        return
      }
    }

    guard let url = URL(string: artUrl), url.scheme == "https" || url.scheme == "http" else {
      return
    }
    URLSession.shared.dataTask(with: url) { data, _, _ in
      guard let data = data, data.count > 128 else { return }
      for c in validContainers {
        try? data.write(to: c.appendingPathComponent(artFileName), options: .atomic)
      }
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
