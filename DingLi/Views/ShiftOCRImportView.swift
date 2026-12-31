import PhotosUI
import SwiftUI
import UIKit

private struct EditableShiftRange: Identifiable {
    let id: UUID
    var start: Date
    var end: Date
    var crossesMidnight: Bool

    init(id: UUID = UUID(), start: Date, end: Date, crossesMidnight: Bool) {
        self.id = id
        self.start = start
        self.end = end
        self.crossesMidnight = crossesMidnight
    }

    static func clock(
        startHour: Int,
        startMinute: Int = 0,
        endHour: Int,
        endMinute: Int = 0,
        crossesMidnight: Bool = false,
        calendar: Calendar = .current
    ) -> EditableShiftRange {
        EditableShiftRange(
            start: clockDate(
                hour: startHour,
                minute: startMinute,
                calendar: calendar
            ),
            end: clockDate(
                hour: endHour,
                minute: endMinute,
                calendar: calendar
            ),
            crossesMidnight: crossesMidnight
        )
    }

    private static func clockDate(hour: Int, minute: Int, calendar: Calendar) -> Date {
        calendar.date(
            from: DateComponents(
                year: 2001,
                month: 1,
                day: 1,
                hour: hour,
                minute: minute
            )
        ) ?? Date()
    }
}

private enum BatchShiftTarget: String, CaseIterable, Identifiable {
    case all
    case early
    case middle
    case late

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            return "全部班次"
        case .early:
            return "早班"
        case .middle:
            return "中班"
        case .late:
            return "晚班"
        }
    }

    func matches(_ name: String) -> Bool {
        self == .all || title == name
    }
}

private struct EditableAttendanceShift: Identifiable {
    let id: UUID
    var date: Date
    var name: String
    var isRestDay: Bool
    var segments: [EditableShiftRange]
    var rests: [EditableShiftRange]

    init(
        id: UUID = UUID(),
        date: Date,
        name: String,
        isRestDay: Bool,
        segments: [EditableShiftRange],
        rests: [EditableShiftRange]
    ) {
        self.id = id
        self.date = date
        self.name = name
        self.isRestDay = isRestDay
        self.segments = segments
        self.rests = rests
    }

    init(shift: AttendanceShift, calendar: Calendar) {
        id = UUID()
        date = shift.date
        name = shift.name
        isRestDay = shift.isRestDay
        segments = shift.segments.map {
            EditableShiftRange(
                start: Self.date(from: $0.start, calendar: calendar),
                end: Self.date(from: $0.end, calendar: calendar),
                crossesMidnight: ($0.end?.dayOffset ?? 0) > 0
            )
        }
        rests = shift.rests.map {
            EditableShiftRange(
                start: Self.date(from: $0.start, calendar: calendar),
                end: Self.date(from: $0.end, calendar: calendar),
                crossesMidnight: ($0.end?.dayOffset ?? 0) > 0
            )
        }
    }

    static func newManual(date: Date, calendar: Calendar) -> EditableAttendanceShift {
        return EditableAttendanceShift(
            date: date,
            name: "早班",
            isRestDay: false,
            segments: [
                EditableShiftRange.clock(
                    startHour: 7,
                    endHour: 15,
                    calendar: calendar
                )
            ],
            rests: []
        )
    }

