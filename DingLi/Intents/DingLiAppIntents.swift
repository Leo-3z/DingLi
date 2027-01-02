import AppIntents
import Foundation

struct QueryTodayShiftIntent: AppIntent {
    static var title: LocalizedStringResource = "查询今天的排班"
    static var description = IntentDescription("从钉历已同步的本地数据中查询今天的排班。")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: SiriQueryAnswer.make { $0.todayShiftAnswer() })
    }
}

struct QueryTomorrowShiftIntent: AppIntent {
    static var title: LocalizedStringResource = "查询明天的排班"
    static var description = IntentDescription("从钉历已同步的本地数据中查询明天的排班。")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: SiriQueryAnswer.make { $0.tomorrowShiftAnswer() })
    }
}

struct QueryShiftByDateIntent: AppIntent {
    static var title: LocalizedStringResource = "查询指定日期的排班"
    static var description = IntentDescription("查询钉历中某个指定日期的排班。")
    static var openAppWhenRun = false

    @Parameter(title: "日期", description: "要查询排班的日期")
    var date: Date

    init() {}

    init(date: Date) {
        self.date = date
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let date = self.date
        return .result(
            dialog: SiriQueryAnswer.make { $0.shiftAnswer(for: date) }
        )
    }
}

struct QueryTodayEventsIntent: AppIntent {
    static var title: LocalizedStringResource = "查询今天的日程"
    static var description = IntentDescription("从钉历已同步的本地数据中查询今天的日程。")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: SiriQueryAnswer.make { $0.todayEventsAnswer() })
    }
}

struct QueryEventsByDateIntent: AppIntent {
    static var title: LocalizedStringResource = "查询指定日期的日程"
    static var description = IntentDescription("查询钉历中某个指定日期的日程。")
    static var openAppWhenRun = false

    @Parameter(title: "日期", description: "要查询日程的日期")
    var date: Date

    init() {}

    init(date: Date) {
        self.date = date
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let date = self.date
        return .result(
            dialog: SiriQueryAnswer.make { $0.eventsAnswer(for: date) }
        )
    }
}

struct QueryNextRestDayIntent: AppIntent {
    static var title: LocalizedStringResource = "查询下一个休息日"
    static var description = IntentDescription("从钉历已同步的排班中查找下一个休息日。")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: SiriQueryAnswer.make { $0.nextRestDayAnswer() })
    }
}

struct QueryWeekShiftsIntent: AppIntent {
    static var title: LocalizedStringResource = "查询本周排班"
    static var description = IntentDescription("查询钉历中本周已经同步的排班。")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: SiriQueryAnswer.make { $0.thisWeekShiftsAnswer() })
    }
}

enum SiriQueryAnswer {
    static func make(
        _ handler: (CalendarVoiceQueryService) -> String
    ) -> IntentDialog {
        let store = SharedStore.shared
        let settings = store.loadSettings()
        let calendar = Calendar.dingLi(
            firstWeekday: settings.weekStartsOnMonday ? 2 : 1
        )
        let service = CalendarVoiceQueryService(
            snapshot: store.loadFinalSnapshot(calendar: calendar),
            calendar: calendar,
            now: Date()
        )
        let answer = handler(service)
        return IntentDialog("\(answer)")
    }
}

struct DingLiAppShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor = .teal

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: QueryTodayShiftIntent(),
            phrases: [
                "查询\(.applicationName)今天的排班",
                "\(.applicationName)今天上什么班"
            ],
            shortTitle: "今天排班",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: QueryTomorrowShiftIntent(),
            phrases: [
                "查询\(.applicationName)明天的排班",
                "\(.applicationName)明天几点上班"
            ],
            shortTitle: "明天排班",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: QueryShiftByDateIntent(),
            phrases: [
                "查询\(.applicationName)指定日期的排班"
            ],
            shortTitle: "指定日期排班",
            systemImageName: "calendar"
        )
        AppShortcut(
            intent: QueryTodayEventsIntent(),
            phrases: [
                "查询\(.applicationName)今天的日程"
            ],
            shortTitle: "今天日程",
            systemImageName: "calendar.day.timeline.left"
        )
        AppShortcut(
            intent: QueryEventsByDateIntent(),
            phrases: [
                "查询\(.applicationName)指定日期的日程"
            ],
            shortTitle: "指定日期日程",
            systemImageName: "calendar"
        )
        AppShortcut(
            intent: QueryNextRestDayIntent(),
            phrases: [
                "\(.applicationName)下一个休息日是什么时候",
                "查询\(.applicationName)下一个休息日"
            ],
            shortTitle: "下一个休息日",
            systemImageName: "sun.max"
        )
        AppShortcut(
            intent: QueryWeekShiftsIntent(),
            phrases: [
                "查询\(.applicationName)本周排班"
            ],
            shortTitle: "本周排班",
            systemImageName: "calendar.badge.clock"
        )
    }
}
