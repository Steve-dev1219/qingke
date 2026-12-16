import SwiftData
import SwiftUI
import UserNotifications

/// 课前通知点击 / 快捷按钮：进前台后立刻为下一节课开启灵动岛
@MainActor
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    var onStartLive: (@MainActor () -> Void)?
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { self.onStartLive?() }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@main
struct QingKeApp: App {
    @State private var store = ScheduleStore()
    @AppStorage("qingke.appearance") private var appearance = "system"
    private let modelContainer: ModelContainer?

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        _ = NotificationManager.shared
        let schema = Schema([CourseRecord.self])
        // 依次尝试：App Group 共享容器 → 本地容器 → 内存容器；全部失败则显示错误页，绝不崩溃
        modelContainer =
            (SharedStore.isAppGroupAvailable ? (try? ModelContainer(for: schema, configurations: [ModelConfiguration("QingKe", schema: schema, groupContainer: .identifier(SharedStore.appGroupID))])) : nil)
            ?? (try? ModelContainer(for: schema, configurations: [ModelConfiguration("QingKeLocal", schema: schema)]))
            ?? (try? ModelContainer(for: schema, configurations: [ModelConfiguration("QingKeMemory", schema: schema, isStoredInMemoryOnly: true)]))
    }

    var body: some Scene {
        WindowGroup {
            if let modelContainer {
                ContentView().environment(store).modelContainer(modelContainer).preferredColorScheme(appearance == "dark" ? .dark : (appearance == "light" ? .light : nil))
            } else {
                ContentUnavailableView("数据初始化失败", systemImage: "exclamationmark.triangle",
                    description: Text("无法打开本地数据库，请重启 App；若仍失败，请在系统设置中检查存储空间。"))
            }
        }
        .backgroundTask(.appRefresh(LiveActivityManager.dismissTaskID)) {
            await LiveActivityManager.endExpiredActivities()
        }
    }
}
