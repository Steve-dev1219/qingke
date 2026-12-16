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
    @State private var scrolledWeek: Int?
    @State private var inited = false
    @State private var showWeekend = true
    @State private var selected: CourseDTO?
    @State private var pendingEdit: CourseDTO?
    @State private var editing: CourseDTO?
    @State private var createMode: CourseEditView.Mode?
    @State private var bg = BackgroundStore.shared
    @State private var showBackgroundPicker = false

    // 预分组缓存：week -> weekday -> courses，records/config 变化时重算，避免滑动中重复过滤
    @State private var index: [Int: [Int: [CourseDTO]]] = [:]

    private var all: [CourseDTO] { records.map { $0.toDTO() } }
    private var curWeek: Int { store.config.currentWeek() }
    private var days: [Int] { showWeekend ? [1, 2, 3, 4, 5, 6, 7] : [1, 2, 3, 4, 5] }
    private var hasSample: Bool { records.contains { $0.isSample } }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
            let count = max(1, store.config.periods.count)
            let fitH = floor(max(0, geo.size.height - 60) / CGFloat(count))
            let effRowH = min(max(rowH, fitH), max(rowH * 1.7, 96))
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(1...max(1, store.config.totalWeeks), id: \.self) { w in
                        WeekPageView(
                            week: w, isCurrentWeek: w == curWeek, days: days,
                            dates: store.config.weekDates(for: w),
                            coursesByDay: index[w] ?? [:],
                            periods: store.config.periods,
                            rowH: effRowH, colW: colW,
                            cardOpacity: bg.config.isCustom ? bg.config.cardOpacity : 1,
                            onSelect: { selected = $0 },
                            onTapEmpty: { wd, sp, ep in
                                createMode = .create(defaultWeekday: wd, defaultStartPeriod: sp,
                                                     defaultEndPeriod: ep, viewingWeek: w)
                            }
                        )
                        .equatable()
                        .containerRelativeFrame(.horizontal)
                        .id(w)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $scrolledWeek)
            .background { ScheduleBackgroundView(store: bg).drawingGroup(opaque: true) }
            }
            .navigationTitle("第 \(week) 周").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Toggle("显示周末", isOn: $showWeekend)
                        Button("回本周（第\(curWeek)周）") { go(to: curWeek) }
                        Button("更换背景", systemImage: "photo.on.rectangle.angled") { showBackgroundPicker = true }
                        if hasSample { Button("清空示例", role: .destructive) { Task { await store.clearSampleCourses(in: modelContext) } } }
                    } label: { Label("选项", systemImage: "line.3.horizontal.decrease.circle") }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        createMode = .create(defaultWeekday: SemesterConfig.isoWeekday(for: .now), viewingWeek: week)
                    } label: { Label("添加", systemImage: "plus") }
                }
            }
            .safeAreaInset(edge: .bottom) { weekPill.padding(.bottom, 8) }
            .onAppear {
                rebuildIndex()
                if !inited {
                    week = curWeek
                    var t = Transaction(); t.disablesAnimations = true
                    withTransaction(t) { scrolledWeek = curWeek }
                    inited = true
                }
            }
            .onChange(of: store.dataVersion, initial: true) { _, _ in rebuildIndex() }
            .onChange(of: store.config) { _, cfg in
                rebuildIndex()
                if week > cfg.totalWeeks { go(to: max(1, cfg.totalWeeks)) }
            }
            .onChange(of: scrolledWeek) { _, v in if let v, v != week { week = v } }
            .sensoryFeedback(.selection, trigger: createMode?.id)
            .sheet(item: $createMode) { CourseEditView(mode: $0) }
            .sheet(isPresented: $showBackgroundPicker) {
                NavigationStack { BackgroundPickerView() }
            }
            .sheet(item: $selected, onDismiss: { if let n = pendingEdit { pendingEdit = nil; editing = n } }) { c in
                CourseDetailSheet(course: c, periods: store.config.periods,
                                  onEdit: { pendingEdit = c; selected = nil },
                                  onDelete: { selected = nil; Task { await store.delete(id: c.id, in: modelContext) } })
            }
            .sheet(item: $editing) { CourseEditView(mode: .edit($0)) }
        }
    }

    private func go(to w: Int) {
        withAnimation(.snappy) { scrolledWeek = w }
        week = w
    }

    private func rebuildIndex() {
        var idx: [Int: [Int: [CourseDTO]]] = [:]
        let enrolled = store.courses.filter { $0.status == .enrolled }
        for w in 1...max(1, store.config.totalWeeks) {
            var byDay: [Int: [CourseDTO]] = [:]
            for c in enrolled where c.occurs(inWeek: w) { byDay[c.weekday, default: []].append(c) }
            for k in byDay.keys { byDay[k]?.sort { $0.startPeriod < $1.startPeriod } }
            idx[w] = byDay
        }
        index = idx
    }

    @ViewBuilder
    private var weekPill: some View {
        let content = HStack(spacing: 2) {
            Button { if week > 1 { go(to: week - 1) } } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .buttonStyle(.plain).disabled(week <= 1).accessibilityLabel("上一周")
            Button { go(to: curWeek) } label: {
                HStack(spacing: 5) {
                    Text("第 \(week) 周").font(.subheadline.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text(week == curWeek ? "本周" : "回本周").font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(week == curWeek ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.1), in: Capsule())
                        .foregroundStyle(week == curWeek ? Color.accentColor : .primary)
                }.padding(.horizontal, 6).frame(minHeight: 44)
            }.buttonStyle(.plain)
            Button { if week < store.config.totalWeeks { go(to: week + 1) } } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .buttonStyle(.plain).disabled(week >= store.config.totalWeeks).accessibilityLabel("下一周")
        }.foregroundStyle(.primary).padding(.horizontal, 4)
        if reduceTransparency {
            content.background(Color(.secondarySystemBackground), in: Capsule())
                .overlay { Capsule().strokeBorder(Color(.separator), lineWidth: 0.6) }
        } else {
            content.glassEffect(.regular.interactive(), in: Capsule())
        }
    }
}

