import Foundation
import SwiftUI
import UIKit
import WidgetKit

private let zyloArtFile = "zylo_widget_art.jpg"
private let zyloStateFile = "zylo_widget_state.json"
private let zyloCrimson = Color(red: 250.0 / 255.0, green: 45.0 / 255.0, blue: 72.0 / 255.0)
private let zyloDeepCrimson = Color(red: 46.0 / 255.0, green: 13.0 / 255.0, blue: 24.0 / 255.0)

private func zyloAppGroupCandidates() -> [String] {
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

/// Samples a tiny thumbnail to extract a rich, darkened dominant tint matching
/// Zylo's full-bleed Apple Music landscape Now Playing background.
private func zyloExtractDominantColor(from image: UIImage?) -> Color {
  guard let cgImage = image?.cgImage else { return zyloDeepCrimson }
  let w = 12
  let h = 12
  var raw = [UInt8](repeating: 0, count: w * h * 4)
  guard let ctx = CGContext(
    data: &raw,
    width: w,
    height: h,
    bitsPerComponent: 8,
    bytesPerRow: w * 4,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
  ) else {
    return zyloDeepCrimson
  }
  ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

  var rSum: Double = 0
  var gSum: Double = 0
  var bSum: Double = 0
  var weightSum: Double = 0

  for i in 0..<(w * h) {
    let r = Double(raw[i * 4]) / 255.0
    let g = Double(raw[i * 4 + 1]) / 255.0
    let b = Double(raw[i * 4 + 2]) / 255.0
    let maxC = max(r, g, b)
    let minC = min(r, g, b)
    let sat = maxC > 0 ? (maxC - minC) / maxC : 0
    // Favor saturated, non-extreme pixels for lush album tinting.
    let weight = 0.25 + sat * 1.6
    rSum += r * weight
    gSum += g * weight
    bSum += b * weight
    weightSum += weight
  }

  guard weightSum > 0 else { return zyloDeepCrimson }
  let avgR = rSum / weightSum
  let avgG = gSum / weightSum
  let avgB = bSum / weightSum

  // Deepen color slightly so white text always reads with effortless contrast.
  let darken = 0.42
  return Color(
    red: max(0.06, avgR * darken),
    green: max(0.05, avgG * darken),
    blue: max(0.08, avgB * darken)
  )
}

struct ZyloWidgetData {
  let title: String
  let artist: String
  let album: String
  let artUrl: String
  let isPlaying: Bool
  let positionMs: Int64
  let durationMs: Int64
  let updatedAtMs: Int64
  let artwork: UIImage?
  let dominantColor: Color

  var hasTrack: Bool {
    !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title != "Zylo Music"
  }

  var progress: Double {
    guard durationMs > 0 else { return 0 }
    return min(1.0, max(0.0, Double(positionMs) / Double(durationMs)))
  }

  var timerRange: ClosedRange<Date>? {
    guard isPlaying, durationMs > 1000 else { return nil }
    let elapsedSec = Double(max(0, positionMs)) / 1000.0
    let totalSec = Double(durationMs) / 1000.0
    let baseDate = updatedAtMs > 0
      ? Date(timeIntervalSince1970: Double(updatedAtMs) / 1000.0)
      : Date()
    let start = baseDate.addingTimeInterval(-elapsedSec)
    let end = start.addingTimeInterval(totalSec)
    guard end > start else { return nil }
    return start...end
  }

  static let placeholder = ZyloWidgetData(
    title: "Zylo Music",
    artist: "Tap to listen",
    album: "Personal Player",
    artUrl: "",
    isPlaying: false,
    positionMs: 0,
    durationMs: 0,
    updatedAtMs: 0,
    artwork: nil,
    dominantColor: zyloDeepCrimson
  )

  static func loadFromSharedStorage() -> ZyloWidgetData {
    let groups = zyloAppGroupCandidates()
    var bestTitle = ""
    var bestArtist = ""
    var bestAlbum = ""
    var bestArtUrl = ""
    var bestPlaying = false
    var bestPos: Int64 = 0
    var bestDur: Int64 = 0
    var bestUpdated: Int64 = 0
    var bestArt: UIImage? = nil

    // 1. Prefer atomic JSON state file across all candidate App Groups.
    for group in groups {
      guard let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: group
      ) else { continue }

      let artURL = container.appendingPathComponent(zyloArtFile)
      if bestArt == nil, let data = try? Data(contentsOf: artURL), data.count > 128 {
        bestArt = UIImage(data: data)
      }

      let stateURL = container.appendingPathComponent(zyloStateFile)
      if let data = try? Data(contentsOf: stateURL),
         let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        let t = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !t.isEmpty && bestTitle.isEmpty {
          bestTitle = t
          bestArtist = (obj["artist"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          bestAlbum = (obj["album"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          bestArtUrl = (obj["artUrl"] as? String) ?? ""
          bestPlaying = (obj["isPlaying"] as? Bool) ?? false
          bestPos = (obj["positionMs"] as? NSNumber)?.int64Value ?? 0
          bestDur = (obj["durationMs"] as? NSNumber)?.int64Value ?? 0
          bestUpdated = (obj["updatedAtMs"] as? NSNumber)?.int64Value ?? 0
        }
      }
    }

    // 2. Fallback to UserDefaults suites if JSON file was empty.
    if bestTitle.isEmpty {
      for group in groups {
        guard let defaults = UserDefaults(suiteName: group) else { continue }
        let t = defaults.string(forKey: "title")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !t.isEmpty {
          bestTitle = t
          bestArtist = defaults.string(forKey: "artist")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          bestAlbum = defaults.string(forKey: "album")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          bestArtUrl = defaults.string(forKey: "artUrl") ?? ""
          bestPlaying = defaults.bool(forKey: "isPlaying")
          bestPos = Int64(defaults.integer(forKey: "positionMs"))
          bestDur = Int64(defaults.integer(forKey: "durationMs"))
          bestUpdated = Int64(defaults.double(forKey: "updatedAtMs"))
          break
        }
      }
    }

    // 3. Final fallback to standard defaults.
    if bestTitle.isEmpty {
      let std = UserDefaults.standard
      let t = std.string(forKey: "title")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      if !t.isEmpty {
        bestTitle = t
        bestArtist = std.string(forKey: "artist")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        bestAlbum = std.string(forKey: "album")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        bestArtUrl = std.string(forKey: "artUrl") ?? ""
        bestPlaying = std.bool(forKey: "isPlaying")
        bestPos = Int64(std.integer(forKey: "positionMs"))
        bestDur = Int64(std.integer(forKey: "durationMs"))
        bestUpdated = Int64(std.double(forKey: "updatedAtMs"))
      }
    }

    let finalTitle = bestTitle.isEmpty ? "Zylo Music" : bestTitle
    let finalArtist = bestArtist.isEmpty ? "Tap to listen" : bestArtist
    let finalAlbum = bestAlbum.isEmpty ? "Personal Player" : bestAlbum
    let dominant = zyloExtractDominantColor(from: bestArt)

    return ZyloWidgetData(
      title: finalTitle,
      artist: finalArtist,
      album: finalAlbum,
      artUrl: bestArtUrl,
      isPlaying: bestPlaying,
      positionMs: max(0, bestPos),
      durationMs: max(0, bestDur),
      updatedAtMs: max(0, bestUpdated),
      artwork: bestArt,
      dominantColor: dominant
    )
  }

  func withArtwork(_ image: UIImage) -> ZyloWidgetData {
    ZyloWidgetData(
      title: title,
      artist: artist,
      album: album,
      artUrl: artUrl,
      isPlaying: isPlaying,
      positionMs: positionMs,
      durationMs: durationMs,
      updatedAtMs: updatedAtMs,
      artwork: image,
      dominantColor: zyloExtractDominantColor(from: image)
    )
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
    completion(ZyloWidgetEntry(date: Date(), data: .loadFromSharedStorage()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<ZyloWidgetEntry>) -> Void) {
    let base = ZyloWidgetData.loadFromSharedStorage()
    let nextRefresh = Calendar.current.date(byAdding: .minute, value: 10, to: Date()) ?? Date().addingTimeInterval(600)

    // If cached artwork file isn't ready yet but artUrl exists, fetch once inside getTimeline.
    if base.artwork == nil, let url = URL(string: base.artUrl),
       (url.scheme == "https" || url.scheme == "http") {
      URLSession.shared.dataTask(with: url) { data, _, _ in
        if let data = data, data.count > 128, let img = UIImage(data: data) {
          for group in zyloAppGroupCandidates() {
            if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
              try? data.write(to: container.appendingPathComponent(zyloArtFile), options: .atomic)
            }
          }
          completion(Timeline(entries: [ZyloWidgetEntry(date: Date(), data: base.withArtwork(img))], policy: .after(nextRefresh)))
        } else {
          completion(Timeline(entries: [ZyloWidgetEntry(date: Date(), data: base)], policy: .after(nextRefresh)))
        }
      }.resume()
      return
    }

    completion(Timeline(entries: [ZyloWidgetEntry(date: Date(), data: base)], policy: .after(nextRefresh)))
  }
}

struct ZyloFullBleedArt: View {
  let image: UIImage?

  var body: some View {
    if let img = image {
      Image(uiImage: img)
        .resizable()
        .aspectRatio(contentMode: .fill)
    } else {
      ZStack {
        LinearGradient(
          colors: [
            Color(red: 250.0 / 255.0, green: 45.0 / 255.0, blue: 72.0 / 255.0),
            Color(red: 120.0 / 255.0, green: 18.0 / 255.0, blue: 44.0 / 255.0),
            Color(red: 28.0 / 255.0, green: 11.0 / 255.0, blue: 22.0 / 255.0),
          ],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
        Image(systemName: "music.note")
          .font(.system(size: 46, weight: .semibold))
          .foregroundColor(.white.opacity(0.92))
      }
    }
  }
}

/// Full-bleed edge-to-edge feathered artwork poster matching Zylo's Landscape Now Playing screen!
struct ZyloMediumLandscapeWidget: View {
  let data: ZyloWidgetData

  var body: some View {
    GeometryReader { geo in
      let artW = geo.size.width * 0.64

      ZStack(alignment: .leading) {
        // 1. Continuous seamless dominant ambient wash covering 100% of the widget (ZERO seams!).
        LinearGradient(
          gradient: Gradient(stops: [
            .init(color: data.dominantColor, location: 0.0),
            .init(color: data.dominantColor.opacity(0.95), location: 0.42),
            .init(color: Color(red: 12.0 / 255.0, green: 11.0 / 255.0, blue: 16.0 / 255.0), location: 1.0),
          ]),
          startPoint: .leading,
          endPoint: .trailing
        )

        // 2. Full-bleed left artwork edge-to-edge, alpha-masked cleanly into background (ZERO hard line!).
        ZyloFullBleedArt(image: data.artwork)
          .frame(width: artW, height: geo.size.height)
          .clipped()
          .mask(
            LinearGradient(
              gradient: Gradient(stops: [
                .init(color: .white, location: 0.0),
                .init(color: .white, location: 0.30),
                .init(color: .white.opacity(0.62), location: 0.56),
                .init(color: .white.opacity(0.16), location: 0.80),
                .init(color: .clear, location: 1.0),
              ]),
              startPoint: .leading,
              endPoint: .trailing
            )
          )

        // 3. Soft ambient vertical vignette for crisp text readability.
        LinearGradient(
          colors: [.black.opacity(0.06), .clear, .black.opacity(0.30)],
          startPoint: .top,
          endPoint: .bottom
        )

        // 4. Right panel — controls & metadata floating smoothly right of the feather!
        HStack(spacing: 0) {
          Spacer(minLength: geo.size.width * 0.43)

          VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
              Image(systemName: data.isPlaying ? "waveform" : "music.note")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundColor(data.isPlaying ? .white : .white.opacity(0.65))
              Text(data.isPlaying ? "NOW PLAYING" : "ZYLO")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.0)
                .foregroundColor(.white.opacity(0.76))
            }

            Link(destination: URL(string: "zylo://widget?action=open")!) {
              VStack(alignment: .leading, spacing: 1.5) {
                Text(data.title)
                  .font(.system(size: 16.5, weight: .bold))
                  .foregroundColor(.white)
                  .lineLimit(1)
                  .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 1)

                Text(data.artist)
                  .font(.system(size: 12.5, weight: .medium))
                  .foregroundColor(.white.opacity(0.78))
                  .lineLimit(1)
                  .shadow(color: .black.opacity(0.35), radius: 3, x: 0, y: 1)
              }
            }

            Spacer(minLength: 2)

            // Live ticking progress bar on iOS 16+ while playing!
            Group {
              if #available(iOS 16.0, *), let range = data.timerRange {
                ProgressView(timerInterval: range, countsDown: false) {
                  EmptyView()
                } currentValueLabel: {
                  EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(.white)
              } else {
                GeometryReader { barGeo in
                  ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.24)).frame(height: 3.5)
                    Capsule()
                      .fill(Color.white)
                      .frame(width: max(0, barGeo.size.width * CGFloat(data.progress)), height: 3.5)
                  }
                }
                .frame(height: 4)
              }
            }
            .padding(.bottom, 3)

            // Tactile Apple Music frosted glass transport controls (pure white center Play/Pause!)
            HStack(spacing: 12) {
              Link(destination: URL(string: "zylo://widget?action=previous")!) {
                Image(systemName: "backward.fill")
                  .font(.system(size: 12.5, weight: .semibold))
                  .foregroundColor(.white)
                  .frame(width: 30, height: 30)
                  .background(Color.white.opacity(0.18))
                  .clipShape(Circle())
              }

              Link(destination: URL(string: "zylo://widget?action=play_pause")!) {
                Image(systemName: data.isPlaying ? "pause.fill" : "play.fill")
                  .font(.system(size: 14.5, weight: .bold))
                  .foregroundColor(.black)
                  .frame(width: 38, height: 38)
                  .background(Color.white)
                  .clipShape(Circle())
                  .shadow(color: .black.opacity(0.32), radius: 6, x: 0, y: 2)
              }

              Link(destination: URL(string: "zylo://widget?action=next")!) {
                Image(systemName: "forward.fill")
                  .font(.system(size: 12.5, weight: .semibold))
                  .foregroundColor(.white)
                  .frame(width: 30, height: 30)
                  .background(Color.white.opacity(0.18))
                  .clipShape(Circle())
              }
              Spacer(minLength: 0)
            }
          }
          .padding(.vertical, 14)
          .padding(.trailing, 14)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .clipped()
    }
    .widgetURL(URL(string: "zylo://widget?action=open"))
  }
}

