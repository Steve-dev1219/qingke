import SwiftUI
import WidgetKit

struct QingKeWidgetEntry: TimelineEntry, Sendable {
    let date: Date; let weekText: String; let next: ScheduledOccurrence?
    let today: [ScheduledOccurrence]; let tomorrow: [ScheduledOccurrence]; let counts: [Int]; let periods: [PeriodTime]
}

struct QingKeWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> QingKeWidgetEntry { make(.now, sample()) }
    func getSnapshot(in context: Context, completion: @escaping (QingKeWidgetEntry) -> Void) {
        let s = SharedStore.loadSnapshot()
        completion(make(.now, (context.isPreview && s.courses.isEmpty) ? sample() : s))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<QingKeWidgetEntry>) -> Void) {
        let now = Date.now, s = SharedStore.loadSnapshot(), cal = Calendar.qingKe
        let tom = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now.addingTimeInterval(86400)
        var pts = [now]
        for x in ScheduleQuery.courses(from: s.courses, on: now, config: s.config) {
            if x.startDate > now { pts.append(x.startDate) }
            if x.endDate > now { pts.append(x.endDate) }
        }
        if tom > now { pts.append(tom) }
        completion(Timeline(entries: Array(Set(pts)).sorted().map { make($0, s) }, policy: .after(cal.date(byAdding: .minute, value: 5, to: tom) ?? now.addingTimeInterval(21600))))
    }
    private func make(_ d: Date, _ s: ScheduleSnapshot) -> QingKeWidgetEntry {
        let tom = Calendar.qingKe.date(byAdding: .day, value: 1, to: d) ?? d.addingTimeInterval(86400)
        let wk = ScheduleQuery.courses(from: s.courses, inWeek: s.config.currentWeek(on: d))
        return .init(date: d, weekText: s.config.weekStatusText(on: d), next: ScheduleQuery.currentOrNextOccurrence(from: s.courses, at: d, config: s.config),
                     today: ScheduleQuery.courses(from: s.courses, on: d, config: s.config), tomorrow: ScheduleQuery.courses(from: s.courses, on: tom, config: s.config),
                     counts: (1...7).map { wd in wk.filter { $0.weekday == wd }.count }, periods: s.config.periods)
    }
    private func sample() -> ScheduleSnapshot { .init(updatedAt: .now, config: SemesterConfig(), courses: SampleSchedule.sampleCourses) }
}

