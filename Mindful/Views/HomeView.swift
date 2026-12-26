import SwiftUI

/// Figma frame "Home screen" (14:947).
struct HomeView: View {
    @Environment(HabitStore.self) private var store
    @State private var path: [Habit.ID] = []
    @State private var showingNewHabit = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.habits.isEmpty {
                    ContentUnavailableView {
                        Label("No habits", systemImage: "square.grid.3x3")
                    } actions: {
                        Button("New habit") { showingNewHabit = true }
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(store.habits) { habit in
                                HabitSummary(habit: habit) {
                                    path.append(habit.id)
                                }
                            }
                        }
                        .padding(.bottom)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Tracker")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New habit", systemImage: "plus") {
                        showingNewHabit = true
                    }
                }
            }
            .navigationDestination(for: Habit.ID.self) { id in
                HabitDetailView(habitID: id)
            }
            .sheet(isPresented: $showingNewHabit) {
                HabitFormView(mode: .new)
            }
        }
    }
}

/// One habit on the home screen: its name and its history grid.
///
/// The grid scrolls sideways to go back in time. It starts at the current week,
/// on the right. Opening the habit uses a tap gesture, not a NavigationLink:
/// a link is a button, and a button inside a scroll view treats the start of a
/// swipe as a press and dims.
private struct HabitSummary: View {
    let habit: Habit
    let open: () -> Void

    @Environment(HabitStore.self) private var store
    /// Starts at the trailing edge so the current week is on screen.
    @State private var gridPosition = ScrollPosition(edge: .trailing)
    /// Width of the grid's scroll view, so the grid can fill it.
    @State private var viewportWidth: CGFloat = 0

    /// Smaller than the detail screen's squares, so each grid is about 33% shorter
    /// and more weeks fit across the screen.
    private static let cellSize = CGSize(width: 18.75, height: 17.4)
    /// Gap between squares. Same ratio to the square width as the detail screen:
    /// 5 pt gap / 34.6 pt square.
    private static let spacing = cellSize.width * 5 / 34.6

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(habit.name)
                .font(.title2.bold())
                .foregroundStyle(.primary)
                .frame(minHeight: 41)
                .padding(.horizontal, 20)

            ScrollView(.horizontal) {
                // Real squares start on the day the habit was created. Faint
                // placeholder squares fill the rest of the screen width.
                let firstDay = store.firstDay(of: habit)
                let fit = HabitGrid.fit(width: viewportWidth, nominalCellSize: Self.cellSize, spacing: Self.spacing)
                HabitGrid(
                    habit: habit,
                    weeks: max(store.weeks(from: firstDay), fit.columns),
                    cellSize: fit.cellSize,
                    spacing: Self.spacing,
                    firstDay: firstDay
                )
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewportWidth = $0 }
            // When the grid is narrower than the screen, it sits at the right edge.
            .defaultScrollAnchor(.trailing, for: .alignment)
            .scrollPosition($gridPosition)
        }
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(habit.name)
        .accessibilityHint("Opens the habit")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
    }
}

#Preview {
    HomeView()
        .environment(HabitStore.sample())
}
