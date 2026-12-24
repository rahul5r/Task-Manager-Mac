import SwiftUI

struct PerformanceView: View {
    @Bindable var store: MetricsStore

    var body: some View {
        HStack(spacing: 0) {
            // Left resource selector list with mini sparklines (Windows 11 Task Manager style).
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(PerformanceCategory.allCases) { category in
                        MetricSidebarCard(
                            store: store,
                            category: category,
                            isSelected: store.selectedCategory == category
                        )
                        .onTapGesture {
                            store.selectedCategory = category
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .frame(width: 222)

            Divider()

            // Right hero detail panel.
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch store.selectedCategory {
                    case .cpu: CPUDetailPanel(store: store)
                    case .memory: MemoryDetailPanel(store: store)
                    case .disk: DiskDetailPanel(store: store)
                    case .network: NetworkDetailPanel(store: store)
                    case .npu: NPUDetailPanel(store: store)
                    case .gpu: GPUDetailPanel(store: store)
                    case .power: PowerDetailPanel(store: store)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct MetricSidebarCard: View {
    let store: MetricsStore
    let category: PerformanceCategory
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            sparkline
                .frame(width: 58, height: 42)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Text(valueText)
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? TMPalette.selectedCardBackground : Color.clear)
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(TMPalette.cardBorder, lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var sparkline: some View {
        let color = TMPalette.color(for: category)
        switch category {
        case .cpu:
            SparklineView(values: store.cpuHistory.values, color: color)
        case .memory:
            SparklineView(values: store.memoryHistory.values, color: color)
        case .disk:
            SparklineView(values: store.diskActiveHistory.values, color: color)
        case .network:
            SparklineView(
                values: store.netRecvHistory.values,
                secondaryValues: store.netSendHistory.values,
                color: color,
                autoScale: true
            )
        case .npu:
            SparklineView(values: store.npuHistory.values, color: color)
        case .gpu:
            SparklineView(values: store.gpuHistory.values, color: color)
        case .power:
            SparklineView(values: store.powerHistory.values, color: color, autoScale: true)
        }
    }

    private var title: String {
        switch category {
        case .cpu: return "CPU"
        case .memory: return "Memory"
        case .disk: return "Disk 0"
        case .network: return store.current.network.displayName
        case .npu: return "NPU 0"
        case .gpu: return "GPU 0"
        case .power: return "Power"
        }
    }

    private var subtitle: String? {
        switch category {
        case .cpu: return nil
        case .memory: return nil
        case .disk: return "SSD (NVMe)"
        case .network: return store.current.network.activeInterface
        case .npu: return "Apple Neural Engine"
        case .gpu: return store.hardware.gpuName
        case .power: return store.current.power.hasBattery ? "\(store.current.power.batteryPercent)% • \(store.current.power.powerSource)" : "AC Power"
        }
    }

    private var valueText: String {
        let s = store.current
        switch category {
        case .cpu:
            if s.cpu.frequencyGHz > 0 {
                return String(format: "%.0f%% %.2f GHz", s.cpu.totalPercent, s.cpu.frequencyGHz)
            }
            return String(format: "%.0f%%", s.cpu.totalPercent)
        case .memory:
            return String(
                format: "%.1f/%.1f GB (%.0f%%)",
                Double(s.memory.usedBytes) / 1_073_741_824,
                Double(s.memory.totalBytes) / 1_073_741_824,
                s.memory.usedPercent
            )
        case .disk:
            return String(format: "%.0f%%", s.disk.activePercent)
        case .network:
            return "S: \(MetricsFormat.bitsPerSecValueOnly(s.network.sendBitsPerSec)) R: \(MetricsFormat.bitsPerSecValueOnly(s.network.receiveBitsPerSec))"
        case .npu:
            if s.npu.powerAvailable {
                return String(format: "%.0f%%  %@", s.npu.estimatedUtilizationPercent, MetricsFormat.watts(s.npu.watts))
            }
            return String(format: "%.0f%%", s.npu.estimatedUtilizationPercent)
        case .gpu:
            return String(format: "%.0f%%", s.gpu.utilizationPercent)
        case .power:
            return s.power.powerMetricsAvailable ? MetricsFormat.watts(s.power.packageWatts) : s.power.thermalState.label
        }
    }
}

private struct DetailHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.primary)
            Spacer()
            Text(subtitle)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

private struct CPUDetailPanel: View {
    @Bindable var store: MetricsStore

    var body: some View {
        let cpu = store.current.cpu
        let hw = store.hardware

        DetailHeader(title: "CPU", subtitle: hw.chipName)

        VStack(spacing: 5) {
            HStack {
                Menu {
                    ForEach(CPUGraphMode.allCases) { mode in
                        Button {
                            store.cpuGraphMode = mode
                        } label: {
                            HStack {
                                Text(mode.rawValue)
                                if store.cpuGraphMode == mode {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                        Text(store.cpuGraphMode == .overall ? "% Utilization" : "Logical processors (\(hw.logicalCoreCount))")
                            .font(.system(size: 11.5))
                    }
                    .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer()
                Text(String(format: "%.0f%%", cpu.totalPercent))
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            if store.cpuGraphMode == .overall || store.perCoreHistory.isEmpty {
                LiveAreaChartView(values: store.cpuHistory.values, color: TMPalette.cpu)
                    .frame(height: 230)
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: min(5, max(2, Int(ceil(Double(store.perCoreHistory.count) / 2.0)))))
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Array(store.perCoreHistory.enumerated()), id: \.offset) { idx, ring in
                        let val = ring.last ?? 0
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text("Core \(idx)")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(String(format: "%.0f%%", val))
                                    .font(.system(size: 9.5))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            LiveAreaChartView(
                                values: ring.values,
                                color: TMPalette.cpu,
                                gridColumns: 4,
                                gridRows: 4,
                                lineWidth: 1.2
                            )
                            .frame(height: 76)
                        }
                    }
                }
                .frame(minHeight: 230, alignment: .top)
            }

            HStack {
                Text("60 seconds")
                Spacer()
                Text("0")
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
        }

        // Bottom Windows-style stat grid
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 24) {
                    BigStatItem(label: "Utilization", value: String(format: "%.0f%%", cpu.totalPercent))
                    BigStatItem(
                        label: "Speed",
                        value: cpu.frequencyGHz > 0 ? String(format: "%.2f GHz", cpu.frequencyGHz) : "—"
                    )
                }
                HStack(spacing: 24) {
                    BigStatItem(label: "Processes", value: "\(cpu.processCount)")
                    BigStatItem(label: "Threads", value: "\(cpu.threadCount)")
                }
                HStack(spacing: 24) {
                    BigStatItem(label: "Up time", value: MetricsFormat.uptime(cpu.uptimeSeconds))
                    BigStatItem(
                        label: "User / System",
                        value: String(format: "%.0f%% / %.0f%%", cpu.userPercent, cpu.systemPercent)
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                MetaRow(label: "Chip:", value: hw.chipName)
                MetaRow(label: "Architecture:", value: hw.architecture)
                MetaRow(label: "Cores:", value: "\(hw.physicalCoreCount)")
                MetaRow(label: "Logical processors:", value: "\(hw.logicalCoreCount)")
                if hw.perfCoreCount > 0 || hw.effCoreCount > 0 {
                    MetaRow(
                        label: "Clusters:",
                        value: "\(hw.perfCoreCount) \(hw.perfClusterName) + \(hw.effCoreCount) \(hw.effClusterName)"
                    )
                }
                if cpu.watts > 0 {
                    MetaRow(label: "Package power:", value: MetricsFormat.watts(cpu.watts))
                }
                MetaRow(label: "macOS version:", value: "\(hw.osVersion) (\(hw.osBuild))")
            }
        }
        .padding(.top, 4)
    }
}

private struct MemoryDetailPanel: View {
    @Bindable var store: MetricsStore

    var body: some View {
        let mem = store.current.memory
        let hw = store.hardware

        DetailHeader(title: "Memory", subtitle: "\(MetricsFormat.bytesGB(mem.totalBytes, decimals: 0)) Unified Memory")

        VStack(spacing: 5) {
            ChartHeaderRow(left: "Memory usage", right: MetricsFormat.bytesGB(mem.totalBytes, decimals: 1))
            LiveAreaChartView(values: store.memoryHistory.values, color: TMPalette.memory)
                .frame(height: 220)
            HStack {
                Text("60 seconds")
                Spacer()
                Text("0")
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
        }

        // Stacked memory composition bar (like Windows Task Manager).
        VStack(alignment: .leading, spacing: 5) {
            ChartHeaderRow(left: "Memory composition", right: "Pressure: \(mem.pressure.label)")
            GeometryReader { geo in
                let total = max(1, Double(mem.totalBytes))
                let wApp = geo.size.width * min(1, Double(mem.appBytes) / total)
                let wWired = geo.size.width * min(1, Double(mem.wiredBytes) / total)
                let wComp = geo.size.width * min(1, Double(mem.compressedBytes) / total)
                let wCache = geo.size.width * min(1, Double(mem.cachedBytes) / total)
                HStack(spacing: 0) {
                    Rectangle().fill(TMPalette.memory).frame(width: wApp)
                    Rectangle().fill(TMPalette.memory.opacity(0.68)).frame(width: wWired)
                    Rectangle().fill(Color.orange.opacity(0.75)).frame(width: wComp)
                    Rectangle().fill(TMPalette.memory.opacity(0.28)).frame(width: wCache)
                    Spacer(minLength: 0)
                }
                .background(TMPalette.chartBackground)
                .overlay(Rectangle().strokeBorder(TMPalette.chartBorderStrong, lineWidth: 1))
            }
            .frame(height: 28)

            HStack(spacing: 14) {
                legendDot(TMPalette.memory, "App (\(MetricsFormat.bytesGB(mem.appBytes)))")
                legendDot(TMPalette.memory.opacity(0.68), "Wired (\(MetricsFormat.bytesGB(mem.wiredBytes)))")
                legendDot(Color.orange.opacity(0.75), "Compressed (\(MetricsFormat.bytesGB(mem.compressedBytes)))")
                legendDot(TMPalette.memory.opacity(0.28), "Cached (\(MetricsFormat.bytesGB(mem.cachedBytes)))")
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
        }

        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 24) {
                    BigStatItem(
                        label: "In use (Compressed)",
                        value: "\(MetricsFormat.bytesGB(mem.usedBytes)) (\(MetricsFormat.bytesGB(mem.compressedBytes)))"
                    )
                    BigStatItem(label: "Available", value: MetricsFormat.bytesGB(mem.availableBytes))
                }
                HStack(spacing: 24) {
                    BigStatItem(label: "Swap used", value: "\(MetricsFormat.bytesGB(mem.swapUsedBytes)) / \(MetricsFormat.bytesGB(mem.swapTotalBytes))")
                    BigStatItem(label: "Cached files", value: MetricsFormat.bytesGB(mem.cachedBytes))
                }
                HStack(spacing: 24) {
                    BigStatItem(label: "Wired memory", value: MetricsFormat.bytesGB(mem.wiredBytes))
                    BigStatItem(label: "Memory pressure", value: mem.pressure.label)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                MetaRow(label: "Architecture:", value: "Unified (SoC)")
                MetaRow(label: "Model:", value: hw.modelIdentifier)
                MetaRow(label: "Total installed:", value: MetricsFormat.bytesGB(mem.totalBytes, decimals: 1))
                MetaRow(label: "Page ins:", value: "\(mem.pageIns)")
                MetaRow(label: "Page outs:", value: "\(mem.pageOuts)")
                MetaRow(label: "macOS version:", value: hw.osVersion)
            }
        }
        .padding(.top, 4)
    }

    private func legendDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Rectangle().fill(color).frame(width: 8, height: 8)
            Text(text).monospacedDigit()
        }
    }
}

private struct DiskDetailPanel: View {
    @Bindable var store: MetricsStore

    var body: some View {
        let disk = store.current.disk
        let hw = store.hardware

        DetailHeader(title: "Disk 0", subtitle: hw.diskName)

        VStack(spacing: 5) {
            ChartHeaderRow(left: "Active time", right: String(format: "%.0f%%", disk.activePercent))
            LiveAreaChartView(values: store.diskActiveHistory.values, color: TMPalette.disk)
                .frame(height: 195)
            HStack {
                Text("60 seconds")
                Spacer()
                Text("0")
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
        }

        VStack(spacing: 5) {
            let peak = max(store.diskReadHistory.values.max() ?? 0, store.diskWriteHistory.values.max() ?? 0, 1_048_576)
            ChartHeaderRow(left: "Disk transfer rate (Read solid / Write dashed)", right: MetricsFormat.bytesPerSec(peak))
            LiveAreaChartView(
                values: store.diskReadHistory.values,
                secondaryValues: store.diskWriteHistory.values,
                color: TMPalette.disk,
                maxValue: peak * 1.1,
                gridRows: 4
            )
            .frame(height: 92)
        }

        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 24) {
                    BigStatItem(label: "Active time", value: String(format: "%.0f%%", disk.activePercent))
                    BigStatItem(label: "Average response time", value: String(format: "%.1f ms", disk.avgResponseMs))
                }
                HStack(spacing: 24) {
                    BigStatItem(label: "Read speed", value: MetricsFormat.bytesPerSec(disk.readBytesPerSec))
                    BigStatItem(label: "Write speed", value: MetricsFormat.bytesPerSec(disk.writeBytesPerSec))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                MetaRow(label: "Capacity:", value: MetricsFormat.bytesCompact(disk.totalBytes))
                MetaRow(label: "Free space:", value: MetricsFormat.bytesCompact(disk.freeBytes))
                MetaRow(label: "Read IOPS:", value: String(format: "%.0f", disk.readIOPS))
                MetaRow(label: "Write IOPS:", value: String(format: "%.0f", disk.writeIOPS))
                MetaRow(label: "Type:", value: "SSD (NVMe)")
                MetaRow(label: "Model:", value: hw.diskName)
            }
        }
        .padding(.top, 4)
    }
}

private struct NetworkDetailPanel: View {
    @Bindable var store: MetricsStore

    var body: some View {
        let net = store.current.network

        DetailHeader(title: net.displayName, subtitle: net.connectionType)

        VStack(spacing: 5) {
            let maxRate = max(store.netRecvHistory.values.max() ?? 0, store.netSendHistory.values.max() ?? 0, 100_000)
            ChartHeaderRow(left: "Throughput (Receive solid / Send dashed)", right: MetricsFormat.bitsPerSec(maxRate))
            LiveAreaChartView(
                values: store.netRecvHistory.values,
                secondaryValues: store.netSendHistory.values,
                color: TMPalette.network,
                maxValue: maxRate * 1.15
            )
            .frame(height: 225)
            HStack {
                Text("60 seconds")
                Spacer()
                Text("0")
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
        }

        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 24) {
                    BigStatItem(label: "Send", value: MetricsFormat.bitsPerSec(net.sendBitsPerSec))
                    BigStatItem(label: "Receive", value: MetricsFormat.bitsPerSec(net.receiveBitsPerSec))
                }
                HStack(spacing: 24) {
                    BigStatItem(label: "Total sent", value: MetricsFormat.bytesCompact(net.totalSentBytes))
                    BigStatItem(label: "Total received", value: MetricsFormat.bytesCompact(net.totalReceivedBytes))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                MetaRow(label: "Adapter name:", value: net.activeInterface)
                MetaRow(label: "Connection type:", value: net.displayName)
                MetaRow(label: "IPv4 address:", value: net.ipv4Address)
                MetaRow(label: "Active interfaces:", value: "\(net.interfaces.count)")
            }
        }
        .padding(.top, 4)

        if net.interfaces.count > 1 {
            Divider().padding(.vertical, 4)
            VStack(alignment: .leading, spacing: 6) {
                Text("All Active Interfaces")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                ForEach(net.interfaces) { iface in
                    HStack {
                        Text("\(iface.connectionType) (\(iface.name))")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        Text(iface.ipv4Address)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Text("S: \(MetricsFormat.bitsPerSec(iface.sendBitsPerSec))  R: \(MetricsFormat.bitsPerSec(iface.receiveBitsPerSec))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(width: 210, alignment: .trailing)
                    }
                }
            }
        }
    }
}

/// Closely mirrors the uploaded Windows 11 Task Manager NPU 0 screenshot!
private struct NPUDetailPanel: View {
    @Bindable var store: MetricsStore

    var body: some View {
        let npu = store.current.npu
        let hw = store.hardware

        DetailHeader(title: "NPU", subtitle: "Apple Neural Engine")

        VStack(spacing: 5) {
            ChartHeaderRow(
                left: "Neural",
                right: String(format: "%.0f%%", npu.estimatedUtilizationPercent),
                showChevron: true
            )
            LiveAreaChartView(values: store.npuHistory.values, color: TMPalette.npu)
                .frame(height: 205)
        }

        VStack(spacing: 5) {
            ChartHeaderRow(
                left: "Shared memory",
                right: MetricsFormat.bytesGB(npu.totalMemoryBudgetBytes, decimals: 1)
            )
            LiveAreaChartView(
                values: store.npuMemHistory.values,
                color: TMPalette.npu,
                gridRows: 4
            )
            .frame(height: 82)
        }

        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 24) {
                    BigStatItem(
                        label: npu.usesResidency ? "Utilization" : "Utilization (est.)",
                        value: String(format: "%.0f%%", npu.estimatedUtilizationPercent)
                    )
                    BigStatItem(
                        label: "Shared memory",
                        value: "\(MetricsFormat.bytesGB(npu.sharedMemoryBytes))/\(MetricsFormat.bytesGB(npu.totalMemoryBudgetBytes))"
                    )
                }
                HStack(spacing: 24) {
                    BigStatItem(
                        label: "Power draw",
                        value: npu.powerAvailable ? MetricsFormat.watts(npu.watts) : "—"
                    )
                    BigStatItem(
                        label: "Total memory",
                        value: MetricsFormat.bytesGB(hw.totalMemoryBytes)
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                MetaRow(label: "OS version:", value: hw.osVersion)
                MetaRow(label: "Build:", value: hw.osBuild)
                MetaRow(label: "Data source:", value: npu.usesResidency ? "IOReport ANE Stats" : "IOReport Energy Model")
                MetaRow(label: "Peak observed:", value: npu.powerAvailable ? MetricsFormat.watts(npu.peakObservedWatts) : "—")
                MetaRow(label: "Chip:", value: hw.chipName)
            }
        }
        .padding(.top, 4)

        if !npu.usesResidency {
            Text("Note: macOS does not publish a native 0–100% Neural Engine counter. Activity % is estimated from live ANE power draw via IOReport (reference peak configurable in Settings).")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
    }
}

private struct GPUDetailPanel: View {
    @Bindable var store: MetricsStore

    var body: some View {
        let gpu = store.current.gpu
        let hw = store.hardware

        DetailHeader(title: "GPU 0", subtitle: hw.gpuName)

        VStack(spacing: 5) {
            ChartHeaderRow(
                left: "GPU",
                right: String(format: "%.0f%%", gpu.utilizationPercent),
                showChevron: true
            )
            LiveAreaChartView(values: store.gpuHistory.values, color: TMPalette.gpu)
                .frame(height: 205)
        }

        VStack(spacing: 5) {
            ChartHeaderRow(
                left: "Shared GPU memory",
                right: MetricsFormat.bytesGB(gpu.sharedMemoryLimitBytes, decimals: 1)
            )
            LiveAreaChartView(
                values: store.gpuMemHistory.values,
                color: TMPalette.gpu,
                gridRows: 4
            )
            .frame(height: 82)
        }

        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 24) {
                    BigStatItem(label: "Utilization", value: String(format: "%.0f%%", gpu.utilizationPercent))
                    BigStatItem(
                        label: "Shared GPU memory",
                        value: "\(MetricsFormat.bytesGB(gpu.inUseMemoryBytes))/\(MetricsFormat.bytesGB(gpu.sharedMemoryLimitBytes))"
                    )
                }
                HStack(spacing: 24) {
                    BigStatItem(
                        label: "Renderer / Tiler",
                        value: String(format: "%.0f%% / %.0f%%", gpu.rendererPercent, gpu.tilerPercent)
                    )
                    BigStatItem(
                        label: "Clock / Power",
                        value: gpu.frequencyMHz > 0
                            ? String(format: "%.0f MHz • %@", gpu.frequencyMHz, MetricsFormat.watts(gpu.watts))
                            : (gpu.watts > 0 ? MetricsFormat.watts(gpu.watts) : "—")
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                MetaRow(label: "GPU name:", value: hw.gpuName)
                if hw.gpuCoreCount > 0 {
                    MetaRow(label: "GPU cores:", value: "\(hw.gpuCoreCount)")
                }
                MetaRow(label: "Allocated memory:", value: MetricsFormat.bytesGB(gpu.allocatedMemoryBytes))
                MetaRow(label: "Graphics API:", value: "Metal")
                MetaRow(label: "OS version:", value: "\(hw.osVersion) (\(hw.osBuild))")
            }
        }
        .padding(.top, 4)
    }
}

private struct PowerDetailPanel: View {
    @Bindable var store: MetricsStore

    var body: some View {
        let p = store.current.power

        DetailHeader(title: "Power", subtitle: p.hasBattery ? "\(p.batteryPercent)% • \(p.powerSource)" : "AC Power")

        VStack(spacing: 5) {
            let maxW = max(store.powerHistory.values.max() ?? 0, 10.0)
            ChartHeaderRow(
                left: "Package power",
                right: p.powerMetricsAvailable ? MetricsFormat.watts(p.packageWatts) : "Unavailable"
            )
            LiveAreaChartView(
                values: store.powerHistory.values,
                color: TMPalette.power,
                maxValue: maxW * 1.15
            )
            .frame(height: 195)
        }

        // Breakdown bars
        VStack(alignment: .leading, spacing: 8) {
            let maxRail = max(p.packageWatts, p.cpuWatts, p.gpuWatts, p.aneWatts, p.dramWatts, 1.0)
            powerBar("CPU", watts: p.cpuWatts, maxW: maxRail, color: TMPalette.cpu)
            powerBar("GPU", watts: p.gpuWatts, maxW: maxRail, color: TMPalette.gpu)
            powerBar("NPU (ANE)", watts: p.aneWatts, maxW: maxRail, color: TMPalette.npu)
            powerBar("DRAM", watts: p.dramWatts, maxW: maxRail, color: TMPalette.memory)
        }
        .padding(.vertical, 4)

        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 24) {
                    BigStatItem(label: "Total package", value: p.powerMetricsAvailable ? MetricsFormat.watts(p.packageWatts) : "—")
                    BigStatItem(label: "Thermal state", value: p.thermalState.label)
                }
                if p.hasBattery {
                    HStack(spacing: 24) {
                        BigStatItem(label: "Battery", value: "\(p.batteryPercent)%")
                        BigStatItem(
                            label: "Status",
                            value: p.isCharging ? "Charging" : (p.isPluggedIn ? "Plugged in" : "On battery")
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                MetaRow(label: "Power source:", value: p.powerSource)
                if let mins = p.timeRemainingMinutes {
                    MetaRow(label: p.isCharging ? "Time to full:" : "Time remaining:", value: "\(mins / 60)h \(mins % 60)m")
                }
                MetaRow(label: "Data source:", value: "IOReport Energy Model")
            }
        }
    }

    private func powerBar(_ label: String, watts: Double, maxW: Double, color: Color) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(TMPalette.chartBackground)
                    Rectangle()
                        .fill(color.opacity(0.78))
                        .frame(width: geo.size.width * min(1, max(0, watts / maxW)))
                    Rectangle().strokeBorder(TMPalette.cardBorder, lineWidth: 1)
                }
            }
            .frame(height: 14)
            Text(MetricsFormat.watts(watts))
                .font(.system(size: 11.5))
                .monospacedDigit()
                .frame(width: 68, alignment: .trailing)
        }
    }
}

