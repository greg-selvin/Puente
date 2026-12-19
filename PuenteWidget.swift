import SwiftUI
import WidgetKit

struct Entry: TimelineEntry { let date = Date() }
struct Schedule: TimelineProvider {
  func placeholder(in context: Context) -> Entry { Entry() }
  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(Entry())
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    completion(Timeline(entries: [Entry()], policy: .never))
  }
}
@main struct PuenteBundle: WidgetBundle { var body: some Widget { PuenteWidget() } }
struct PuenteWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "PuenteShortcuts", provider: Schedule()) { _ in
      ShortcutView()
    }.configurationDisplayName("Puente").description(
      "Translate English and Spanish or revisit your history."
    )
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}
struct ShortcutView: View {
  @Environment(\.widgetFamily) private var family
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Image(systemName: "translate").font(.title2)
        Spacer()
        Text("PUENTE").font(.caption.bold()).tracking(1)
      }
      Text("EN ↔ ES").font(.title.bold())
      Spacer(minLength: 0)
      if family == .systemSmall {
        Label("Translate", systemImage: "square.and.pencil")
          .font(.callout.bold()).padding(7)
          .background(.white.opacity(0.18), in: Capsule())
      } else {
        HStack {
          Link(destination: URL(string: "puentegreg://write")!) {
            Label("Translate", systemImage: "square.and.pencil").font(.callout.bold())
              .padding(8).background(.white.opacity(0.18), in: Capsule())
          }
          Spacer()
          Link(destination: URL(string: "puentegreg://history")!) {
            Image(systemName: "clock.arrow.circlepath").font(.title3).padding(4)
          }.accessibilityLabel("History")
        }
      }
    }.foregroundStyle(.white).minimumScaleFactor(0.7)
      .containerBackground(for: .widget) {
        LinearGradient(
          colors: [
            Color(red: 0.03, green: 0.2, blue: 0.28), Color(red: 0, green: 0.46, blue: 0.42),
          ], startPoint: .topLeading, endPoint: .bottomTrailing)
      }.widgetURL(URL(string: "puentegreg://write"))
  }
}
