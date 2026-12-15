import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct ScheduleJSONExport: Transferable, Sendable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation { DataRepresentation(exportedContentType: .json) { $0.data } }
}

struct SettingsView: View {
    @Environment(ScheduleStore.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\CourseRecord.weekday), SortDescriptor(\CourseRecord.startPeriod)])
    private var records: [CourseRecord]

    @State private var name = ""
    @State private var startDate: Date = .now
    @State private var totalWeeks = 18
    @State private var remOn = true
    @State private var remMin = 15
    @State private var auth: UNAuthorizationStatus = .notDetermined
    @State private var confirmClear = false
    @State private var isReady = false
    @AppStorage("qingke.appearance") private var appearance = "system"

    private var all: [CourseDTO] { records.map { $0.toDTO() } }
    private var exportItem: ScheduleJSONExport { .init(data: Data(SharedStore.encodeExportJSON(courses: all, config: store.config).utf8)) }

    var body: some View {
        NavigationStack {
            Form {
                Section("外观") {
                    Picker("主题", selection: $appearance) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }.pickerStyle(.segmented)
                }
                Section("学期") {
                    TextField("学期名", text: $name).onSubmit(commit)
                    DatePicker("开学日期(第1周周一)", selection: $startDate, displayedComponents: .date).onChange(of: startDate) { _, _ in if isReady { commit() } }
                    Stepper("总周数：\(totalWeeks) 周", value: $totalWeeks, in: 1...30).onChange(of: totalWeeks) { _, _ in if isReady { commit() } }
                    LabeledContent("当前周", value: store.config.weekStatusText())
                }
                Section {
                    Toggle("上课前提醒", isOn: $remOn).onChange(of: remOn) { _, on in
                        guard isReady else { return }
                        Task { if on { _ = await NotificationManager.shared.requestAuthorization(); auth = await NotificationManager.shared.authorizationStatus() }; commit() }
                    }
                    if remOn {
                        Picker("提前时间", selection: $remMin) { ForEach([5, 10, 15, 20, 30], id: \.self) { Text("\($0) 分钟").tag($0) } }.onChange(of: remMin) { _, _ in if isReady { commit() } }
                        if auth == .denied { Text("请在系统「设置 › 清课 › 通知」开启。").font(.caption).foregroundStyle(.orange) }
                    }
                } header: { Text("提醒") } footer: { Text("滚动排程未来 14 天内最多 60 条提醒。") }

                Section("节次说明") {
                    let span = "\(store.config.periods.first?.startText ?? "08:20")-\(store.config.periods.last?.endText ?? "22:30")"
                    NavigationLink {
                        List {
                            ForEach(store.config.periods) { p in
                                HStack {
                                    Text("第 \(p.period) 节"); Spacer()
                                    Text(p.rangeText).monospacedDigit().foregroundStyle(.secondary)
                                }
                            }
                            Button("恢复默认作息") { var c = store.config; c.periods = PeriodTime.defaultSchedule; Task { await store.updateConfig(c, in: modelContext) } }
                        }.navigationTitle("节次时间").navigationBarTitleDisplayMode(.inline)
                    } label: { LabeledContent("每日节次", value: "\(store.config.periods.count) 节（\(span)）") }
                }

                Section("数据") {
                    ShareLink(item: exportItem, preview: SharePreview("清课课表.json")) { Label("导出 JSON", systemImage: "square.and.arrow.up") }
                    if all.contains(where: \.isSample) { Button("清空示例课程") { Task { await store.clearSampleCourses(in: modelContext) } } }
                    else if all.isEmpty { Button("载入示例课表") { Task { await store.restoreSampleCourses(in: modelContext) } } }
                    Button("清空全部数据", role: .destructive) { confirmClear = true }.disabled(all.isEmpty)
                }

                Section("关于清课") {
                    LabeledContent("课程数", value: "\(all.count) 门")
                    LabeledContent("App Group", value: SharedStore.isAppGroupAvailable ? "已连接" : "本地回退")
                }
            }
            .navigationTitle("设置")
            .task {
                if !isReady {
                    let c = store.config; name = c.semesterName; startDate = c.startDate; totalWeeks = c.totalWeeks
                    remOn = c.reminderEnabled; remMin = c.reminderMinutesBefore; isReady = true
                }
                auth = await NotificationManager.shared.authorizationStatus()
            }
            .confirmationDialog("清空全部课表？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清空全部", role: .destructive) { Task { await store.clearAllCourses(in: modelContext) } }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func commit() {
        var c = store.config; c.semesterName = name.trimmed.isEmpty ? "当前学期" : name.trimmed
        c.startDate = SemesterConfig.mondayOfWeek(containing: startDate)
        c.totalWeeks = totalWeeks; c.reminderEnabled = remOn; c.reminderMinutesBefore = remMin
        Task { await store.updateConfig(c, in: modelContext) }
    }
}
