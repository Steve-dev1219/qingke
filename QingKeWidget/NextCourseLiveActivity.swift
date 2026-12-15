import ActivityKit
import SwiftUI
import WidgetKit

/// 下一节课 Live Activity：锁屏 + 灵动岛（compact / minimal / expanded）
struct NextCourseLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NextCourseActivityAttributes.self) { context in
            // 锁屏 / 横幅呈现
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(hex: context.state.colorHex))
                    .frame(width: 5)
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.state.courseName).font(.headline).lineLimit(1)
                    Text([context.state.room, context.state.teacher].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(context.state.startDate, style: .time).font(.headline.monospacedDigit())
                    Text("距上课 \(context.state.startDate, style: .relative)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .activityBackgroundTint(Color(.systemBackground).opacity(0.85))
            .widgetURL(URL(string: "qingke://today"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.room.isEmpty ? "教室待定" : context.state.room, systemImage: "mappin.and.ellipse")
                        .font(.subheadline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.startDate, style: .time).font(.headline.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.courseName).font(.headline).lineLimit(1)
                        Spacer()
                        Text("距上课 \(context.state.startDate, style: .relative)")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(Color(hex: context.state.colorHex))
            } compactTrailing: {
                Text(context.state.startDate, style: .relative)
                    .font(.caption.monospacedDigit()).frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(Color(hex: context.state.colorHex))
            }
            .widgetURL(URL(string: "qingke://today"))
            .keylineTint(Color(hex: context.state.colorHex))
        }
    }
}
