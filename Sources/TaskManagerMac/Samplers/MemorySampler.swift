import Foundation
import Darwin

final class MemorySampler {
    private let totalMemoryBytes: UInt64
    private let pageSize: UInt64

    init(totalMemoryBytes: UInt64) {
        self.totalMemoryBytes = totalMemoryBytes
        var ps: vm_size_t = 0
        if host_page_size(mach_host_self(), &ps) == KERN_SUCCESS && ps > 0 {
            self.pageSize = UInt64(ps)
        } else {
            self.pageSize = 16_384
        }
    }

    func sample() -> MemorySnapshot {
        var snap = MemorySnapshot()
        snap.totalBytes = totalMemoryBytes

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        if result == KERN_SUCCESS {
            let internalPages = UInt64(stats.internal_page_count)
            let purgeablePages = UInt64(stats.purgeable_count)
            let wiredPages = UInt64(stats.wire_count)
            let compressedPages = UInt64(stats.compressor_page_count)
            let externalPages = UInt64(stats.external_page_count)
            let freePages = UInt64(stats.free_count)
            let speculativePages = UInt64(stats.speculative_count)
            let inactivePages = UInt64(stats.inactive_count)

            let appPages = internalPages > purgeablePages ? (internalPages - purgeablePages) : 0
            snap.appBytes = appPages * pageSize
            snap.wiredBytes = wiredPages * pageSize
            snap.compressedBytes = compressedPages * pageSize
            snap.cachedBytes = (externalPages + purgeablePages) * pageSize
            snap.usedBytes = min(totalMemoryBytes, snap.appBytes + snap.wiredBytes + snap.compressedBytes)

            let availPages = freePages + inactivePages + speculativePages
            snap.availableBytes = min(totalMemoryBytes, availPages * pageSize)
            snap.pageIns = UInt64(stats.pageins)
            snap.pageOuts = UInt64(stats.pageouts)
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            snap.swapUsedBytes = swap.xsu_used
            snap.swapTotalBytes = swap.xsu_total
        }

        var pressureRaw: Int32 = 1
        var pSize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &pressureRaw, &pSize, nil, 0) == 0 {
            snap.pressure = MemoryPressureLevel(rawValue: Int(pressureRaw)) ?? .normal
        }

        return snap
    }
}

