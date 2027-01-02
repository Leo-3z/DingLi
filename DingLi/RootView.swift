import SwiftUI
import UIKit

private enum AppTab: Hashable {
    case today
    case calendar
    case agent
    case sources
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: AppTab = .today

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                TodayView {
                    selectedTab = .sources
                }
            }
            .tabItem {
                Label("今天", systemImage: "calendar.day.timeline.left")
            }
            .tag(AppTab.today)

            NavigationStack {
                CalendarMonthView()
            }
            .tabItem {
                Label("月历", systemImage: "calendar")
            }
            .tag(AppTab.calendar)

            NavigationStack {
                AgentView(model: model)
            }
            .tabItem {
                Label("Agent", systemImage: "sparkles")
            }
            .tag(AppTab.agent)

            NavigationStack {
                SourcesView()
            }
            .tabItem {
                Label("设置", systemImage: "gearshape")
            }
            .tag(AppTab.sources)
        }
        .tint(AppTheme.primary)
        .sheet(item: $model.selectedEvent) { event in
            EventDetailView(event: event)
                .environmentObject(model)
        }
        .sheet(item: $model.selectedShift) { shift in
            ShiftDetailView(shift: shift)
                .environmentObject(model)
        }
        .sheet(isPresented: $model.isShowingDingTalkSetup) {
            DingTalkSetupView()
                .environmentObject(model)
        }
        .sheet(isPresented: $model.isShowingShiftSetup) {
            DingTalkShiftSetupView()
                .environmentObject(model)
        }
        .sheet(isPresented: $model.isShowingShiftOCRImport) {
            ShiftOCRImportView()
                .environmentObject(model)
        }
        .alert(
            "提示",
            isPresented: Binding(
                get: {
                    model.actionMessage != nil &&
                        model.selectedEvent == nil &&
                        model.selectedShift == nil
                },
                set: { isPresented in
                    if !isPresented {
                        model.actionMessage = nil
                    }
                }
            )
        ) {
            Button("好") {
                model.actionMessage = nil
            }
        } message: {
            Text(model.actionMessage ?? "")
        }
        .onOpenURL(perform: handleDeepLink)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            if model.refreshToday() {
                Task { await model.sync(force: true) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            if model.refreshToday() {
                Task { await model.sync(force: true) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .dingLiOpenDateFromNotification)) { notification in
            guard let userInfo = notification.userInfo,
                  let date = ShiftNotificationDeepLink.date(
                    from: userInfo,
                    calendar: model.calendar
                  ) else {
                return
            }
            model.openDate(date)
            selectedTab = .today
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                let didChangeDay = model.refreshToday()
                Task { await model.sync(force: didChangeDay) }
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if !Task.isCancelled {
                    if model.refreshToday() {
                        Task { await model.sync(force: true) }
                    }
                }
            }
        }
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme == SharedConfig.deepLinkScheme else {
            return
        }
        switch url.host {
        case "today":
            model.openToday()
            selectedTab = .today
        case "calendar":
            selectedTab = .calendar
        case "sources", "settings":
            selectedTab = .sources
        case "event":
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let id = components?.queryItems?.first(where: { $0.name == "id" })?.value
            if let id, let event = model.event(withID: id) {
                model.selectedDate = event.start
                model.displayedMonth = event.start
                selectedTab = .today
                model.selectedEvent = event
            } else {
                selectedTab = .today
            }
        default:
            break
        }
    }
}
