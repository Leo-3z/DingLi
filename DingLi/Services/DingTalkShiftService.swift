import Foundation

struct AttendanceSyncConfiguration: Sendable {
    let settings: AttendanceSettings
    let accessToken: String
    let gatewayToken: String?
}

enum DingTalkShiftError: LocalizedError {
    case missingConfiguration
    case invalidEndpoint
    case insecureGateway
    case invalidResponse
    case apiError(code: Int, message: String)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .missingConfiguration:
            return "请填写钉钉 userId、操作人 userId 和访问凭据"
        case .invalidEndpoint:
            return "排班接口地址无效"
        case .insecureGateway:
            return "排班网关必须使用 HTTPS，本机调试可使用 localhost"
        case .invalidResponse:
            return "钉钉排班接口返回了无法识别的数据"
        case let .apiError(code, message):
            let detail = message.isEmpty ? "未提供错误说明" : message
            return "钉钉排班接口错误（\(code)）：\(detail)。请确认应用已开通 qyapi_attendance_group_manage（建议同时开通 qyapi_attendance_group_read、qyapi_base）、权限已审批并发布、token 已重新获取，同时检查 userId 与操作人 userId。"
        case let .transport(message):
            return "排班同步网络失败：\(message)"
        }
    }
}

final class DingTalkShiftService {
    func testConnection(
        configuration: AttendanceSyncConfiguration,
        calendar: Calendar
    ) async throws -> [AttendanceShift] {
        let today = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 2, to: today) ?? today.addingTimeInterval(172_800)
        return try await sync(
            configuration: configuration,
            rangeStart: today,
            rangeEnd: end,
            calendar: calendar
        ).shifts
    }

    func sync(
        configuration: AttendanceSyncConfiguration,
        rangeStart: Date,
        rangeEnd: Date,
        calendar: Calendar
    ) async throws -> AttendanceSyncResult {
        switch configuration.settings.mode {
        case .direct:
            return try await syncDirect(
                configuration: configuration,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd,
                calendar: calendar
            )
        case .gateway:
            return try await syncGateway(
                configuration: configuration,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd,
                calendar: calendar
            )
        case .imageImport:
            throw DingTalkShiftError.missingConfiguration
        }
    }

    private func syncDirect(
        configuration: AttendanceSyncConfiguration,
        rangeStart: Date,
        rangeEnd: Date,
        calendar: Calendar
    ) async throws -> AttendanceSyncResult {
        guard configuration.settings.hasIdentity,
              !configuration.accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DingTalkShiftError.missingConfiguration
        }
        guard let scheduleURL = URL(string: AttendanceSettings.officialScheduleEndpoint) else {
            throw DingTalkShiftError.invalidEndpoint
        }

        var cursor = calendar.startOfDay(for: rangeStart)
        let final = calendar.startOfDay(for: rangeEnd)
        var schedules: [DingTalkScheduledShiftDTO] = []

        while cursor < final {
            let next = min(
                calendar.date(byAdding: .day, value: 7, to: cursor) ?? cursor.addingTimeInterval(7 * 86_400),
                final
            )
            let endMilliseconds = max(
                Int64(cursor.timeIntervalSince1970 * 1_000),
                Int64(next.addingTimeInterval(-0.001).timeIntervalSince1970 * 1_000)
            )
            let fields = [
                "op_user_id": configuration.settings.operatorUserID,
                "userids": configuration.settings.userID,
                "from_date_time": String(Int64(cursor.timeIntervalSince1970 * 1_000)),
                "to_date_time": String(endMilliseconds)
            ]
            let data = try await postForm(
                url: scheduleURL,
                accessToken: configuration.accessToken,
                fields: fields
            )
            let response: DingTalkBatchShiftResponse
            do {
                response = try JSONDecoder().decode(DingTalkBatchShiftResponse.self, from: data)
            } catch {
                throw DingTalkShiftError.invalidResponse
            }
            try validate(code: response.errcode, message: response.errmsg, success: response.success)
            schedules.append(contentsOf: response.result ?? [])
            cursor = next
        }

        var details: [Int64: DingTalkShiftDetailDTO] = [:]
        let shiftIDs = Set(schedules.flatMap { $0.shiftIDs ?? [] })
        let detailURL = try shiftDetailURL(from: scheduleURL)
        for shiftID in shiftIDs {
            let data = try await postForm(
                url: detailURL,
                accessToken: configuration.accessToken,
                fields: [
                    "op_user_id": configuration.settings.operatorUserID,
                    "shift_id": String(shiftID)
                ]
            )
            let response: DingTalkShiftDetailResponse
            do {
                response = try JSONDecoder().decode(DingTalkShiftDetailResponse.self, from: data)
            } catch {
                throw DingTalkShiftError.invalidResponse
            }
            try validate(code: response.errcode, message: response.errmsg, success: response.success)
            if let result = response.result {
                details[shiftID] = result
            }
        }

        let shifts = try DingTalkShiftCodec.normalizeDingTalk(
            schedules: schedules,
            detailsByShiftID: details,
            calendar: calendar
        )
        return AttendanceSyncResult(
            shifts: shifts,
            sourceLabel: "钉钉考勤"
        )
    }

    private func syncGateway(
        configuration: AttendanceSyncConfiguration,
        rangeStart: Date,
        rangeEnd: Date,
        calendar: Calendar
    ) async throws -> AttendanceSyncResult {
        guard configuration.settings.hasIdentity else {
            throw DingTalkShiftError.missingConfiguration
        }
        let endpoint = configuration.settings.gatewayEndpoint
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: endpoint),
              let scheme = url.scheme?.lowercased(),
              let host = url.host,
              !host.isEmpty else {
            throw DingTalkShiftError.invalidEndpoint
        }
        let isLocal = host == "localhost" || host == "127.0.0.1"
        guard scheme == "https" || (scheme == "http" && isLocal) else {
            throw DingTalkShiftError.insecureGateway
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let gatewayToken = configuration.gatewayToken, !gatewayToken.isEmpty {
            request.setValue("Bearer \(gatewayToken)", forHTTPHeaderField: "Authorization")
        }
        let payload: [String: Any] = [
            "userId": configuration.settings.userID,
            "operatorUserId": configuration.settings.operatorUserID,
            "from": Int64(calendar.startOfDay(for: rangeStart).timeIntervalSince1970 * 1_000),
            "to": Int64(calendar.startOfDay(for: rangeEnd).timeIntervalSince1970 * 1_000)
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw DingTalkShiftError.transport(error.localizedDescription)
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DingTalkShiftError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let raw = String(data: data.prefix(500), encoding: .utf8) ?? ""
            throw DingTalkShiftError.apiError(
                code: httpResponse.statusCode,
                message: raw.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        let gatewayResponse: DingTalkShiftGatewayResponse
        do {
            gatewayResponse = try JSONDecoder().decode(DingTalkShiftGatewayResponse.self, from: data)
        } catch {
            throw DingTalkShiftError.invalidResponse
        }
        let shifts = try DingTalkShiftCodec.normalizeGateway(
            gatewayResponse,
            calendar: calendar
        )
        return AttendanceSyncResult(
            shifts: shifts,
            sourceLabel: "钉钉排班网关"
        )
    }

    private func postForm(
        url: URL,
        accessToken: String,
        fields: [String: String]
    ) async throws -> Data {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw DingTalkShiftError.invalidEndpoint
        }
        var queryItems = components.queryItems ?? []
        queryItems.removeAll { $0.name == "access_token" }
        queryItems.append(URLQueryItem(name: "access_token", value: accessToken))
        components.queryItems = queryItems
        guard let requestURL = components.url else {
            throw DingTalkShiftError.invalidEndpoint
        }

        var request = URLRequest(url: requestURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue(
            "application/x-www-form-urlencoded; charset=utf-8",
            forHTTPHeaderField: "Content-Type"
        )
        request.httpBody = fields
            .map { "\(formEncode($0.key))=\(formEncode($0.value))" }
            .sorted()
            .joined(separator: "&")
            .data(using: .utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw DingTalkShiftError.transport(error.localizedDescription)
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DingTalkShiftError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let raw = String(data: data.prefix(500), encoding: .utf8) ?? ""
            throw DingTalkShiftError.apiError(
                code: httpResponse.statusCode,
                message: raw.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return data
    }

    private func validate(code: Int?, message: String?, success: Bool?) throws {
        if let code, code != 0 {
            throw DingTalkShiftError.apiError(code: code, message: message ?? "")
        }
        if success == false {
            throw DingTalkShiftError.apiError(code: code ?? -1, message: message ?? "")
        }
    }

    private func shiftDetailURL(from scheduleURL: URL) throws -> URL {
        guard var components = URLComponents(url: scheduleURL, resolvingAgainstBaseURL: false) else {
            throw DingTalkShiftError.invalidEndpoint
        }
        if components.path.hasSuffix("/schedule/shift/listbydays") {
            components.path = components.path.replacingOccurrences(
                of: "/schedule/shift/listbydays",
                with: "/shift/query"
            )
        } else {
            components.path = "/topapi/attendance/shift/query"
        }
        guard let url = components.url else {
            throw DingTalkShiftError.invalidEndpoint
        }
        return url
    }

    private func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

struct AttendanceSyncResult: Sendable {
    let shifts: [AttendanceShift]
    let sourceLabel: String
}
