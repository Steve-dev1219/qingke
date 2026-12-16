import ActivityKit
import BackgroundTasks
import Foundation

/// 灵动岛 / 锁屏 Live Activity：显示下一节课倒计时与教室
/// 免费侧载无 APNs Push-to-Start，后台不能静默启动；靠前台自动预启动 + 通知一键开启。
@MainActor
enum LiveActivityManager {
    static var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }
    static let dismissTaskID = "com.cook.qingke.dismissLiveActivity"

    /// 上课后请系统后台唤醒一次自动关岛（时间由系统调度，允许延迟）
    static func scheduleAutoDismiss(after startDate: Date) {
        let req = BGAppRefreshTaskRequest(identifier: dismissTaskID)
        req.earliestBeginDate = max(startDate, Date.now.addingTimeInterval(60))
        try? BGTaskScheduler.shared.submit(req)
    }

    static func endExpiredActivities() async {
        for a in Activity<NextCourseActivityAttributes>.activities
        where a.content.state.startDate <= .now {
            programmaticallyEndedIDs.insert(a.id)
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }
    private static let dismissedKey = "qingke.liveActivity.dismissedOccurrence"
    private static var syncing = false
    private static var pending: ([CourseDTO], SemesterConfig)?
    private static var observedIDs: Set<String> = []
    private static var programmaticallyEndedIDs: Set<String> = []

    static func state(for o: ScheduledOccurrence, next: ScheduledOccurrence?) -> NextCourseActivityAttributes.ContentState {
        .init(courseName: o.course.name, room: o.course.room, teacher: o.course.teacher,
              startDate: o.startDate, endDate: o.endDate, colorHex: o.course.resolvedColorHex,
              occurrenceId: o.id,
              nextCourseName: next?.course.name, nextCourseRoom: next?.course.room,
              nextCourseStart: next?.startDate)
    }

    static func start(for occurrence: ScheduledOccurrence, semesterName: String, next: ScheduledOccurrence? = nil) {
        guard isAvailable else { return }
        UserDefaults.standard.removeObject(forKey: dismissedKey)
        let st = state(for: occurrence, next: next)
        Task {
            await endAll()
            let content = ActivityContent(state: st, staleDate: occurrence.startDate, relevanceScore: 0)
            if let act = try? Activity.request(attributes: NextCourseActivityAttributes(semesterName: semesterName),
                                               content: content, pushType: nil) {
                observeDismissal(activityID: act.id, occurrenceID: occurrence.id)
                scheduleAutoDismiss(after: occurrence.startDate)
            }
        }
    }

    /// 监听用户划掉活动（按 activity.id 去重；程序主动 end 的不记 dismissed）
    private static func observeDismissal(activityID: String, occurrenceID: String) {
        guard !observedIDs.contains(activityID) else { return }
        observedIDs.insert(activityID)
        Task.detached {
            for a in Activity<NextCourseActivityAttributes>.activities where a.id == activityID {
                for await s in a.activityStateUpdates where s == .dismissed {
                    await MainActor.run {
                        if !programmaticallyEndedIDs.contains(activityID) {
                            UserDefaults.standard.set(occurrenceID, forKey: dismissedKey)
                        }
                        observedIDs.remove(activityID)
                        programmaticallyEndedIDs.remove(activityID)
                    }
                }
            }
        }
    }

    /// 前台自动同步：窗口内有课则预启动/更新，无课则结束。并发调用走 pending 合并，不吞最新请求。
    static func autoSync(courses: [CourseDTO], config: SemesterConfig) {
        guard isAvailable else { return }
        if syncing { pending = (courses, config); return }
        syncing = true
        var job: ([CourseDTO], SemesterConfig)? = (courses, config)
        while let (cs, cfg) = job {
            performSync(courses: cs, config: cfg)
            job = pending; pending = nil
        }
        syncing = false
    }

    private static func performSync(courses: [CourseDTO], config: SemesterConfig) {
        guard config.autoLiveActivityEnabled ?? true else {
            Task { await endAll() }
            return
        }
        let now = Date.now
        let window = TimeInterval(config.effectiveLiveWindowMinutes * 60)
        guard let occ = ScheduleQuery.currentOrNextOccurrence(from: courses, at: now, config: config, horizonDays: 1),
              occ.startDate.timeIntervalSince(now) <= window else {
            Task { await endAll() }
            return
        }
        if now > occ.startDate {
            // 已上课超过 5 分钟：结束本节活动；下一节在窗口内则直接切过去
            if let nxt = ScheduleQuery.upcomingOccurrences(from: courses, from: occ.endDate, days: 1, config: config).first,
               nxt.startDate.timeIntervalSince(now) <= window {
                start(for: nxt, semesterName: config.semesterName)
            } else {
                Task { await endAll() }
            }
            return
        }
        let existing = Activity<NextCourseActivityAttributes>.activities
        if UserDefaults.standard.string(forKey: dismissedKey) == occ.id, existing.isEmpty { return }
        let next = ScheduleQuery.upcomingOccurrences(from: courses, from: occ.endDate, days: 1, config: config).first
        let st = state(for: occ, next: next)
        if let cur = existing.first {
            observeDismissal(activityID: cur.id, occurrenceID: occ.id)
            if cur.content.state == st, existing.count == 1 { return }
            // agy 修法：detached 只捕获 Sendable 值，在非隔离上下文重新取 activities
            let keepID = cur.id
            let staleDate = occ.startDate
            let sameOccurrence = cur.content.state.occurrenceId == st.occurrenceId
            if sameOccurrence {
                Task.detached {
                    let content = ActivityContent(state: st, staleDate: staleDate, relevanceScore: 0)
                    for a in Activity<NextCourseActivityAttributes>.activities {
                        if a.id == keepID { await a.update(content) }
                        else { await a.end(nil, dismissalPolicy: .immediate) }
                    }
                }
                return
            }
        }
        start(for: occ, semesterName: config.semesterName, next: next)
    }

    static func endAll() async {
        for activity in Activity<NextCourseActivityAttributes>.activities {
            programmaticallyEndedIDs.insert(activity.id)
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
