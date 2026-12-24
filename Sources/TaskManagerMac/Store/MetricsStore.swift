import Foundation
import AppKit
import Observation
import IOReportBridge

public enum NavSection: String, CaseIterable, Identifiable {
    case processes = "Processes"
    case performance = "Performance"
    case appHistory = "App history"
    case startup = "Startup apps"
    case users = "Users"
    case details = "Details"
    case settings = "Settings"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .processes: return "square.grid.2x2"
        case .performance: return "waveform.path.ecg"
        case .appHistory: return "clock.arrow.circlepath"
        case .startup: return "gauge.with.dots.needle.33percent"
        case .users: return "person.2"
        case .details: return "list.bullet.rectangle"
        case .settings: return "gearshape"
        }
    }
}

public enum PerformanceCategory: String, CaseIterable, Identifiable {
    case cpu = "CPU"
    case memory = "Memory"
    case disk = "Disk"
    case network = "Network"
    case npu = "NPU"
    case gpu = "GPU"
    case power = "Power"

    public var id: String { rawValue }
}

public enum UpdateSpeed: String, CaseIterable, Identifiable {
    case high = "High"
    case normal = "Normal"
    case low = "Low"
    case paused = "Paused"

    public var id: String { rawValue }

    public var intervalSeconds: TimeInterval? {
        switch self {
        case .high: return 0.5
        case .normal: return 1.0
        case .low: return 2.0
        case .paused: return nil
        }
    }

    public var descriptionLabel: String {
        switch self {
        case .high: return "High (0.5s)"
        case .normal: return "Normal (1s)"
        case .low: return "Low (2s)"
        case .paused: return "Paused"
        }
    }
}

public enum CPUGraphMode: String, CaseIterable, Identifiable {
    case overall = "Overall utilization"
    case logicalProcessors = "Logical processors"

    public var id: String { rawValue }
}

private final class SamplerEngine: @unchecked Sendable {
    private let cpuSampler: CPUSampler
    private let memorySampler: MemorySampler
    private let gpuSampler: GPUSampler
    private let diskSampler: DiskSampler
    private let networkSampler: NetworkSampler
    private let powerSampler: PowerSampler
    private let processSampler: ProcessSampler
    private let ioReport: OpaquePointer?
    private let hardware: SystemHardwareInfo
    private var peakANEWattsObserved: Double = 0.0

    init(hardware: SystemHardwareInfo) {
        self.hardware = hardware
        self.cpuSampler = CPUSampler()
        self.memorySampler = MemorySampler(totalMemoryBytes: hardware.totalMemoryBytes)
        self.gpuSampler = GPUSampler()
        self.diskSampler = DiskSampler()
        self.networkSampler = NetworkSampler()
        self.powerSampler = PowerSampler()
        self.processSampler = ProcessSampler()
        self.ioReport = tm_ioreport_create()
    }

    deinit {
        if let ioReport {
            tm_ioreport_destroy(ioReport)
        }
    }

    struct TickOutput: Sendable {
        let snapshot: MetricsSnapshot
        let processes: [ProcessEntry]
        let history: [AppHistoryEntry]
        let users: [UserSessionEntry]
    }

