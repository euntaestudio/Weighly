// © 2026 Euntae Studio. All rights reserved.
// Home Screen widgets (iOS 17+): small = latest weight + log today, medium = 4-week trend.
// Layout follows the design team's final version (Weighly_status.md 4. 홈 화면 위젯, 2026.12.15).
import SwiftUI
import CoreText
import WidgetKit
import AppIntents

let appGroup = "group.com.euntaestudio.weighly"

struct Palette: Codable { var bg, fg, sub, faint, accent, onAccent, track: String }
struct Snapshot: Codable {
    var date: String?          // yyyy-MM-dd of the latest weight
    var dateLabel: String?     // that date in the app's date format, for older entries
    var weight: String?        // nil when the app is locked
    var unit: String?
    var lang: String?
    var remain: String?        // kg/lb left to the goal (nil without a goal)
    var progress: Double?      // 0...1 along the goal
    var points: [Double]?      // last 28 days, days without an entry carry the last weight
    var start: String?, end: String?
    var light: Palette?, dark: Palette?
    var plus: Bool?            // widgets are a Weighly Plus feature; nil (older app) counts as open
}

// IBM Plex Sans KR (OFL 1.1), small subsets bundled with the widget (UIAppFonts)
/// Distance from the text's start to the left edge of its first letter's ink (IBM Plex Sans KR).
func inkLeft(_ s: String, _ size: CGFloat) -> CGFloat {
    guard let ch = s.utf16.first else { return 0 }
    let f = CTFontCreateWithName("IBMPlexSansKR" as CFString, size, nil)
    var c = ch, gl: CGGlyph = 0
    guard CTFontGetGlyphsForCharacters(f, &c, &gl, 1) else { return 0 }
    var r = CGRect.zero; CTFontGetBoundingRectsForGlyphs(f, .horizontal, &gl, &r, 1)
    return max(0, r.minX)
}
func plex(_ size: CGFloat, bold: Bool = false) -> Font { .custom(bold ? "IBMPlexSansKR-Bold" : "IBMPlexSansKR", fixedSize: size) }

struct Entry: TimelineEntry { let date: Date; let data: Snapshot?; let hide: Bool }

struct Provider: TimelineProvider {
    func entry() -> Entry {
        let store = UserDefaults(suiteName: appGroup)
        var snap: Snapshot? = nil
        if let s = store?.string(forKey: "widget") { snap = try? JSONDecoder().decode(Snapshot.self, from: Data(s.utf8)) }
        return Entry(date: Date(), data: snap, hide: store?.bool(forKey: "hideNum") ?? false)
    }
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), data: nil, hide: false) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // Refresh after midnight so "today" turns into "yesterday".
        let next = Calendar.current.startOfDay(for: Date().addingTimeInterval(86400))
        completion(Timeline(entries: [entry()], policy: .after(next)))
    }
}

/// The eye button: same switch as the app's hide-numbers. The app reads it back when it next opens.
struct ToggleHideIntent: AppIntent {
    static var title: LocalizedStringResource = "Hide numbers"
    func perform() async throws -> some IntentResult {
        let s = UserDefaults(suiteName: appGroup)
        s?.set(!(s?.bool(forKey: "hideNum") ?? false), forKey: "hideNum")
        s?.set(true, forKey: "hidePending")
        return .result()
    }
}

