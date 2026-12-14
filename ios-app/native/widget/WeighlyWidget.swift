// © 2026 Euntae Studio. All rights reserved.
import SwiftUI
import WidgetKit

struct Snapshot: Codable {
    var date: String        // yyyy-MM-dd of the latest entry
    var weight: String      // already formatted, or masked by the app
    var unit: String
    var remain: String?     // nil when there is no goal
    var points: [Double]    // empty when numbers are hidden
    var lang: String
}

struct Entry: TimelineEntry { let date: Date; let data: Snapshot? }

struct Provider: TimelineProvider {
    func load() -> Snapshot? {
        guard let s = UserDefaults(suiteName: "group.com.euntaestudio.weighly")?.string(forKey: "widget") else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: Data(s.utf8))
    }
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), data: nil) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: Date(), data: load())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // Refresh after midnight so "today" does not stay on yesterday's entry.
        let next = Calendar.current.startOfDay(for: Date().addingTimeInterval(86400))
        completion(Timeline(entries: [Entry(date: Date(), data: load())], policy: .after(next)))
    }
}

struct Spark: Shape {
    let values: [Double]
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard values.count > 1, let lo = values.min(), let hi = values.max() else { return p }
        for (i, v) in values.enumerated() {
            let x = r.minX + r.width * CGFloat(i) / CGFloat(values.count - 1)
            let y = hi == lo ? r.midY : r.maxY - r.height * CGFloat((v - lo) / (hi - lo))
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        return p
    }
}

func dayKey(_ date: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    return f.string(from: date)
}

struct WidgetView: View {
    let entry: Entry
    var body: some View {
        let d = entry.data
        let isToday = d?.date == dayKey(entry.date)
        let en = d?.lang == "en"
        VStack(alignment: .leading, spacing: 4) {
            Text(isToday ? (en ? "Today" : "오늘") : (en ? "Latest" : "최근 기록")).font(.caption).foregroundStyle(.secondary)
            if let d = d {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(d.weight).font(.system(size: 30, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1)
                    Text(d.unit).font(.subheadline)
                }
                if let r = d.remain { Text(en ? "\(r) to go" : "목표까지 \(r)").font(.caption).lineLimit(1) }
                Spark(values: d.points).stroke(Color(red: 0.18, green: 0.37, blue: 0.31), lineWidth: 2).frame(maxHeight: .infinity)
            } else {
                Spacer()
                Text("Everyweigh").font(.headline)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(URL(string: "weighly://record"))
    }
}

@main
struct WeighlyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeighlyWidget", provider: Provider()) { entry in
            if #available(iOS 17.0, *) { WidgetView(entry: entry).containerBackground(.background, for: .widget) }
            else { WidgetView(entry: entry).padding() }
        }
        .configurationDisplayName("Everyweigh")
        .description("Latest weight at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
