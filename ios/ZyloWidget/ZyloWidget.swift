import Foundation
import SwiftUI
import UIKit
import WidgetKit

private let zyloAppGroup = "group.com.pulse.music.pulse"
private let zyloArtFile = "zylo_widget_art.jpg"

struct ZyloWidgetData {
  let title: String
  let artist: String
  let album: String
  let isPlaying: Bool
  let positionMs: Int64
  let durationMs: Int64
  let artwork: UIImage?

  static let placeholder = ZyloWidgetData(
    title: "Zylo Music",
    artist: "Tap to listen",
    album: "Personal Player",
    isPlaying: false,
    positionMs: 0,
    durationMs: 0,
    artwork: nil
  )

  static func load() -> ZyloWidgetData {
    let defaults = UserDefaults(suiteName: zyloAppGroup) ?? UserDefaults.standard
    let rawTitle = defaults.string(forKey: "title")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let rawArtist = defaults.string(forKey: "artist")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let rawAlbum = defaults.string(forKey: "album")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let isPlaying = defaults.bool(forKey: "isPlaying")
    let positionMs = Int64(defaults.integer(forKey: "positionMs"))
    let durationMs = Int64(defaults.integer(forKey: "durationMs"))

    var image: UIImage? = nil
    if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: zyloAppGroup) {
      let artURL = groupURL.appendingPathComponent(zyloArtFile)
      if let data = try? Data(contentsOf: artURL) {
        image = UIImage(data: data)
      }
    }

    return ZyloWidgetData(
      title: rawTitle.isEmpty ? "Zylo Music" : rawTitle,
      artist: rawArtist.isEmpty ? "Tap to listen" : rawArtist,
      album: rawAlbum.isEmpty ? "Personal Player" : rawAlbum,
      isPlaying: isPlaying,
      positionMs: max(0, positionMs),
      durationMs: max(0, durationMs),
      artwork: image
    )
  }

  var progress: Double {
    guard durationMs > 0 else { return 0 }
    return min(1.0, max(0.0, Double(positionMs) / Double(durationMs)))
  }
}

struct ZyloWidgetEntry: TimelineEntry {
  let date: Date
  let data: ZyloWidgetData
}

struct ZyloWidgetProvider: TimelineProvider {
  func placeholder(in context: Context) -> ZyloWidgetEntry {
    ZyloWidgetEntry(date: Date(), data: .placeholder)
  }

  func getSnapshot(in context: Context, completion: @escaping (ZyloWidgetEntry) -> Void) {
    completion(ZyloWidgetEntry(date: Date(), data: .load()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<ZyloWidgetEntry>) -> Void) {
    let entry = ZyloWidgetEntry(date: Date(), data: .load())
    let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
    completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
  }
}

private let zyloCrimson = Color(red: 250.0 / 255.0, green: 45.0 / 255.0, blue: 72.0 / 255.0)

struct ZyloArtworkView: View {
  let image: UIImage?
  let cornerRadius: CGFloat

  var body: some View {
    if let img = image {
      Image(uiImage: img)
        .resizable()
        .aspectRatio(contentMode: .fill)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    } else {
      ZStack {
        LinearGradient(
          colors: [zyloCrimson, Color(red: 184.0 / 255.0, green: 29.0 / 255.0, blue: 58.0 / 255.0)],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
        Image(systemName: "music.note")
          .font(.system(size: cornerRadius * 1.45, weight: .semibold))
          .foregroundColor(.white)
      }
      .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
  }
}

struct ZyloSmallWidgetView: View {
  let data: ZyloWidgetData

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top) {
        ZyloArtworkView(image: data.artwork, cornerRadius: 12)
          .frame(width: 68, height: 68)
          .shadow(color: .black.opacity(0.45), radius: 8, x: 0, y: 4)
        Spacer()
        Circle()
          .fill(data.isPlaying ? zyloCrimson : Color.white.opacity(0.32))
          .frame(width: 8, height: 8)
          .padding(.top, 4)
      }

      Spacer(minLength: 0)

      VStack(alignment: .leading, spacing: 2) {
        Text(data.title)
          .font(.system(size: 14, weight: .bold))
          .foregroundColor(.white)
          .lineLimit(1)
        Text(data.artist)
          .font(.system(size: 11.5, weight: .medium))
          .foregroundColor(.white.opacity(0.72))
          .lineLimit(1)
      }
    }
    .padding(14)
    .widgetURL(URL(string: "zylo://widget?action=open"))
  }
}

struct ZyloMediumWidgetView: View {
  let data: ZyloWidgetData

  var body: some View {
    HStack(spacing: 14) {
      Link(destination: URL(string: "zylo://widget?action=open")!) {
        ZyloArtworkView(image: data.artwork, cornerRadius: 16)
          .frame(width: 112, height: 112)
          .shadow(color: .black.opacity(0.5), radius: 10, x: 0, y: 5)
      }

      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 5) {
          Circle()
            .fill(data.isPlaying ? zyloCrimson : Color.white.opacity(0.35))
            .frame(width: 6, height: 6)
          Text(data.isPlaying ? "ZYLO • PLAYING" : "ZYLO • PAUSED")
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.8)
            .foregroundColor(zyloCrimson.opacity(0.95))
        }

