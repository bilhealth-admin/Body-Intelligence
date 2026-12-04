import SwiftUI
import WidgetKit

// A static launcher has no health snapshot, account, persistence or network.
private struct BILWatchDiaryEntry: TimelineEntry {
  let date: Date
}

private struct BILWatchDiaryProvider: TimelineProvider {
  func placeholder(in context: Context) -> BILWatchDiaryEntry { BILWatchDiaryEntry(date: Date()) }

  func getSnapshot(in context: Context, completion: @escaping (BILWatchDiaryEntry) -> Void) {
    completion(BILWatchDiaryEntry(date: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<BILWatchDiaryEntry>) -> Void) {
    completion(Timeline(entries: [BILWatchDiaryEntry(date: Date())], policy: .never))
  }
}

private struct BILWatchDiaryWidgetView: View {
  @Environment(\.widgetFamily) private var family

  var body: some View {
    Group {
      if #available(watchOS 10.0, *) {
        content.containerBackground(.clear, for: .widget)
      } else {
        content
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("watch.complication.name"))
    .widgetURL(BILWatchDiaryLaunch.water.url)
  }

  @ViewBuilder
  private var content: some View {
    switch family {
    case .accessoryCircular:
      ZStack {
        AccessoryWidgetBackground()
        VStack(spacing: 1) {
          Text("BIL").font(.caption2.weight(.bold))
          Image(systemName: "book.closed").widgetAccentable()
        }
      }
    case .accessoryInline:
      Label { Text("BIL") } icon: { Image(systemName: "book.closed") }
    default:
      VStack(alignment: .leading, spacing: 2) {
        Label { Text("BIL").font(.headline) } icon: { Image(systemName: "book.closed") }
        Text("watch.complication.open_diary").font(.caption)
        Text("watch.complication.water").font(.caption2)
      }
    }
  }
}

@main
struct BILWatchDiaryWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "bil.watch.diary.shortcut", provider: BILWatchDiaryProvider()) { _ in
      BILWatchDiaryWidgetView()
    }
    .configurationDisplayName(Text("watch.complication.name"))
    .description(Text("watch.complication.open_diary"))
    .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
  }
}
