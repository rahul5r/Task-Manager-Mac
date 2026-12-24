import SwiftUI

struct ProcessesView: View {
    @Bindable var store: MetricsStore

    enum SortColumn: String, CaseIterable {
        case name = "Name"
        case cpu = "CPU"
        case memory = "Memory"
        case threads = "Threads"
        case pid = "PID"
    }

    @State private var searchText = ""
    @State private var sortColumn: SortColumn = .cpu
    @State private var sortAscending = false
    @State private var selectedPID: Int32?
    @State private var showApps = true
    @State private var showBackground = true
    @State private var pendingForceKill: ProcessEntry?

    var body: some View {
        VStack(spacing: 0) {
            // Filter + summary toolbar
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12))
                    TextField("Search processes or PID", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(TMPalette.chartBackground, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(TMPalette.cardBorder, lineWidth: 1))
                .frame(maxWidth: 260)

                Spacer()

                if let entry = selectedEntry {
                    Button {
                        store.endTask(entry, force: false)
                    } label: {
                        Label("End task", systemImage: "xmark.octagon")
                            .font(.system(size: 12))
                    }
                    .controlSize(.small)

                    Button("Force quit") {
                        pendingForceKill = entry
                    }
                    .controlSize(.small)
                    .tint(.red)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)

            Divider()

            // Header row with global utilization heat summary like Windows Task Manager.
            HStack(spacing: 0) {
                sortHeader(.name, title: "Name", width: nil, align: .leading)
                sortHeader(.cpu, title: String(format: "%.0f%%  CPU", store.current.cpu.totalPercent), width: 92, align: .trailing)
                sortHeader(.memory, title: String(format: "%.0f%%  Memory", store.current.memory.usedPercent), width: 112, align: .trailing)
                sortHeader(.threads, title: "Threads", width: 72, align: .trailing)
                sortHeader(.pid, title: "PID", width: 68, align: .trailing)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.03))

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    sectionHeader("Apps (\(apps.count))", expanded: $showApps)
                    if showApps {
                        ForEach(apps) { proc in
                            processRow(proc)
                        }
                    }

                    sectionHeader("Background processes (\(background.count))", expanded: $showBackground)
                        .padding(.top, 6)
                    if showBackground {
                        ForEach(background) { proc in
                            processRow(proc)
                        }
                    }
                }
                .padding(.bottom, 12)
            }
        }
        .confirmationDialog(
            "Force quit \(pendingForceKill?.name ?? "process")?",
            isPresented: Binding(
                get: { pendingForceKill != nil },
                set: { if !$0 { pendingForceKill = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Force Quit (SIGKILL)", role: .destructive) {
                if let target = pendingForceKill {
                    store.endTask(target, force: true)
                }
                pendingForceKill = nil
            }
            Button("Cancel", role: .cancel) {
                pendingForceKill = nil
            }
        } message: {
            Text("Unsaved work in this process will be lost immediately.")
        }
    }

    private var filtered: [ProcessEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = query.isEmpty
            ? store.processes
            : store.processes.filter {
                $0.name.lowercased().contains(query) ||
                String($0.pid).contains(query) ||
                $0.username.lowercased().contains(query)
            }
        return base.sorted { lhs, rhs in
            let asc = sortAscending
            switch sortColumn {
            case .name:
                let cmp = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                return asc ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            case .cpu:
                return asc ? (lhs.cpuPercent < rhs.cpuPercent) : (lhs.cpuPercent > rhs.cpuPercent)
            case .memory:
                return asc ? (lhs.memoryBytes < rhs.memoryBytes) : (lhs.memoryBytes > rhs.memoryBytes)
            case .threads:
                return asc ? (lhs.threadCount < rhs.threadCount) : (lhs.threadCount > rhs.threadCount)
            case .pid:
                return asc ? (lhs.pid < rhs.pid) : (lhs.pid > rhs.pid)
            }
        }
    }

    private var apps: [ProcessEntry] {
        filtered.filter(\.isGUIApp)
    }

    private var background: [ProcessEntry] {
        filtered.filter { !$0.isGUIApp }
    }

    private var selectedEntry: ProcessEntry? {
        guard let pid = selectedPID else { return nil }
        return store.processes.first(where: { $0.pid == pid })
    }

    private func sortHeader(_ col: SortColumn, title: String, width: CGFloat?, align: Alignment) -> some View {
        Button {
            if sortColumn == col {
                sortAscending.toggle()
            } else {
                sortColumn = col
                sortAscending = (col == .name)
            }
        } label: {
            HStack(spacing: 4) {
                if align == .trailing { Spacer(minLength: 0) }
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if sortColumn == col {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                if align == .leading { Spacer(minLength: 0) }
            }
            .frame(width: width, alignment: align)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sectionHeader(_ title: String, expanded: Binding<Bool>) -> some View {
        Button {
            expanded.wrappedValue.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.035))
        }
        .buttonStyle(.plain)
    }

    private func processRow(_ proc: ProcessEntry) -> some View {
        let isSelected = selectedPID == proc.pid
        return HStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: store.icon(for: proc))
                    .resizable()
                    .frame(width: 16, height: 16)
                Text(proc.name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(String(format: "%.1f%%", proc.cpuPercent))
                .font(.system(size: 12))
                .monospacedDigit()
                .frame(width: 92, alignment: .trailing)
                .padding(.vertical, 4)
                .background(heatColor(proc.cpuPercent, scale: 80))

            Text(MetricsFormat.bytesCompact(proc.memoryBytes))
                .font(.system(size: 12))
                .monospacedDigit()
                .frame(width: 112, alignment: .trailing)
                .padding(.vertical, 4)
                .background(heatColor(Double(proc.memoryBytes) / 1_048_576.0, scale: 1500))

            Text("\(proc.threadCount)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .trailing)

            Text("\(proc.pid)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 68, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .frame(height: 26)
        .background(isSelected ? TMPalette.accent.opacity(0.18) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture {
            selectedPID = proc.pid
        }
        .contextMenu {
            Button("End task (SIGTERM)") {
                store.endTask(proc, force: false)
            }
            Button("Force quit (SIGKILL)") {
                pendingForceKill = proc
            }
            if !proc.executablePath.isEmpty {
                Divider()
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: proc.executablePath)])
                }
            }
        }
    }

    private func heatColor(_ value: Double, scale: Double) -> Color {
        let ratio = min(1, max(0, value / scale))
        if ratio < 0.04 { return .clear }
        return Color.orange.opacity(0.08 + ratio * 0.28)
    }
}