        Link(destination: URL(string: "zylo://widget?action=open")!) {
          VStack(alignment: .leading, spacing: 1.5) {
            Text(data.title)
              .font(.system(size: 16, weight: .bold))
              .foregroundColor(.white)
              .lineLimit(1)
            Text(data.artist)
              .font(.system(size: 12.5, weight: .medium))
              .foregroundColor(.white.opacity(0.76))
              .lineLimit(1)
          }
        }

        // Thin crimson progress bar
        GeometryReader { geo in
          ZStack(alignment: .leading) {
            Capsule()
              .fill(Color.white.opacity(0.18))
              .frame(height: 3.5)
            Capsule()
              .fill(zyloCrimson)
              .frame(width: max(0, geo.size.width * CGFloat(data.progress)), height: 3.5)
          }
        }
        .frame(height: 4)
        .padding(.vertical, 2)

        HStack(spacing: 14) {
          Link(destination: URL(string: "zylo://widget?action=previous")!) {
            Image(systemName: "backward.fill")
              .font(.system(size: 13, weight: .semibold))
              .foregroundColor(.white)
              .frame(width: 32, height: 32)
              .background(Color.white.opacity(0.14))
              .clipShape(Circle())
          }

          Link(destination: URL(string: "zylo://widget?action=play_pause")!) {
            Image(systemName: data.isPlaying ? "pause.fill" : "play.fill")
              .font(.system(size: 15, weight: .bold))
              .foregroundColor(.white)
              .frame(width: 38, height: 38)
              .background(zyloCrimson)
              .clipShape(Circle())
          }

          Link(destination: URL(string: "zylo://widget?action=next")!) {
            Image(systemName: "forward.fill")
              .font(.system(size: 13, weight: .semibold))
              .foregroundColor(.white)
              .frame(width: 32, height: 32)
              .background(Color.white.opacity(0.14))
              .clipShape(Circle())
          }
          Spacer()
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(14)
  }
}

@available(iOS 16.0, *)
struct ZyloLockRectView: View {
  let data: ZyloWidgetData

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: data.isPlaying ? "waveform" : "music.note")
        .font(.system(size: 18, weight: .semibold))
      VStack(alignment: .leading, spacing: 1) {
        Text(data.title)
          .font(.system(size: 13, weight: .bold))
          .lineLimit(1)
        Text(data.artist)
          .font(.system(size: 11))
          .opacity(0.75)
          .lineLimit(1)
      }
      Spacer(minLength: 0)
    }
    .widgetURL(URL(string: "zylo://widget?action=open"))
  }
}

@available(iOS 16.0, *)
struct ZyloLockCircleView: View {
  let data: ZyloWidgetData

  var body: some View {
    ZStack {
      AccessoryWidgetBackground()
      Image(systemName: data.isPlaying ? "waveform" : "music.note")
        .font(.system(size: 20, weight: .semibold))
    }
    .widgetURL(URL(string: "zylo://widget?action=open"))
  }
}

private var zyloWidgetGradient: some View {
  LinearGradient(
    colors: [
      Color(red: 41.0 / 255.0, green: 17.0 / 255.0, blue: 24.0 / 255.0),
      Color(red: 16.0 / 255.0, green: 15.0 / 255.0, blue: 21.0 / 255.0),
    ],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
  )
}

extension View {
  @ViewBuilder
  func zyloWidgetBackground() -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      self.containerBackground(for: .widget) {
        zyloWidgetGradient
      }
    } else {
      self.background(zyloWidgetGradient)
    }
  }
}

struct ZyloWidgetEntryView: View {
  @Environment(\.widgetFamily) private var family
  let entry: ZyloWidgetProvider.Entry

  var body: some View {
    switch family {
    case .systemSmall:
      ZyloSmallWidgetView(data: entry.data)
        .zyloWidgetBackground()
    case .systemMedium:
      ZyloMediumWidgetView(data: entry.data)
        .zyloWidgetBackground()
    default:
      if #available(iOS 16.0, *) {
        if family == .accessoryRectangular {
          ZyloLockRectView(data: entry.data)
            .zyloWidgetBackground()
        } else if family == .accessoryCircular {
          ZyloLockCircleView(data: entry.data)
            .zyloWidgetBackground()
        } else {
          ZyloMediumWidgetView(data: entry.data)
            .zyloWidgetBackground()
        }
      } else {
        ZyloMediumWidgetView(data: entry.data)
          .zyloWidgetBackground()
      }
    }
  }
}

private func zyloSupportedFamilies() -> [WidgetFamily] {
  if #available(iOS 16.0, *) {
    return [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular]
  }
  return [.systemSmall, .systemMedium]
}

extension WidgetConfiguration {
  func zyloContentMarginsDisabled() -> some WidgetConfiguration {
    if #available(iOSApplicationExtension 17.0, *) {
      return self.contentMarginsDisabled()
    } else {
      return self
    }
  }
}

struct ZyloNowPlayingWidget: Widget {
  let kind: String = "ZyloNowPlayingWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: ZyloWidgetProvider()) { entry in
      ZyloWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("Zylo Now Playing")
    .description("Apple Music–style frosted widget with live cover art and quick playback controls.")
    .supportedFamilies(zyloSupportedFamilies())
    .zyloContentMarginsDisabled()
  }
}

@main
struct ZyloWidgetBundle: WidgetBundle {
  var body: some Widget {
    ZyloNowPlayingWidget()
  }
}
