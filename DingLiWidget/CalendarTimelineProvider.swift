import Foundation
import WidgetKit

struct CalendarWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: CalendarSnapshot
    let weekStartsOnMonday: Bool
    let showsAllDayEvents: Bool
    let isPlaceholder: Bool

    var calendar: Calendar {
        Calendar.dingLi(firstWeekday: weekStartsOnMonday ? 2 : 1)
    }

    var sortedEvents: [CalendarEvent] {
        snapshot.sortedEvents.filter { showsAllDayEvents || !$0.isAllDay }
    }

    func events(on day: Date) -> [CalendarEvent] {
        sortedEvents.filter { $0.occurs(on: day, calendar: calendar) }
    }

    func shift(on day: Date) -> AttendanceShift? {
        snapshot.attendanceShifts.first { $0.occurs(on: day, calendar: calendar) }
    }

    var todayShift: AttendanceShift? {
        shift(on: date)
    }

    func upcomingShifts(limit: Int = 2) -> [AttendanceShift] {
        let today = calendar.startOfDay(for: date)
        return Array(
            snapshot.attendanceShifts
                .filter { calendar.startOfDay(for: $0.date) >= today }
                .sorted { $0.date < $1.date }
                .prefix(limit)
        )
    }

    var todayEvents: [CalendarEvent] {
        events(on: date)
    }

    var focusEvent: CalendarEvent? {
        let today = todayEvents
        if let active = today.first(where: { !$0.isAllDay && $0.start <= date && $0.end > date }) {
            return active
        }
        if let next = today.first(where: { $0.start > date }) {
            return next
        }
        if let allDay = today.first(where: \.isAllDay) {
            return allDay
        }
        return sortedEvents.first(where: { $0.end > date })
    }

    var nextEventAfterToday: CalendarEvent? {
        let calendar = calendar
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) else {
            return nil
        }
        return sortedEvents.first(where: { $0.start >= tomorrow })
    }

    var hasSyncedSnapshot: Bool {
        snapshot.generatedAt != .distantPast
    }
}

struct CalendarTimelineProvider: TimelineProvider {
    private let store = SharedStore.shared

    func placeholder(in context: Context) -> CalendarWidgetEntry {
        makeEntry(date: Date(), snapshot: DemoData.snapshot(), isPlaceholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (CalendarWidgetEntry) -> Void) {
        let now = Date()
        if context.isPreview {
            completion(makeEntry(date: now, snapshot: DemoData.snapshot(now: now), isPlaceholder: true))
            return
        }
        let settings = store.loadSettings()
        let snapshot = store.loadFinalSnapshot(
            calendar: .dingLi(firstWeekday: settings.weekStartsOnMonday ? 2 : 1)
        )
        completion(makeEntry(date: now, snapshot: snapshot, isPlaceholder: false))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarWidgetEntry>) -> Void) {
        let now = Date()
        let settings = store.loadSettings()
        let snapshot = store.loadFinalSnapshot(
            calendar: .dingLi(firstWeekday: settings.weekStartsOnMonday ? 2 : 1)
        )
        var dates: [Date] = [now]
        let horizon = now.addingTimeInterval(12 * 3_600)

        for event in snapshot.sortedEvents where event.end > now && event.start < horizon {
            if event.start > now.addingTimeInterval(60) {
                dates.append(event.start)
            }
            if event.end > now.addingTimeInterval(60) {
                dates.append(event.end)
            }
        }

        dates.append(now.addingTimeInterval(30 * 60))
        dates.sort()

        var uniqueDates: [Date] = []
        for date in dates {
            if let last = uniqueDates.last, abs(date.timeIntervalSince(last)) < 30 {
                continue
            }
            uniqueDates.append(date)
            if uniqueDates.count == 8 {
                break
            }
        }

        let entries = uniqueDates.map { date in
            CalendarWidgetEntry(
                date: date,
                snapshot: snapshot,
                weekStartsOnMonday: settings.weekStartsOnMonday,
                showsAllDayEvents: settings.showsAllDayEvents,
                isPlaceholder: false
            )
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }

    private func makeEntry(
        date: Date,
        snapshot: CalendarSnapshot,
        isPlaceholder: Bool
    ) -> CalendarWidgetEntry {
        let settings = store.loadSettings()
        return CalendarWidgetEntry(
            date: date,
            snapshot: snapshot,
            weekStartsOnMonday: settings.weekStartsOnMonday,
            showsAllDayEvents: settings.showsAllDayEvents,
            isPlaceholder: isPlaceholder
        )
    }
}
