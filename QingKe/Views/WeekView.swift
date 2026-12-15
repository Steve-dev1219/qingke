import SwiftData
import SwiftUI

struct WeekView: View {
    @Environment(ScheduleStore.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Query(sort: [SortDescriptor(\CourseRecord.weekday), SortDescriptor(\CourseRecord.startPeriod)])
    private var records: [CourseRecord]

    @ScaledMetric(relativeTo: .body) private var rowH: CGFloat = 56
    @ScaledMetric(relativeTo: .caption2) private var colW: CGFloat = 36

    @State private var week = 1
    @State private var inited = false
    @State private var showWeekend = true
    @State private var selected: CourseDTO?
    @State private var pendingEdit: CourseDTO?
    @State private var editing: CourseDTO?
    @State private var adding = false

    private var all: [CourseDTO] { records.map { $0.toDTO() } }
    private var curWeek: Int { store.config.currentWeek() }
    private var days: [Int] { showWeekend ? [1,2,3,4,5,6,7] : [1,2,3,4,5] }
    private func weekCourses(_ w: Int) -> [CourseDTO] { ScheduleQuery.courses(from: all, inWeek: w) }

    var body: some View {
        NavigationStack {
            TabView(selection: $week) {
                ForEach(1...max(1, store.config.totalWeeks), id: \.self) { w in
                    VStack(spacing: 0) {
                        headerRow(for: w); Divider()
                        ScrollView(.vertical) { grid(for: w).padding(.top, 5).padding(.bottom, 84) }
                    }.tag(w)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(Color(.systemBackground))
            .navigationTitle("第 \(week) 周").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Toggle("显示周末", isOn: $showWeekend)
                        Button("回本周（第\(curWeek)周）") { week = curWeek }
                        if all.contains(where: \.isSample) { Button("清空示例", role: .destructive) { Task { await store.clearSampleCourses(in: modelContext) } } }
                    } label: { Label("选项", systemImage: "line.3.horizontal.decrease.circle") }
                }
                ToolbarItem(placement: .primaryAction) { Button { adding = true } label: { Label("添加", systemImage: "plus") } }
            }
            .safeAreaInset(edge: .bottom) { weekPill.padding(.bottom, 8) }
            .onAppear { if !inited { week = curWeek; inited = true } }
            .sheet(isPresented: $adding) { CourseEditView(mode: .create(defaultWeekday: SemesterConfig.isoWeekday(for: .now))) }
            .sheet(item: $selected, onDismiss: { if let n = pendingEdit { pendingEdit = nil; editing = n } }) { c in
                CourseDetailSheet(course: c, periods: store.config.periods,
                                  onEdit: { pendingEdit = c; selected = nil },
                                  onDelete: { selected = nil; Task { await store.delete(id: c.id, in: modelContext) } })
            }
            .sheet(item: $editing) { CourseEditView(mode: .edit($0)) }
        }
    }

    private func headerRow(for w: Int) -> some View {
        let dates = store.config.weekDates(for: w), cal = Calendar.qingKe
        return HStack(spacing: 3) {
            Text(dates.first.map { "\(cal.component(.month, from: $0))月" } ?? "").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).frame(width: colW)
            ForEach(days, id: \.self) { wd in
                let d = dates.indices.contains(wd - 1) ? dates[wd - 1] : .now, td = cal.isDateInToday(d)
                VStack(spacing: 2) {
                    Text(CourseDTO.weekdayName(wd)).font(.caption2.weight(td ? .bold : .medium)).foregroundStyle(td ? Color.accentColor : .secondary)
                    Text("\(cal.component(.day, from: d))").font(.caption2.monospacedDigit().weight(td ? .bold : .regular))
                        .foregroundStyle(td ? .white : .secondary).frame(minWidth: 20, minHeight: 18).background { if td { Circle().fill(Color.accentColor) } }
                }.frame(maxWidth: .infinity).padding(.vertical, 5)
            }
        }.padding(.horizontal, 5).background(Color(.secondarySystemBackground).opacity(0.6))
    }

    private func grid(for w: Int) -> some View {
        let ps = store.config.periods, h = CGFloat(ps.count) * rowH
        return HStack(alignment: .top, spacing: 3) {
            VStack(spacing: 0) {
                ForEach(ps) { p in
                    VStack(spacing: 1) {
                        Text("\(p.period)").font(.caption.monospacedDigit().weight(.semibold))
                        Text(p.startText).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).minimumScaleFactor(0.75).lineLimit(1)
                    }.frame(width: colW, height: rowH)
                }
            }
            ForEach(days, id: \.self) { wd in
                ZStack(alignment: .top) {
                    VStack(spacing: 0) { ForEach(ps) { _ in VStack(spacing: 0) { Spacer(); Divider().opacity(0.28) }.frame(height: rowH) } }
                    ForEach(weekCourses(w).filter { $0.weekday == wd }) { cell($0) }
                }.frame(maxWidth: .infinity).frame(height: h)
            }
        }.padding(.horizontal, 5)
    }

    private func cell(_ c: CourseDTO) -> some View {
        let span = max(1, c.endPeriod - c.startPeriod + 1), ac = Color.courseAccent(hex: c.colorHex, colorScheme: scheme)
        let ch = CGFloat(span) * rowH - 4, oy = CGFloat(c.startPeriod - 1) * rowH + 2
        return Button { selected = c } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(c.name).font(.caption2.weight(.semibold)).foregroundStyle(.primary).lineLimit(span >= 3 ? 4 : 3).minimumScaleFactor(0.85)
                if !c.room.isEmpty { Text(c.room).font(.caption2).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8) }
                Spacer(minLength: 0)
                if c.weekParity != .all { Text(c.weekParity.shortLabel).font(.caption2.weight(.bold)).foregroundStyle(ac).padding(.horizontal, 4).background(ac.opacity(0.16), in: Capsule()) }
            }
            .padding(4.5).frame(maxWidth: .infinity, minHeight: ch, maxHeight: ch, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.courseSurface(hex: c.colorHex, colorScheme: scheme)))
            .overlay(alignment: .top) { RoundedRectangle(cornerRadius: 1.5).fill(ac).frame(height: 2.5).padding(.horizontal, 5).padding(.top, 2) }
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Color.courseBorder(hex: c.colorHex, colorScheme: scheme), lineWidth: 0.6) }
        }.buttonStyle(.plain).padding(.top, oy)
    }

    @ViewBuilder
    private var weekPill: some View {
        let content = HStack(spacing: 2) {
            Button { if week > 1 { week -= 1 } } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.buttonStyle(.plain).disabled(week <= 1).accessibilityLabel("上一周")
            Button { week = curWeek } label: {
                HStack(spacing: 5) {
                    Text("第 \(week) 周").font(.subheadline.weight(.semibold).monospacedDigit())
                    Text(week == curWeek ? "本周" : "回本周").font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(week == curWeek ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.1), in: Capsule())
                        .foregroundStyle(week == curWeek ? Color.accentColor : .primary)
                }.padding(.horizontal, 6).frame(minHeight: 44)
            }.buttonStyle(.plain)
            Button { if week < store.config.totalWeeks { week += 1 } } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.buttonStyle(.plain).disabled(week >= store.config.totalWeeks).accessibilityLabel("下一周")
        }.foregroundStyle(.primary).padding(.horizontal, 4)
        if reduceTransparency {
            content.background(Color(.secondarySystemBackground), in: Capsule()).overlay { Capsule().strokeBorder(Color(.separator), lineWidth: 0.6) }
        } else {
            content.glassEffect(.regular.interactive(), in: Capsule())
        }
    }
}