    func tick(aneReferenceWatts: Double) -> TickOutput {
        var reading = TMIOReportReading()
        var hasIOReport = false
        if let ioReport {
            hasIOReport = tm_ioreport_sample(ioReport, &reading) && reading.valid
        }

        let procResult = processSampler.sample()
        let uptime = Date().timeIntervalSince(hardware.bootTime)
        var cpu = cpuSampler.sample(
            uptimeSeconds: max(0, uptime),
            processCount: procResult.processes.count,
            threadCount: procResult.totalThreads
        )
        if hasIOReport {
            cpu.perfFreqGHz = reading.cpuPerfFreqMHz / 1000.0
            cpu.effFreqGHz = reading.cpuEffFreqMHz / 1000.0
            if cpu.perfFreqGHz > 0 && cpu.effFreqGHz > 0 {
                cpu.frequencyGHz = max(cpu.perfFreqGHz, cpu.effFreqGHz)
            } else {
                cpu.frequencyGHz = max(cpu.perfFreqGHz, cpu.effFreqGHz)
            }
            cpu.watts = reading.cpuWatts
        }

        let memory = memorySampler.sample()
        let disk = diskSampler.sample()
        let network = networkSampler.sample()
        let gpu = gpuSampler.sample(
            fallbackBusyRatio: hasIOReport ? reading.gpuBusyRatio : -1.0,
            freqMHz: hasIOReport ? reading.gpuFreqMHz : 0.0,
            watts: hasIOReport ? reading.gpuWatts : 0.0
        )

        var npu = NPUSnapshot()
        npu.totalMemoryBudgetBytes = gpu.sharedMemoryLimitBytes > 0 ? gpu.sharedMemoryLimitBytes : hardware.totalMemoryBytes
        npu.sharedMemoryBytes = 0
        if hasIOReport {
            npu.powerAvailable = true
            npu.watts = max(0, reading.aneWatts)
            peakANEWattsObserved = max(peakANEWattsObserved, npu.watts)
            npu.peakObservedWatts = peakANEWattsObserved
            if reading.aneBusyRatio >= 0 {
                npu.usesResidency = true
                npu.estimatedUtilizationPercent = min(100, max(0, reading.aneBusyRatio * 100.0))
            } else {
                let refW = max(1.0, aneReferenceWatts, peakANEWattsObserved)
                npu.estimatedUtilizationPercent = min(100, max(0, (npu.watts / refW) * 100.0))
            }
        }

        let power = powerSampler.sample(
            cpuWatts: hasIOReport ? reading.cpuWatts : 0,
            gpuWatts: hasIOReport ? reading.gpuWatts : 0,
            aneWatts: hasIOReport ? reading.aneWatts : 0,
            dramWatts: hasIOReport ? reading.dramWatts : 0,
            packageWatts: hasIOReport ? reading.packageWatts : 0,
            metricsAvailable: hasIOReport
        )

        let users = UsersSampler.build(from: procResult.processes)

        let snapshot = MetricsSnapshot(
            timestamp: Date(),
            cpu: cpu,
            memory: memory,
            disk: disk,
            network: network,
            gpu: gpu,
            npu: npu,
            power: power
        )

        return TickOutput(
            snapshot: snapshot,
            processes: procResult.processes,
            history: procResult.history,
            users: users
        )
    }

    func dumpIOReportChannels() -> [String] {
        guard let ioReport else { return ["IOReport unavailable"] }
        final class Collector {
            var lines: [String] = []
        }
        let collector = Collector()
        let ptr = Unmanaged.passUnretained(collector).toOpaque()
        tm_ioreport_dump_channels(ioReport, { group, subgroup, channel, unit, value, ctx in
            guard let ctx, let group, let subgroup, let channel, let unit else { return }
            let col = Unmanaged<Collector>.fromOpaque(ctx).takeUnretainedValue()
            let g = String(cString: group)
            let s = String(cString: subgroup)
            let c = String(cString: channel)
            let u = String(cString: unit)
            col.lines.append("\(g) | \(s) | \(c) [\(u)] = \(value)")
        }, ptr)
        return collector.lines
    }
}

@MainActor
@Observable
public final class MetricsStore {
    public let hardware: SystemHardwareInfo
    public var selectedSection: NavSection = .performance
    public var selectedCategory: PerformanceCategory = .cpu
    public var sidebarExpanded: Bool = false
    public var cpuGraphMode: CPUGraphMode = .overall
    public var updateSpeed: UpdateSpeed = .normal {
        didSet { restartTimer() }
    }
    public var alwaysOnTop: Bool = false {
        didSet { applyWindowLevel() }
    }
    public var aneReferenceWatts: Double = 8.0

    public var current = MetricsSnapshot()
    public var processes: [ProcessEntry] = []
    public var appHistory: [AppHistoryEntry] = []
    public var startupItems: [StartupEntry] = []
    public var users: [UserSessionEntry] = []

    // Fixed 60-sample ring buffers for charts.
    public var cpuHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var perCoreHistory: [RingBuffer<Double>] = []
    public var memoryHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var diskActiveHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var diskReadHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var diskWriteHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var netRecvHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var netSendHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var gpuHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var gpuMemHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var npuHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var npuPowerHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var npuMemHistory = RingBuffer<Double>(capacity: 60, repeating: 0)
    public var powerHistory = RingBuffer<Double>(capacity: 60, repeating: 0)

    public var isWindowVisible: Bool = true {
        didSet {
            if isWindowVisible {
                restartTimer()
            } else {
                pollingTask?.cancel()
                pollingTask = nil
            }
        }
    }

    public var statusMessage: String?

    private let engine: SamplerEngine
    private let samplerQueue = DispatchQueue(label: "local.rahul.TaskManager.sampler", qos: .utility)
    private var pollingTask: Task<Void, Never>?
    private var iconCache: [String: NSImage] = [:]

    public init() {
        let hw = HardwareInfoReader.read()
        self.hardware = hw
        self.engine = SamplerEngine(hardware: hw)
        self.perCoreHistory = (0..<max(1, hw.logicalCoreCount)).map { _ in
            RingBuffer<Double>(capacity: 60, repeating: 0)
        }
        self.startupItems = StartupSampler.loadItems()
        performSingleSample()
        restartTimer()
    }

