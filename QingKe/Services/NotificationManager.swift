import Foundation
import UserNotifications

/// 上课前提醒：排程未来 14 天内最多 60 条，变更后重排
@MainActor
final class NotificationManager {
    static let shared = NotificationManager()
    private let prefix = "qingke.course."
    static let categoryID = "COURSE_REMINDER"
    static let startLiveActionID = "START_LIVE_ACTIVITY"
    private init() { registerCategory() }

    func registerCategory() {
        let act = UNNotificationAction(identifier: Self.startLiveActionID, title: "开启灵动岛倒计时", options: [.foreground])
        let cat = UNNotificationCategory(identifier: Self.categoryID, actions: [act], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([cat])
    }

    func authorizationStatus() async -> UNAuthorizationStatus { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
    func requestAuthorization() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false }

    func clearScheduledCourseReminders() async {
        let c = UNUserNotificationCenter.current()
        let ids = await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        if !ids.isEmpty { c.removePendingNotificationRequests(withIdentifiers: ids) }
    }

    func reschedule(courses: [CourseDTO], config: SemesterConfig) async {
        await clearScheduledCourseReminders()
        guard config.reminderEnabled else { return }
        let st = await authorizationStatus()
        guard st == .authorized || st == .provisional || st == .ephemeral else { return }
        let c = UNUserNotificationCenter.current(), now = Date.now, lead = TimeInterval(config.reminderMinutesBefore * 60), cal = Calendar.qingKe
        var n = 0
        for x in ScheduleQuery.upcomingOccurrences(from: courses, from: now, days: 14, config: config) {
            guard n < 60 else { break }
            let fire = x.startDate.addingTimeInterval(-lead); guard fire > now else { continue }
            let ct = UNMutableNotificationContent()
            ct.title = "即将上课：\(x.course.name)"
            ct.subtitle = "\(x.course.room.isEmpty ? "未填教室" : x.course.room) · \(x.course.periodRangeText)"
            ct.body = "距上课还有 \(config.reminderMinutesBefore) 分钟\(x.course.teacher.isEmpty ? "" : "（\(x.course.teacher)）")"
            ct.sound = .default
            ct.categoryIdentifier = Self.categoryID
            ct.userInfo = ["action": "startLive"]
            let trig = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year,.month,.day,.hour,.minute,.second], from: fire), repeats: false)
            try? await c.add(UNNotificationRequest(identifier: "\(prefix)\(x.course.id.uuidString).\(Int(x.startDate.timeIntervalSince1970))", content: ct, trigger: trig))
            n += 1
        }
    }
}
