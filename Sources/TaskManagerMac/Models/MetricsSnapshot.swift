import Foundation
import AppKit

/// Fixed-capacity ring buffer keeping chart history flat in memory.
public struct RingBuffer<Element: Sendable>: Sendable {
    public let capacity: Int
    private var storage: [Element] = []

    public init(capacity: Int = 60, repeating initial: Element? = nil) {
        self.capacity = max(1, capacity)
        if let initial {
            self.storage = Array(repeating: initial, count: self.capacity)
        }
    }

    public mutating func append(_ element: Element) {
        if storage.count >= capacity {
            storage.removeFirst(storage.count - capacity + 1)
        }
        storage.append(element)
    }

    public var values: [Element] { storage }
    public var last: Element? { storage.last }
    public var count: Int { storage.count }
}

public enum MemoryPressureLevel: Int, Sendable {
    case normal = 1
    case warning = 2
    case critical = 4
    case unknown = 0

    public var label: String {
        switch self {
        case .normal: return "Normal"
        case .warning: return "Warning"
        case .critical: return "Critical"
        case .unknown: return "Normal"
        }
    }
}

public enum ThermalCondition: Sendable {
    case nominal, fair, serious, critical

    public var label: String {
        switch self {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Elevated"
        case .critical: return "Critical"
        }
    }
}

public struct SystemHardwareInfo: Sendable {
    public let chipName: String
    public let modelIdentifier: String
    public let architecture: String
    public let totalMemoryBytes: UInt64
    public let logicalCoreCount: Int
    public let physicalCoreCount: Int
    public let perfClusterName: String
    public let perfCoreCount: Int
    public let effClusterName: String
    public let effCoreCount: Int
    public let gpuName: String
    public let gpuCoreCount: Int
    public let diskName: String
    public let diskTotalBytes: UInt64
    public let osVersion: String
    public let osBuild: String
    public let bootTime: Date

    public static let placeholder = SystemHardwareInfo(
        chipName: "Apple Silicon",
        modelIdentifier: "Mac",
        architecture: "arm64",
        totalMemoryBytes: 0,
        logicalCoreCount: 0,
        physicalCoreCount: 0,
        perfClusterName: "Performance",
        perfCoreCount: 0,
        effClusterName: "Efficiency",
        effCoreCount: 0,
        gpuName: "Apple GPU",
        gpuCoreCount: 0,
        diskName: "Macintosh HD",
        diskTotalBytes: 0,
        osVersion: "macOS",
        osBuild: "",
        bootTime: Date()
    )
}

public struct CPUSnapshot: Sendable {
    public var totalPercent: Double = 0
    public var userPercent: Double = 0
    public var systemPercent: Double = 0
    public var perCorePercent: [Double] = []
    public var frequencyGHz: Double = 0
    public var perfFreqGHz: Double = 0
    public var effFreqGHz: Double = 0
    public var watts: Double = 0
    public var processCount: Int = 0
    public var threadCount: Int = 0
    public var uptimeSeconds: TimeInterval = 0
}

public struct MemorySnapshot: Sendable {
    public var totalBytes: UInt64 = 0
    public var usedBytes: UInt64 = 0
    public var appBytes: UInt64 = 0
    public var wiredBytes: UInt64 = 0
    public var compressedBytes: UInt64 = 0
    public var cachedBytes: UInt64 = 0
    public var availableBytes: UInt64 = 0
    public var swapUsedBytes: UInt64 = 0
    public var swapTotalBytes: UInt64 = 0
    public var pressure: MemoryPressureLevel = .normal
    public var pageIns: UInt64 = 0
    public var pageOuts: UInt64 = 0

    public var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100, max(0, Double(usedBytes) / Double(totalBytes) * 100))
    }
}

public struct DiskSnapshot: Sendable {
    public var activePercent: Double = 0
    public var readBytesPerSec: Double = 0
    public var writeBytesPerSec: Double = 0
    public var readIOPS: Double = 0
    public var writeIOPS: Double = 0
    public var totalBytes: UInt64 = 0
    public var freeBytes: UInt64 = 0
    public var avgResponseMs: Double = 0
    public var metricsAvailable: Bool = true
}

public struct NetworkInterfaceSnapshot: Sendable, Identifiable {
    public var id: String { name }
    public let name: String
    public let displayName: String
    public let connectionType: String
    public let ipv4Address: String
    public var sendBitsPerSec: Double = 0
    public var receiveBitsPerSec: Double = 0
    public var totalSentBytes: UInt64 = 0
    public var totalReceivedBytes: UInt64 = 0
}

public struct NetworkSnapshot: Sendable {
    public var activeInterface: String = "en0"
    public var displayName: String = "Wi-Fi"
    public var connectionType: String = "Wi-Fi"
    public var ipv4Address: String = "—"
    public var sendBitsPerSec: Double = 0
    public var receiveBitsPerSec: Double = 0
    public var totalSentBytes: UInt64 = 0
    public var totalReceivedBytes: UInt64 = 0
    public var interfaces: [NetworkInterfaceSnapshot] = []
}

public struct GPUSnapshot: Sendable {
    public var utilizationPercent: Double = 0
    public var rendererPercent: Double = 0
    public var tilerPercent: Double = 0
    public var inUseMemoryBytes: UInt64 = 0
    public var allocatedMemoryBytes: UInt64 = 0
    public var sharedMemoryLimitBytes: UInt64 = 0
    public var frequencyMHz: Double = 0
    public var watts: Double = 0
    public var sourceAvailable: Bool = false
}

