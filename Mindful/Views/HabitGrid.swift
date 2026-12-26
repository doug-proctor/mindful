import SwiftUI

/// The weeks × weekdays grid of coloured squares.
/// Each column is one week (Monday at the top). The last column is the current week.
struct HabitGrid: View {
    let habit: Habit
    var weeks: Int = 12
    var cellSize: CGSize
    var spacing: CGFloat = 5
    /// The day drawn with the black outline. nil = no selection.
    var selectedDay: Date? = nil
    /// When set, every past or present day is a button.
    var onSelect: ((Date) -> Void)? = nil
    /// Days before this day get a faint placeholder square that cannot be tapped.
    /// The placeholders only make the grid read as a grid. nil = no placeholders.
    var firstDay: Date? = nil

    /// How many columns fill the screen width, and the square size that makes
    /// them fill it exactly.
    struct Fit {
        var columns: Int
        var cellSize: CGSize
    }

    /// Fits columns into `width`, after `padding` on each side. The column count
    /// is the one that keeps the squares closest to `nominalCellSize`. The squares
    /// then grow or shrink so the grid's left and right edges are exactly
    /// `padding` from the edges of the screen. Height changes by the same factor.
    static func fit(width: CGFloat, nominalCellSize: CGSize, spacing: CGFloat = 5, padding: CGFloat = 20) -> Fit {
        let available = width - padding * 2
        guard available > nominalCellSize.width else {
            return Fit(columns: 0, cellSize: nominalCellSize)
        }
        let columns = max(1, Int(((available + spacing) / (nominalCellSize.width + spacing)).rounded()))
        let cellWidth = (available - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let scale = cellWidth / nominalCellSize.width
        return Fit(columns: columns, cellSize: CGSize(width: cellWidth, height: nominalCellSize.height * scale))
    }

    @Environment(HabitStore.self) private var store

    private let calendar = Calendar.habits

    var body: some View {
        let today = calendar.startOfDay(for: .now)
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today

        HStack(spacing: spacing) {
            ForEach(0..<weeks, id: \.self) { week in
                let weekStart = calendar.date(byAdding: .day, value: (week - (weeks - 1)) * 7, to: thisWeek)!
                VStack(spacing: spacing) {
                    ForEach(0..<7, id: \.self) { weekday in
                        let day = calendar.date(byAdding: .day, value: weekday, to: weekStart)!
                        cell(for: day, today: today)
                            .zIndex(isSelected(day) ? 1 : 0)
                    }
                }
                .zIndex(containsSelection(weekStart) ? 1 : 0)
            }
        }
    }

    @ViewBuilder
    private func cell(for day: Date, today: Date) -> some View {
        if day > today {
            Color.clear.frame(width: cellSize.width, height: cellSize.height)
        } else if let firstDay, day < firstDay {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color("DayEmpty").opacity(0.35))
                .frame(width: cellSize.width, height: cellSize.height)
                .accessibilityHidden(true)
        } else if let onSelect {
            // A tap gesture, not a Button: a Button runs its action inside its own
            // press-release animation, which made the selection outline slow.
            square(for: day)
                .onTapGesture { onSelect(day) }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onSelect(day) }
                .accessibilityLabel(accessibilityLabel(for: day))
                .accessibilityAddTraits(isSelected(day) ? .isSelected : [])
        } else {
            square(for: day)
        }
    }

    private func square(for day: Date) -> some View {
        let selected = isSelected(day)
        let shape = RoundedRectangle(cornerRadius: selected ? 5 : 4)
        let hasNote = !store.entry(for: habit.id, on: day).note.isEmpty
        let status = store.status(of: habit, on: day)

        return shape
            .fill(color(for: status))
            .overlay {
                if hasNote {
                    Circle()
                        .fill(noteDotColor(for: status))
                        .frame(width: cellSize.width * 0.3)
                }
            }
            // The outline is always drawn and shown with opacity. An `if` here would
            // insert a new view, and its default fade-in is much slower than the
            // selection animation.
            .overlay {
                shape.strokeBorder(.white, lineWidth: 1.3)
                    .opacity(selected ? 1 : 0)
            }
            .background {
                shape.inset(by: -3.9).fill(Color.primary)
                    .opacity(selected ? 1 : 0)
            }
            .frame(width: cellSize.width, height: cellSize.height)
            .scaleEffect(selected ? 1.3 : 1)
            .contentShape(.rect)
    }

    private func color(for status: DayStatus) -> Color {
        switch status {
        case .empty: Color("DayEmpty")
        case .done: Color("DayDone")
        case .missed: Color("DayMissed")
        }
    }

    /// A slightly darker shade of the square's own color.
    private func noteDotColor(for status: DayStatus) -> Color {
        switch status {
        case .empty: Color("DayNoteDotEmpty")
        case .done: Color("DayNoteDot")
        case .missed: Color("DayNoteDotMissed")
        }
    }

    private func isSelected(_ day: Date) -> Bool {
        guard let selectedDay else { return false }
        return calendar.isDate(day, inSameDayAs: selectedDay)
    }

    private func containsSelection(_ weekStart: Date) -> Bool {
        guard let selectedDay else { return false }
        return calendar.isDate(selectedDay, equalTo: weekStart, toGranularity: .weekOfYear)
    }

    private func accessibilityLabel(for day: Date) -> String {
        let date = day.formatted(date: .complete, time: .omitted)
        switch store.status(of: habit, on: day) {
        case .empty: return "\(date), not logged"
        case .done: return "\(date), done"
        case .missed: return "\(date), missed"
        }
    }
}
