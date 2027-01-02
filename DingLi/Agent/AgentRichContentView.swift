import SwiftUI

struct AgentMarkdownView: View {
    let text: String

    var body: some View {
        let blocks = AgentMarkdownParser.parse(text)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(blocks) { block in
                switch block.kind {
                case let .markdown(value):
                    Text(attributedMarkdown(value))
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(AppTheme.textPrimary)
                        .tint(AppTheme.primary)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                case let .code(language, value):
                    codeBlock(language: language, code: value)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func attributedMarkdown(_ value: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: value, options: options))
            ?? AttributedString(value)
    }

    private func codeBlock(language: String?, code: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let language, !language.isEmpty {
                Text(language.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundStyle(AppTheme.textPrimary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.fill.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(AppTheme.separator.opacity(0.28), lineWidth: 0.6)
        }
    }
}

struct AgentToolActivityView: View {
    let activity: AgentToolActivity

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                statusIcon
                    .frame(width: 16, height: 16)
                Text(activity.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer(minLength: 8)
                Text(statusText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(statusColor)
            }
            .padding(.horizontal, 11)
            .frame(height: 36)
            .background(AppTheme.fill.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if let card = activity.card {
                cardView(card)
            }
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch activity.status {
        case .running:
            ProgressView()
                .controlSize(.mini)
                .tint(AppTheme.primary)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.primary)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.coral)
        }
    }

    private var statusText: String {
        switch activity.status {
        case .running:
            return "进行中"
        case .completed:
            return "已完成"
        case .failed:
            return "失败"
        }
    }

    private var statusColor: Color {
        switch activity.status {
        case .running:
            return AppTheme.textSecondary
        case .completed:
            return AppTheme.primary
        case .failed:
            return AppTheme.coral
        }
    }

    @ViewBuilder
    private func cardView(_ card: AgentToolCard) -> some View {
        switch card {
        case let .shift(result):
            shiftCard(result)
        case let .events(result):
            eventsCard(result)
        case let .week(result):
            weekCard(result)
        case let .rest(result):
            restCard(result)
        case let .summary(result):
            summaryCard(result)
        }
    }

    @ViewBuilder
    private func shiftCard(_ result: AgentDateShiftResult) -> some View {
        if let shift = result.shift {
            let tint = shiftTint(shift)
            HStack(spacing: 12) {
                Text(shiftBadge(shift))
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                    .frame(width: 42, height: 42)
                    .background(tint.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(shift.name)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(formattedDateKey(shift.date))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                    Text(shift.timeSummary)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tint)
                    if let minutes = shift.workMinutes, minutes > 0 {
                        Text("计划工时 \(formattedMinutes(minutes))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    if !shift.rests.isEmpty {
                        Text("休息 \(shift.rests.joined(separator: "、"))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(cardBorder)
        } else {
            emptyResultCard(
                symbol: "calendar.badge.exclamationmark",
                text: result.message ?? "\(formattedDateKey(result.date))没有排班记录"
            )
        }
    }

    private func eventsCard(_ result: AgentDateEventsResult) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(formattedDateKey(result.date))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Text("\(result.events.count) 项日程")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .padding(.bottom, result.events.isEmpty ? 8 : 10)

            if result.events.isEmpty {
                Text(result.message ?? "没有日程")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
            } else {
                ForEach(Array(result.events.prefix(5).enumerated()), id: \.offset) { index, event in
                    if index > 0 {
                        Divider().padding(.vertical, 8)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        Text(event.isAllDay ? "全天" : (event.startTime ?? "--:--"))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primary)
                            .frame(width: 42, alignment: .leading)
                            .monospacedDigit()
                        VStack(alignment: .leading, spacing: 3) {
                            Text(event.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(2)
                            if !event.isAllDay,
                               let endTime = event.endTime,
                               endTime != event.startTime {
                                Text("至 \(endTime)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            if let location = event.location, !location.isEmpty {
                                Label(location, systemImage: "mappin.and.ellipse")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                if result.events.count > 5 {
                    Text("另有 \(result.events.count - 5) 项日程")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AppTheme.textTertiary)
                        .padding(.top, 9)
                }
            }
        }
        .padding(12)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(cardBorder)
    }

    private func weekCard(_ result: AgentUpcomingWeekResult) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("7 天排班")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Text("\(shortDate(result.startDate)) – \(shortDate(result.endDate))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .padding(.bottom, 10)

            ForEach(Array(result.days.enumerated()), id: \.offset) { index, day in
                if index > 0 {
                    Divider().padding(.vertical, 7)
                }
                HStack(spacing: 10) {
                    VStack(spacing: 1) {
                        Text(day.weekday)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Text(shortDate(day.date))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.textPrimary)
                            .monospacedDigit()
                    }
                    .frame(width: 38)

                    if let shift = day.shift {
                        let tint = shiftTint(shift)
                        Text(shiftBadge(shift))
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(tint)
                            .frame(width: 28, height: 22)
                            .background(tint.opacity(0.13))
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shift.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text(shift.timeSummary)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(AppTheme.textSecondary)
                                .lineLimit(1)
                        }
                    } else {
                        Text("无排班")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                    Spacer(minLength: 0)
                    if !day.events.isEmpty {
                        Label("\(day.events.count)", systemImage: "calendar")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
            }
        }
        .padding(12)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(cardBorder)
    }

    @ViewBuilder
    private func restCard(_ result: AgentNextRestDayResult) -> some View {
        if result.found, let day = result.day {
            HStack(spacing: 12) {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AppTheme.gold)
                    .frame(width: 42, height: 42)
                    .background(AppTheme.gold.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(formattedDateKey(day.date)) \(day.weekday)")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(day.shift?.name ?? "休息日")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppTheme.primary)
                }
                Spacer()
            }
            .padding(12)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(cardBorder)
        } else {
            emptyResultCard(
                symbol: "sun.max",
                text: result.message ?? "未来 60 天内没有找到休息日"
            )
        }
    }

    private func summaryCard(_ result: AgentWeeklySummaryResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                summaryMetric("\(result.totalEvents)", label: "日程")
                summaryMetric("\(result.workDayCount)", label: "工作日")
                summaryMetric("\(result.restDayCount)", label: "休息日")
            }
            Text(result.summary)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(cardBorder)
    }

    private func summaryMetric(_ value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)
                .monospacedDigit()
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
        }
    }

    private func emptyResultCard(symbol: String, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.textTertiary)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(cardBorder)
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(AppTheme.separator.opacity(0.28), lineWidth: 0.6)
    }

    private func shiftTint(_ shift: AgentShiftDTO) -> Color {
        if shift.isRestDay || shift.name.contains("休") || shift.name.contains("假") {
            return Color(hex: "#7C8798")
        }
        if shift.name.contains("早") || shift.name.contains("白") || shift.name.contains("行政") {
            return Color(hex: "#247A64")
        }
        if shift.name.contains("中") {
            return Color(hex: "#D17A19")
        }
        if shift.name.contains("晚") || shift.name.contains("夜") {
            return Color(hex: "#6D5BD0")
        }
        return Color(hex: "#386FA4")
    }

    private func shiftBadge(_ shift: AgentShiftDTO) -> String {
        if shift.isRestDay {
            return "休"
        }
        let stripped = shift.name
            .replacingOccurrences(of: "班", with: "")
            .replacingOccurrences(of: " ", with: "")
        return String((stripped.isEmpty ? shift.name : stripped).prefix(1))
    }

    private func formattedMinutes(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 {
            return "\(remainder) 分钟"
        }
        return remainder == 0 ? "\(hours) 小时" : "\(hours) 小时 \(remainder) 分钟"
    }

    private func shortDate(_ value: String) -> String {
        let parts = value.split(separator: "-")
        guard parts.count == 3,
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return value
        }
        return "\(month)/\(day)"
    }

    private func formattedDateKey(_ value: String) -> String {
        let parts = value.split(separator: "-")
        guard parts.count == 3,
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return value
        }
        return "\(month)月\(day)日"
    }
}

private struct AgentMarkdownBlock: Identifiable {
    enum Kind {
        case markdown(String)
        case code(language: String?, value: String)
    }