// MARK: - 单周页面（Equatable，避免无关状态变化整页重绘）

struct WeekPageView: View, Equatable {
    let week: Int
    let isCurrentWeek: Bool
    let days: [Int]
    let dates: [Date]
    let coursesByDay: [Int: [CourseDTO]]
    let periods: [PeriodTime]
    let rowH: CGFloat
    let colW: CGFloat
    let cardOpacity: Double
    let onSelect: (CourseDTO) -> Void
    let onTapEmpty: (Int, Int, Int) -> Void

    nonisolated static func == (a: WeekPageView, b: WeekPageView) -> Bool {
        a.week == b.week && a.isCurrentWeek == b.isCurrentWeek && a.days == b.days
            && a.dates == b.dates && a.coursesByDay == b.coursesByDay && a.periods == b.periods
            && a.rowH == b.rowH && a.colW == b.colW && a.cardOpacity == b.cardOpacity
    }

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            headerRow
            Divider()
            ScrollView(.vertical) { grid.padding(.top, 5).padding(.bottom, 10) }
        }
    }

    private var headerRow: some View {
        let cal = Calendar.qingKe
        return HStack(spacing: 3) {
            Text(dates.first.map { "\(cal.component(.month, from: $0))月" } ?? "")
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).frame(width: colW)
            ForEach(days, id: \.self) { wd in
                let d = dates.indices.contains(wd - 1) ? dates[wd - 1] : .now
                let td = cal.isDateInToday(d)
                VStack(spacing: 2) {
                    Text(CourseDTO.weekdayName(wd)).font(.caption2.weight(td ? .bold : .medium))
                        .foregroundStyle(td ? Color.accentColor : .secondary)
                    Text("\(cal.component(.day, from: d))").font(.caption2.monospacedDigit().weight(td ? .bold : .regular))
                        .foregroundStyle(td ? .white : .secondary)
                        .frame(minWidth: 20, minHeight: 18)
                        .background { if td { Circle().fill(Color.accentColor) } }
                }.frame(maxWidth: .infinity).padding(.vertical, 5)
            }
        }
        .padding(.horizontal, 5)
        .background(Color(.systemBackground).opacity(0.82))
    }

    private var grid: some View {
        let h = CGFloat(periods.count) * rowH
        return HStack(alignment: .top, spacing: 3) {
            VStack(spacing: 0) {
                ForEach(periods) { p in
                    VStack(spacing: 1) {
                        Text("\(p.period)").font(.caption.monospacedDigit().weight(.semibold))
                        Text(p.startText).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            .minimumScaleFactor(0.75).lineLimit(1)
                    }.frame(width: colW, height: rowH)
                }
            }
            ForEach(days, id: \.self) { wd in
                dayColumn(wd, height: h)
            }
        }.padding(.horizontal, 5)
    }

    private func dayColumn(_ wd: Int, height h: CGFloat) -> some View {
        let dayCourses = coursesByDay[wd] ?? []
        let isToday = isCurrentWeek && wd == SemesterConfig.isoWeekday(for: .now)
        return ZStack(alignment: .top) {
            Canvas { ctx, size in
                if isToday {
                    ctx.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .color(Color.accentColor.opacity(0.05)))
                }
                for i in 1..<periods.count {
                    let y = CGFloat(i) * rowH
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                    let p = periods[i].period
                    if p == 5 || p == 9 {
                        ctx.stroke(path, with: .color(Color.secondary.opacity(0.35)),
                                   style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
                    } else {
                        ctx.stroke(path, with: .color(Color.secondary.opacity(0.18)), lineWidth: 0.5)
                    }
                }
                if isToday, let y = nowLineY() {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(path, with: .color(Color.accentColor), lineWidth: 1.5)
                    ctx.fill(Path(ellipseIn: CGRect(x: -2.5, y: y - 2.5, width: 5, height: 5)),
                             with: .color(Color.accentColor))
                }
            }
            .frame(height: h)
            .allowsHitTesting(false)

            // 空格触控层：反算节次，预填添加
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { location in
                    let idx = min(max(Int(location.y / rowH), 0), max(0, periods.count - 1))
                    guard periods.indices.contains(idx) else { return }
                    let p = periods[idx].period
                    let occupied = Set(dayCourses.flatMap { $0.startPeriod...$0.endPeriod })
                    guard !occupied.contains(p) else { return }
                    let nextP = idx + 1 < periods.count ? periods[idx + 1].period : p
                    let ep = occupied.contains(nextP) ? p : nextP
                    onTapEmpty(wd, p, ep)
                }
                .frame(height: h)

            ForEach(dayCourses) { cell($0) }
        }
        .frame(maxWidth: .infinity)
        .frame(height: h)
    }

    private func nowLineY() -> CGFloat? {
        let cal = Calendar.qingKe
        let mins = cal.component(.hour, from: .now) * 60 + cal.component(.minute, from: .now)
        guard let first = periods.first, let last = periods.last,
              mins >= first.startMinutes, mins <= last.endMinutes else { return nil }
        for (i, p) in periods.enumerated() {
            if mins < p.startMinutes {
                // 课间：落在上一节结束与本节开始之间
                guard i > 0 else { return 0 }
                let prev = periods[i - 1]
                let frac = Double(mins - prev.endMinutes) / Double(max(1, p.startMinutes - prev.endMinutes))
                return CGFloat(i) * rowH - CGFloat(1 - frac) * 0 // 贴齐本节顶部
            }
            if mins <= p.endMinutes {
                let frac = Double(mins - p.startMinutes) / Double(max(1, p.endMinutes - p.startMinutes))
                return (CGFloat(i) + CGFloat(frac)) * rowH
            }
        }
        return CGFloat(periods.count) * rowH
    }

    private func cell(_ c: CourseDTO) -> some View {
        let span = max(1, c.endPeriod - c.startPeriod + 1)
        let ac = Color.courseAccent(hex: c.resolvedColorHex, colorScheme: scheme)
        let ch = CGFloat(span) * rowH - 4
        let startIdx = periods.firstIndex { $0.period == c.startPeriod } ?? max(0, c.startPeriod - 1)
        let oy = CGFloat(startIdx) * rowH + 2
        return Button { onSelect(c) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(c.name).font(.caption2.weight(.semibold)).foregroundStyle(.primary)
                    .lineLimit(span >= 3 ? 4 : 3).minimumScaleFactor(0.85)
                if !c.room.isEmpty {
                    Text(c.room).font(.caption2).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                if c.weekParity != .all {
                    Text(c.weekParity.shortLabel).font(.caption2.weight(.bold)).foregroundStyle(ac)
                        .padding(.horizontal, 4).background(ac.opacity(0.16), in: Capsule())
                }
            }
            .padding(4.5)
            .frame(maxWidth: .infinity, minHeight: ch, maxHeight: ch, alignment: .topLeading)
            .background {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.courseSurface(hex: c.resolvedColorHex, colorScheme: scheme))
                        .background(Color(.systemBackground).opacity(cardOpacity),
                                    in: RoundedRectangle(cornerRadius: 10))
                    RoundedRectangle(cornerRadius: 1.5).fill(ac).frame(height: 2.5)
                        .padding(.horizontal, 5).padding(.top, 2)
                }
            }
        }
        .buttonStyle(PressScaleButtonStyle())
        .padding(.top, oy)
    }
}

struct PressScaleButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