struct QingKeWidget: Widget {
    let kind = "QingKeScheduleWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QingKeWidgetProvider()) { entry in
            QingKeWidgetEntryView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("清课课表")
        .description("查看下一节课倒计时、今日与明日课程。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct QingKeWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme
    let entry: QingKeWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall: smallView
            case .systemMedium: mediumView
            case .systemLarge: largeView
            case .accessoryRectangular: rectView
            case .accessoryCircular: circView
            case .accessoryInline: inlineView
            default: smallView
            }
        }.widgetURL(family == .systemSmall ? (entry.next.flatMap { URL(string: "qingke://course/\($0.course.id.uuidString)") } ?? URL(string: "qingke://today")) : URL(string: "qingke://today"))
    }

    private func ac(_ c: CourseDTO) -> Color { mode == .fullColor ? Color.courseAccent(hex: c.resolvedColorHex, colorScheme: scheme) : .primary }
    private func surf(_ c: CourseDTO, _ fallbackOpacity: Double = 0.08) -> Color { mode == .fullColor ? Color.courseSurface(hex: c.resolvedColorHex, colorScheme: scheme) : Color.primary.opacity(fallbackOpacity) }

    @ViewBuilder private var smallView: some View {
        if let x = entry.next {
            let on = x.isOngoing(at: entry.date), td = Calendar.qingKe.isDate(x.startDate, inSameDayAs: entry.date), c = ac(x.course)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Circle().fill(c).frame(width: 7, height: 7).widgetAccentable()
                    Text(on ? "上课中" : (td ? "下一节" : shortDay(x.startDate))).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer(minLength: 2); Text(entry.weekText).font(.caption2).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 2)
                Text(x.course.name).font(.headline.weight(.bold)).lineLimit(2).minimumScaleFactor(0.85)
                if !x.course.room.isEmpty { Label(x.course.room, systemImage: "mappin.and.ellipse").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 2)
                HStack(spacing: 4) {
                    Text(clk(x)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).layoutPriority(1); Spacer(minLength: 2)
                    if on || td { Text(on ? x.endDate : x.startDate, style: .relative).font(.caption2.monospacedDigit().weight(.bold)).multilineTextAlignment(.trailing).foregroundStyle(c).widgetAccentable() }
                    else { Text(x.course.periodRangeText).font(.caption2.weight(.semibold)).foregroundStyle(.secondary) }
                }.padding(.horizontal, 7).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 8).fill(surf(x.course, 0.1)))
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack { Image(systemName: "sun.max.fill").widgetAccentable(); Spacer(); Text(entry.weekText).font(.caption2) }.foregroundStyle(.secondary)
                Spacer(); Text("近期无课").font(.headline.weight(.bold)); Text("自由安排").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var mediumView: some View {
        let up = entry.today.filter { !$0.isFinished(at: entry.date) }, items = Array((up.isEmpty ? entry.today : up).prefix(3))
        return VStack(alignment: .leading, spacing: 6) {
            HStack { Label("今日课表", systemImage: "calendar").font(.caption.weight(.semibold)).widgetAccentable(); Spacer(); Text(SharedStore.isAppGroupAvailable ? "\(entry.weekText)·\(entry.today.count)门" : "未同步").font(.caption2) }.foregroundStyle(.secondary)
            if items.isEmpty {
                Spacer(); Text(SharedStore.isAppGroupAvailable ? "今天没有课程" : "打开清课同步课表").font(.subheadline.weight(.semibold))
                if let n = entry.next { Text("下节：\(shortDay(n.startDate)) \(n.course.name)").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Spacer()
            } else { ForEach(items) { row($0) }; Spacer(minLength: 0) }
        }
    }

    private var largeView: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) { Text("清课 · 今日").font(.headline.weight(.bold)); Text("\(entry.weekText) · \(entry.today.count) 门").font(.caption).foregroundStyle(.secondary) }.layoutPriority(1)
                Spacer()
                if let n = entry.next, Calendar.qingKe.isDate(n.startDate, inSameDayAs: entry.date) {
                    Text(n.isOngoing(at: entry.date) ? n.endDate : n.startDate, style: .relative).font(.caption.monospacedDigit().weight(.bold)).multilineTextAlignment(.trailing).widgetAccentable()
                }
            }
            if entry.today.isEmpty { Text("今日无课").font(.subheadline).foregroundStyle(.secondary) } else { ForEach(Array(entry.today.prefix(4))) { row($0) } }
            Divider()
            HStack { Text("明日预告").font(.caption.weight(.semibold)); Spacer(); Text("\(entry.tomorrow.count) 门").font(.caption2) }.foregroundStyle(.secondary)
            if entry.tomorrow.isEmpty { Text("明日无课").font(.caption).foregroundStyle(.secondary) }
            else {
                ForEach(Array(entry.tomorrow.prefix(2))) { x in
                    HStack(spacing: 6) {
                        Circle().fill(ac(x.course)).frame(width: 6, height: 6).widgetAccentable()
                        Text(x.course.name).font(.caption.weight(.medium)).lineLimit(1); Spacer()
                        Text("\(clk(x)) \(x.course.room)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                let td = SemesterConfig.isoWeekday(for: entry.date)
                ForEach(0..<7, id: \.self) { i in
                    VStack(spacing: 1) { Text(String(CourseDTO.weekdayName(i + 1).suffix(1))); Text("\(entry.counts.indices.contains(i) ? entry.counts[i] : 0)").monospacedDigit().fontWeight(.semibold) }
                        .font(.caption2).frame(maxWidth: .infinity).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6).fill(i + 1 == td ? Color.primary.opacity(0.12) : .clear))
                }
            }
        }
    }

    @ViewBuilder private var rectView: some View {
        if let x = entry.next {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(x.isOngoing(at: entry.date) ? "上课中" : clk(x)) · \(x.course.periodRangeText)").font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(.secondary)
                Text(x.course.name).font(.headline).lineLimit(1)
                Text(x.course.room.isEmpty ? x.course.teacher : x.course.room).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else { Text("清课 · 近期无课").font(.headline).frame(maxWidth: .infinity, alignment: .leading) }
    }

    private var circView: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let x = entry.next {
                VStack(spacing: 1) {
                    Text(clk(x)).font(.caption2.monospacedDigit().weight(.bold)).minimumScaleFactor(0.8)
                    Text(String(x.course.name.prefix(3))).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                }.padding(4)
            } else { VStack(spacing: 1) { Image(systemName: "sun.max.fill").font(.caption); Text("无课").font(.caption2) } }
        }
    }

    @ViewBuilder private var inlineView: some View {
        if let x = entry.next { Label("\(clk(x)) \(x.course.name)\(x.course.room.isEmpty ? "" : "·\(x.course.room)")", systemImage: "book.closed.fill") }
        else { Label("清课 · 近期无课", systemImage: "sun.max.fill") }
    }

    private func row(_ x: ScheduledOccurrence) -> some View {
        let done = x.isFinished(at: entry.date)
        return HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2).fill(ac(x.course)).frame(width: 3, height: 24).widgetAccentable()
            VStack(alignment: .leading, spacing: 1) {
                Text(x.course.name).font(.caption.weight(.semibold)).foregroundStyle(done ? .secondary : .primary).lineLimit(1)
                Text("\(x.course.periodRangeText)\(x.course.room.isEmpty ? "" : " · \(x.course.room)")").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(clk(x)).font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(done ? .tertiary : .secondary)
        }
        .padding(.horizontal, 7).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 8).fill(surf(x.course))).opacity(done ? 0.65 : 1)
    }

    private func clk(_ x: ScheduledOccurrence) -> String { entry.periods.first(where: { $0.period == x.course.startPeriod })?.startText ?? x.course.periodRangeText }
    private func shortDay(_ d: Date) -> String {
        if Calendar.qingKe.isDateInTomorrow(d) { return "明天" }
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M/d E"; return f.string(from: d)
    }
}
