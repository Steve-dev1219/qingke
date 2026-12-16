import SwiftData
import SwiftUI

struct CourseDetailSheet: View {
    let course: CourseDTO; let periods: [PeriodTime]
    let onEdit: () -> Void; let onDelete: () -> Void
    @State private var confirmDel = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 3).fill(Color(hex: course.resolvedColorHex)).frame(width: 5, height: 34)
                        VStack(alignment: .leading) { Text(course.name).font(.title3.weight(.bold)); if course.isSample { Text("示例数据").font(.caption2).foregroundStyle(.secondary) } }
                    }
                }
                Section("信息") {
                    LabeledContent("时间", value: "\(course.weekdayText) \(course.periodRangeText)（\(course.clockRangeText(periods: periods))）")
                    LabeledContent("周次", value: course.weekRangeText)
                    LabeledContent("教室", value: course.room.isEmpty ? "未填" : course.room)
                    LabeledContent("教师", value: course.teacher.isEmpty ? "未填" : course.teacher)
                    if !course.note.isEmpty { LabeledContent("备注", value: course.note) }
                }
                Section {
                    Button { onEdit() } label: { Label("编辑", systemImage: "pencil") }
                    Button(role: .destructive) { confirmDel = true } label: { Label("删除", systemImage: "trash") }
                }
            }
            .navigationTitle("详情").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .confirmationDialog("删除「\(course.name)」？", isPresented: $confirmDel, titleVisibility: .visible) {
                Button("删除", role: .destructive) { onDelete() }; Button("取消", role: .cancel) {}
            }
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}

struct CourseEditView: View {
    enum Mode: Identifiable {
        case create(defaultWeekday: Int, defaultStartPeriod: Int = 1, defaultEndPeriod: Int? = nil, viewingWeek: Int? = nil)
        case edit(CourseDTO)
        var id: String {
            switch self {
            case .create(let d, let sp, let ep, let vw): "c-\(d)-\(sp)-\(ep ?? sp)-\(vw ?? 0)"
            case .edit(let c): c.id.uuidString
            }
        }
    }