    func makeAttendanceShift(calendar: Calendar) -> AttendanceShift {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = cleanName.isEmpty ? (isRestDay ? "排休" : "班次") : cleanName
        let builtSegments = isRestDay ? [] : segments.enumerated().compactMap { index, range in
            makeSegment(
                range,
                id: "image-\(id.uuidString)-segment-\(index)",
                calendar: calendar
            )
        }
        let builtRests = isRestDay ? [] : rests.enumerated().compactMap { index, range in
            makeRest(
                range,
                id: "image-\(id.uuidString)-rest-\(index)",
                calendar: calendar
            )
        }
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let dateKey = String(
            format: "%04d%02d%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
        let workMinutes = builtSegments.compactMap(\.durationMinutes).reduce(0, +)
        return AttendanceShift(
            id: "image-\(dateKey)-\(id.uuidString)",
            date: calendar.startOfDay(for: date),
            name: resolvedName,
            shiftID: nil,
            segments: builtSegments,
            rests: builtRests,
            workMinutes: workMinutes > 0 ? workMinutes : nil,
            isRestDay: isRestDay,
            sourceLabel: "图片识别",
            syncedAt: Date()
        )
    }

    private func makeSegment(
        _ range: EditableShiftRange,
        id: String,
        calendar: Calendar
    ) -> AttendanceShiftSegment? {
        let startComponents = calendar.dateComponents([.hour, .minute], from: range.start)
        let endComponents = calendar.dateComponents([.hour, .minute], from: range.end)
        let start = ShiftTime(
            hour: startComponents.hour ?? 9,
            minute: startComponents.minute ?? 0
        )
        var endOffset = range.crossesMidnight ? 1 : 0
        var end = ShiftTime(
            hour: endComponents.hour ?? 18,
            minute: endComponents.minute ?? 0,
            dayOffset: endOffset
        )
        if end.minutesFromDayStart <= start.minutesFromDayStart {
            endOffset += 1
            end = ShiftTime(
                hour: end.hour,
                minute: end.minute,
                dayOffset: endOffset
            )
        }
        return AttendanceShiftSegment(id: id, start: start, end: end)
    }

    private func makeRest(
        _ range: EditableShiftRange,
        id: String,
        calendar: Calendar
    ) -> AttendanceRestPeriod? {
        let startComponents = calendar.dateComponents([.hour, .minute], from: range.start)
        let endComponents = calendar.dateComponents([.hour, .minute], from: range.end)
        let start = ShiftTime(
            hour: startComponents.hour ?? 12,
            minute: startComponents.minute ?? 0
        )
        let end = ShiftTime(
            hour: endComponents.hour ?? 13,
            minute: endComponents.minute ?? 0,
            dayOffset: range.crossesMidnight ? 1 : 0
        )
        return AttendanceRestPeriod(id: id, start: start, end: end)
    }

    private static func date(from time: ShiftTime?, calendar: Calendar) -> Date {
        let hour = time?.hour ?? 9
        let minute = time?.minute ?? 0
        return clockDate(hour: hour, minute: minute, calendar: calendar)
    }

    private static func clockDate(hour: Int, minute: Int, calendar: Calendar) -> Date {
        let components = DateComponents(
            year: 2001,
            month: 1,
            day: 1,
            hour: hour,
            minute: minute
        )
        return calendar.date(from: components) ?? Date()
    }
}

struct ShiftOCRImportView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var previewImage: UIImage?
    @State private var recognizedLines: [String] = []
    @State private var editableShifts: [EditableAttendanceShift] = []
    @State private var isRecognizing = false
    @State private var errorMessage: String?
    @State private var didLoad = false
    @State private var showShiftTemplates = true
    @State private var earlyTemplate = EditableShiftRange.clock(
        startHour: 7,
        endHour: 15
    )
    @State private var middleTemplate = EditableShiftRange.clock(
        startHour: 15,
        endHour: 23
    )
    @State private var lateTemplate = EditableShiftRange.clock(
        startHour: 23,
        endHour: 7,
        crossesMidnight: true
    )
    @State private var batchTarget: BatchShiftTarget = .all
    @State private var batchRange = EditableShiftRange.clock(
        startHour: 7,
        endHour: 15
    )

    private let ocrService = ShiftOCRService()

