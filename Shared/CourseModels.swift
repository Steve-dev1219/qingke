import Foundation
import SwiftUI

enum WeekParity: String, Codable, CaseIterable, Sendable, Identifiable {
    case all, odd, even
    var id: String { rawValue }
    var displayName: String { self == .all ? "全周" : (self == .odd ? "单周" : "双周") }
    var shortLabel: String { self == .all ? "" : (self == .odd ? "单" : "双") }
    func matches(week: Int) -> Bool { self == .all || (self == .odd ? week % 2 == 1 : week % 2 == 0) }
}

struct PeriodTime: Codable, Hashable, Sendable, Identifiable {
    var id: Int { period }
    var period, startHour, startMinute, endHour, endMinute: Int
    var startText: String { String(format: "%02d:%02d", startHour, startMinute) }
    var endText: String { String(format: "%02d:%02d", endHour, endMinute) }
    var rangeText: String { "\(startText)-\(endText)" }
    var startMinutes: Int { startHour * 60 + startMinute }
    var endMinutes: Int { endHour * 60 + endMinute }

    func date(on day: Date, hour: Int, minute: Int, calendar: Calendar = .qingKe) -> Date? {
        var c = calendar.dateComponents([.year, .month, .day], from: day)
        c.hour = hour; c.minute = minute; c.second = 0
        return calendar.date(from: c)
    }
    func startDate(on day: Date, calendar: Calendar = .qingKe) -> Date? { date(on: day, hour: startHour, minute: startMinute, calendar: calendar) }
    func endDate(on day: Date, calendar: Calendar = .qingKe) -> Date? { date(on: day, hour: endHour, minute: endMinute, calendar: calendar) }

    static let defaultSchedule: [PeriodTime] = [
        (1,8,20,9,5),(2,9,15,10,0),(3,10,20,11,5),(4,11,15,12,0),
        (5,14,0,14,45),(6,14,55,15,40),(7,16,0,16,45),(8,16,55,17,40),
        (9,19,0,19,45),(10,19,55,20,40),(11,20,50,21,35),(12,21,45,22,30)
    ].map { PeriodTime(period: $0.0, startHour: $0.1, startMinute: $0.2, endHour: $0.3, endMinute: $0.4) }
}

enum CourseStatus: String, Codable, Sendable { case enrolled, pending
    var displayName: String { self == .enrolled ? "已选上" : "待筛选" }
}

struct CourseDTO: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var name, teacher, room, colorHex: String
    var weekday, startPeriod, endPeriod, startWeek, endWeek: Int
    var weekParity: WeekParity
    var note: String
    var isSample: Bool
    var status: CourseStatus = .enrolled
    var customWeeks: [Int]?

    init(
        id: UUID = UUID(), name: String, teacher: String = "", room: String = "",
        colorHex: String = CoursePalette.defaultHex, weekday: Int, startPeriod: Int, endPeriod: Int,
        startWeek: Int = 1, endWeek: Int = 16, weekParity: WeekParity = .all, note: String = "", isSample: Bool = false, status: CourseStatus = .enrolled,
        customWeeks: [Int]? = nil
    ) {
        self.id = id; self.name = name; self.teacher = teacher; self.room = room; self.colorHex = colorHex
        self.weekday = min(max(weekday, 1), 7)
        self.startPeriod = min(max(startPeriod, 1), 20); self.endPeriod = min(max(endPeriod, self.startPeriod), 20)
        self.startWeek = max(startWeek, 1); self.endWeek = max(endWeek, self.startWeek)
        self.weekParity = weekParity; self.note = note; self.isSample = isSample; self.status = status
        if let cw = customWeeks, !cw.isEmpty {
            let sorted = Array(Set(cw.filter { $0 >= 1 })).sorted()
            self.customWeeks = sorted.isEmpty ? nil : sorted
            if let lo = sorted.first, let hi = sorted.last { self.startWeek = lo; self.endWeek = hi }
        } else { self.customWeeks = nil }
    }

    var isAutoColor: Bool { colorHex.trimmed.isEmpty }
    var resolvedColorHex: String { isAutoColor ? CoursePalette.hex(forCourseName: name) : colorHex }

    func occurs(inWeek w: Int) -> Bool {
        if let cw = customWeeks, !cw.isEmpty { return cw.contains(w) }
        return w >= startWeek && w <= endWeek && weekParity.matches(week: w)
    }
    var periodRangeText: String { startPeriod == endPeriod ? "第\(startPeriod)节" : "第\(startPeriod)-\(endPeriod)节" }
    var weekRangeText: String {
        if let cw = customWeeks, !cw.isEmpty {
            var segs: [String] = []; var lo = cw[0]; var prev = cw[0]
            for w in cw.dropFirst() {
                if w == prev + 1 { prev = w } else { segs.append(lo == prev ? "\(lo)" : "\(lo)-\(prev)"); lo = w; prev = w }
            }
            segs.append(lo == prev ? "\(lo)" : "\(lo)-\(prev)")
            return segs.joined(separator: ",") + "周"
        }
        let base = startWeek == endWeek ? "第\(startWeek)周" : "\(startWeek)-\(endWeek)周"
        return weekParity == .all ? base : "\(base)(\(weekParity.displayName))"
    }
    var weekdayText: String { Self.weekdayName(weekday) }
    static func weekdayName(_ wd: Int) -> String { ["周一","周二","周三","周四","周五","周六","周日"][min(max(wd - 1, 0), 6)] }

    func clockRangeText(periods: [PeriodTime]) -> String {
        guard let s = periods.first(where: { $0.period == startPeriod }), let e = periods.first(where: { $0.period == endPeriod }) else { return periodRangeText }
        return "\(s.startText)-\(e.endText)"
    }
    func startDate(on day: Date, periods: [PeriodTime], calendar: Calendar = .qingKe) -> Date? { periods.first(where: { $0.period == startPeriod })?.startDate(on: day, calendar: calendar) }
    func endDate(on day: Date, periods: [PeriodTime], calendar: Calendar = .qingKe) -> Date? { periods.first(where: { $0.period == endPeriod })?.endDate(on: day, calendar: calendar) }
}

