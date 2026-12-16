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
                        RoundedRectangle(cornerRadius: 3).fill(Color(hex: course.colorHex)).frame(width: 5, height: 34)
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
    @State private var confirmDel = false

    private var isEdit: Bool { if case .edit = mode { return true }; return false }

    init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .create(let d, let dsp, let dep, let vw):
            _id = State(initialValue: UUID()); _name = State(initialValue: ""); _teacher = State(initialValue: "")
            _room = State(initialValue: ""); _colorHex = State(initialValue: CoursePalette.defaultHex); _note = State(initialValue: "")
            _weekday = State(initialValue: min(max(d, 1), 7))
            _sp = State(initialValue: max(1, dsp)); _ep = State(initialValue: max(max(1, dsp), dep ?? (dsp + 1)))
            _sw = State(initialValue: 1); _ew = State(initialValue: max(16, vw ?? 1)); _parity = State(initialValue: .all)
        case .edit(let c):
            _id = State(initialValue: c.id); _name = State(initialValue: c.name); _teacher = State(initialValue: c.teacher)
            _room = State(initialValue: c.room); _colorHex = State(initialValue: c.colorHex); _note = State(initialValue: c.note)
            _weekday = State(initialValue: c.weekday); _sp = State(initialValue: c.startPeriod); _ep = State(initialValue: c.endPeriod)
            _sw = State(initialValue: c.startWeek); _ew = State(initialValue: c.endWeek); _parity = State(initialValue: c.weekParity)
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
                    let maxW = max(store.config.totalWeeks, ew, sw, 1)
                    Stepper("起始：第 \(sw) 周", value: $sw, in: 1...maxW).onChange(of: sw) { _, v in if ew < v { ew = v } }
                    Stepper("结束：第 \(ew) 周", value: $ew, in: sw...maxW)
                    Picker("单双周", selection: $parity) { ForEach(WeekParity.allCases) { Text($0.displayName).tag($0) } }.pickerStyle(.segmented)
                }
                Section("颜色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 6) {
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
                        let dto = CourseDTO(id: id, name: name.trimmed, teacher: teacher.trimmed, room: room.trimmed,
                                            colorHex: colorHex, weekday: weekday, startPeriod: sp, endPeriod: max(sp, ep),
                                            startWeek: sw, endWeek: max(sw, ew), weekParity: parity, note: note.trimmed, isSample: false)
                        Task { await store.upsert(dto: dto, in: modelContext); dismiss() }
                    }.disabled(name.trimmed.isEmpty)
                }
            }
            .confirmationDialog("删除「\(name)」？", isPresented: $confirmDel, titleVisibility: .visible) {
                Button("删除", role: .destructive) { Task { await store.delete(id: id, in: modelContext); dismiss() } }
                Button("取消", role: .cancel) {}
            }
        }
    }
}
