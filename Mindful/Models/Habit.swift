import Foundation

nonisolated struct Habit: Identifiable, Hashable, Codable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Codable, Sendable {
        case boolean
        case duration

        var id: Self { self }

        var title: String {
            switch self {
            case .boolean: "Boolean"
            case .duration: "Duration"
            }
        }
    }

    let id: UUID
    var name: String
    var details: String
    var kind: Kind
    /// Sets the order of habits on every device.
    var createdAt: Date
    /// When name, description or type last changed. The newest version wins
    /// when two devices changed the same habit.
    var updatedAt: Date

    init(id: UUID = UUID(), name: String, details: String = "", kind: Kind, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.details = details
        self.kind = kind
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    /// Files saved before the date fields existed have no dates. They read as
    /// `distantPast`, so any newer change wins over them.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        details = try container.decodeIfPresent(String.self, forKey: .details) ?? ""
        kind = try container.decode(Kind.self, forKey: .kind)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
    }
}

/// What the user logged for one habit on one day.
nonisolated struct DayEntry: Hashable, Codable, Sendable {
    /// Boolean habits: true = Yes, false = No, nil = not logged.
    var answer: Bool?
    /// Duration habits: minutes spent. 0 = not logged.
    var minutes: Int = 0
    var note: String = ""
    /// When this entry last changed. The newest version wins when two devices
    /// changed the same day.
    var updatedAt: Date = .distantPast

    init(answer: Bool? = nil, minutes: Int = 0, note: String = "") {
        self.answer = answer
        self.minutes = minutes
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        answer = try container.decodeIfPresent(Bool.self, forKey: .answer)
        minutes = try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
    }
}

enum DayStatus {
    case empty, done, missed
}

extension Calendar {
    /// Weeks start on Monday, so each grid row is one weekday (Mon at the top).
    nonisolated static var habits: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }
}

/// Everything that is saved in habits.json.
nonisolated struct HabitData: Codable, Equatable, Sendable {
    var habits: [Habit] = []
    /// Habit ID → day key ("2026-11-06") → entry. Day keys are calendar dates,
    /// not timestamps, so a change of time zone does not move entries to another day.
    var entries: [Habit.ID: [String: DayEntry]] = [:]
    /// Habit ID → when it was deleted. Kept so that a merge with an older copy
    /// from another device does not bring a deleted habit back.
    var deleted: [Habit.ID: Date] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        habits = try container.decodeIfPresent([Habit].self, forKey: .habits) ?? []
        entries = try container.decodeIfPresent([Habit.ID: [String: DayEntry]].self, forKey: .entries) ?? [:]
        deleted = try container.decodeIfPresent([Habit.ID: Date].self, forKey: .deleted) ?? [:]
    }

    /// Combines 2 copies of the data, for example from 2 devices.
    /// For each habit and each day, the copy with the later `updatedAt` wins.
    /// A habit deleted after its last change stays deleted.
    static func merged(_ a: HabitData, _ b: HabitData) -> HabitData {
        var result = HabitData()
        result.deleted = a.deleted.merging(b.deleted, uniquingKeysWith: max)

        var habitsByID: [Habit.ID: Habit] = [:]
        for habit in a.habits + b.habits {
            if let existing = habitsByID[habit.id], existing.updatedAt >= habit.updatedAt { continue }
            habitsByID[habit.id] = habit
        }
        result.habits = habitsByID.values
            .filter { habit in
                guard let deletedAt = result.deleted[habit.id] else { return true }
                return habit.updatedAt > deletedAt
            }
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }

        for habit in result.habits {
            let days = (a.entries[habit.id] ?? [:]).merging(b.entries[habit.id] ?? [:]) { first, second in
                first.updatedAt >= second.updatedAt ? first : second
            }
            if !days.isEmpty { result.entries[habit.id] = days }
        }
        return result
    }
}
