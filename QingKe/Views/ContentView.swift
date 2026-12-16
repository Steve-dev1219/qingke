import SwiftData
import SwiftUI

/// 四页签根视图（采用系统 Liquid Glass 标签栏）
struct ContentView: View {
    @Environment(ScheduleStore.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var s = store
        TabView(selection: $s.selectedTab) {
            Tab("今日", systemImage: "sun.max.fill", value: AppTab.today) { TodayView() }
            Tab("课表", systemImage: "tablecells.fill", value: AppTab.week) { WeekView() }
            Tab("导入", systemImage: "square.and.arrow.down.fill", value: AppTab.importSchedule) { ImportView() }
            Tab("设置", systemImage: "gearshape.fill", value: AppTab.settings) { SettingsView() }
        }
        .task {
            NotificationDelegate.shared.onStartLive = { Task { await store.syncAll(from: modelContext) } }
            await store.seedSampleIfNeeded(in: modelContext)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.syncAll(from: modelContext) } }
        }
        .onOpenURL { store.handleDeepLink($0) }
    }
}
