import SwiftUI
import WidgetKit

@main
struct DingLiWidgetBundle: WidgetBundle {
    var body: some Widget {
        DingLiCalendarWidget()
    }
}

struct DingLiCalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: SharedConfig.widgetKind,
            provider: CalendarTimelineProvider()
        ) { entry in
            CalendarWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("钉历 · 日程")
        .description("快速查看下一项日程、今日安排和本周节奏。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryInline,
            .accessoryRectangular,
            .accessoryCircular
        ])
        .contentMarginsDisabled()
    }
}
