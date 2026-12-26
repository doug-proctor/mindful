import Foundation
import Observation

/// Holds the habits and what was logged each day, for the screens.
///
/// Every change is passed to `HabitFile`, which saves it locally and to iCloud
/// Drive. Changes that arrive from other devices are merged in with
/// `HabitData.merged`.
@Observable
final class HabitStore {
    private var data: HabitData
    /// nil = keep in memory only (previews and sample data).
    @ObservationIgnored private let file: HabitFile?

    var habits: [Habit] { data.habits }

    private init(data: HabitData, file: HabitFile?) {
        self.data = data
        self.file = file
    }

    /// The app's store: shows the local copy at once, then syncs with iCloud.
    static func saved() -> HabitStore {
        let file = HabitFile()
        let store = HabitStore(data: file.loadLocal(), file: file)
        file.start { [weak store] incoming in
            store?.receive(incoming)
        }
        return store
    }

    /// Call with true when the app comes to the front and false when it leaves.
    func setActive(_ active: Bool) {
        file?.setActive(active)
    }

    /// Merges data read from iCloud. If this device has changes that the iCloud
    /// copy does not, saves the merged data back.
    private func receive(_ incoming: HabitData) {
        let merged = HabitData.merged(data, incoming)
        if merged != data { data = merged }
        if merged != incoming { file?.save(merged) }
    }

    private func save() {
        file?.save(data)
    }

    // MARK: Reading

    func habit(_ id: Habit.ID) -> Habit? {
        data.habits.first { $0.id == id }
    }

    func entry(for habitID: Habit.ID, on day: Date) -> DayEntry {
        data.entries[habitID]?[Self.key(day)] ?? DayEntry()
    }

    func status(of habit: Habit, on day: Date) -> DayStatus {
        let entry = entry(for: habit.id, on: day)
        switch habit.kind {
        case .boolean:
            switch entry.answer {
            case true?: return .done
            case false?: return .missed
            case nil: return .empty
            }
        case .duration:
            // No minutes logged counts as missed, so the square is red.
            return entry.minutes > 0 ? .done : .missed
        }
    }

    /// The first day the habit detail grid shows: the day the habit was created.
    /// Habits saved before `createdAt` existed have `distantPast`. For those, the
    /// earliest logged day is used, or today when nothing is logged.
    func firstDay(of habit: Habit) -> Date {
        let calendar = Calendar.habits
        if habit.createdAt != .distantPast {
            return calendar.startOfDay(for: habit.createdAt)
        }
        if let firstKey = data.entries[habit.id]?.keys.min(),
           let day = Self.date(fromKey: firstKey) {
            return calendar.startOfDay(for: day)
        }
        return calendar.startOfDay(for: .now)
    }

    /// How many week columns a grid needs to show every day from `firstDay`
    /// to today, counting the current week.
    func weeks(from firstDay: Date) -> Int {
        let calendar = Calendar.habits
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: .now)?.start,
              let firstWeek = calendar.dateInterval(of: .weekOfYear, for: firstDay)?.start
        else { return 1 }
        let weeksBack = calendar.dateComponents([.weekOfYear], from: firstWeek, to: thisWeek).weekOfYear ?? 0
        return max(1, weeksBack + 1)
    }

    // MARK: Changing

    func setEntry(_ entry: DayEntry, for habitID: Habit.ID, on day: Date) {
        var entry = entry
        entry.updatedAt = .now
        data.entries[habitID, default: [:]][Self.key(day)] = entry
        save()
    }

    func add(_ habit: Habit) {
        data.habits.append(habit)
        save()
    }

    func update(_ habit: Habit) {
        guard let index = data.habits.firstIndex(where: { $0.id == habit.id }) else { return }
        var habit = habit
        habit.updatedAt = .now
        data.habits[index] = habit
        save()
    }

    func delete(_ habitID: Habit.ID) {
        data.habits.removeAll { $0.id == habitID }
        data.entries[habitID] = nil
        data.deleted[habitID] = .now
        save()
    }

    // MARK: Day keys

    /// "2026-11-06" for 6 Nov 2026 in the current calendar. Zero-padded, so keys
    /// sort in date order.
    private static func key(_ day: Date) -> String {
        let parts = Calendar.habits.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func date(fromKey key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.habits.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

// MARK: - Sample data

extension HabitStore {
    /// Three habits with the same history as the Figma file. For Xcode previews
    /// and development only. The app itself starts from `saved()`.
    ///
    /// Each pattern is the 12-week × 7-day grid from the design, one string per row.
    /// `.` = nothing logged, `g` = done, `r` = missed, `n` = done with a note,
    /// `T` = today (nothing logged yet). Missing characters at the end of a row are future days.
    static func sample(today: Date = .now) -> HabitStore {
        // Created on the Monday of the first of the 12 weeks, so every pattern day
        // is on or after the creation day.
        let calendar = Calendar.habits
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let createdAt = calendar.date(byAdding: .day, value: -11 * 7, to: thisWeek) ?? today
        let habit1 = Habit(name: "Habit 1", kind: .boolean, createdAt: createdAt)
        let habit2 = Habit(name: "Habit 2", kind: .duration, createdAt: createdAt)
        let habit3 = Habit(name: "Habit 3", kind: .duration, createdAt: createdAt)

        let habit1Pattern = [
            "........ggrg",
            ".......ggrgr",
            "........rggg",
            ".......ggrg.",
            ".......grggT",
            "g.......ggr",
            "......g.grr",
        ]
        let habit2Pattern = [
            "........gg.n",
            ".......gg.g.",
            ".........ngg",
            ".......ng.g.",
            ".......g.gnT",
            "g.......gg.",
            "......g.g..",
        ]
        let habit3Pattern = [
            "........gg.g",
            ".......gg.g.",
            ".........ggg",
            ".......gg.g.",
            ".......g.ggT",
            "g.......gg.",
            "......g.g..",
        ]

        // In memory only: sample data is never written to habits.json.
        var data = HabitData()
        data.habits = [habit1, habit2, habit3]
        let store = HabitStore(data: data, file: nil)
        store.fill(habit1, from: habit1Pattern, today: today)
        store.fill(habit2, from: habit2Pattern, today: today)
        store.fill(habit3, from: habit3Pattern, today: today)
        return store
    }

    private func fill(_ habit: Habit, from pattern: [String], today: Date) {
        let calendar = Calendar.habits
        // Each character keeps its row and column from the design, so the home
        // screen looks like the Figma file whichever weekday today is.
        let todayRow = (calendar.component(.weekday, from: today) - calendar.firstWeekday + 7) % 7
        for (row, line) in pattern.enumerated() {
            for (column, symbol) in line.enumerated() {
                let daysAgo = (11 - column) * 7 + (todayRow - row)
                guard daysAgo > 0,
                      let day = calendar.date(byAdding: .day, value: -daysAgo, to: today)
                else { continue }

                var entry = DayEntry()
                switch symbol {
                case "g", "n":
                    entry.answer = true
                    // Row 5, week 11 is the "7 days ago" cell in the design: 20 mins.
                    entry.minutes = (row, column) == (4, 10) ? 20 : [10, 15, 25, 30][daysAgo % 4]
                    if symbol == "n" { entry.note = "Felt good." }
                case "r":
                    entry.answer = false
                default:
                    continue
                }
                if habit.kind == .duration { entry.answer = nil }
                setEntry(entry, for: habit.id, on: day)
            }
        }
    }
}
