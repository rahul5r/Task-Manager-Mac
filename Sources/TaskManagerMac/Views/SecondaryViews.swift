import SwiftUI
import AppKit

struct AppHistoryView: View {
    let store: MetricsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Resource usage observed during this Task Manager session.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
            Divider()
            Table(store.appHistory) {
                TableColumn("Name") { item in
                    Text(item.name).font(.system(size: 12))
                }
                TableColumn("CPU time") { item in
                    Text(MetricsFormat.cpuDuration(item.totalCPUTimeSeconds))
                        .font(.system(size: 12))
                        .monospacedDigit()
                }
                .width(min: 100, ideal: 120)
                TableColumn("Peak memory") { item in
                    Text(MetricsFormat.bytesCompact(item.peakMemoryBytes))
                        .font(.system(size: 12))
                        .monospacedDigit()
                }
                .width(min: 100, ideal: 120)
                TableColumn("Bundle ID") { item in
                    Text(item.bundleIdentifier ?? "—")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct StartupAppsView: View {
    @Bindable var store: MetricsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("LaunchAgents & system daemons registered on this Mac.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Refresh") {
                    store.reloadStartupItems()
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)

            Divider()

            Table(store.startupItems) {
                TableColumn("Name") { item in
                    Text(item.label).font(.system(size: 12, weight: .medium))
                }
                TableColumn("Scope") { item in
                    Text(item.scope).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                .width(min: 120, ideal: 145)
                TableColumn("Status") { item in
                    Text(item.isEnabled ? "Enabled" : "Disabled")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(item.isEnabled ? Color.green : Color.secondary)
                }
                .width(78)
                TableColumn("Run at load") { item in
                    Text(item.runAtLoad ? "Yes" : "No")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .width(80)
                TableColumn("Actions") { item in
                    HStack(spacing: 6) {
                        Button("Reveal") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                        }
                        .controlSize(.mini)
                        if item.isUserEditable {
                            Button(item.isEnabled ? "Disable" : "Enable") {
                                store.toggleStartupItem(item)
                            }
                            .controlSize(.mini)
                        }
                    }
                }
                .width(120)
            }
        }
    }
}

struct UsersView: View {
    let store: MetricsStore

    var body: some View {
        Table(store.users) {
            TableColumn("User") { user in
                HStack(spacing: 6) {
                    Image(systemName: "person.circle")
                        .foregroundStyle(.secondary)
                    Text(user.username).font(.system(size: 12, weight: .medium))
                }
            }
            TableColumn("Session") { user in
                Text(user.terminal).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            .width(100)
            TableColumn("Status") { user in
                Text(user.status).font(.system(size: 11.5))
            }
            .width(90)
            TableColumn("Processes") { user in
                Text("\(user.processCount)").font(.system(size: 12)).monospacedDigit()
            }
            .width(90)
            TableColumn("CPU") { user in
                Text(String(format: "%.1f%%", user.cpuPercent)).font(.system(size: 12)).monospacedDigit()
            }
            .width(90)
            TableColumn("Memory") { user in
                Text(MetricsFormat.bytesCompact(user.memoryBytes)).font(.system(size: 12)).monospacedDigit()
            }
            .width(110)
        }
    }
}

struct DetailsView: View {
    @Bindable var store: MetricsStore
    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Filter by name, PID, or user...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 280)
                Spacer()
                Text("\(filtered.count) processes")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)

            Divider()

            Table(filtered) {
                TableColumn("Name") { proc in
                    Text(proc.name).font(.system(size: 12))
                }
                TableColumn("PID") { proc in
                    Text("\(proc.pid)").font(.system(size: 12)).monospacedDigit()
                }
                .width(68)
                TableColumn("User") { proc in
                    Text(proc.username).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                .width(96)
                TableColumn("CPU") { proc in
                    Text(String(format: "%.1f%%", proc.cpuPercent)).font(.system(size: 12)).monospacedDigit()
                }
                .width(72)
                TableColumn("Memory") { proc in
                    Text(MetricsFormat.bytesCompact(proc.memoryBytes)).font(.system(size: 12)).monospacedDigit()
                }
                .width(96)
                TableColumn("Threads") { proc in
                    Text("\(proc.threadCount)").font(.system(size: 12)).monospacedDigit()
                }
                .width(72)
                TableColumn("Executable path") { proc in
                    Text(proc.executablePath).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }

    private var filtered: [ProcessEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sorted = store.processes.sorted { $0.pid < $1.pid }
        if q.isEmpty { return sorted }
        return sorted.filter {
            $0.name.lowercased().contains(q) ||
            String($0.pid).contains(q) ||
            $0.username.lowercased().contains(q)
        }
    }
}

struct SettingsView: View {
    @Bindable var store: MetricsStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                settingsCard(title: "General") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Real time update speed")
                                .font(.system(size: 13, weight: .medium))
                            Text("Controls how often CPU, Memory, GPU, NPU, Disk, Network, and Processes refresh.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: $store.updateSpeed) {
                            ForEach(UpdateSpeed.allCases) { speed in
                                Text(speed.descriptionLabel).tag(speed)
                            }
                        }
                        .frame(width: 150)
                    }

                    Divider()

                    Toggle("Always on top", isOn: $store.alwaysOnTop)
                        .font(.system(size: 13, weight: .medium))
                }

                settingsCard(title: "Neural Engine (NPU 0)") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Estimated peak ANE power reference")
                                .font(.system(size: 13, weight: .medium))
                            Spacer()
                            Text(String(format: "%.1f W", store.aneReferenceWatts))
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $store.aneReferenceWatts, in: 2.0...20.0, step: 0.5)
                        Text("Used to estimate 0–100% NPU activity when macOS reports ANE power via IOReport instead of a direct utilization counter.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                settingsCard(title: "About Task Manager") {
                    VStack(alignment: .leading, spacing: 4) {
                        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
                        Text("Task Manager \(version)")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Bundle ID: local.rahul.TaskManager")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Text("Chip: \(store.hardware.chipName) • \(store.hardware.osVersion) (\(store.hardware.osBuild))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: 720, alignment: .leading)
        }
    }

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TMPalette.chartBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(TMPalette.cardBorder, lineWidth: 1))
        }
    }
}