public struct NPUSnapshot: Sendable {
    /// Estimated 0–100% activity derived from ANE power (or residency when reported).
    public var estimatedUtilizationPercent: Double = 0
    public var watts: Double = 0
    public var peakObservedWatts: Double = 0
    public var sharedMemoryBytes: UInt64 = 0
    public var totalMemoryBudgetBytes: UInt64 = 0
    public var usesResidency: Bool = false
    public var powerAvailable: Bool = false
}

public struct PowerSnapshot: Sendable {
    public var cpuWatts: Double = 0
    public var gpuWatts: Double = 0
    public var aneWatts: Double = 0
    public var dramWatts: Double = 0
    public var packageWatts: Double = 0
    public var hasBattery: Bool = false
    public var batteryPercent: Int = 100
    public var isCharging: Bool = false
    public var isPluggedIn: Bool = true
    public var powerSource: String = "AC Power"
    public var timeRemainingMinutes: Int? = nil
    public var thermalState: ThermalCondition = .nominal
    public var powerMetricsAvailable: Bool = false
}

public struct MetricsSnapshot: Sendable {
    public var timestamp: Date = Date()
    public var cpu = CPUSnapshot()
    public var memory = MemorySnapshot()
    public var disk = DiskSnapshot()
    public var network = NetworkSnapshot()
    public var gpu = GPUSnapshot()
    public var npu = NPUSnapshot()
    public var power = PowerSnapshot()
}

public struct ProcessEntry: Identifiable, Hashable, Sendable {
    public var id: Int32 { pid }
    public let pid: Int32
    public let name: String
    public let bundleIdentifier: String?
    public let executablePath: String
    public let username: String
    public let isGUIApp: Bool
    public let cpuPercent: Double
    public let memoryBytes: UInt64
    public let threadCount: Int
    public let diskReadBytes: UInt64
    public let diskWriteBytes: UInt64
}

public struct AppHistoryEntry: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let bundleIdentifier: String?
    public let totalCPUTimeSeconds: Double
    public let peakMemoryBytes: UInt64
    public let lastSeen: Date
}

public struct StartupEntry: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let label: String
    public let scope: String
    public let command: String
    public let path: String
    public let isEnabled: Bool
    public let runAtLoad: Bool
    public let isUserEditable: Bool
}

public struct UserSessionEntry: Identifiable, Hashable, Sendable {
    public var id: String { "\(username)-\(terminal)" }
    public let username: String
    public let terminal: String
    public let status: String
    public let processCount: Int
    public let cpuPercent: Double
    public let memoryBytes: UInt64
}

public enum MetricsFormat {
    public static func bytesGB(_ bytes: UInt64, decimals: Int = 1) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        return String(format: "%.\(decimals)f GB", gb)
    }

    public static func bytesCompact(_ bytes: UInt64) -> String {
        let d = Double(bytes)
        if d >= 1_099_511_627_776 {
            return String(format: "%.1f TB", d / 1_099_511_627_776)
        } else if d >= 1_073_741_824 {
            return String(format: "%.1f GB", d / 1_073_741_824)
        } else if d >= 1_048_576 {
            return String(format: "%.1f MB", d / 1_048_576)
        } else if d >= 1024 {
            return String(format: "%.0f KB", d / 1024)
        } else {
            return "\(bytes) B"
        }
    }

    public static func bytesPerSec(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_073_741_824 {
            return String(format: "%.1f GB/s", bytesPerSec / 1_073_741_824)
        } else if bytesPerSec >= 1_048_576 {
            return String(format: "%.1f MB/s", bytesPerSec / 1_048_576)
        } else if bytesPerSec >= 1024 {
            return String(format: "%.0f KB/s", bytesPerSec / 1024)
        } else {
            return String(format: "%.0f B/s", max(0, bytesPerSec))
        }
    }

    public static func bitsPerSec(_ bps: Double) -> String {
        if bps >= 1_000_000_000 {
            return String(format: "%.1f Gbps", bps / 1_000_000_000)
        } else if bps >= 1_000_000 {
            return String(format: "%.1f Mbps", bps / 1_000_000)
        } else if bps >= 1_000 {
            return String(format: "%.1f Kbps", bps / 1_000)
        } else {
            return String(format: "%.0f bps", max(0, bps))
        }
    }

    public static func bitsPerSecValueOnly(_ bps: Double) -> String {
        if bps >= 1_000_000 {
            return String(format: "%.1f Mbps", bps / 1_000_000)
        } else if bps >= 1_000 {
            return String(format: "%.0f Kbps", bps / 1_000)
        } else {
            return String(format: "%.0f bps", max(0, bps))
        }
    }

    public static func uptime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        let secs = total % 60
        return String(format: "%d:%02d:%02d:%02d", days, hours, minutes, secs)
    }

    public static func watts(_ watts: Double) -> String {
        if watts > 0 && watts < 1.0 {
            return String(format: "%.0f mW", watts * 1000.0)
        }
        return String(format: "%.2f W", max(0, watts))
    }

    public static func cpuDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        return String(format: "%d:%02d:%02d", hours, mins, secs)
    }
}

