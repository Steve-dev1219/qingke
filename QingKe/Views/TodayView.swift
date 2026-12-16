import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(ScheduleStore.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme
    @Query(sort: [SortDescriptor(\CourseRecord.weekday), SortDescriptor(\CourseRecord.startPeriod)])
    private var records: [CourseRecord]

    @ScaledMetric(relativeTo: .footnote) private var timeColW: CGFloat = 44
    @State private var selected: CourseDTO?
    @State private var pendingEdit: CourseDTO?
    @State private var editing: CourseDTO?
    @State private var adding = false

    private var all: [CourseDTO] { records.map { $0.toDTO() } }
    private var cardBg: Color { Color(.secondarySystemGroupedBackground) }
    private func ac(_ c: CourseDTO) -> Color { Color.courseAccent(hex: c.resolvedColorHex, colorScheme: scheme) }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                let now = ctx.date
                let today = ScheduleQuery.courses(from: all, on: now, config: store.config)
                let next = ScheduleQuery.currentOrNextOccurrence(from: all, at: now, config: store.config)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fmt(now, "M月d日 EEEE")).font(.subheadline).foregroundStyle(.secondary)
                                Text(greeting(now: now, today: today)).font(.headline)
                            }
                            Spacer()
                            Text(store.config.weekStatusText(on: now)).font(.footnote.weight(.semibold))
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(Color.accentColor.opacity(scheme == .dark ? 0.24 : 0.12), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                        if all.contains(where: \.isSample) {
                            HStack {
                                Label("当前为示例课表", systemImage: "sparkles").font(.subheadline.weight(.medium))
                                Spacer()
                                Button("清空示例") { Task { await store.clearSampleCourses(in: modelContext) } }.buttonStyle(.bordered).controlSize(.small)
                            }.padding(10).background(cardBg, in: RoundedRectangle(cornerRadius: 12))
                        }
                        if all.isEmpty {
                            ContentUnavailableView { Label("还没有课程", systemImage: "calendar.badge.plus") } description: { Text("前往导入页抓取课表，或点右上角添加。") } actions: {
                                Button("前往导入") { store.selectedTab = .importSchedule }.buttonStyle(.borderedProminent)
                                Button("手动添加") { adding = true }.buttonStyle(.bordered)
                            }
                        } else {
                            heroCard(next, now: now)
                            if let next, !next.isOngoing(at: now) {
                                Button {
                                    LiveActivityManager.start(for: next, semesterName: store.config.semesterName)
                                } label: {
                                    Label("在灵动岛显示下一节课", systemImage: "capsule.portrait.fill")
                                        .frame(maxWidth: .infinity)
                                }.buttonStyle(.bordered)
                            }
                            Text("今日时间线").font(.headline)
                            if today.isEmpty {
                                Text("今天没有课程，自由安排。").font(.subheadline).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity).padding(.vertical, 22).background(cardBg, in: RoundedRectangle(cornerRadius: 14))
                            } else { ForEach(today) { row($0, now: now) } }
                        }
                    }.padding(16)
                }.background(Color(.systemGroupedBackground))
            }
            .navigationTitle("今日")
            .toolbar { ToolbarItem(placement: .primaryAction) { Button { adding = true } label: { Label("添加", systemImage: "plus") } } }
            .sheet(isPresented: $adding) { CourseEditView(mode: .create(defaultWeekday: SemesterConfig.isoWeekday(for: .now))) }
            .sheet(item: $selected, onDismiss: { if let n = pendingEdit { pendingEdit = nil; editing = n } }) { c in
                CourseDetailSheet(course: c, periods: store.config.periods,
                                  onEdit: { pendingEdit = c; selected = nil },
                                  onDelete: { selected = nil; Task { await store.delete(id: c.id, in: modelContext) } })
            }
            .sheet(item: $editing) { CourseEditView(mode: .edit($0)) }
            .task(id: store.highlightedCourseID) {
                guard let id = store.highlightedCourseID, let hit = all.first(where: { $0.id == id }) else { return }
                selected = hit; store.highlightedCourseID = nil
            }
        }
    }

    @ViewBuilder
    private func heroCard(_ o: ScheduledOccurrence?, now: Date) -> some View {
        if let o {
            let on = o.isOngoing(at: now), td = Calendar.qingKe.isDate(o.startDate, inSameDayAs: now), c = ac(o.course)
            Button { selected = o.course } label: {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(on ? "正在上课" : (td ? "下一节课" : "近期首节")).font(.caption.weight(.semibold)).foregroundStyle(c)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(c.opacity(scheme == .dark ? 0.24 : 0.14), in: Capsule())
                        Spacer()
                        if on { Text("距下课 \(o.endDate, style: .relative)").font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(.secondary) }
                        else if td { Text("距上课 \(o.startDate, style: .relative)").font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(c) }
                        else { Text(shortDay(o.startDate)).font(.caption).foregroundStyle(.secondary) }
                    }
                    Text(o.course.name).font(.title2.weight(.bold)).foregroundStyle(.primary)
                    Text([o.course.room, o.course.teacher].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                    if on {
                        ProgressView(value: min(max(now.timeIntervalSince(o.startDate) / max(1, o.endDate.timeIntervalSince(o.startDate)), 0), 1))
                            .tint(c)
                    }
                    Divider()
                    HStack {
                        Text("\(td ? "今天" : shortDay(o.startDate)) \(o.course.clockRangeText(periods: store.config.periods))").font(.footnote.monospacedDigit())
                        Spacer()
                        Text("\(o.course.periodRangeText) · 第\(o.weekNumber)周").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .background {
                    RoundedRectangle(cornerRadius: 16).fill(cardBg)
                        .overlay { RoundedRectangle(cornerRadius: 16).fill(
                            LinearGradient(colors: [c.opacity(scheme == .dark ? 0.22 : 0.13), .clear],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)) }
                }
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 4).padding(.vertical, 12).padding(.leading, 4) }
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.courseBorder(hex: o.course.resolvedColorHex, colorScheme: scheme), lineWidth: 0.7) }
            }.buttonStyle(.plain)
        } else {
            Text("未来 14 天内暂无排课").font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(14).background(cardBg, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func row(_ o: ScheduledOccurrence, now: Date) -> some View {
        let done = o.isFinished(at: now), on = o.isOngoing(at: now), c = ac(o.course)
        let s = store.config.periods.first(where: { $0.period == o.course.startPeriod })?.startText ?? ""
        let e = store.config.periods.first(where: { $0.period == o.course.endPeriod })?.endText ?? ""
        return Button { selected = o.course } label: {
            HStack(alignment: .top, spacing: 9) {
                VStack(alignment: .trailing) { Text(s).font(.footnote.monospacedDigit().weight(.semibold)); Text(e).font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }.frame(minWidth: timeColW, alignment: .trailing)
                ZStack {
                    if on { Circle().strokeBorder(c.opacity(0.45), lineWidth: 2).frame(width: 16, height: 16) }
                    Circle().fill(on ? c : (done ? Color.secondary.opacity(0.35) : c.opacity(0.75))).frame(width: 8, height: 8)
                }.frame(width: 16, height: 16).padding(.top, 3)
                VStack(alignment: .leading, spacing: 3) {
                    HStack { Text(o.course.name).font(.body.weight(.semibold)); Spacer(); if on { Text("进行中").font(.caption2).foregroundStyle(c) } else if done { Text("已结束").font(.caption2).foregroundStyle(.tertiary) } }
                    Text([o.course.periodRangeText, o.course.room, o.course.teacher].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.courseSurface(hex: o.course.resolvedColorHex, colorScheme: scheme)))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.courseBorder(hex: o.course.resolvedColorHex, colorScheme: scheme), lineWidth: 0.6) }
                .opacity(done ? 0.68 : 1)
            }
        }.buttonStyle(.plain)
    }

    private static let formatters: [String: DateFormatter] = {
        var m: [String: DateFormatter] = [:]
        for f in ["M月d日 EEEE", "M/d E"] {
            let df = DateFormatter(); df.locale = Locale(identifier: "zh_CN"); df.dateFormat = f; m[f] = df
        }
        return m
    }()
    private func fmt(_ d: Date, _ f: String) -> String { Self.formatters[f]?.string(from: d) ?? "" }
    private func greeting(now: Date, today: [ScheduledOccurrence]) -> String {
        let h = Calendar.qingKe.component(.hour, from: now)
        let part = h < 6 ? "夜深了" : (h < 12 ? "上午好" : (h < 14 ? "中午好" : (h < 18 ? "下午好" : "晚上好")))
        let remaining = today.filter { $0.endDate > now }.count
        if today.isEmpty { return "\(part) · 今日无课，自由安排" }
        return remaining == 0 ? "\(part) · 今日课程已结束" : "\(part) · 还有 \(remaining) 节课"
    }
    private func shortDay(_ d: Date) -> String { Calendar.qingKe.isDateInTomorrow(d) ? "明天" : fmt(d, "M/d E") }
}