struct SemesterConfig: Codable, Hashable, Sendable {
    var semesterName: String
    var startDate: Date
    var totalWeeks: Int
    var periods: [PeriodTime]
    var reminderEnabled: Bool
    var reminderMinutesBefore: Int
    var autoLiveActivityEnabled: Bool?
    var liveActivityWindowHours: Int?
    var liveActivityWindowMinutes: Int?
    var effectiveLiveWindowMinutes: Int {
        if let m = liveActivityWindowMinutes { return min(max(m, 15), 240) }
        if let h = liveActivityWindowHours { return min(max(h * 60, 15), 240) }
        return 240
    }

    init(semesterName: String = "当前学期", startDate: Date = SemesterConfig.defaultStartDate(), totalWeeks: Int = 18, periods: [PeriodTime] = PeriodTime.defaultSchedule, reminderEnabled: Bool = true, reminderMinutesBefore: Int = 15) {
        self.semesterName = semesterName; self.startDate = SemesterConfig.mondayOfWeek(containing: startDate)
        self.totalWeeks = min(max(totalWeeks, 1), 30)
        self.periods = periods.isEmpty ? PeriodTime.defaultSchedule : periods.sorted { $0.period < $1.period }
        self.reminderEnabled = reminderEnabled; self.reminderMinutesBefore = min(max(reminderMinutesBefore, 5), 60)
    }

    static func defaultStartDate(reference: Date = .now, calendar: Calendar = .qingKe) -> Date {
        let m = mondayOfWeek(containing: reference, calendar: calendar)
        return calendar.date(byAdding: .weekOfYear, value: -4, to: m) ?? m
    }
    static func mondayOfWeek(containing date: Date, calendar: Calendar = .qingKe) -> Date {
        let d = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -(isoWeekday(for: d, calendar: calendar) - 1), to: d) ?? d
    }
    static func isoWeekday(for date: Date, calendar: Calendar = .qingKe) -> Int { let w = calendar.component(.weekday, from: date); return w == 1 ? 7 : w - 1 }
    func rawWeek(on date: Date = .now, calendar: Calendar = .qingKe) -> Int {
        let s = calendar.startOfDay(for: Self.mondayOfWeek(containing: startDate, calendar: calendar))
        let days = calendar.dateComponents([.day], from: s, to: calendar.startOfDay(for: date)).day ?? 0
        return days >= 0 ? (days / 7) + 1 : ((days + 1) / 7)
    }
    func currentWeek(on date: Date = .now, calendar: Calendar = .qingKe) -> Int { min(max(rawWeek(on: date, calendar: calendar), 1), totalWeeks) }
    func weekStatusText(on date: Date = .now, calendar: Calendar = .qingKe) -> String {
        let w = rawWeek(on: date, calendar: calendar)
        return w < 1 ? "未开学" : (w > totalWeeks ? "已结课" : "第 \(w) 周")
    }
    func weekDates(for week: Int, calendar: Calendar = .qingKe) -> [Date] {
        let b = Self.mondayOfWeek(containing: startDate, calendar: calendar)
        let ws = calendar.date(byAdding: .day, value: (week - 1) * 7, to: b) ?? b
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: ws) }
    }
}

