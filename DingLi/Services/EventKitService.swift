import CoreGraphics
import EventKit
import Foundation
import UIKit

struct SystemCalendarInfo: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let colorHex: String
    let sourceTitle: String
}

enum EventKitServiceError: LocalizedError {
    case accessDenied
    case noWritableCalendar

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "没有系统日历访问权限，请在系统设置中允许访问"
        case .noWritableCalendar:
            return "没有可写入的系统日历"
        }
    }
}

@MainActor
final class EventKitService {
    private let store = EKEventStore()

    var authorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    var hasReadAccess: Bool {
        switch authorizationStatus {
        case .fullAccess, .authorized:
            return true
        default:
            return false
        }
    }

    func requestFullAccess() async throws -> Bool {
        try await store.requestFullAccessToEvents()
    }

    func calendars() -> [SystemCalendarInfo] {
        guard hasReadAccess else {
            return []
        }
        return store.calendars(for: .event)
            .map { calendar in
                SystemCalendarInfo(
                    id: calendar.calendarIdentifier,
                    title: calendar.title,
                    colorHex: colorHex(from: calendar.cgColor),
                    sourceTitle: calendar.source.title
                )
            }
            .sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
    }

    func fetchEvents(
        calendarIDs: [String]?,
        rangeStart: Date,
        rangeEnd: Date
    ) throws -> [CalendarEvent] {
        guard hasReadAccess else {
            throw EventKitServiceError.accessDenied
        }

        let calendars = store.calendars(for: .event)
        let selectedCalendars: [EKCalendar]
        if let calendarIDs {
            let selected = Set(calendarIDs)
            selectedCalendars = calendars.filter { selected.contains($0.calendarIdentifier) }
        } else {
            selectedCalendars = calendars
        }

        let predicate = store.predicateForEvents(
            withStart: rangeStart,
            end: rangeEnd,
            calendars: selectedCalendars
        )
        let events = store.events(matching: predicate)
        return events.map(mapEvent).sorted { $0.start < $1.start }
    }

    @discardableResult
    func addToSystemCalendar(_ event: CalendarEvent) async throws -> String {
        if !hasReadAccess {
            let granted = try await requestFullAccess()
            guard granted else {
                throw EventKitServiceError.accessDenied
            }
        }
        guard let calendar = store.defaultCalendarForNewEvents else {
            throw EventKitServiceError.noWritableCalendar
        }

        let systemEvent = EKEvent(eventStore: store)
        systemEvent.calendar = calendar
        systemEvent.title = event.title
        systemEvent.startDate = event.start
        systemEvent.endDate = event.end
        systemEvent.isAllDay = event.isAllDay
        systemEvent.location = event.location
        systemEvent.notes = event.notes
        systemEvent.url = event.meetingURL
        systemEvent.addAlarm(EKAlarm(relativeOffset: -15 * 60))
        try store.save(systemEvent, span: .thisEvent, commit: true)
        return systemEvent.eventIdentifier ?? event.title
    }

    private func mapEvent(_ event: EKEvent) -> CalendarEvent {
        let start = event.startDate ?? Date()
        let fallbackEnd = start.addingTimeInterval(event.isAllDay ? 86_400 : 3_600)
        let end = max(event.endDate ?? fallbackEnd, start.addingTimeInterval(60))
        let identifier = event.eventIdentifier ?? "\(event.calendarItemIdentifier)-\(start.timeIntervalSince1970)"
        let color = colorHex(from: event.calendar.cgColor)
        let attendees = (event.attendees ?? []).enumerated().map { index, participant in
            CalendarAttendee(
                id: "\(identifier)-attendee-\(index)",
                name: participant.name ?? participant.url.absoluteString,
                email: participant.url.scheme == "mailto" ? participant.url.path : nil,
                status: "\(participant.participantStatus.rawValue)"
            )
        }
        let organizerName: String?
        if let organizer = event.organizer {
            organizerName = organizer.name ?? organizer.url.absoluteString
        } else {
            organizerName = nil
        }

        return CalendarEvent(
            id: "system-\(identifier)-\(Int(start.timeIntervalSince1970))",
            uid: identifier,
            title: event.title?.nilIfBlank ?? "未命名日程",
            start: start,
            end: end,
            isAllDay: event.isAllDay,
            location: event.location?.nilIfBlank,
            notes: event.notes?.nilIfBlank,
            meetingURL: event.url,
            attendees: attendees,
            organizer: organizerName,
            source: .systemCalendar,
            calendarName: event.calendar.title,
            colorHex: color,
            status: event.hasRecurrenceRules ? .confirmed : .confirmed,
            isRecurring: event.hasRecurrenceRules
        )
    }

    private func colorHex(from cgColor: CGColor) -> String {
        let color = UIColor(cgColor: cgColor)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        if color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            return String(
                format: "#%02X%02X%02X",
                Int((red * 255).rounded()),
                Int((green * 255).rounded()),
                Int((blue * 255).rounded())
            )
        }
        return EventColorPalette.color(forCalendar: color.description)
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
