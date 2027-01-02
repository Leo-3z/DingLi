import Foundation

final class SharedStore: @unchecked Sendable {
    static let shared = SharedStore()

    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: SharedConfig.appGroupID) ?? .standard
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
    }

    func loadSnapshot() -> CalendarSnapshot {
        guard let data = defaults.data(forKey: SharedConfig.snapshotDefaultsKey),
              let snapshot = try? decoder.decode(CalendarSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }

    func saveSnapshot(_ snapshot: CalendarSnapshot) {
        guard let data = try? encoder.encode(snapshot) else {
            return
        }
        defaults.set(data, forKey: SharedConfig.snapshotDefaultsKey)
    }

    func loadSettings() -> AppSettings {
        guard let data = defaults.data(forKey: SharedConfig.settingsDefaultsKey),
              let settings = try? decoder.decode(AppSettings.self, from: data) else {
            return .default
        }
        return settings
    }

    func saveSettings(_ settings: AppSettings) {
        guard let data = try? encoder.encode(settings) else {
            return
        }
        defaults.set(data, forKey: SharedConfig.settingsDefaultsKey)
    }

    func loadShiftOverrides() -> [LocalShiftOverride] {
        guard let data = defaults.data(forKey: SharedConfig.shiftOverridesDefaultsKey),
              let overrides = try? decoder.decode([LocalShiftOverride].self, from: data) else {
            return []
        }
        return overrides.sorted { $0.date < $1.date }
    }

    func saveShiftOverrides(_ overrides: [LocalShiftOverride]) {
        guard let data = try? encoder.encode(overrides) else {
            return
        }
        defaults.set(data, forKey: SharedConfig.shiftOverridesDefaultsKey)
    }

    func loadFinalSnapshot(calendar: Calendar) -> CalendarSnapshot {
        var snapshot = loadSnapshot()
        snapshot.attendanceShifts = ShiftOverrideResolver.resolve(
            rawShifts: snapshot.attendanceShifts,
            overrides: loadShiftOverrides(),
            calendar: calendar
        )
        return snapshot
    }
}
