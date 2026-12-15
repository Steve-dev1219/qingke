import ActivityKit
import Foundation

/// 灵动岛 / 锁屏 Live Activity：显示下一节课倒计时与教室
@MainActor
enum LiveActivityManager {
    static var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    static func start(for occurrence: ScheduledOccurrence, semesterName: String) {
        guard isAvailable else { return }
        Task { await endAll() }
        let state = NextCourseActivityAttributes.ContentState(
            courseName: occurrence.course.name,
            room: occurrence.course.room,
            teacher: occurrence.course.teacher,
            startDate: occurrence.startDate,
            endDate: occurrence.endDate,
            colorHex: occurrence.course.colorHex
        )
        let content = ActivityContent(state: state, staleDate: occurrence.endDate)
        _ = try? Activity.request(
            attributes: NextCourseActivityAttributes(semesterName: semesterName),
            content: content,
            pushType: nil
        )
    }

    static func endAll() async {
        for activity in Activity<NextCourseActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