// MARK: helpers
extension Color {
    init(hex: String?, _ fallback: Color) {
        guard var h = hex?.trimmingCharacters(in: .whitespaces), h.hasPrefix("#") else { self = fallback; return }
        h.removeFirst()
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { self = fallback; return }
        self = Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }
}
struct Colors {
    let bg, fg, sub, faint, accent, onAccent, track: Color
    init(_ p: Palette?, dark: Bool) {
        // before the app has sent anything: sage / graphite
        bg = Color(hex: p?.bg, dark ? Color(hex: "#0F1012", .black) : Color(hex: "#F7F6F3", .white))
        fg = Color(hex: p?.fg, dark ? Color(hex: "#EDEDEE", .white) : Color(hex: "#1D1D1F", .black))
        sub = Color(hex: p?.sub, .secondary)
        faint = Color(hex: p?.faint, .secondary)
        accent = Color(hex: p?.accent, dark ? Color(hex: "#D5D8DC", .white) : Color(hex: "#2F5D50", .green))
        onAccent = Color(hex: p?.onAccent, dark ? .black : .white)
        track = Color(hex: p?.track, .gray.opacity(0.2))
    }
}
func dayKey(_ date: Date) -> String {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
    return f.string(from: date)
}

// Shapes drawn from the app's own 24×24 icons (index.html IC.star, IC.eye, IC.eyeOff).
struct StarShape: Shape {
    func path(in r: CGRect) -> Path {
        let s = r.width / 24, p = { (x: CGFloat, y: CGFloat) in CGPoint(x: r.minX + x * s, y: r.minY + y * s) }
        var path = Path()
        path.move(to: p(12, 5))
        path.addCurve(to: p(19, 12), control1: p(12.6, 9.4), control2: p(14.6, 11.4))
        path.addCurve(to: p(12, 19), control1: p(14.6, 12.6), control2: p(12.6, 14.6))
        path.addCurve(to: p(5, 12), control1: p(11.4, 14.6), control2: p(9.4, 12.6))
        path.addCurve(to: p(12, 5), control1: p(9.4, 11.4), control2: p(11.4, 9.4))
        path.closeSubpath()
        return path
    }
}
struct EyeIcon: View {
    let closed: Bool; let color: Color
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 24, p = { (x: CGFloat, y: CGFloat) in CGPoint(x: x * s, y: y * s) }
            let style = StrokeStyle(lineWidth: 1.6 * s, lineCap: .round, lineJoin: .round)
            if closed {
                var lids = Path()
                for dx in [CGFloat(0), 8] {
                    lids.move(to: p(4.5 + dx, 12))
                    lids.addCurve(to: p(8 + dx, 15.3), control1: p(5.5 + dx, 14.2), control2: p(6.7 + dx, 15.3))
                    lids.addCurve(to: p(11.5 + dx, 12), control1: p(9.3 + dx, 15.3), control2: p(10.5 + dx, 14.2))
                }
                ctx.stroke(lids, with: .color(color), style: style)
                var lash = Path()
                for (a, b) in [((5.3, 13.6), (3.4, 14.1)), ((7.0, 14.9), (5.6, 16.4)), ((9.0, 15.2), (8.5, 17.1)),
                               ((18.7, 13.6), (20.6, 14.1)), ((17.0, 14.9), (18.4, 16.4)), ((15.0, 15.2), (15.5, 17.1))] {
                    lash.move(to: p(a.0, a.1)); lash.addLine(to: p(b.0, b.1))
                }
                ctx.stroke(lash, with: .color(color), style: StrokeStyle(lineWidth: 1.1 * s, lineCap: .round))
            } else {
                var eyes = Path()
                eyes.addEllipse(in: CGRect(x: 4 * s, y: 6.5 * s, width: 8 * s, height: 11 * s))
                eyes.addEllipse(in: CGRect(x: 12 * s, y: 6.5 * s, width: 8 * s, height: 11 * s))
                ctx.stroke(eyes, with: .color(color), style: style)
                var pupils = Path()
                pupils.addEllipse(in: CGRect(x: 7.3 * s, y: 11.3 * s, width: 4 * s, height: 4 * s))
                pupils.addEllipse(in: CGRect(x: 15.3 * s, y: 11.3 * s, width: 4 * s, height: 4 * s))
                ctx.fill(pupils, with: .color(color))
            }
        }
    }
}
struct Spark: Shape {
    let values: [Double]
    static func point(_ values: [Double], _ i: Int, in r: CGRect) -> CGPoint {
        let lo = values.min() ?? 0, hi = values.max() ?? 0
        let x = r.minX + r.width * CGFloat(i) / CGFloat(max(values.count - 1, 1))
        let y = hi == lo ? r.midY : r.maxY - r.height * CGFloat((values[i] - lo) / (hi - lo))
        return CGPoint(x: x, y: y)
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard values.count > 1 else { return p }
        for i in values.indices {
            let pt = Spark.point(values, i, in: r)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

// MARK: shared pieces
struct Texts {
    let en: Bool, label: String, done: Bool, weight: String, unit: String
    init(_ e: Entry) {
        let d = e.data
        en = d?.lang == "en"
        let today = dayKey(e.date), yest = dayKey(Calendar.current.date(byAdding: .day, value: -1, to: e.date) ?? e.date)
        let latest = en ? "Latest" : "최근 기록"
        if let k = d?.date {
            let rel = k == today ? (en ? "today" : "오늘") : k == yest ? (en ? "yesterday" : "어제") : (d?.dateLabel ?? "")
            label = rel.isEmpty ? latest : "\(latest) · \(rel)"
        } else { label = latest }
        done = d?.date == today
        let hidden = e.hide || d?.weight == nil
        weight = hidden ? "––.–" : (d?.weight ?? "––.–")
        unit = d?.unit ?? "kg"
    }
}
struct WeightLine: View {
    let t: Texts; let c: Colors
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(t.weight).font(plex(25, bold: true)).monospacedDigit()
            Text(t.unit).font(plex(13))
        }.foregroundColor(c.fg).lineLimit(1)
    }
}

// MARK: small: star + eye, latest weight, log today
struct SmallView: View {
    let e: Entry; let c: Colors
    var body: some View {
        let t = Texts(e)
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                StarShape().fill(c.accent).frame(width: 20, height: 20).position(x: 27, y: 22)
                // works with App Lock on too (2026.12.15 Tae): the eye alone decides whether the numbers show
                Button(intent: ToggleHideIntent()) { EyeIcon(closed: e.hide, color: c.sub).frame(width: 22, height: 22) }
                    .buttonStyle(.plain).frame(width: 44, height: 44).contentShape(Rectangle()).position(x: w - 27, y: 22)
                Text(t.label).font(plex(13)).foregroundColor(c.sub).lineLimit(1).position(x: w / 2, y: 49.5)
                WeightLine(t: t, c: c).position(x: w / 2, y: 88.75)
                HStack(spacing: 8) {
                    Text(t.done ? (t.en ? "Logged today" : "오늘 기록 완료") : (t.en ? "Log today" : "오늘 기록하기"))
                        .font(plex(13, bold: true)).foregroundColor(c.fg).lineLimit(1).minimumScaleFactor(0.8)
                    ZStack {
                        Circle().fill(c.accent)
                        Image(systemName: t.done ? "checkmark" : "plus").font(.system(size: 12, weight: .heavy)).foregroundColor(c.onAccent)
                    }.frame(width: 25, height: 25)
                }.position(x: w / 2, y: 132.5)
            }
        }
    }
}

