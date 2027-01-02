import Foundation

enum LocalEventStore {
    static func normalize(
        _ event: CalendarEvent,
        calendar: Calendar
    ) -> Result<CalendarEvent, LocalEventValidationError> {
        let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return .failure(.missingTitle)
        }
        var normalized = event
        normalized.title = title
        normalized.source = .local
        normalized.status = .confirmed
        if normalized.isAllDay {
            normalized.start = calendar.startOfDay(for: event.start)
            let minimumEnd = calendar.date(byAdding: .day, value: 1, to: normalized.start) ?? normalized.start
            if normalized.end <= normalized.start {
                normalized.end = minimumEnd
            } else {
                normalized.end = calendar.startOfDay(for: normalized.end)
                if normalized.end <= normalized.start {
                    normalized.end = minimumEnd
                }
            }
        }
        guard normalized.end > normalized.start else {
            return .failure(.invalidRange)
        }
        return .success(normalized)
    }

    static func upsert(
        _ event: CalendarEvent,
        in snapshot: CalendarSnapshot
    ) -> CalendarSnapshot {
        var updated = snapshot
        updated.events.removeAll { $0.id == event.id }
        updated.events.append(event)
        updated.events.sort { $0.start < $1.start }
        updated.generatedAt = Date()
        return updated
    }

    static func delete(
        eventID: String,
        from snapshot: CalendarSnapshot
    ) -> CalendarSnapshot {
        var updated = snapshot
        updated.events.removeAll { $0.id == eventID && $0.source == .local }
        updated.generatedAt = Date()
        return updated
    }
}

enum LocalEventValidationError: Error, Equatable {
    case missingTitle
    case invalidRange
}