struct ScheduledOccurrence: Hashable, Sendable, Identifiable {
    var id: String { "\(course.id.uuidString)-\(Int(startDate.timeIntervalSince1970))" }
    var course: CourseDTO
    var startDate, endDate: Date
    var weekNumber: Int
    func isOngoing(at now: Date) -> Bool { now >= startDate && now < endDate }
    func isFinished(at now: Date) -> Bool { now >= endDate }
    func minutesUntilStart(from now: Date) -> Int { max(0, Int(ceil(startDate.timeIntervalSince(now) / 60))) }
    func minutesUntilEnd(from now: Date) -> Int { max(0, Int(ceil(endDate.timeIntervalSince(now) / 60))) }
}

struct ScheduleSnapshot: Codable, Sendable {
    var updatedAt: Date = .now; var config: SemesterConfig = SemesterConfig(); var courses: [CourseDTO] = []
}

enum ScheduleQuery: Sendable {
    static func courses(from all: [CourseDTO], on date: Date, config: SemesterConfig, calendar: Calendar = .qingKe) -> [ScheduledOccurrence] {
        let wk = config.rawWeek(on: date, calendar: calendar); guard (1...config.totalWeeks).contains(wk) else { return [] }
        let wd = SemesterConfig.isoWeekday(for: date, calendar: calendar)
        return all.filter { $0.status == .enrolled && $0.weekday == wd && $0.occurs(inWeek: wk) }
            .sorted { $0.startPeriod != $1.startPeriod ? $0.startPeriod < $1.startPeriod : $0.name < $1.name }
            .compactMap { c in
                guard let s = c.startDate(on: date, periods: config.periods, calendar: calendar), let e = c.endDate(on: date, periods: config.periods, calendar: calendar) else { return nil }
                return ScheduledOccurrence(course: c, startDate: s, endDate: e, weekNumber: wk)
            }
    }
    static func courses(from all: [CourseDTO], inWeek week: Int) -> [CourseDTO] {
        all.filter { $0.status == .enrolled && $0.occurs(inWeek: week) }.sorted { $0.weekday != $1.weekday ? $0.weekday < $1.weekday : $0.startPeriod < $1.startPeriod }
    }
    static func currentOrNextOccurrence(from all: [CourseDTO], at now: Date = .now, config: SemesterConfig, horizonDays: Int = 14, calendar: Calendar = .qingKe) -> ScheduledOccurrence? {
        let sd = calendar.startOfDay(for: now)
        for off in 0..<max(horizonDays, 1) {
            if let d = calendar.date(byAdding: .day, value: off, to: sd), let hit = courses(from: all, on: d, config: config, calendar: calendar).first(where: { $0.endDate > now }) { return hit }
        }
        return nil
    }
    static func upcomingOccurrences(from all: [CourseDTO], from now: Date = .now, days: Int = 14, config: SemesterConfig, calendar: Calendar = .qingKe) -> [ScheduledOccurrence] {
        let sd = calendar.startOfDay(for: now)
        return (0..<max(days, 1)).compactMap { calendar.date(byAdding: .day, value: $0, to: sd) }
            .flatMap { courses(from: all, on: $0, config: config, calendar: calendar).filter { $0.startDate > now } }
            .sorted { $0.startDate < $1.startDate }
    }
}