// MARK: medium: latest weight + goal on the left, last 4 weeks on the right
struct MediumView: View {
    let e: Entry; let c: Colors
    var body: some View {
        let t = Texts(e), d = e.data, pts = d?.points ?? []
        GeometryReader { g in
            let w = g.size.width, gr = CGRect(x: w - 20 - 200, y: 45, width: 200, height: 70)
            ZStack(alignment: .topLeading) {
                StarShape().fill(c.accent).frame(width: 20, height: 20).position(x: 27, y: 22)
                Text(t.en ? "Last 4 weeks" : "최근 4주").font(plex(13)).foregroundColor(c.sub)
                    .frame(width: 200, alignment: .trailing).position(x: gr.midX, y: 22)
                Text(t.label).font(plex(13)).foregroundColor(c.sub).lineLimit(1).fixedSize()
                    .frame(width: 110, alignment: .leading).position(x: 20 + 55, y: 49.5)
                WeightLine(t: t, c: c).fixedSize().frame(width: 110, alignment: .leading).position(x: 20 + 55, y: 88.75)
                if let r = d?.remain {
                    let shown = (e.hide || d?.weight == nil) ? "–.–" : r
                    (Text(t.en ? "" : "목표까지 ").foregroundColor(c.sub)
                     + Text("\(shown)\(t.unit)").bold().foregroundColor(c.accent)
                     + Text(t.en ? " to go" : "").foregroundColor(c.sub))
                        .font(plex(13)).lineLimit(1).fixedSize()
                        .overlay(alignment: .bottomLeading) {
                            GeometryReader { b in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(c.track)
                                    Capsule().fill(c.accent).frame(width: b.size.width * CGFloat(min(max(d?.progress ?? 0, 0), 1)))
                                }
                            }.frame(height: 4).offset(y: 10)
                        }
                        .frame(width: 110, alignment: .leading).position(x: 20 + 55, y: 132.5)
                }
                if pts.count > 1 {
                    // the line starts at the same x as the first digit of the start date below (ink, not text box; 2026.12.16 Tae)
                    let lx = gr.minX + inkLeft(d?.start ?? "", 13)
                    let inner = CGRect(x: lx, y: gr.minY + 3, width: gr.maxX - 3 - lx, height: gr.height - 6)
                    Spark(values: pts).stroke(c.accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .frame(width: inner.width, height: inner.height).position(x: inner.midX, y: inner.midY)
                    let last = Spark.point(pts, pts.count - 1, in: CGRect(origin: .zero, size: inner.size))
                    Circle().fill(c.accent).frame(width: 6, height: 6).position(x: inner.minX + last.x, y: inner.minY + last.y)
                }
                Text(d?.start ?? "").font(plex(13)).foregroundColor(c.sub).fixedSize()
                    .frame(width: 100, alignment: .leading).position(x: gr.minX + 50, y: 132.5)
                Text(d?.end ?? "").font(plex(13)).foregroundColor(c.sub).fixedSize()
                    .frame(width: 100, alignment: .trailing).position(x: gr.maxX - 50, y: 132.5)
            }
        }
    }
}

