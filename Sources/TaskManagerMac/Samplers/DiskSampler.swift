import Foundation
import Darwin
import IOKit

final class DiskSampler {
    private struct Counters {
        let readBytes: UInt64
        let writeBytes: UInt64
        let readOps: UInt64
        let writeOps: UInt64
        let totalTimeNs: UInt64
        let timestamp: TimeInterval
    }

    private var previous: Counters?

    func sample() -> DiskSnapshot {
        var snap = DiskSnapshot()

        var fs = statfs()
        if statfs("/", &fs) == 0 {
            let blockSize = UInt64(fs.f_bsize)
            snap.totalBytes = UInt64(fs.f_blocks) * blockSize
            snap.freeBytes = UInt64(fs.f_bavail) * blockSize
        }

        guard let matching = IOServiceMatching("IOBlockStorageDriver") else {
            snap.metricsAvailable = false
            return snap
        }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            snap.metricsAvailable = false
            return snap
        }
        defer { IOObjectRelease(iterator) }

        var readBytes: UInt64 = 0
        var writeBytes: UInt64 = 0
        var readOps: UInt64 = 0
        var writeOps: UInt64 = 0
        var totalTimeNs: UInt64 = 0
        var sawStats = false

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let stats = IORegistryEntryCreateCFProperty(
                service,
                "Statistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] else {
                continue
            }
            sawStats = true
            readBytes &+= uint64(stats["Bytes (Read)"])
            writeBytes &+= uint64(stats["Bytes (Write)"])
            readOps &+= uint64(stats["Operations (Read)"])
            writeOps &+= uint64(stats["Operations (Write)"])
            totalTimeNs &+= uint64(stats["Total Time (Read)"])
            totalTimeNs &+= uint64(stats["Total Time (Write)"])
        }

        snap.metricsAvailable = sawStats
        guard sawStats else { return snap }

        let now = ProcessInfo.processInfo.systemUptime
        let cur = Counters(
            readBytes: readBytes,
            writeBytes: writeBytes,
            readOps: readOps,
            writeOps: writeOps,
            totalTimeNs: totalTimeNs,
            timestamp: now
        )

        if let prev = previous {
            let dt = now - prev.timestamp
            if dt >= 0.05 {
                let dReadB = cur.readBytes >= prev.readBytes ? cur.readBytes - prev.readBytes : 0
                let dWriteB = cur.writeBytes >= prev.writeBytes ? cur.writeBytes - prev.writeBytes : 0
                let dReadOps = cur.readOps >= prev.readOps ? cur.readOps - prev.readOps : 0
                let dWriteOps = cur.writeOps >= prev.writeOps ? cur.writeOps - prev.writeOps : 0
                let dTimeNs = cur.totalTimeNs >= prev.totalTimeNs ? cur.totalTimeNs - prev.totalTimeNs : 0

                snap.readBytesPerSec = Double(dReadB) / dt
                snap.writeBytesPerSec = Double(dWriteB) / dt
                snap.readIOPS = Double(dReadOps) / dt
                snap.writeIOPS = Double(dWriteOps) / dt

                let busyPercent = (Double(dTimeNs) / (dt * 1_000_000_000.0)) * 100.0
                snap.activePercent = min(100, max(0, busyPercent))

                let totalOps = dReadOps + dWriteOps
                if totalOps > 0 {
                    snap.avgResponseMs = (Double(dTimeNs) / 1_000_000.0) / Double(totalOps)
                }
            }
        }

        previous = cur
        return snap
    }

    private func uint64(_ value: Any?) -> UInt64 {
        if let n = value as? NSNumber {
            return n.uint64Value
        }
        return 0
    }
}

