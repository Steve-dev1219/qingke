import ActivityKit
import Foundation

/// 灵动岛 / 锁屏 Live Activity：显示下一节课倒计时与教室
/// 免费侧载无 APNs Push-to-Start，后台不能静默启动；靠前台自动预启动 + 通知一键开启。
@MainActor
enum LiveActivityManager {
    static var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    static func state(for o: ScheduledOccurrence, next: ScheduledOccurrence?) -> NextCourseActivityAttributes.ContentState {
        .init(courseName: o.course.name, room: o.course.room, teacher: o.course.teacher,
              startDate: o.startDate, endDate: o.endDate, colorHex: o.course.colorHex,
              occurrenceId: o.id,
              nextCourseName: next?.course.name, nextCourseRoom: next?.course.room,
              nextCourseStart: next?.startDate)
    }

    static func start(for occurrence: ScheduledOccurrence, semesterName: String, next: ScheduledOccurrence? = nil) {
        guard isAvailable else { return }
        let st = state(for: occurrence, next: next)
        Task {
            await endAll()
            let content = ActivityContent(state: st, staleDate: occurrence.endDate)
            if let act = try? Activity.request(attributes: NextCourseActivityAttributes(semesterName: semesterName),
                                               content: content, pushType: nil) {
                Task {
                    for await st in act.activityStateUpdates where st == .dismissed {
                        UserDefaults.standard.set(occurrence.id, forKey: dismissedKey)
                    }
                }
            }
        }
    }

    /// 前台自动同步：窗口内有课则预启动/更新，无课则结束。由 syncAll 与 scenePhase 触发。
    private static var syncing = false
    private static let dismissedKey = "qingke.liveActivity.dismissedOccurrence"

    static func autoSync(courses: [CourseDTO], config: SemesterConfig) {
        guard isAvailable, config.autoLiveActivityEnabled ?? true, !syncing else { return }
        syncing = true
        defer { syncing = false }
        let now = Date.now
        let window = TimeInterval((config.liveActivityWindowHours ?? 4) * 3600)
        guard let occ = ScheduleQuery.currentOrNextOccurrence(from: courses, at: now, config: config, horizonDays: 1),
              occ.startDate.timeIntervalSince(now) <= window else {
            Task { await endAll() }
            return
        }
        if UserDefaults.standard.string(forKey: dismissedKey) == occ.id,
           Activity<NextCourseActivityAttributes>.activities.isEmpty { return }
        let next = ScheduleQuery.upcomingOccurrences(from: courses, from: occ.endDate, days: 1, config: config).first
        let st = state(for: occ, next: next)
        let existing = Activity<NextCourseActivityAttributes>.activities
        if existing.count > 1 {
            Task { for a in existing.dropFirst() { await a.end(nil, dismissalPolicy: .immediate) } }
        }
        if let cur = existing.first {
            if cur.content.state == st { return }
            if cur.content.state.occurrenceId == st.occurrenceId {
                Task { await cur.update(ActivityContent(state: st, staleDate: occ.endDate)) }
                return
            }
        }
        start(for: occ, semesterName: config.semesterName, next: next)
    }

    static func endAll() async {
        for activity in Activity<NextCourseActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
