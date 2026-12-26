import SwiftUI

/// Figma frames "Habit detail view - today" (14:402 boolean, 14:779 duration)
/// and "Habit detail view - 7 days ago" (14:2506).
/// Tapping a square in the grid selects that day and shows its entry below.
struct HabitDetailView: View {
    let habitID: Habit.ID

    @Environment(HabitStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDay = Calendar.habits.startOfDay(for: .now)
    @State private var showingEdit = false
    @State private var deleteRequested = false
    /// Starts at the trailing edge so the current week is on screen.
    @State private var gridPosition = ScrollPosition(edge: .trailing)
    /// Width of the grid's scroll view, so the grid can fill it.
    @State private var viewportWidth: CGFloat = 0

    private static let cellSize = CGSize(width: 34.6, height: 32.1)

    var body: some View {
        if let habit = store.habit(habitID) {
            content(for: habit)
        } else {
            ContentUnavailableView("Habit deleted", systemImage: "trash")
        }
    }

    private func content(for habit: Habit) -> some View {
        // Real squares start on the day the habit was created. Faint placeholder
        // squares fill the rest of the screen width.
        let firstDay = store.firstDay(of: habit)
        let fit = HabitGrid.fit(width: viewportWidth, nominalCellSize: Self.cellSize)
        return ScrollView {
            VStack(alignment: .leading, spacing: 27) {
                ScrollView(.horizontal) {
                    HabitGrid(
                        habit: habit,
                        weeks: max(store.weeks(from: firstDay), fit.columns),
                        cellSize: fit.cellSize,
                        selectedDay: selectedDay,
                        onSelect: { day in selectedDay = day },
                        firstDay: firstDay
                    )
                    // Only the selection outline animates. The heading and fields
                    // below change at once.
                    .animation(.snappy(duration: 0.07), value: selectedDay)
                    // Room for the enlarged, outlined square of the selected day.
                    .padding(.vertical, 12)
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewportWidth = $0 }
                // When the grid is narrower than the screen, it sits at the right edge.
                .defaultScrollAnchor(.trailing, for: .alignment)
                .scrollPosition($gridPosition)

                VStack(alignment: .leading, spacing: 12) {
                    Text(dayTitle)
                        .font(.title2.bold())

                    switch habit.kind {
                    case .boolean:
                        YesNoPicker(answer: entry.answer)
                    case .duration:
                        TimeSpentRow(minutes: entry.minutes)
                    }

                    TextField("Notes...", text: entry.note, axis: .vertical)
                        .lineLimit(6...)
                        .padding(20)
                        .frame(minHeight: 182, alignment: .topLeading)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 10))
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(habit.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { showingEdit = true }
            }
        }
        .sheet(isPresented: $showingEdit, onDismiss: deleteIfRequested) {
            HabitFormView(mode: .edit(habit)) {
                deleteRequested = true
            }
        }
    }

    private var entry: Binding<DayEntry> {
        Binding(
            get: { store.entry(for: habitID, on: selectedDay) },
            set: { store.setEntry($0, for: habitID, on: selectedDay) }
        )
    }

    private var dayTitle: String {
        if Calendar.habits.isDateInToday(selectedDay) { return "Today" }
        // For example "Fri 6 Nov". The order follows the device's region.
        return selectedDay.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private func deleteIfRequested() {
        guard deleteRequested else { return }
        store.delete(habitID)
        dismiss()
    }
}

/// Figma component set "Frame 12" (14:3054): two buttons. A chosen Yes turns green and a
/// chosen No turns red, to match the grid colours. (The Figma variant shows No in green.)
/// Tapping the chosen button again clears the answer.
private struct YesNoPicker: View {
    @Binding var answer: Bool?

    var body: some View {
        HStack(spacing: 12) {
            option("Yes", value: true)
            option("No", value: false)
        }
        .sensoryFeedback(.selection, trigger: answer)
    }

    private func option(_ title: String, value: Bool) -> some View {
        let isChosen = answer == value
        return Button {
            withAnimation(.snappy) { answer = isChosen ? nil : value }
        } label: {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(isChosen ? Color.white : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    isChosen
                        ? Color(value ? "DayDone" : "DayMissed")
                        : Color(.secondarySystemGroupedBackground),
                    in: .rect(cornerRadius: 10)
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// "Time spent" row for duration habits. The value is a menu of 5-minute steps.
private struct TimeSpentRow: View {
    @Binding var minutes: Int

    var body: some View {
        LabeledContent("Time spent") {
            Picker("Time spent", selection: $minutes) {
                Text("None").tag(0)
                ForEach(Array(stride(from: 5, through: 180, by: 5)), id: \.self) { value in
                    Text("\(value) mins").tag(value)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(.primary)
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 48)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 10))
    }
}

#Preview {
    let store = HabitStore.sample()
    NavigationStack {
        HabitDetailView(habitID: store.habits[0].id)
    }
    .environment(store)
}
