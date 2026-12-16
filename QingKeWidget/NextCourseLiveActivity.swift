import ActivityKit
import SwiftUI
import WidgetKit

/// 下一节课 Live Activity：锁屏 + 灵动岛（compact / minimal / expanded）
/// 倒计时用系统 timerInterval 原生刷新：compact 总分钟格式（65:00 / 59:12）不截断
struct NextCourseLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NextCourseActivityAttributes.self) { context in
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
                    if context.state.startDate > .now {
                        Text(context.state.startDate, style: .time).font(.headline.monospacedDigit())
                        HStack(spacing: 3) {
                            Text("距上课")
                            CountdownText(target: context.state.startDate, showsHours: true)
                        }.font(.caption).foregroundStyle(.secondary)
                    } else if context.state.endDate > .now {
                        Text(context.state.endDate, style: .time).font(.headline.monospacedDigit())
                        HStack(spacing: 3) {
                            Text("距下课")
                            CountdownText(target: context.state.endDate, showsHours: true)
                        }.font(.caption).foregroundStyle(.secondary)
                    } else if let nn = context.state.nextCourseName {
                        Text("已下课").font(.headline)
                        Text("下一节 \(nn)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text("已下课").font(.headline)
                    }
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
                        if context.state.startDate > .now {
                            HStack(spacing: 3) {
                                Text("距上课")
                                CountdownText(target: context.state.startDate, showsHours: true)
                            }.font(.subheadline).foregroundStyle(.secondary)
                        } else if context.state.endDate > .now {
                            HStack(spacing: 3) {
                                Text("距下课")
                                CountdownText(target: context.state.endDate, showsHours: true)
                            }.font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(Color(hex: context.state.colorHex))
            } compactTrailing: {
                if context.state.endDate <= .now {
                    Text("已下课").font(.caption.weight(.semibold)).frame(width: 46, alignment: .center).padding(.trailing, 2)
                } else if context.isStale || context.state.startDate <= .now {
                    Text("已上课").font(.caption.weight(.semibold)).frame(width: 46, alignment: .center).padding(.trailing, 2)
                } else {
                    CountdownText(target: context.state.startDate, showsHours: false)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: 46, alignment: .center)
                    .padding(.trailing, 2)
                }
            } minimal: {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(Color(hex: context.state.colorHex))
            }
            .widgetURL(URL(string: "qingke://today"))
            .keylineTint(Color(hex: context.state.colorHex))
        }
    }
}

private struct CountdownText: View {
    let target: Date
    let showsHours: Bool
    var body: some View {
        if target > .now {
            Text(timerInterval: Date.now...target, countsDown: true, showsHours: showsHours)
                .monospacedDigit()
        } else {
            Text("0:00").monospacedDigit()
        }
    }
}
