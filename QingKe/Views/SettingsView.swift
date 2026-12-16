import ImageIO
import PhotosUI
import SwiftData
import SwiftUI
import UIKit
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
                    NavigationLink { BackgroundPickerView() } label: {
                        Label("课表背景", systemImage: "photo.on.rectangle.angled")
                    }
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

                Section {
                    Toggle("自动开启灵动岛", isOn: Binding(
                        get: { store.config.autoLiveActivityEnabled ?? true },
                        set: { v in var c = store.config; c.autoLiveActivityEnabled = v; store.config = c; Task { await store.syncAll(from: modelContext) } }
                    ))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("提前开启")
                            Spacer()
                            Text(windowText(store.config.effectiveLiveWindowMinutes)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Slider(value: Binding(
                            get: { Double(store.config.effectiveLiveWindowMinutes) },
                            set: { v in var c = store.config; c.liveActivityWindowMinutes = Int(v); c.liveActivityWindowHours = nil; store.config = c }
                        ), in: 15...240, step: 15) { editing in
                            if !editing { Task { await store.syncAll(from: modelContext) } }
                        }
                        HStack(spacing: 8) {
                            ForEach([30, 60, 120, 240], id: \.self) { m in
                                Button(windowText(m)) {
                                    var c = store.config; c.liveActivityWindowMinutes = m; c.liveActivityWindowHours = nil
                                    store.config = c; Task { await store.syncAll(from: modelContext) }
                                }
                                .font(.caption.weight(.medium)).buttonStyle(.bordered).controlSize(.small)
                            }
                        }
                    }
                } header: { Text("实时活动") } footer: {
                    Text("受 iOS 系统限制，打开 App 时会自动为提前窗口内（最长 4 小时）的课程开启锁屏与灵动岛倒计时；点击课前提醒通知也可一键开启。")
                }

                Section("节次时间") {
                    let span = "\(store.config.periods.first?.startText ?? "08:20")-\(store.config.periods.last?.endText ?? "22:30")"
                    NavigationLink { PeriodScheduleEditorView() } label: {
                        LabeledContent("每日节次", value: "\(store.config.periods.count) 节（\(span)）")
                    }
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

    private func windowText(_ m: Int) -> String {
        m < 60 ? "\(m) 分钟" : (m % 60 == 0 ? "\(m / 60) 小时" : "\(m / 60) 小时 \(m % 60) 分")
    }

    private func commit() {
        var c = store.config; c.semesterName = name.trimmed.isEmpty ? "当前学期" : name.trimmed
        c.startDate = SemesterConfig.mondayOfWeek(containing: startDate)
        c.totalWeeks = totalWeeks; c.reminderEnabled = remOn; c.reminderMinutesBefore = remMin
        Task { await store.updateConfig(c, in: modelContext) }
    }
}

// MARK: - 课表背景（纯色 / 渐变 / 本地图片）

enum ScheduleBackgroundStyle: Codable, Hashable, Sendable {
    case system
    case solid(hex: String)
    case gradient(id: String)
    case photo
}

struct ScheduleBackgroundConfig: Codable, Hashable, Sendable {
    var style: ScheduleBackgroundStyle = .system
    var dimOpacity: Double = 0.22
    var cardOpacity: Double = 0.88
    var isCustom: Bool { style != .system }
}

enum BackgroundPresets {
    static let gradients: [(id: String, name: String, hexes: [String])] = [
        ("mint-sky", "薄荷晴空", ["#CFF7E8", "#BFE3FF"]),
        ("peach-soda", "蜜桃汽水", ["#FFE3EC", "#FFF3D6"]),
        ("taro-milk", "香芋奶盖", ["#E9E2FF", "#FFDFF2"]),
        ("sea-salt", "海盐气泡", ["#D8F3FF", "#E4FFF5"]),
        ("sunset", "落日晚霞", ["#FFD9C0", "#FFC7DD"]),
        ("matcha", "抹茶拿铁", ["#E6F4D7", "#FFF8E1"]),
        ("night-lake", "夜湖", ["#1D2B53", "#2E4A7A"]),
        ("grape-night", "葡萄夜色", ["#2A1E4F", "#5B3A8E"])
    ]
    static let solids: [(name: String, hex: String)] = [
        ("奶白", "#FAF7F0"), ("雾蓝", "#EAF2FB"), ("薄荷", "#E7F8F1"), ("樱粉", "#FFF0F4"),
        ("柠檬", "#FFF9DB"), ("雾紫", "#F1EDFF"), ("深海", "#16233C"), ("墨绿", "#12332B")
    ]
    static func gradient(id: String) -> [String] { gradients.first { $0.id == id }?.hexes ?? gradients[0].hexes }
}