    let id: Int
    let kind: Kind
}

private enum AgentMarkdownParser {
    static func parse(_ source: String) -> [AgentMarkdownBlock] {
        let lines = source.components(separatedBy: .newlines)
        var blocks: [AgentMarkdownBlock] = []
        var markdownLines: [String] = []
        var codeLines: [String] = []
        var codeLanguage: String?
        var inCodeBlock = false

        func flushMarkdown() {
            let value = markdownLines.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                blocks.append(
                    AgentMarkdownBlock(
                        id: blocks.count,
                        kind: .markdown(value)
                    )
                )
            }
            markdownLines.removeAll()
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCodeBlock {
                    blocks.append(
                        AgentMarkdownBlock(
                            id: blocks.count,
                            kind: .code(
                                language: codeLanguage,
                                value: codeLines.joined(separator: "\n")
                            )
                        )
                    )
                    codeLines.removeAll()
                    codeLanguage = nil
                    inCodeBlock = false
                } else {
                    flushMarkdown()
                    let language = String(trimmed.dropFirst(3))
                        .trimmingCharacters(in: .whitespaces)
                    codeLanguage = language.isEmpty ? nil : language
                    inCodeBlock = true
                }
                continue
            }

            if inCodeBlock {
                codeLines.append(line)
            } else {
                markdownLines.append(line)
            }
        }

        if inCodeBlock {
            blocks.append(
                AgentMarkdownBlock(
                    id: blocks.count,
                    kind: .code(
                        language: codeLanguage,
                        value: codeLines.joined(separator: "\n")
                    )
                )
            )
        } else {
            flushMarkdown()
        }
        return blocks
    }
}
