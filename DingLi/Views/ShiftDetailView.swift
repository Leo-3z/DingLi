import SwiftUI

struct ShiftDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let shift: AttendanceShift

    private var calendar: Calendar {
        .current
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    timeCard

                    if !shift.rests.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle(title: "休息时段")
                            VStack(spacing: 0) {
                                ForEach(shift.rests) { rest in
                                    detailRow(
                                        symbol: "cup.and.saucer",
                                        title: "休息",
                                        value: rest.rangeText ?? "已配置"
                                    )
                                }
                            }
                            .padding(.horizontal, 14)
                            .background(AppTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(AppTheme.blue)
                        Text("这里显示钉钉计划班次，不包含实际打卡、迟到或缺卡结果。")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .background(AppTheme.blue.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    HStack {
                        Label(shift.sourceLabel, systemImage: "building.2")
                        Spacer()
                        Text("\(DingLiDateFormatter.monthDay(shift.syncedAt)) \(DingLiDateFormatter.time(shift.syncedAt)) 同步")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("班次详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Text(shift.shortLabel)
                .font(.system(size: 25, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(Color(hex: shift.badgeColorHex))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                Text(DingLiDateFormatter.longDate(shift.date, calendar: calendar))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                Text(shift.name)
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(shift.timeSummary)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(hex: shift.badgeColorHex))
            }
        }
    }

    private var timeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "班次时段")
            VStack(spacing: 0) {
                if shift.segments.isEmpty {
                    detailRow(
                        symbol: shift.isRestDay ? "moon.zzz" : "clock",
                        title: shift.isRestDay ? "排休" : "时段",
                        value: shift.timeSummary
                    )
                } else {
                    ForEach(Array(shift.segments.enumerated()), id: \.element.id) { index, segment in
                        detailRow(
                            symbol: "clock",
                            title: shift.segments.count > 1 ? "卡段 \(index + 1)" : "上下班",
                            value: segment.rangeText ?? "已配置"
                        )
                        if index < shift.segments.count - 1 {
                            Divider().padding(.leading, 46)
                        }
                    }
                }
                if let workMinutes = shift.workMinutes, workMinutes > 0 {
                    Divider().padding(.leading, 46)
                    detailRow(
                        symbol: "hourglass",
                        title: "计划工时",
                        value: DingLiDateFormatter.duration(TimeInterval(workMinutes * 60))
                    )
                }
            }
            .padding(.horizontal, 14)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func detailRow(symbol: String, title: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(hex: shift.badgeColorHex))
                .frame(width: 26, height: 30)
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
}
