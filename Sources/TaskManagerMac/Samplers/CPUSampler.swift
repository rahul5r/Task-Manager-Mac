import Foundation
import Darwin

final class CPUSampler {
    private struct CoreTicks {
        let user: UInt64
        let system: UInt64
        let idle: UInt64
        let nice: UInt64

        var active: UInt64 { user + system + nice }
        var total: UInt64 { user + system + idle + nice }
    }

    private var previousTicks: [CoreTicks] = []

    func sample(uptimeSeconds: TimeInterval, processCount: Int, threadCount: Int) -> CPUSnapshot {
        var snapshot = CPUSnapshot()
        snapshot.uptimeSeconds = uptimeSeconds
        snapshot.processCount = processCount
        snapshot.threadCount = threadCount

        var cpuCount: natural_t = 0
        var infoArray: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &infoArray,
            &infoCount
        )

        guard result == KERN_SUCCESS, let infoArray, cpuCount > 0 else {
            return snapshot
        }

        // Prevent VM leak: Mach allocates infoArray via vm_allocate on every call.
        defer {
            let byteCount = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: infoArray), byteCount)
        }

        let stride = Int(CPU_STATE_MAX)
        var current: [CoreTicks] = []
        current.reserveCapacity(Int(cpuCount))

        for core in 0..<Int(cpuCount) {
            let base = core * stride
            let user = UInt64(UInt32(bitPattern: infoArray[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: infoArray[base + Int(CPU_STATE_SYSTEM)]))
            let idle = UInt64(UInt32(bitPattern: infoArray[base + Int(CPU_STATE_IDLE)]))
            let nice = UInt64(UInt32(bitPattern: infoArray[base + Int(CPU_STATE_NICE)]))
            current.append(CoreTicks(user: user, system: system, idle: idle, nice: nice))
        }

        if previousTicks.count == current.count {
            var totalUser: UInt64 = 0
            var totalSys: UInt64 = 0
            var totalNice: UInt64 = 0
            var totalAll: UInt64 = 0
            var perCore: [Double] = []
            perCore.reserveCapacity(current.count)

            for i in 0..<current.count {
                let du = current[i].user >= previousTicks[i].user ? current[i].user - previousTicks[i].user : 0
                let ds = current[i].system >= previousTicks[i].system ? current[i].system - previousTicks[i].system : 0
                let dn = current[i].nice >= previousTicks[i].nice ? current[i].nice - previousTicks[i].nice : 0
                let di = current[i].idle >= previousTicks[i].idle ? current[i].idle - previousTicks[i].idle : 0
                let dTotal = du + ds + dn + di

                totalUser += du
                totalSys += ds
                totalNice += dn
                totalAll += dTotal

                if dTotal > 0 {
                    perCore.append(min(100, max(0, Double(du + ds + dn) / Double(dTotal) * 100)))
                } else {
                    perCore.append(0)
                }
            }

            if totalAll > 0 {
                snapshot.userPercent = Double(totalUser + totalNice) / Double(totalAll) * 100
                snapshot.systemPercent = Double(totalSys) / Double(totalAll) * 100
                snapshot.totalPercent = min(100, max(0, snapshot.userPercent + snapshot.systemPercent))
            }
            snapshot.perCorePercent = perCore
        } else {
            snapshot.perCorePercent = Array(repeating: 0, count: current.count)
        }

        previousTicks = current
        return snapshot
    }
}

