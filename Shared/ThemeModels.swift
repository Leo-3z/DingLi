import Foundation

enum AppThemeKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case forest
    case ocean
    case sunset
    case berry
    case amber
    case indigo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .forest:
            return "森绿"
        case .ocean:
            return "海蓝"
        case .sunset:
            return "暖橙"
        case .berry:
            return "莓红"
        case .amber:
            return "琥珀"
        case .indigo:
            return "靛青"
        }
    }

    var primaryHex: String {
        switch self {
        case .forest:
            return "#247A64"
        case .ocean:
            return "#2563A6"
        case .sunset:
            return "#C5522D"
        case .berry:
            return "#A33F63"
        case .amber:
            return "#946510"
        case .indigo:
            return "#4257A6"
        }
    }

    var primaryPressedHex: String {
        switch self {
        case .forest:
            return "#1B5F4E"
        case .ocean:
            return "#1D4D82"
        case .sunset:
            return "#9C3F21"
        case .berry:
            return "#7D2F4C"
        case .amber:
            return "#714C0B"
        case .indigo:
            return "#324382"
        }
    }

    var secondaryHex: String {
        switch self {
        case .forest:
            return "#386FA4"
        case .ocean:
            return "#278A8A"
        case .sunset:
            return "#7A5BA8"
        case .berry:
            return "#586FC9"
        case .amber:
            return "#2E7B82"
        case .indigo:
            return "#168A7C"
        }
    }

    var contactAccentHex: String {
        switch self {
        case .forest:
            return "#D2643F"
        case .ocean:
            return "#DD7440"
        case .sunset:
            return "#D8A134"
        case .berry:
            return "#D9792D"
        case .amber:
            return "#C95432"
        case .indigo:
            return "#D36A45"
        }
    }
}