/// Full-bleed square poster card for Small Home Screen widget.
struct ZyloSmallPosterWidget: View {
  let data: ZyloWidgetData

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .bottomLeading) {
        ZyloFullBleedArt(image: data.artwork)
          .frame(width: geo.size.width, height: geo.size.height)
          .clipped()

        LinearGradient(
          gradient: Gradient(stops: [
            .init(color: .black.opacity(0.18), location: 0.0),
            .init(color: .clear, location: 0.35),
            .init(color: data.dominantColor.opacity(0.75), location: 0.72),
            .init(color: .black.opacity(0.88), location: 1.0),
          ]),
          startPoint: .top,
          endPoint: .bottom
        )

        VStack(alignment: .leading, spacing: 0) {
          HStack {
            Spacer()
            ZStack {
              Circle().fill(Color.black.opacity(0.36)).frame(width: 24, height: 24)
              Image(systemName: data.isPlaying ? "waveform" : "music.note")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(data.isPlaying ? zyloCrimson : .white)
            }
          }
          Spacer()
          Text(data.title)
            .font(.system(size: 14.5, weight: .bold))
            .foregroundColor(.white)
            .lineLimit(1)
            .shadow(color: .black.opacity(0.55), radius: 3, x: 0, y: 1)
          Text(data.artist)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundColor(.white.opacity(0.82))
            .lineLimit(1)
        }
        .padding(13)
      }
    }
    .widgetURL(URL(string: "zylo://widget?action=open"))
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
          .opacity(0.78)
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

