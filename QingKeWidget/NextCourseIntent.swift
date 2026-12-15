import AppIntents
import Foundation

/// App Intents：Siri/快捷指令查下节课
struct NextCourseIntent: AppIntent {
    static let title: LocalizedStringResource = "查询下一节课"
    static let description: IntentDescription? = IntentDescription("读取清课中当前或下一节课程时间与教室。")

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let now = Date.now, s = SharedStore.loadSnapshot()
        let msg: String
        if let x = ScheduleQuery.currentOrNextOccurrence(from: s.courses, at: now, config: s.config) {
            let clk = x.course.clockRangeText(periods: s.config.periods), rm = x.course.room.isEmpty ? "未填教室" : x.course.room
            if x.isOngoing(at: now) { msg = "正在上「\(x.course.name)」，\(rm)，距下课约\(x.minutesUntilEnd(from: now))分钟（\(clk)）。" }
            else if Calendar.qingKe.isDate(x.startDate, inSameDayAs: now) { msg = "下节今天\(clk)「\(x.course.name)」，\(rm)，还有约\(x.minutesUntilStart(from: now))分钟。" }
            else { msg = "近期首节\(Calendar.qingKe.isDateInTomorrow(x.startDate) ? "明天" : x.course.weekdayText)\(clk)「\(x.course.name)」，\(rm)。" }
        } else { msg = "未来 14 天内暂无课程。" }
        return .result(value: msg, dialog: IntentDialog("\(msg)"))
    }
}

#if !QINGKE_WIDGET
struct QingKeAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        [AppShortcut(intent: NextCourseIntent(), phrases: ["用\(.applicationName)查下一节课", "在\(.applicationName)查看下节课"], shortTitle: "下一节课", systemImageName: "calendar.badge.clock")]
    }
}
#endif