@MainActor
@Observable
final class BackgroundStore {
    static let shared = BackgroundStore()
    private(set) var config: ScheduleBackgroundConfig
    private(set) var photo: UIImage?
    private let key = "qingke.scheduleBackground.v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let cfg = try? JSONDecoder().decode(ScheduleBackgroundConfig.self, from: data) {
            config = cfg
        } else { config = ScheduleBackgroundConfig() }
        if config.style == .photo { photo = Self.loadPhoto() }
    }

    func update(_ cfg: ScheduleBackgroundConfig) {
        config = cfg
        if let data = try? JSONEncoder().encode(cfg) { UserDefaults.standard.set(data, forKey: key) }
    }

    func setPhoto(data: Data) {
        Task {
            let jpg = await Task.detached(priority: .userInitiated) {
                Self.downsample(data: data, maxPixel: 1600)?.jpegData(compressionQuality: 0.82)
            }.value
            guard let jpg, let img = UIImage(data: jpg) else { return }
            applyPhoto(img: img, jpg: jpg)
        }
    }

    private func applyPhoto(img: UIImage, jpg: Data) {
        let url = Self.photoURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? jpg.write(to: url, options: [.atomic])
        var u = url; var rv = URLResourceValues(); rv.isExcludedFromBackup = true
        try? u.setResourceValues(rv)
        photo = img
        var cfg = config; cfg.style = .photo; update(cfg)
    }

    static var photoURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("QingKeBackgrounds/current.jpg")
    }

    static func loadPhoto() -> UIImage? {
        guard let data = try? Data(contentsOf: photoURL) else { return nil }
        return downsample(data: data, maxPixel: 1600)
    }

    nonisolated static func downsample(data: Data, maxPixel: Int) -> UIImage? {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(data as CFData, opts as CFDictionary) else { return nil }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

struct ScheduleBackgroundView: View {
    let store: BackgroundStore
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            switch store.config.style {
            case .system:
                Color(.systemBackground)
            case .solid(let hex):
                Color(hex: hex)
            case .gradient(let id):
                LinearGradient(colors: BackgroundPresets.gradient(id: id).map { Color(hex: $0) },
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            case .photo:
                if let img = store.photo {
                    Image(uiImage: img).resizable().scaledToFill()
                } else { Color(.systemBackground) }
            }
            if scheme == .dark {
                Color.black.opacity(store.config.isCustom ? max(store.config.dimOpacity, 0.58) : 0)
            } else if store.config.isCustom {
                Color.white.opacity(store.config.dimOpacity)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - 节次时间编辑

struct PeriodScheduleEditorView: View {
    @Environment(ScheduleStore.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var draft: [PeriodTime] = []
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                Stepper("每日节数：\(draft.count) 节", value: Binding(
                    get: { draft.count },
                    set: { resize(to: $0) }
                ), in: 4...16)
            } footer: { Text("减少节数时，超出节次的课程不会被删除，但课表上可能显示不全，请谨慎。") }
            Section("每节起止时间") {
                ForEach(draft.indices, id: \.self) { i in
                    HStack(spacing: 6) {
                        Text("第 \(draft[i].period) 节").font(.subheadline.weight(.medium)).frame(width: 52, alignment: .leading)
                        DatePicker("", selection: timeBinding(i, start: true), displayedComponents: .hourAndMinute).labelsHidden()
                        Text("–").foregroundStyle(.secondary)
                        DatePicker("", selection: timeBinding(i, start: false), displayedComponents: .hourAndMinute).labelsHidden()
                        if overlapsNext(i) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                        }
                    }
                }
            }
            Section {
                Button("恢复默认作息") { draft = PeriodTime.defaultSchedule }
            }
        }
        .navigationTitle("节次时间").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    var fixed = draft.sorted { $0.startMinutes < $1.startMinutes }
                    for i in fixed.indices {
                        fixed[i].period = i + 1
                        if fixed[i].endMinutes <= fixed[i].startMinutes {
                            let e = min(fixed[i].startMinutes + 45, 23 * 60 + 55)
                            fixed[i].endHour = e / 60; fixed[i].endMinute = e % 60
                        }
                    }
                    var c = store.config; c.periods = fixed
                    Task { await store.updateConfig(c, in: modelContext); dismiss() }
                }.disabled(draft.isEmpty)
            }
        }
        .task { if !loaded { draft = store.config.periods; loaded = true } }
    }

    private func overlapsNext(_ i: Int) -> Bool {
        draft.indices.contains(i + 1) && draft[i].endMinutes > draft[i + 1].startMinutes
    }

    private func resize(to n: Int) {
        if n > draft.count {
            var last = draft.last ?? PeriodTime.defaultSchedule[0]
            while draft.count < n {
                let start = min(last.endMinutes + 10, 23 * 60)
                let end = min(start + 45, 23 * 60 + 55)
                let p = PeriodTime(period: draft.count + 1, startHour: start / 60, startMinute: start % 60,
                                   endHour: end / 60, endMinute: end % 60)
                draft.append(p); last = p
            }
        } else if n < draft.count {
            draft = Array(draft.prefix(n))
        }
    }

    private func timeBinding(_ i: Int, start: Bool) -> Binding<Date> {
        Binding(
            get: {
                let p = draft.indices.contains(i) ? draft[i] : PeriodTime.defaultSchedule[0]
                let mins = start ? p.startMinutes : p.endMinutes
                return Calendar.qingKe.date(bySettingHour: mins / 60, minute: mins % 60, second: 0, of: .now) ?? .now
            },
            set: { d in
                guard draft.indices.contains(i) else { return }
                let cal = Calendar.qingKe
                var mins = cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d)
                mins = min(max(mins, 6 * 60), 23 * 60 + 55)
                if start {
                    draft[i].startHour = mins / 60; draft[i].startMinute = mins % 60
                    if draft[i].endMinutes <= mins {
                        let e = min(mins + 45, 23 * 60 + 55)
                        draft[i].endHour = e / 60; draft[i].endMinute = e % 60
                    }
                } else {
                    if mins <= draft[i].startMinutes { mins = min(draft[i].startMinutes + 45, 23 * 60 + 55) }
                    draft[i].endHour = mins / 60; draft[i].endMinute = mins % 60
                }
            }
        )
    }
}