    public func icon(for entry: ProcessEntry) -> NSImage {
        let key = entry.bundleIdentifier ?? entry.executablePath
        if let cached = iconCache[key] {
            return cached
        }
        let rawIcon: NSImage
        if !entry.executablePath.isEmpty && entry.executablePath.contains(".app/") {
            let appPath = entry.executablePath.components(separatedBy: ".app/").first.map { $0 + ".app" } ?? entry.executablePath
            rawIcon = NSWorkspace.shared.icon(forFile: appPath)
        } else if let bundleId = entry.bundleIdentifier,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            rawIcon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            rawIcon = NSImage(systemSymbolName: entry.isGUIApp ? "app" : "gearshape.2", accessibilityDescription: nil) ?? NSImage()
        }
        rawIcon.size = NSSize(width: 16, height: 16)
        if iconCache.count < 256 {
            iconCache[key] = rawIcon
        }
        return rawIcon
    }

    public func refreshNow() {
        performSingleSample()
    }

    public func reloadStartupItems() {
        let items = StartupSampler.loadItems()
        startupItems = items
    }

    public func toggleStartupItem(_ entry: StartupEntry) {
        let ok = StartupSampler.toggleLaunchAgent(entry)
        statusMessage = ok ? "Updated \(entry.label)" : "Could not toggle \(entry.label)"
        reloadStartupItems()
    }

    public func endTask(_ entry: ProcessEntry, force: Bool) {
        let ok = ProcessSampler.terminateProcess(pid: entry.pid, force: force)
        statusMessage = ok
            ? "\(force ? "Force quit" : "Sent terminate to") \(entry.name) (PID \(entry.pid))"
            : "Permission denied for \(entry.name) (PID \(entry.pid))"
        performSingleSample()
    }

    public func runNewTask(_ input: String) -> Result<String, Error> {
        let result = NewTaskLauncher.launch(input)
        switch result {
        case .success(let msg): statusMessage = msg
        case .failure(let err): statusMessage = err.localizedDescription
        }
        return result
    }

    public func dumpIOReportLines() -> [String] {
        engine.dumpIOReportChannels()
    }

    private func restartTimer() {
        pollingTask?.cancel()
        pollingTask = nil
        guard isWindowVisible, let interval = updateSpeed.intervalSeconds else { return }

        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { break }
                self?.performSingleSample()
            }
        }
    }

    private func performSingleSample() {
        let refWatts = aneReferenceWatts
        let engine = self.engine
        samplerQueue.async { [weak self] in
            let output = engine.tick(aneReferenceWatts: refWatts)
            Task { @MainActor [weak self] in
                self?.apply(output)
            }
        }
    }

    private func apply(_ output: SamplerEngine.TickOutput) {
        let s = output.snapshot
        current = s
        processes = output.processes
        appHistory = output.history
        users = output.users

        cpuHistory.append(s.cpu.totalPercent)
        if perCoreHistory.count != s.cpu.perCorePercent.count && !s.cpu.perCorePercent.isEmpty {
            perCoreHistory = s.cpu.perCorePercent.map { _ in RingBuffer<Double>(capacity: 60, repeating: 0) }
        }
        for i in 0..<min(perCoreHistory.count, s.cpu.perCorePercent.count) {
            perCoreHistory[i].append(s.cpu.perCorePercent[i])
        }

        memoryHistory.append(s.memory.usedPercent)
        diskActiveHistory.append(s.disk.activePercent)
        diskReadHistory.append(s.disk.readBytesPerSec)
        diskWriteHistory.append(s.disk.writeBytesPerSec)
        netRecvHistory.append(s.network.receiveBitsPerSec)
        netSendHistory.append(s.network.sendBitsPerSec)
        gpuHistory.append(s.gpu.utilizationPercent)

        let gpuMemPct: Double
        if s.gpu.sharedMemoryLimitBytes > 0 {
            gpuMemPct = min(100, Double(s.gpu.inUseMemoryBytes) / Double(s.gpu.sharedMemoryLimitBytes) * 100)
        } else {
            gpuMemPct = 0
        }
        gpuMemHistory.append(gpuMemPct)

        npuHistory.append(s.npu.estimatedUtilizationPercent)
        npuPowerHistory.append(s.npu.watts)
        let npuMemPct: Double
        if s.npu.totalMemoryBudgetBytes > 0 {
            npuMemPct = min(100, Double(s.npu.sharedMemoryBytes) / Double(s.npu.totalMemoryBudgetBytes) * 100)
        } else {
            npuMemPct = 0
        }
        npuMemHistory.append(npuMemPct)
        powerHistory.append(s.power.packageWatts)
    }

    private func applyWindowLevel() {
        for window in NSApp.windows {
            window.level = alwaysOnTop ? .floating : .normal
        }
    }
}