    var body: some View {
        NavigationStack {
            Form {
                photoSection

                if let errorMessage {
                    Section {
                        ErrorBanner(message: errorMessage)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }

                if editableShifts.isEmpty {
                    Section {
                        Button {
                            addManualShift()
                        } label: {
                            Label("手动添加一天班次", systemImage: "plus.circle")
                        }
                    } footer: {
                        Text("可以只选图片，也可以完全手动录入；保存后会替换相同日期的已有班次。")
                    }
                } else {
                    batchToolsSection

                    ForEach($editableShifts) { $shift in
                        shiftEditorSection(shift: $shift)
                    }

                    Section {
                        Button {
                            addManualShift()
                        } label: {
                            Label("再加一天班次", systemImage: "plus.circle")
                        }

                        Button {
                            save()
                        } label: {
                            HStack {
                                Spacer()
                                Image(systemName: "checkmark.circle.fill")
                                Text("保存 \(editableShifts.count) 天班次")
                                    .fontWeight(.semibold)
                                Spacer()
                            }
                            .foregroundStyle(.white)
                        }
                        .listRowBackground(AppTheme.primary)
                    } footer: {
                        Text("保存后会更新月历、今日页和桌面小组件，并切换为「图片导入」排班来源。")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("识别与编辑班次")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .disabled(isRecognizing)
                }
            }
            .onAppear {
                guard !didLoad else {
                    return
                }
                didLoad = true
                if model.settings.attendance.mode == .imageImport {
                    editableShifts = model.snapshot.attendanceShifts.map {
                        EditableAttendanceShift(shift: $0, calendar: model.calendar)
                    }
                }
            }
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else {
                    return
                }
                Task {
                    await recognize(item)
                }
            }
        }
    }

    private var photoSection: some View {
        Section {
            PhotosPicker(
                selection: $selectedPhotoItem,
                matching: .images,
                photoLibrary: .shared()
            ) {
                Label(
                    previewImage == nil ? "选择排班截图" : "更换排班截图",
                    systemImage: "photo.on.rectangle.angled"
                )
                .font(.system(size: 15, weight: .semibold))
            }
            .disabled(isRecognizing)

            if let previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            }

            if isRecognizing {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在本机识别文字与班次…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }

            if !recognizedLines.isEmpty {
                DisclosureGroup("查看识别文字（\(recognizedLines.count) 行）") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(recognizedLines.enumerated()), id: \.offset) { index, line in
                            Text("\(index + 1). \(line)")
                                .font(.system(size: 12, weight: .regular, design: .monospaced))
                                .foregroundStyle(AppTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        } header: {
            Text("图片识别")
        } footer: {
            Text("图片只在 iPhone 本机通过系统 Vision 识别，不会上传到服务器。建议使用文字清晰、包含日期与班次时间的钉钉排班截图。")
        }
    }

    @ViewBuilder
    private var batchToolsSection: some View {
        Section {
            DisclosureGroup(
                "早班 / 中班 / 晚班时间模板",
                isExpanded: $showShiftTemplates
            ) {
                VStack(alignment: .leading, spacing: 14) {
                    templateEditor(
                        title: "早班",
                        range: $earlyTemplate,
                        tint: AppTheme.primary
                    )
                    Divider()
                    templateEditor(
                        title: "中班",
                        range: $middleTemplate,
                        tint: AppTheme.blue
                    )
                    Divider()
                    templateEditor(
                        title: "晚班",
                        range: $lateTemplate,
                        tint: AppTheme.gold
                    )
                    Button {
                        applyTemplatesByName()
                    } label: {
                        Label("按班次名称套用到全部日期", systemImage: "wand.and.stars")
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                .padding(.vertical, 8)
            }

            Picker("批量对象", selection: $batchTarget) {
                ForEach(BatchShiftTarget.allCases) { target in
                    Text(target.title).tag(target)
                }
            }
            .pickerStyle(.segmented)

            templateEditor(
                title: "统一时间",
                range: $batchRange,
                tint: AppTheme.coral
            )

            Button {
                applyBatchRange()
            } label: {
                Label(
                    "批量设置\(batchTarget.title)时间",
                    systemImage: "clock.arrow.2.circlepath"
                )
                .font(.system(size: 14, weight: .semibold))
            }
        } header: {
            Text("批量设置班次与时间")
        } footer: {
            Text("上方模板会按每天的名称匹配并覆盖对应班次的上下班时段；下方可把同一时间一次套用到全部、早班、中班或晚班。排休不会被批量修改。")
        }
    }

    private func templateEditor(
        title: String,
        range: Binding<EditableShiftRange>,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: "clock")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
            DatePicker(
                "开始",
                selection: range.start,
                displayedComponents: .hourAndMinute
            )
            DatePicker(
                "结束",
                selection: range.end,
                displayedComponents: .hourAndMinute
            )
            Toggle("结束时间为次日", isOn: range.crossesMidnight)
                .font(.system(size: 12, weight: .medium))
                .tint(tint)
        }
    }

    @ViewBuilder
    private func shiftEditorSection(shift: Binding<EditableAttendanceShift>) -> some View {
        let shiftID = shift.wrappedValue.id
        Section {
            DatePicker(
                "日期",
                selection: shift.date,
                displayedComponents: .date
            )

            Picker("班次类型", selection: shiftTypeBinding(for: shift)) {
                Text("早班").tag("早班")
                Text("中班").tag("中班")
                Text("晚班").tag("晚班")
            }
            .pickerStyle(.segmented)

            TextField("班次名称，可填写自定义班次或排休", text: shift.name)
                .textInputAutocapitalization(.characters)

            Toggle(
                "排休 / 无需打卡",
                isOn: Binding(
                    get: { shift.wrappedValue.isRestDay },
                    set: { isRest in
                        shift.wrappedValue.isRestDay = isRest
                        if isRest {
                            shift.wrappedValue.segments = []
                            shift.wrappedValue.rests = []
                        } else if shift.wrappedValue.segments.isEmpty {
                            shift.wrappedValue.segments = [
                                defaultRange(startHour: 7, startMinute: 0, endHour: 15, endMinute: 0)
                            ]
                        }
                        if isRest && shift.wrappedValue.name.trimmingCharacters(in: .whitespaces).isEmpty {
                            shift.wrappedValue.name = "排休"
                        }
                    }
                )
            )
            .tint(AppTheme.primary)

            if !shift.wrappedValue.isRestDay {
                if shift.wrappedValue.segments.isEmpty {
                    Text("还没有上下班时段，请添加卡段或在下方手动补全。")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                }

                ForEach(shift.segments) { $segment in
                    let rangeID = segment.id
                    editableRangeRow(
                        title: "班次卡段",
                        range: $segment,
                        tint: AppTheme.blue
                    ) {
                        shift.wrappedValue.segments.removeAll { $0.id == rangeID }
                    }
                }

                Button {
                    shift.wrappedValue.segments.append(
                        defaultRange(startHour: 7, startMinute: 0, endHour: 15, endMinute: 0)
                    )
                } label: {
                    Label("添加班次卡段", systemImage: "plus.circle")
                }

                if !shift.wrappedValue.rests.isEmpty {
                    ForEach(shift.rests) { $rest in
                        let rangeID = rest.id
                        editableRangeRow(
                            title: "休息时段",
                            range: $rest,
                            tint: AppTheme.gold
                        ) {
                            shift.wrappedValue.rests.removeAll { $0.id == rangeID }
                        }
                    }
                }

                Button {
                    shift.wrappedValue.rests.append(
                        defaultRange(
                            startHour: 12,
                            startMinute: 0,
                            endHour: 13,
                            endMinute: 30
                        )
                    )
                } label: {
                    Label("添加休息时段", systemImage: "cup.and.saucer")
                }
            }

            Button(role: .destructive) {
                editableShifts.removeAll { $0.id == shiftID }
            } label: {
                Label("删除这一天", systemImage: "trash")
            }
        } header: {
            Text(DingLiDateFormatter.monthDay(shift.wrappedValue.date, calendar: model.calendar))
        }
    }

    private func editableRangeRow(
        title: String,
        range: Binding<EditableShiftRange>,
        tint: Color,
        onDelete: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: "clock")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(AppTheme.coral)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除\(title)")
            }

            DatePicker(
                "开始",
                selection: range.start,
                displayedComponents: .hourAndMinute
            )
            DatePicker(
                "结束",
                selection: range.end,
                displayedComponents: .hourAndMinute
            )
            Toggle("结束时间为次日", isOn: range.crossesMidnight)
                .font(.system(size: 13, weight: .medium))
                .tint(tint)
        }
        .padding(.vertical, 5)
    }

    private func shiftTypeBinding(
        for shift: Binding<EditableAttendanceShift>
    ) -> Binding<String> {
        Binding(
            get: {
                let name = shift.wrappedValue.name
                return ["早班", "中班", "晚班"].contains(name) ? name : ""
            },
            set: { newValue in
                guard !newValue.isEmpty,
                      let template = templateRange(for: newValue) else {
                    return
                }
                shift.wrappedValue.name = newValue
                applyRange(template, to: &shift.wrappedValue)
            }
        )
    }

    private func templateRange(for name: String) -> EditableShiftRange? {
        switch name {
        case "早班":
            return earlyTemplate
        case "中班":
            return middleTemplate
        case "晚班":
            return lateTemplate
        default:
            return nil
        }
    }

    private func applyRange(
        _ source: EditableShiftRange,
        to shift: inout EditableAttendanceShift
    ) {
        shift.isRestDay = false
        shift.segments = [
            EditableShiftRange(
                start: source.start,
                end: source.end,
                crossesMidnight: source.crossesMidnight
            )
        ]
    }

    private func applyTemplatesByName() {
        var applied = 0
        for index in editableShifts.indices {
            guard !editableShifts[index].isRestDay,
                  let template = templateRange(for: editableShifts[index].name) else {
                continue
            }
            applyRange(template, to: &editableShifts[index])
            applied += 1
        }
        errorMessage = applied > 0
            ? nil
            : "没有找到名称为早班、中班或晚班的班次，请先修改班次名称。"
    }

    private func applyBatchRange() {
        let source = batchRange
        var applied = 0
        for index in editableShifts.indices {
            let shift = editableShifts[index]
            guard !shift.isRestDay,
                  batchTarget.matches(shift.name) else {
                continue
            }
            applyRange(source, to: &editableShifts[index])
            applied += 1
        }
        errorMessage = applied > 0
            ? nil
            : "没有匹配到可批量设置的\(batchTarget.title)，排休不会被修改。"
    }

    private func defaultRange(
        startHour: Int,
        startMinute: Int,
        endHour: Int,
        endMinute: Int
    ) -> EditableShiftRange {
        EditableShiftRange(
            start: clockDate(hour: startHour, minute: startMinute),
            end: clockDate(hour: endHour, minute: endMinute),
            crossesMidnight: false
        )
    }

    private func clockDate(hour: Int, minute: Int) -> Date {
        model.calendar.date(
            from: DateComponents(
                year: 2001,
                month: 1,
                day: 1,
                hour: hour,
                minute: minute
            )
        ) ?? Date()
    }

    private func addManualShift() {
        editableShifts.append(
            .newManual(date: model.selectedDate, calendar: model.calendar)
        )
        errorMessage = nil
    }

    private func recognize(_ item: PhotosPickerItem) async {
        isRecognizing = true
        errorMessage = nil
        defer {
            isRecognizing = false
        }

        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                throw ShiftOCRServiceError.invalidImage
            }
            previewImage = image
            let lines = try await ocrService.recognizeLines(from: image)
            recognizedLines = lines
            let parsed = ShiftOCRParser.parse(
                lines: lines,
                referenceDate: Date(),
                calendar: model.calendar
            )
            if parsed.isEmpty {
                errorMessage = "识别到了文字，但没有找到明确日期/班次。可以查看识别文字，或点“手动添加一天班次”补全。"
            } else {
                editableShifts = parsed.map {
                    EditableAttendanceShift(shift: $0, calendar: model.calendar)
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() {
        let wasImageImport = model.settings.attendance.mode == .imageImport
        let cleaned = editableShifts.map {
            $0.makeAttendanceShift(calendar: model.calendar)
        }
        guard !cleaned.isEmpty else {
            errorMessage = "请至少添加一天班次"
            return
        }
        let missingNameIndex = editableShifts.firstIndex {
            !$0.isRestDay && $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard missingNameIndex == nil else {
            errorMessage = "请填写班次名称"
            return
        }
        model.importAttendanceShifts(
            cleaned,
            replacingExistingImageImport: wasImageImport
        )
        dismiss()
    }
}