    let mode: Mode
    @Environment(ScheduleStore.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var id: UUID
    @State private var name: String
    @State private var teacher: String
    @State private var room: String
    @State private var colorHex: String
    @State private var note: String
    @State private var weekday: Int
    @State private var sp: Int
    @State private var ep: Int
    @State private var sw: Int
    @State private var ew: Int
    @State private var parity: WeekParity
    @State private var selectedWeeks: Set<Int>
    @State private var showWeekPicker = false
    @State private var confirmDel = false

    private var isEdit: Bool { if case .edit = mode { return true }; return false }
    private var weeksSummary: String {
        let w = selectedWeeks.sorted()
        guard let lo = w.first, let hi = w.last else { return "未选择" }
        if w.count == hi - lo + 1 { return lo == hi ? "第\(lo)周" : "第\(lo)-\(hi)周" }
        return CourseDTO(name: "x", weekday: 1, startPeriod: 1, endPeriod: 1, customWeeks: w).weekRangeText
    }

    init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .create(let d, let dsp, let dep, let vw):
            _id = State(initialValue: UUID()); _name = State(initialValue: ""); _teacher = State(initialValue: "")
            _room = State(initialValue: ""); _colorHex = State(initialValue: ""); _note = State(initialValue: "")
            _weekday = State(initialValue: min(max(d, 1), 7))
            _sp = State(initialValue: max(1, dsp)); _ep = State(initialValue: max(max(1, dsp), dep ?? (dsp + 1)))
            _sw = State(initialValue: 1); _ew = State(initialValue: max(16, vw ?? 1)); _parity = State(initialValue: .all)
            _selectedWeeks = State(initialValue: Set(1...max(16, vw ?? 1)))
        case .edit(let c):
            _id = State(initialValue: c.id); _name = State(initialValue: c.name); _teacher = State(initialValue: c.teacher)
            _room = State(initialValue: c.room); _colorHex = State(initialValue: c.colorHex); _note = State(initialValue: c.note)
            _weekday = State(initialValue: c.weekday); _sp = State(initialValue: c.startPeriod); _ep = State(initialValue: c.endPeriod)
            _sw = State(initialValue: c.startWeek); _ew = State(initialValue: c.endWeek); _parity = State(initialValue: c.weekParity)
            _selectedWeeks = State(initialValue: Set(c.customWeeks ?? (c.startWeek...c.endWeek).filter { c.weekParity.matches(week: $0) }))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本") { TextField("课程名（必填）", text: $name); TextField("教师", text: $teacher); TextField("教室", text: $room) }
                Section("时间") {
                    Picker("星期", selection: $weekday) { ForEach(1...7, id: \.self) { Text(CourseDTO.weekdayName($0)).tag($0) } }
                    Picker("开始节", selection: $sp) { ForEach(store.config.periods) { Text("第\($0.period)节(\($0.startText))").tag($0.period) } }.onChange(of: sp) { _, v in if ep < v { ep = v } }
                    Picker("结束节", selection: $ep) { ForEach(store.config.periods.filter { $0.period >= sp }) { Text("第\($0.period)节(\($0.endText))").tag($0.period) } }
                }
                Section("周次") {
                    Button { showWeekPicker = true } label: {
                        HStack {
                            Text("上课周数").foregroundStyle(.primary)
                            Spacer()
                            Text(weeksSummary).foregroundStyle(.secondary).lineLimit(1)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                }
                Section("颜色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 6) {
                        Button { colorHex = "" } label: {
                            VStack(spacing: 2) {
                                Circle().fill(Color(hex: CoursePalette.hex(forCourseName: name.trimmed.isEmpty ? "课" : name)))
                                    .frame(width: 32, height: 32)
                                    .overlay { Image(systemName: "sparkles").font(.caption.weight(.bold)).foregroundStyle(.white) }
                                    .overlay { if colorHex.isEmpty { Circle().strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 2.5).padding(-4) } }
                                Text("自动").font(.caption2).foregroundStyle(.secondary)
                            }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("自动颜色")
                        ForEach(CoursePalette.swatches) { s in
                            let sel = s.hex.caseInsensitiveCompare(colorHex) == .orderedSame
                            Button { colorHex = s.hex } label: {
                                Circle().fill(Color(hex: s.hex)).frame(width: 32, height: 32)
                                    .overlay { if sel { Circle().strokeBorder(Color(hex: s.hex).opacity(0.55), lineWidth: 2.5).padding(-4) } }
                                    .overlay { if sel { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white) } }
                                    .scaleEffect(sel ? 1.08 : 1)
                                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: sel)
                                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel(s.name).accessibilityAddTraits(sel ? .isSelected : [])
                        }
                    }.padding(.vertical, 2)
                }
                Section("备注") { TextField("备注", text: $note, axis: .vertical).lineLimit(2...3) }
                if isEdit { Section { Button("删除课程", role: .destructive) { confirmDel = true } } }
            }
            .navigationTitle(isEdit ? "编辑课程" : "添加课程").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let weeks = selectedWeeks.sorted()
                        let dto = CourseDTO(id: id, name: name.trimmed, teacher: teacher.trimmed, room: room.trimmed,
                                            colorHex: colorHex, weekday: weekday, startPeriod: sp, endPeriod: max(sp, ep),
                                            startWeek: weeks.first ?? sw, endWeek: weeks.last ?? ew, weekParity: .all,
                                            note: note.trimmed, isSample: false, customWeeks: weeks.isEmpty ? nil : weeks)
                        Task { await store.upsert(dto: dto, in: modelContext); dismiss() }
                    }.disabled(name.trimmed.isEmpty || selectedWeeks.isEmpty)
                }
            }
            .sheet(isPresented: $showWeekPicker) {
                WeekPickerSheet(totalWeeks: max(store.config.totalWeeks, selectedWeeks.max() ?? 1),
                                selected: $selectedWeeks)
            }
            .confirmationDialog("删除「\(name)」？", isPresented: $confirmDel, titleVisibility: .visible) {
                Button("删除", role: .destructive) { Task { await store.delete(id: id, in: modelContext); dismiss() } }
                Button("取消", role: .cancel) {}
            }
        }
    }
}

// MARK: - 周数网格多选（WakeUp 式）

struct WeekPickerSheet: View {
    let totalWeeks: Int
    @Binding var selected: Set<Int>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    quickButton("单周") { selected = Set((1...totalWeeks).filter { $0 % 2 == 1 }) }
                    quickButton("双周") { selected = Set((1...totalWeeks).filter { $0 % 2 == 0 }) }
                    quickButton("全选") { selected = Set(1...totalWeeks) }
                    quickButton("清空") { selected = [] }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                    ForEach(1...max(1, totalWeeks), id: \.self) { w in
                        let on = selected.contains(w)
                        Button {
                            if on { selected.remove(w) } else { selected.insert(w) }
                        } label: {
                            Text("\(w)").font(.body.weight(on ? .semibold : .regular).monospacedDigit())
                                .foregroundStyle(on ? Color.accentColor : .secondary)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(on ? Color.accentColor.opacity(0.14) : Color(.secondarySystemFill),
                                            in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain)
                    }
                }
                Spacer()
                Text(selected.isEmpty ? "至少选择一周" : "已选 \(selected.count) 周")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(16)
            .navigationTitle("上课周数").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.disabled(selected.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func quickButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Color(.secondarySystemFill), in: Capsule())
            .buttonStyle(.plain)
    }
}
