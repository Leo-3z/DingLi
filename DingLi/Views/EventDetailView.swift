import SwiftUI
import UIKit

struct EventDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let event: CalendarEvent

    @State private var localMessage: String?
    @State private var isAdding = false
    @State private var isEditing = false
    @State private var isConfirmingDelete = false

    private var calendar: Calendar {
        model.calendar
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    titleSection
                    primaryDetails

                    if let notes = event.notes, !notes.isEmpty {
                        notesSection(notes)
                    }

                    if !event.attendees.isEmpty {
                        attendeesSection
                    }

                    sourceSection
                    actionSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("日程详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .alert(
                "日程详情",
                isPresented: Binding(
                    get: { localMessage != nil },
                    set: { visible in
                        if !visible {
                            localMessage = nil
                        }
                    }
                )
            ) {
                Button("好") {
                    localMessage = nil
                }
            } message: {
                Text(localMessage ?? "")
            }
            .sheet(isPresented: $isEditing) {
                EventEditorView(existingEvent: event, defaultDate: event.start)
                    .environmentObject(model)
            }
            .confirmationDialog(
                "删除这个本地日程？",
                isPresented: $isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button("删除日程", role: .destructive) {
                    model.deleteLocalEvent(event)
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后无法恢复，但不会影响钉钉或系统日历中的原始数据。")
            }
        }
    }

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(hex: event.colorHex))
                        .frame(width: 7, height: 7)
                    Text(event.calendarName ?? event.source.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if event.status == .cancelled {
                    statusBadge("已取消", tint: AppTheme.coral)
                } else if event.status == .tentative {
                    statusBadge("待确认", tint: AppTheme.gold)
                } else if event.isRecurring {
                    statusBadge("重复日程", tint: AppTheme.blue)
                }
            }

            Text(event.title)
                .font(.system(size: 25, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Text(DingLiDateFormatter.eventRange(
                start: event.start,
                end: event.end,
                isAllDay: event.isAllDay,
                calendar: calendar
            ))
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(AppTheme.primary)
        }
    }

    private var primaryDetails: some View {
        VStack(spacing: 0) {
            detailRow(
                symbol: "clock",
                title: "时间",
                value: eventTimeDescription
            )

            if let location = event.location, !location.isEmpty {
                Divider().padding(.leading, 46)
                Button {
                    openMap(location)
                } label: {
                    HStack(spacing: 12) {
                        detailIcon("mappin.and.ellipse")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("地点")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AppTheme.textSecondary)
                            Text(location)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(AppTheme.primary)
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if let meetingURL = event.meetingURL {
                Divider().padding(.leading, 46)
                Link(destination: meetingURL) {
                    HStack(spacing: 12) {
                        detailIcon("video")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("入会链接")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AppTheme.textSecondary)
                            Text(meetingURL.host ?? meetingURL.absoluteString)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.primary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(AppTheme.primary)
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
            }

            if let organizer = event.organizer, !organizer.isEmpty {
                Divider().padding(.leading, 46)
                detailRow(
                    symbol: "person.crop.circle",
                    title: "组织者",
                    value: organizer
                )
            }
        }
        .padding(.horizontal, 14)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func notesSection(_ notes: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "备注")
            Text(notes)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(AppTheme.textPrimary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var attendeesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "参与人", detail: "\(event.attendees.count) 人")
            VStack(spacing: 0) {
                ForEach(Array(event.attendees.prefix(12).enumerated()), id: \.element.id) { index, attendee in
                    HStack(spacing: 11) {
                        Text(String(attendee.name.prefix(1)))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(AppTheme.primary)
                            .frame(width: 30, height: 30)
                            .background(AppTheme.primary.opacity(0.1))
                            .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(attendee.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                            if let email = attendee.email, !email.isEmpty {
                                Text(email)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        Text(attendeeStatus(attendee.status))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(attendeeStatusColor(attendee.status))
                    }
                    .padding(.vertical, 9)
                    if index < min(event.attendees.count, 12) - 1 {
                        Divider().padding(.leading, 41)
                    }
                }
                if event.attendees.count > 12 {
                    Divider().padding(.leading, 41)
                    Text("另有 \(event.attendees.count - 12) 位参与人")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 11)
                }
            }
            .padding(.horizontal, 14)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var sourceSection: some View {
        HStack(spacing: 10) {
            Image(systemName: sourceSymbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.primary)
            Text(event.source == .local ? "钉历本地日程" : "由\(event.source.title)同步")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
            Spacer()
            Text(event.source == .local ? "可编辑" : "只读快照")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppTheme.textTertiary)
        }
        .padding(.horizontal, 2)
    }

    private var actionSection: some View {
        Group {
            if event.source == .systemCalendar {
                Label("此日程已位于系统日历中", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(AppTheme.primary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                if event.source == .local {
                    HStack(spacing: 10) {
                        Button {
                            isEditing = true
                        } label: {
                            Label("编辑日程", systemImage: "pencil")
                        }
                        .buttonStyle(SecondaryActionButtonStyle())

                        Button(role: .destructive) {
                            isConfirmingDelete = true
                        } label: {
                            Label("删除", systemImage: "trash")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.coral)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(AppTheme.coral.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
                Button {
                    addToSystemCalendar()
                } label: {
                    HStack(spacing: 8) {
                        if isAdding {
                            ProgressView()
                                .tint(.white)
                                .controlSize(.small)
                        } else {
                            Image(systemName: "calendar.badge.plus")
                        }
                        Text(isAdding ? "正在添加" : "添加到系统日历")
                    }
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .disabled(isAdding || event.status == .cancelled)
            }
        }
    }

    private var eventTimeDescription: String {
        let range = DingLiDateFormatter.eventRange(
            start: event.start,
            end: event.end,
            isAllDay: event.isAllDay,
            calendar: calendar
        )
        if event.isAllDay {
            return range
        }
        return "\(range) · \(DingLiDateFormatter.duration(event.duration))"
    }

    private var sourceSymbol: String {
        switch event.source {
        case .demo:
            return "sparkles"
        case .dingTalkCalDAV:
            return "message.fill"
        case .systemCalendar:
            return "calendar"
        case .local:
            return "calendar.badge.plus"
        }
    }

    private func statusBadge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(tint.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func detailIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(AppTheme.primary)
            .frame(width: 26, height: 30)
    }

    private func detailRow(symbol: String, title: String, value: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            detailIcon(symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                Text(value)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
    }

    private func attendeeStatus(_ raw: String?) -> String {
        switch raw?.lowercased() {
        case "accepted":
            return "已接受"
        case "declined":
            return "已拒绝"
        case "tentative":
            return "待确认"
        case "needs-action":
            return "未回复"
        default:
            return "已邀请"
        }
    }

    private func attendeeStatusColor(_ raw: String?) -> Color {
        switch raw?.lowercased() {
        case "accepted":
            return AppTheme.primary
        case "declined":
            return AppTheme.coral
        case "tentative", "needs-action":
            return AppTheme.gold
        default:
            return AppTheme.textSecondary
        }
    }

    private func openMap(_ location: String) {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [URLQueryItem(name: "q", value: location)]
        if let url = components?.url {
            UIApplication.shared.open(url)
        }
    }

    private func addToSystemCalendar() {
        guard !isAdding else {
            return
        }
        isAdding = true
        Task {
            await model.addToSystemCalendar(event)
            isAdding = false
            localMessage = model.actionMessage
        }
    }
}