extension View {
  @ViewBuilder
  func zyloEdgeToEdgeBackground(_ color: Color) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      self.containerBackground(for: .widget) {
        color
      }
    } else {
      self.background(color)
    }
  }
}

struct ZyloWidgetEntryView: View {
  @Environment(\.widgetFamily) private var family
  let entry: ZyloWidgetProvider.Entry

  var body: some View {
    switch family {
    case .systemSmall:
      ZyloSmallPosterWidget(data: entry.data)
        .zyloEdgeToEdgeBackground(entry.data.dominantColor)
    case .systemMedium:
      ZyloMediumLandscapeWidget(data: entry.data)
        .zyloEdgeToEdgeBackground(entry.data.dominantColor)
    default:
      if #available(iOS 16.0, *) {
        if family == .accessoryRectangular {
          ZyloLockRectView(data: entry.data)
            .zyloEdgeToEdgeBackground(.clear)
        } else if family == .accessoryCircular {
          ZyloLockCircleView(data: entry.data)
            .zyloEdgeToEdgeBackground(.clear)
        } else {
          ZyloMediumLandscapeWidget(data: entry.data)
            .zyloEdgeToEdgeBackground(entry.data.dominantColor)
        }
      } else {
        ZyloMediumLandscapeWidget(data: entry.data)
          .zyloEdgeToEdgeBackground(entry.data.dominantColor)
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
    .description("Full-bleed feathered landscape widget matching Zylo's Apple Music player.")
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