// MARK: - 背景选择

struct BackgroundPickerView: View {
    @State private var bg = BackgroundStore.shared
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        Form {
            Section("预览") {
                ZStack {
                    ScheduleBackgroundView(store: bg)
                    VStack(spacing: 6) {
                        ForEach(0..<3, id: \.self) { r in
                            HStack(spacing: 6) {
                                ForEach(0..<4, id: \.self) { c in
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(hex: CoursePalette.swatches[(r * 4 + c) % CoursePalette.swatches.count].hex).opacity(0.35))
                                        .frame(height: 26)
                                }
                            }
                        }
                    }.padding(10)
                }
                .frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 14))
                .listRowInsets(EdgeInsets())
            }
            Section("样式") {
                Button { set(.system) } label: { row("跟随系统", selected: bg.config.style == .system) }
                let isPhoto = bg.config.style == .photo
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    HStack { Text("从相册选择图片").foregroundStyle(.primary); Spacer(); if isPhoto { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) } }
                }
            }
            Section("青春渐变") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                    ForEach(BackgroundPresets.gradients, id: \.id) { g in
                        Button { set(.gradient(id: g.id)) } label: {
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(LinearGradient(colors: g.hexes.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(height: 44)
                                    .overlay { if bg.config.style == .gradient(id: g.id) { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2.5) } }
                                Text(g.name).font(.caption2).foregroundStyle(.primary)
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical, 4)
            }
            Section("纯色") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                    ForEach(BackgroundPresets.solids, id: \.hex) { s in
                        Button { set(.solid(hex: s.hex)) } label: {
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 10).fill(Color(hex: s.hex)).frame(height: 44)
                                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(
                                        bg.config.style == .solid(hex: s.hex) ? Color.accentColor : Color.secondary.opacity(0.25),
                                        lineWidth: bg.config.style == .solid(hex: s.hex) ? 2.5 : 0.6) }
                                Text(s.name).font(.caption2).foregroundStyle(.primary)
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical, 4)
            }
            if bg.config.isCustom {
                Section("可读性") {
                    sliderRow("遮罩强度", value: Binding(get: { bg.config.dimOpacity }, set: { var c = bg.config; c.dimOpacity = $0; bg.update(c) }), range: 0...0.6)
                    sliderRow("卡片不透明度", value: Binding(get: { bg.config.cardOpacity }, set: { var c = bg.config; c.cardOpacity = $0; bg.update(c) }), range: 0.65...1.0)
                }
            }
        }
        .navigationTitle("课表背景").navigationBarTitleDisplayMode(.inline)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { bg.setPhoto(data: data) }
                pickerItem = nil
            }
        }
    }

    private func set(_ style: ScheduleBackgroundStyle) { var c = bg.config; c.style = style; bg.update(c) }

    private func row(_ title: String, selected: Bool) -> some View {
        HStack { Text(title).foregroundStyle(.primary); Spacer(); if selected { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) } }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline)
            Slider(value: value, in: range)
        }
    }
}
