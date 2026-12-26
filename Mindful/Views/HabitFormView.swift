import SwiftUI

/// Figma frames "New habit" (14:2852) and "Edit habit" (14:2946). Shown as a sheet.
struct HabitFormView: View {
    enum Mode {
        case new
        case edit(Habit)
    }

    let mode: Mode
    /// Called when the user confirms "Delete habit". The presenter removes the habit.
    var onDelete: () -> Void = {}

    @Environment(HabitStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var details: String
    @State private var kind: Habit.Kind
    @State private var confirmingDelete = false

    init(mode: Mode, onDelete: @escaping () -> Void = {}) {
        self.mode = mode
        self.onDelete = onDelete
        switch mode {
        case .new:
            _name = State(initialValue: "")
            _details = State(initialValue: "")
            _kind = State(initialValue: .boolean)
        case .edit(let habit):
            _name = State(initialValue: habit.name)
            _details = State(initialValue: habit.details)
            _kind = State(initialValue: habit.kind)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                }

                Section {
                    TextField("Description", text: $details, axis: .vertical)
                }

                Section {
                    ForEach(Habit.Kind.allCases) { option in
                        Button {
                            kind = option
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: kind == option ? "checkmark.circle.fill" : "circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(kind == option ? Color.blue : Color(.systemGray4))
                                Text(option.title)
                            }
                        }
                        .tint(Color(.label))
                        .accessibilityAddTraits(kind == option ? .isSelected : [])
                    }
                } header: {
                    Text("Type")
                        .font(.headline)
                        .foregroundStyle(Color(.label))
                        .textCase(nil)
                }

                if isEditing {
                    Section {
                        Button("Delete habit", role: .destructive) {
                            confirmingDelete = true
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit habit" : "New habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) { save() }
                        .disabled(trimmedName.isEmpty)
                }
            }
            .confirmationDialog("Delete this habit?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete habit", role: .destructive) {
                    onDelete()
                    dismiss()
                }
            } message: {
                Text("Its history will be removed.")
            }
        }
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        switch mode {
        case .new:
            store.add(Habit(name: trimmedName, details: details, kind: kind))
        case .edit(var habit):
            habit.name = trimmedName
            habit.details = details
            habit.kind = kind
            store.update(habit)
        }
        dismiss()
    }
}

#Preview("New") {
    HabitFormView(mode: .new)
        .environment(HabitStore.sample())
}

#Preview("Edit") {
    let store = HabitStore.sample()
    HabitFormView(mode: .edit(store.habits[1]))
        .environment(store)
}
