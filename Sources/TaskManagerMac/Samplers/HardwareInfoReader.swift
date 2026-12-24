import Foundation
import Darwin
import IOKit
import Metal

enum HardwareInfoReader {
    static func read() -> SystemHardwareInfo {
        let chipName = sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        let modelID = sysctlString("hw.model") ?? "Mac"
        let totalMem = sysctlUInt64("hw.memsize") ?? ProcessInfo.processInfo.physicalMemory
        let logical = Int(sysctlUInt64("hw.logicalcpu") ?? UInt64(ProcessInfo.processInfo.processorCount))
        let physical = Int(sysctlUInt64("hw.physicalcpu") ?? UInt64(logical))

        let perfName = sysctlString("hw.perflevel0.name") ?? "Performance"
        let perfCores = Int(sysctlUInt64("hw.perflevel0.physicalcpu") ?? 0)
        let effName = sysctlString("hw.perflevel1.name") ?? "Efficiency"
        let effCores = Int(sysctlUInt64("hw.perflevel1.physicalcpu") ?? 0)

        let gpuDevice = MTLCreateSystemDefaultDevice()
        let gpuName = gpuDevice?.name ?? "\(chipName) GPU"
        let gpuCoreCount = readGPUCoreCount()

        let diskTotal = readRootDiskTotalBytes()
        let diskName = readPrimaryDiskName() ?? "NVMe SSD"

        let ver = ProcessInfo.processInfo.operatingSystemVersion
        let osVersion = "macOS \(ver.majorVersion).\(ver.minorVersion).\(ver.patchVersion)"
        let osBuild = sysctlString("kern.osversion") ?? ""
        let bootTime = readBootTime()

        #if arch(arm64)
        let arch = "ARM64"
        #else
        let arch = "x86_64"
        #endif

        return SystemHardwareInfo(
            chipName: chipName,
            modelIdentifier: modelID,
            architecture: arch,
            totalMemoryBytes: totalMem,
            logicalCoreCount: logical,
            physicalCoreCount: physical,
            perfClusterName: perfName,
            perfCoreCount: perfCores,
            effClusterName: effName,
            effCoreCount: effCores,
            gpuName: gpuName,
            gpuCoreCount: gpuCoreCount,
            diskName: diskName,
            diskTotalBytes: diskTotal,
            osVersion: osVersion,
            osBuild: osBuild,
            bootTime: bootTime
        )
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func sysctlUInt64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        if sysctlbyname(name, &value, &size, nil, 0) == 0 {
            if size == MemoryLayout<UInt32>.size {
                var value32: UInt32 = 0
                var s32 = MemoryLayout<UInt32>.size
                guard sysctlbyname(name, &value32, &s32, nil, 0) == 0 else { return nil }
                return UInt64(value32)
            }
            return value
        }
        var value32: Int32 = 0
        var size32 = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value32, &size32, nil, 0) == 0 else { return nil }
        return UInt64(max(0, value32))
    }

    private static func readBootTime() -> Date {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        if sysctl(&mib, 2, &tv, &size, nil, 0) == 0 {
            return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec) + TimeInterval(tv.tv_usec) / 1_000_000)
        }
        return Date().addingTimeInterval(-ProcessInfo.processInfo.systemUptime)
    }

    private static func readRootDiskTotalBytes() -> UInt64 {
        var stat = statfs()
        if statfs("/", &stat) == 0 {
            return UInt64(stat.f_blocks) * UInt64(stat.f_bsize)
        }
        return 0
    }

    private static func readGPUCoreCount() -> Int {
        guard let matching = IOServiceMatching("IOAccelerator") else { return 0 }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return 0
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            if let prop = IORegistryEntryCreateCFProperty(service, "gpu-core-count" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber {
                return prop.intValue
            }
        }
        return 0
    }

    private static func readPrimaryDiskName() -> String? {
        guard let matching = IOServiceMatching("IOMedia") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            defer {
                IOObjectRelease(entry)
                entry = IOIteratorNext(iterator)
            }
            let whole = (IORegistryEntryCreateCFProperty(entry, "Whole" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool) ?? false
            let removable = (IORegistryEntryCreateCFProperty(entry, "Removable" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool) ?? false
            if whole && !removable {
                var nameChars = [CChar](repeating: 0, count: 128)
                if IORegistryEntryGetName(entry, &nameChars) == KERN_SUCCESS {
                    let name = String(cString: nameChars)
                    if !name.isEmpty {
                        return name.replacingOccurrences(of: " Media", with: "")
                    }
                }
            }
        }
        return nil
    }
}

