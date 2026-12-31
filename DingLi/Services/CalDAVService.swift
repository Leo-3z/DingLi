import Foundation

struct CalDAVCalendar: Hashable, Sendable {
    let href: String
    let displayName: String
    let colorHex: String
}

struct CalDAVConnectionInfo: Sendable {
    let calendarCount: Int
    let calendarNames: [String]
}

struct CalDAVSyncResult: Sendable {
    let events: [CalendarEvent]
    let calendarCount: Int
    let calendarNames: [String]
}

final class CalDAVService {
    private let queryFormatter: DateFormatter

    init() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        queryFormatter = formatter
    }

    func testConnection(_ configuration: CalDAVConfiguration) async throws -> CalDAVConnectionInfo {
        let context = try await discoverAndListCalendars(configuration)
        return CalDAVConnectionInfo(
            calendarCount: context.calendars.count,
            calendarNames: context.calendars.map(\.displayName)
        )
    }

    func sync(
        configuration: CalDAVConfiguration,
        rangeStart: Date,
        rangeEnd: Date
    ) async throws -> CalDAVSyncResult {
        let context = try await discoverAndListCalendars(configuration)
        var events: [CalendarEvent] = []

        for calendar in context.calendars {
            guard let calendarURL = DAVMultistatusParser.resolvedURL(
                href: calendar.href,
                relativeTo: context.http.baseURL
            ) else {
                continue
            }
            let documents = try await fetchCalendarDocuments(
                calendarURL: calendarURL,
                http: context.http,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd
            )
            let colorHex = EventColorPalette.normalizedHex(calendar.colorHex) ??
                EventColorPalette.color(forCalendar: calendar.displayName)
            for document in documents {
                let parsed = try ICSParser.events(
                    from: document,
                    source: .dingTalkCalDAV,
                    calendarName: calendar.displayName,
                    colorHex: colorHex,
                    rangeStart: rangeStart,
                    rangeEnd: rangeEnd
                )
                events.append(contentsOf: parsed)
            }
        }

        var byID: [String: CalendarEvent] = [:]
        for event in events {
            byID[event.id] = event
        }
        return CalDAVSyncResult(
            events: byID.values.sorted { $0.start < $1.start },
            calendarCount: context.calendars.count,
            calendarNames: context.calendars.map(\.displayName)
        )
    }

    private struct Context {
        let http: CalDAVHTTPClient
        let calendars: [CalDAVCalendar]
    }

    private func discoverAndListCalendars(
        _ configuration: CalDAVConfiguration
    ) async throws -> Context {
        guard !configuration.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !configuration.password.isEmpty else {
            throw CalDAVError.missingCredentials
        }
        let http = try CalDAVHTTPClient(configuration: configuration)
        let baseURL = http.baseURL
        let wellKnownURL = try makeWellKnownURL(from: baseURL)
        let principalBody = Data(CalDAVRequests.principalDiscovery.utf8)

        var principalURL: URL?
        var homeURL: URL?
        var lastDiagnostic: Error?

        for candidate in uniqueURLs([baseURL, wellKnownURL]) {
            do {
                let result = try await http.send(
                    method: "PROPFIND",
                    url: candidate,
                    headers: ["Depth": "0"],
                    body: principalBody
                )
                try validate(result, allowStatuses: [200, 207])
                let responses = DAVMultistatusParser.parse(result.data)
                let properties = responses.flatMap { response in
                    [response] + [DAVResponse(href: response.href, successfulProperties: response.successfulProperties)]
                }
                principalURL = firstResolvedHref(
                    property: "current-user-principal",
                    responses: properties,
                    relativeTo: candidate
                )
                homeURL = firstResolvedHref(
                    property: "calendar-home-set",
                    responses: properties,
                    relativeTo: candidate
                )
                if principalURL != nil || homeURL != nil {
                    break
                }
            } catch {
                lastDiagnostic = error
                if shouldStopDiscovery(after: error) {
                    throw error
                }
            }
        }

        if homeURL == nil, let principalURL {
            do {
                let result = try await http.send(
                    method: "PROPFIND",
                    url: principalURL,
                    headers: ["Depth": "0"],
                    body: Data(CalDAVRequests.homeSet.utf8)
                )
                try validate(result, allowStatuses: [200, 207])
                let responses = DAVMultistatusParser.parse(result.data)
                homeURL = firstResolvedHref(
                    property: "calendar-home-set",
                    responses: responses,
                    relativeTo: principalURL
                )
            } catch {
                lastDiagnostic = error
                if shouldStopDiscovery(after: error) {
                    throw error
                }
            }
        }

        let homeCandidates = calendarHomeCandidates(
            discoveredHome: homeURL,
            principalURL: principalURL,
            baseURL: baseURL,
            username: configuration.username
        )
        let calendarsBody = Data(CalDAVRequests.calendars.utf8)
        var foundCollections: [[CalDAVCalendar]] = []

        for homeCandidate in homeCandidates {
            do {
                let result = try await http.send(
                    method: "PROPFIND",
                    url: homeCandidate,
                    headers: ["Depth": "1"],
                    body: calendarsBody
                )
                try validate(result, allowStatuses: [200, 207])
                let calendars = parseCalendars(
                    from: result.data,
                    relativeTo: homeCandidate,
                    homeCandidate: homeCandidate
                )
                if !calendars.isEmpty {
                    foundCollections.append(calendars)
                    break
                }
            } catch {
                lastDiagnostic = error
                if shouldStopDiscovery(after: error) {
                    throw error
                }
            }
        }

        guard let calendars = foundCollections.first, !calendars.isEmpty else {
            if let lastDiagnostic {
                if lastDiagnostic is CalDAVError {
                    throw lastDiagnostic
                }
            }
            throw CalDAVError.noCalendars
        }

        return Context(http: http, calendars: calendars)
    }

    private func parseCalendars(
        from data: Data,
        relativeTo baseURL: URL,
        homeCandidate: URL
    ) -> [CalDAVCalendar] {
        let homeKey = DAVMultistatusParser.normalizedURLKey(homeCandidate)
        let responses = DAVMultistatusParser.parse(data)
        var calendars: [CalDAVCalendar] = []
        var seen = Set<String>()

        for response in responses {
            guard let resolved = DAVMultistatusParser.resolvedURL(href: response.href, relativeTo: baseURL) else {
                continue
            }
            let key = DAVMultistatusParser.normalizedURLKey(resolved)
            if key == homeKey || seen.contains(key) {
                continue
            }

            let resourceType = response.successfulProperties["resourcetype"]
            let typeNames = Set((resourceType?.descendants(named: "calendar") ?? []).map { $0.name.lowercased() })
            let isCalendarCollection = resourceType?.descendants(named: "calendar").isEmpty == false ||
                typeNames.contains("calendar")

            let componentNode = response.successfulProperties["supported-calendar-component-set"]
            let componentNames = Set((componentNode?.descendants(named: "comp") ?? []).compactMap {
                $0.attributes["name"]?.uppercased()
            })
            let supportsEvents = componentNames.isEmpty || componentNames.contains("VEVENT")

            let displayName = response.successfulProperties["displayname"]?
                .allText
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let looksLikePrincipal = resolved.path.lowercased().contains("/principals/")
            let looksLikeCalendar = isCalendarCollection ||
                (supportsEvents && !looksLikePrincipal && (displayName?.isEmpty == false))
            guard looksLikeCalendar, supportsEvents, !looksLikePrincipal else {
                continue
            }

            let rawColor = response.successfulProperties["calendar-color"]?.allText
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let name = displayName?.nilIfBlank ?? "钉钉日历 \(calendars.count + 1)"
            let fallbackHref = resolved.path.isEmpty ? response.href : resolved.path
            let color = EventColorPalette.normalizedHex(rawColor ?? "") ??
                EventColorPalette.color(forCalendar: name)
            seen.insert(key)
            calendars.append(
                CalDAVCalendar(
                    href: fallbackHref,
                    displayName: name,
                    colorHex: color
                )
            )
        }

        return calendars.sorted {
            $0.displayName.localizedCompare($1.displayName) == .orderedAscending
        }
    }

    private func fetchCalendarDocuments(
        calendarURL: URL,
        http: CalDAVHTTPClient,
        rangeStart: Date,
        rangeEnd: Date
    ) async throws -> [Data] {
        let queryBody = Data(
            CalDAVRequests.calendarQuery(
                rangeStart: queryFormatter.string(from: rangeStart),
                rangeEnd: queryFormatter.string(from: rangeEnd)
            ).utf8
        )

        do {
            let result = try await http.send(
                method: "REPORT",
                url: calendarURL,
                headers: ["Depth": "1"],
                body: queryBody
            )
            if result.statusCode == 401 || result.statusCode == 403 {
                try validate(result, allowStatuses: [200, 207])
            }
            if [200, 207].contains(result.statusCode) {
                return calendarDocuments(from: result.data)
            }
        } catch let error as CalDAVError {
            if case .unauthorized = error {
                throw error
            }
        } catch {
            // Fall through to the more compatible PROPFIND + multiget path.
        }

        return try await fetchWithPropfindAndMultiget(
            calendarURL: calendarURL,
            http: http
        )
    }

    private func fetchWithPropfindAndMultiget(
        calendarURL: URL,
        http: CalDAVHTTPClient
    ) async throws -> [Data] {
        let listing = try await http.send(
            method: "PROPFIND",
            url: calendarURL,
            headers: ["Depth": "1"],
            body: Data(CalDAVRequests.calendarEntries.utf8)
        )
        try validate(listing, allowStatuses: [200, 207])

        let calendarKey = DAVMultistatusParser.normalizedURLKey(calendarURL)
        var hrefs: [String] = []
        for response in DAVMultistatusParser.parse(listing.data) {
            guard let resolved = DAVMultistatusParser.resolvedURL(href: response.href, relativeTo: calendarURL) else {
                continue
            }
            let key = DAVMultistatusParser.normalizedURLKey(resolved)
            if key == calendarKey {
                continue
            }
            if response.successfulProperties["resourcetype"]?
                .descendants(named: "collection").isEmpty == false {
                continue
            }
            if response.successfulProperties["getetag"] != nil || resolved.path.lowercased().hasSuffix(".ics") {
                hrefs.append(response.href)
            }
        }
        hrefs = Array(hrefs.prefix(600))
        guard !hrefs.isEmpty else {
            return []
        }

        var documents: [Data] = []
        var failedMultiget = false
        var cursor = 0
        while cursor < hrefs.count {
            let end = min(cursor + 60, hrefs.count)
            let chunk = Array(hrefs[cursor..<end])
            do {
                let report = try await http.send(
                    method: "REPORT",
                    url: calendarURL,
                    headers: ["Depth": "1"],
                    body: Data(CalDAVRequests.multiget(hrefs: chunk).utf8)
                )
                if report.statusCode == 401 || report.statusCode == 403 {
                    try validate(report, allowStatuses: [200, 207])
                }
                guard [200, 207].contains(report.statusCode) else {
                    failedMultiget = true
                    break
                }
                documents.append(contentsOf: calendarDocuments(from: report.data))
            } catch let error as CalDAVError {
                if case .unauthorized = error {
                    throw error
                }
                failedMultiget = true
                break
            } catch {
                failedMultiget = true
                break
            }
            cursor = end
        }

        if !failedMultiget {
            return documents
        }

        documents = []
        for href in hrefs {
            guard let eventURL = DAVMultistatusParser.resolvedURL(href: href, relativeTo: calendarURL) else {
                continue
            }
            let result = try await http.send(
                method: "GET",
                url: eventURL,
                headers: ["Accept": "text/calendar"]
            )
            if result.statusCode == 401 || result.statusCode == 403 {
                try validate(result, allowStatuses: [200])
            }
            if result.statusCode == 200 {
                documents.append(result.data)
            }
        }
        return documents
    }

    private func calendarDocuments(from data: Data) -> [Data] {
        DAVMultistatusParser.parse(data).compactMap { response in
            guard let node = response.successfulProperties["calendar-data"] else {
                return nil
            }
            let text = node.allText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.contains("BEGIN:VCALENDAR") else {
                return nil
            }
            return text.data(using: .utf8)
        }
    }

    private func validate(_ result: HTTPResult, allowStatuses: Set<Int>) throws {
        if allowStatuses.contains(result.statusCode) {
            return
        }
        switch result.statusCode {
        case 401:
            throw CalDAVError.unauthorized
        case 403:
            throw CalDAVError.forbidden
        default:
            let raw = String(data: result.data.prefix(1_000), encoding: .utf8) ?? ""
            let message = raw
                .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw CalDAVError.server(status: result.statusCode, message: String(message.prefix(160)))
        }
    }

    private func shouldStopDiscovery(after error: Error) -> Bool {
        if let error = error as? CalDAVError {
            switch error {
            case .unauthorized, .forbidden, .secureConnectionRequired, .missingCredentials, .transport:
                return true
            default:
                return false
            }
        }
        return false
    }

    private func firstResolvedHref(
        property: String,
        responses: [DAVResponse],
        relativeTo baseURL: URL
    ) -> URL? {
        for response in responses {
            if let href = DAVMultistatusParser.hrefProperty(named: property, in: response),
               let url = DAVMultistatusParser.resolvedURL(href: href, relativeTo: baseURL) {
                return url
            }
        }
        return nil
    }

    private func makeWellKnownURL(from baseURL: URL) throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = baseURL.host
        components.port = baseURL.port
        components.path = "/.well-known/caldav"
        guard let url = components.url else {
            throw CalDAVError.invalidServer
        }
        return url
    }

    private func calendarHomeCandidates(
        discoveredHome: URL?,
        principalURL: URL?,
        baseURL: URL,
        username: String
    ) -> [URL] {
        var candidates: [URL] = []
        if let discoveredHome {
            candidates.append(discoveredHome)
        }
        candidates.append(baseURL)
        if let principalURL {
            candidates.append(principalURL)
        }
        if let root = URL(string: "/", relativeTo: baseURL)?.absoluteURL {
            candidates.append(root.appendingPathComponent("dav/calendars/"))
            candidates.append(root.appendingPathComponent("dav/calendars/\(username)/"))
        }
        return uniqueURLs(candidates)
    }

    private func uniqueURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { seen.insert(DAVMultistatusParser.normalizedURLKey($0)).inserted }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
