import Foundation
import IOKit
import Metal

final class GPUSampler {
    let recommendedMaxMemoryBytes: UInt64

    init() {
        self.recommendedMaxMemoryBytes = MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? 0
    }

    func sample(fallbackBusyRatio: Double, freqMHz: Double, watts: Double) -> GPUSnapshot {
        var snap = GPUSnapshot()
        snap.sharedMemoryLimitBytes = recommendedMaxMemoryBytes
        snap.frequencyMHz = freqMHz
        snap.watts = watts

        guard let matching = IOServiceMatching("IOAccelerator") else {
            return applyFallback(snap, busyRatio: fallbackBusyRatio)
        }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return applyFallback(snap, busyRatio: fallbackBusyRatio)
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let perfDict = IORegistryEntryCreateCFProperty(
                service,
                "PerformanceStatistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] else {
                continue
            }

            snap.sourceAvailable = true

            if let dev = number(perfDict["Device Utilization %"]) {
                snap.utilizationPercent = clampPercent(dev)
            }
            if let ren = number(perfDict["Renderer Utilization %"]) {
                snap.rendererPercent = clampPercent(ren)
            }
            if let til = number(perfDict["Tiler Utilization %"]) {
                snap.tilerPercent = clampPercent(til)
            }
            if let inUse = number(perfDict["In use system memory"]) {
                snap.inUseMemoryBytes = UInt64(max(0, inUse))
            }
            if let alloc = number(perfDict["Alloc system memory"]) {
                snap.allocatedMemoryBytes = UInt64(max(0, alloc))
            }
            if snap.utilizationPercent == 0 && (snap.rendererPercent > 0 || snap.tilerPercent > 0) {
                snap.utilizationPercent = max(snap.rendererPercent, snap.tilerPercent)
            }
            break
        }

        if !snap.sourceAvailable {
            return applyFallback(snap, busyRatio: fallbackBusyRatio)
        }
        return snap
    }

    private func applyFallback(_ snap: GPUSnapshot, busyRatio: Double) -> GPUSnapshot {
        var out = snap
        if busyRatio >= 0 {
            out.utilizationPercent = clampPercent(busyRatio * 100.0)
            out.sourceAvailable = true
        }
        return out
    }

    private func number(_ value: Any?) -> Double? {
        if let n = value as? NSNumber {
            return n.doubleValue
        }
        return nil
    }

    private func clampPercent(_ value: Double) -> Double {
        min(100, max(0, value))
    }
}

