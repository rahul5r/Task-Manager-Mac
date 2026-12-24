import SwiftUI

struct ContentView: View {
    @Bindable var store: MetricsStore
    @State private var showRunTaskSheet = false
    @State private var newTaskInput = ""
    @State private var newTaskError: String?

    var body: some View {
        HStack(spacing: 0) {
            navigationRail

            Divider()

            VStack(spacing: 0) {
                topHeaderBar
                Divider()

                Group {
                    switch store.selectedSection {
                    case .processes: ProcessesView(store: store)
                    case .performance: PerformanceView(store: store)
                    case .appHistory: AppHistoryView(store: store)
                    case .startup: StartupAppsView(store: store)
                    case .users: UsersView(store: store)
                    case .details: DetailsView(store: store)
                    case .settings: SettingsView(store: store)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(TMPalette.contentBackground)
            }
        }
        .background(TMPalette.contentBackground)
        .sheet(isPresented: $showRunTaskSheet) {
            runNewTaskSheet
        }
    }

    private var navigationRail: some View {
        VStack(spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    store.sidebarExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 15, weight: .regular))
                        .frame(width: 24)
                    if store.sidebarExpanded {
                        Text("Task Manager")
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                        Spacer()
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Toggle navigation labels")
            .padding(.top, 8)

            ForEach(NavSection.allCases.filter { $0 != .settings }) { section in
                railItem(section)
            }

            Spacer()

            railItem(.settings)
                .padding(.bottom, 10)
        }
        .frame(width: store.sidebarExpanded ? 178 : 50)
        .background(TMPalette.railBackground)
    }

    private func railItem(_ section: NavSection) -> some View {
        let isSelected = store.selectedSection == section
        return Button {
            store.selectedSection = section
        } label: {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.08) : Color.clear)

                if isSelected {
                    Capsule()
                        .fill(TMPalette.accent)
                        .frame(width: 3, height: 18)
                        .padding(.leading, 2)
                }

                HStack(spacing: 12) {
                    Image(systemName: section.systemImage)
                        .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? TMPalette.accent : Color.primary.opacity(0.8))
                        .frame(width: 24)

                    if store.sidebarExpanded {
                        Text(section.rawValue)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                    }
                }
                .padding(.horizontal, 10)
            }
            .frame(height: 36)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(section.rawValue)
    }

    private var topHeaderBar: some View {
        HStack(spacing: 12) {
            Text(store.selectedSection.rawValue)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.primary)

            if let msg = store.statusMessage {
                Text(msg)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, 8)
            }

            Spacer()

            Button {
                newTaskError = nil
                newTaskInput = ""
                showRunTaskSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.rectangle.on.rectangle")
                        .font(.system(size: 12))
                    Text("Run new task")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Menu {
                Menu("Update speed") {
                    ForEach(UpdateSpeed.allCases) { speed in
                        Button {
                            store.updateSpeed = speed
                        } label: {
                            HStack {
                                Text(speed.descriptionLabel)
                                if store.updateSpeed == speed {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }

                Toggle("Always on top", isOn: $store.alwaysOnTop)

                Divider()

                Button("Refresh now") {
                    store.refreshNow()
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(TMPalette.contentBackground)
    }

    private var runNewTaskSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Create new task")
                .font(.system(size: 16, weight: .semibold))
            Text("Type the name of an application (e.g. Safari, Terminal), a file path, a URL, or a shell command.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            TextField("Open:", text: $newTaskInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submitNewTask)

            if let newTaskError {
                Text(newTaskError)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    showRunTaskSheet = false
                }
                .keyboardShortcut(.cancelAction)

                Button("OK", action: submitNewTask)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func submitNewTask() {
        switch store.runNewTask(newTaskInput) {
        case .success:
            showRunTaskSheet = false
        case .failure(let error):
            newTaskError = error.localizedDescription
        }
    }
}

