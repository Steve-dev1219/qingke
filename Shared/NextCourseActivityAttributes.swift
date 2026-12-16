import ActivityKit
import Foundation

/// 下一节课 Live Activity 的共享属性（App 与 Widget Extension 共用）
struct NextCourseActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var courseName: String
        var room: String
        var teacher: String
        var startDate: Date
        var endDate: Date
        var colorHex: String
        var occurrenceId: String?
        var nextCourseName: String?
        var nextCourseRoom: String?
        var nextCourseStart: Date?
    }
    var semesterName: String
}