// Without Weighly Plus: the star and one line; tapping opens the Plus screen in the app.
struct LockedView: View {
    let e: Entry; let c: Colors
    var body: some View {
        let en = e.data?.lang == "en"
        ZStack(alignment: .topLeading) {
            StarShape().fill(c.accent).frame(width: 20, height: 20).position(x: 27, y: 22)
            VStack(alignment: .leading, spacing: 6) {
                Text(en ? "Available with Weighly Plus." : "Weighly Plus에서 쓸 수 있어요.").font(plex(15, bold: true)).foregroundColor(c.fg)
                Text(en ? "Tap to see more" : "눌러서 자세히 보기").font(plex(13)).foregroundColor(c.sub)
            }.padding(.horizontal, 20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.bottom, 20)
        }
    }
}

struct WidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let dark = scheme == .dark, c = Colors(dark ? (entry.data?.dark ?? entry.data?.light) : (entry.data?.light ?? entry.data?.dark), dark: dark)
        let open = entry.data?.plus ?? true
        Group {
            if !open { LockedView(e: entry, c: c) }
            else if family == .systemMedium { MediumView(e: entry, c: c) } else { SmallView(e: entry, c: c) }
        }
        .containerBackground(c.bg, for: .widget)
        .widgetURL(URL(string: open ? "weighly://record" : "weighly://plus"))
    }
}

@main
struct WeighlyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeighlyWidget", provider: Provider()) { entry in WidgetView(entry: entry) }
            .configurationDisplayName("Weighly")
            .description("Latest weight and your 4-week trend.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}
