import SwiftUI
import WidgetKit

/// The App Group both the app and this widget read. A free Apple ID signed
/// with AltStore or SideStore gets its own group id, listed in Info.plist as
/// ALTAppGroups; otherwise it is the one in our entitlements.
enum PulseGroup {
  static let fallback = "group.com.pulse.pulse"
  static let snapshotKey = "pulse.widget.snapshot"

  static var id: String {
    if let groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
      let first = groups.first(where: { $0.hasPrefix("group.") })
    {
      return first
    }
    return fallback
  }

  static var defaults: UserDefaults? { UserDefaults(suiteName: id) }
}

/// What the app last handed over (`lib/data/widget_snapshot.dart`, v1).
struct PulseSnapshot: Codable {
  var hidden: Bool
  var headline: String
  var amount: String
  var caption: String
  var dueLine: String
  var picks: [String]
  var updated: String

  static let empty = PulseSnapshot(
    hidden: true, headline: "Safe to spend today", amount: "",
    caption: "Open Pulse to load today's number", dueLine: "", picks: [], updated: "")

  static func load() -> PulseSnapshot {
    guard let json = PulseGroup.defaults?.string(forKey: PulseGroup.snapshotKey),
      let data = json.data(using: .utf8),
      let snap = try? JSONDecoder().decode(PulseSnapshot.self, from: data)
    else { return .empty }
    return snap
  }
}

struct PulseEntry: TimelineEntry {
  let date: Date
  let snapshot: PulseSnapshot
}

struct PulseProvider: TimelineProvider {
  func placeholder(in context: Context) -> PulseEntry {
    PulseEntry(
      date: Date(),
      snapshot: PulseSnapshot(
        hidden: false, headline: "Safe to spend today", amount: "AED 412",
        caption: "18 days to payday", dueLine: "Next card bill: AED 2,350 on 5 Jan",
        picks: ["Groceries: 5% card"], updated: "Updated 09:00"))
  }

  func getSnapshot(in context: Context, completion: @escaping (PulseEntry) -> Void) {
    completion(context.isPreview ? placeholder(in: context) : PulseEntry(date: Date(), snapshot: .load()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<PulseEntry>) -> Void) {
    // The app reloads the widget whenever its numbers change; this is only a
    // safety net so a day-old number is read again.
    let next = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
    completion(Timeline(entries: [PulseEntry(date: Date(), snapshot: .load())], policy: .after(next)))
  }
}

struct PulseWidgetView: View {
  @Environment(\.widgetFamily) var family
  let entry: PulseEntry

  var body: some View {
    let s = entry.snapshot
    switch family {
    case .accessoryRectangular:
      VStack(alignment: .leading, spacing: 1) {
        Text(s.headline).font(.caption2).foregroundStyle(.secondary)
        Text(s.hidden ? "Open Pulse" : s.amount).font(.headline).widgetAccentable()
        if !s.caption.isEmpty { Text(s.caption).font(.caption2).lineLimit(1) }
      }
    case .accessoryInline:
      Text(s.hidden ? "Pulse" : "\(s.amount) safe today")
    default:
      VStack(alignment: .leading, spacing: 4) {
        Text(s.headline).font(.caption).foregroundStyle(.secondary)
        Text(s.hidden ? "Open Pulse" : s.amount)
          .font(.system(size: family == .systemSmall ? 26 : 30, weight: .bold, design: .rounded))
          .minimumScaleFactor(0.6).lineLimit(1)
        Text(s.caption).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        if family != .systemSmall {
          if !s.dueLine.isEmpty { Text(s.dueLine).font(.caption).lineLimit(1) }
          ForEach(Array(s.picks.prefix(2)), id: \.self) { p in
            Text(p).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
          }
        }
        Spacer(minLength: 0)
        if !s.updated.isEmpty { Text(s.updated).font(.caption2).foregroundStyle(.tertiary) }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }
}

struct PulseWidget: Widget {
  let kind = "PulseWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: PulseProvider()) { entry in
      if #available(iOS 17.0, *) {
        PulseWidgetView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
      } else {
        PulseWidgetView(entry: entry).padding()
      }
    }
    .configurationDisplayName("Pulse")
    .description("Safe to spend today, your next card bill and the best card to use.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
  }
}

@main
struct PulseWidgetBundle: WidgetBundle {
  var body: some Widget { PulseWidget() }
}