enum CoursePalette: Sendable {
    struct Swatch: Hashable, Sendable, Identifiable { var id: String { hex }; let name, hex: String }
    static let defaultHex = "#2E9BFF"
    static let swatches: [Swatch] = [
        ("海盐蓝","#2E9BFF"),("薄荷青","#12B5A5"),("香芋紫","#8B7CF6"),("蜜桃粉","#FF7AA8"),("西柚橙","#FF8A3D"),
        ("柠黄绿","#7BC950"),("晴空蓝","#3E7BFA"),("湖水青","#22A8D8"),("珊瑚红","#FF5C6C"),("葡萄紫","#A259E6"),
        ("奶油金","#F2A93B"),("莓果粉","#E754A8")
    ].map { Swatch(name: $0.0, hex: $0.1) }
    static func hex(forCourseName name: String) -> String {
        var h: UInt64 = 5381; for s in name.unicodeScalars { h = ((h << 5) &+ h) &+ UInt64(s.value) }
        return swatches[Int(h % UInt64(swatches.count))].hex
    }
}

extension String { var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }

extension Calendar {
    static let qingKe: Calendar = { var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; c.locale = Locale(identifier: "zh_CN"); c.timeZone = .autoupdatingCurrent; return c }()
}

extension Color {
    static func rgbComponents(hex: String) -> (Double, Double, Double) {
        if hex.trimmingCharacters(in: .whitespaces).isEmpty { return rgbComponents(hex: CoursePalette.defaultHex) }
        var v: UInt64 = 0
        for ch in hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted).utf8 {
            v <<= 4
            switch ch { case 48...57: v |= UInt64(ch - 48); case 65...70: v |= UInt64(ch - 55); case 97...102: v |= UInt64(ch - 87); default: break }
        }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
    init(hex: String) {
        let (r, g, b) = Self.rgbComponents(hex: hex)
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
    static func courseSurface(hex: String, colorScheme: ColorScheme) -> Color { Color(hex: hex).opacity(colorScheme == .dark ? 0.24 : 0.12) }
    static func courseBorder(hex: String, colorScheme: ColorScheme) -> Color { Color(hex: hex).opacity(colorScheme == .dark ? 0.45 : 0.28) }
    static func courseAccent(hex: String, colorScheme: ColorScheme) -> Color {
        let (r, g, b) = rgbComponents(hex: hex)
        let f: (Double) -> Double = colorScheme == .dark ? { $0 + (1 - $0) * 0.45 } : { $0 * 0.74 }
        return Color(.sRGB, red: f(r), green: f(g), blue: f(b), opacity: 1)
    }
}

enum SampleSchedule: Sendable {
    static let sampleCourses: [CourseDTO] = [
        .init(name: "飞行原理", teacher: "张建国", room: "天府教A-302", colorHex: "#2563EB", weekday: 1, startPeriod: 1, endPeriod: 2, note: "示例", isSample: true),
        .init(name: "大学英语", teacher: "李明月", room: "天府教B-205", colorHex: "#0D9488", weekday: 1, startPeriod: 5, endPeriod: 6, note: "示例", isSample: true),
        .init(name: "航空气象", teacher: "陈志远", room: "天府教A-410", colorHex: "#0284C7", weekday: 2, startPeriod: 3, endPeriod: 4, note: "示例", isSample: true),
        .init(name: "高等数学", teacher: "王素琴", room: "天府教C-108", colorHex: "#4F46E5", weekday: 2, startPeriod: 5, endPeriod: 6, endWeek: 18, note: "示例", isSample: true),
        .init(name: "空中交通管理", teacher: "周航", room: "模拟楼-201", colorHex: "#7C3AED", weekday: 3, startPeriod: 1, endPeriod: 2, note: "示例", isSample: true),
        .init(name: "民航法规", teacher: "刘思齐", room: "天府教B-312", colorHex: "#D97706", weekday: 3, startPeriod: 7, endPeriod: 8, endWeek: 15, weekParity: .odd, note: "示例(单)", isSample: true),
        .init(name: "飞机结构系统", teacher: "赵卫东", room: "实训楼-104", colorHex: "#EA580C", weekday: 4, startPeriod: 1, endPeriod: 3, note: "示例", isSample: true),
        .init(name: "飞行性能计划", teacher: "吴启明", room: "天府教A-208", colorHex: "#E11D48", weekday: 5, startPeriod: 5, endPeriod: 6, startWeek: 2, weekParity: .even, note: "示例(双)", isSample: true)
    ]
}
