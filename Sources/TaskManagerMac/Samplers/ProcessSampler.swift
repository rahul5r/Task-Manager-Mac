import Foundation
import AppKit
import Darwin

final class ProcessSampler {
    private struct ProcTimes {
        let totalNs: UInt64
        let timestamp: TimeInterval
    }

    private var previousTimes: [Int32: ProcTimes] = [:]
    private var historyByName: [String: (bundleId: String?, totalCPU: Double, peakMem: UInt64, lastSeen: Date)] = [:]
    private let timebase: mach_timebase_info_data_t
    private var userCache: [uid_t: String] = [:]

    init() {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        self.timebase = tb
    }

    func sample() -> (processes: [ProcessEntry], totalThreads: Int, history: [AppHistoryEntry]) {
        let now = ProcessInfo.processInfo.systemUptime
        let wallNow = Date()

        // Snapshot GUI apps on main/current context safely via NSWorkspace.
        let runningApps = NSWorkspace.shared.runningApplications
        var appByPid: [Int32: NSRunningApplication] = [:]
        for app in runningApps {
            appByPid[app.processIdentifier] = app
        }

        var pidCount = proc_listallpids(nil, 0)
        if pidCount <= 0 {
            return ([], 0, [])
        }
        // Add slack for processes spawned between calls.
        var capacity = Int(pidCount) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        pidCount = pids.withUnsafeMutableBufferPointer { buf in
            proc_listallpids(buf.baseAddress, Int32(buf.count * MemoryLayout<pid_t>.stride))
        }
        guard pidCount > 0 else { return ([], 0, []) }
        capacity = Int(pidCount)

        var entries: [ProcessEntry] = []
        entries.reserveCapacity(capacity)
        var newTimes: [Int32: ProcTimes] = [:]
        newTimes.reserveCapacity(capacity)
        var totalThreads = 0

        var pathBuffer = [CChar](repeating: 0, count: 4096)
        var nameBuffer = [CChar](repeating: 0, count: 256)

        for i in 0..<capacity {
            let pid = pids[i]
            if pid <= 0 { continue }

            var taskInfo = proc_taskinfo()
            let taskSize = Int32(MemoryLayout<proc_taskinfo>.stride)
            let gotTask = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, taskSize)
            if gotTask != taskSize { continue }

            var bsdInfo = proc_bsdinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
            let gotBsd = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, bsdSize)

            let userNs = ticksToNs(taskInfo.pti_total_user)
            let sysNs = ticksToNs(taskInfo.pti_total_system)
            let totalNs = userNs &+ sysNs

            var cpuPercent: Double = 0
            if let prev = previousTimes[pid] {
                let dt = now - prev.timestamp
                if dt >= 0.05 && totalNs >= prev.totalNs {
                    cpuPercent = Double(totalNs - prev.totalNs) / (dt * 1_000_000_000.0) * 100.0
                }
            }
            newTimes[pid] = ProcTimes(totalNs: totalNs, timestamp: now)

            let memBytes = UInt64(taskInfo.pti_resident_size)
            let threads = Int(taskInfo.pti_threadnum)
            totalThreads += threads

            var readBytes: UInt64 = 0
            var writeBytes: UInt64 = 0
            var rusage = rusage_info_v2()
            let rusageResult = withUnsafeMutablePointer(to: &rusage) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { riPtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, riPtr)
                }
            }
            if rusageResult == 0 {
                readBytes = rusage.ri_diskio_bytesread
                writeBytes = rusage.ri_diskio_byteswritten
            }

            let app = appByPid[pid]
            let isGUI = app?.activationPolicy == .regular

            pathBuffer[0] = 0
            let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
            let exePath = pathLen > 0 ? String(cString: pathBuffer) : ""

            let displayName: String
            if let appName = app?.localizedName, !appName.isEmpty {
                displayName = appName
            } else {
                nameBuffer[0] = 0
                let nLen = proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))
                if nLen > 0 {
                    displayName = String(cString: nameBuffer)
                } else if !exePath.isEmpty {
                    displayName = (exePath as NSString).lastPathComponent
                } else {
                    displayName = "pid \(pid)"
                }
            }

            let username: String
            if gotBsd == bsdSize {
                username = lookupUser(uid: bsdInfo.pbi_uid)
            } else {
                username = "—"
            }

            entries.append(ProcessEntry(
                pid: pid,
                name: displayName,
                bundleIdentifier: app?.bundleIdentifier,
                executablePath: exePath,
                username: username,
                isGUIApp: isGUI,
                cpuPercent: max(0, cpuPercent),
                memoryBytes: memBytes,
                threadCount: threads,
                diskReadBytes: readBytes,
                diskWriteBytes: writeBytes
            ))

            if isGUI || cpuPercent >= 0.5 {
                let cpuSec = Double(totalNs) / 1_000_000_000.0
                if let existing = historyByName[displayName] {
                    historyByName[displayName] = (
                        bundleId: existing.bundleId ?? app?.bundleIdentifier,
                        totalCPU: max(existing.totalCPU, cpuSec),
                        peakMem: max(existing.peakMem, memBytes),
                        lastSeen: wallNow
                    )
                } else {
                    historyByName[displayName] = (
                        bundleId: app?.bundleIdentifier,
                        totalCPU: cpuSec,
                        peakMem: memBytes,
                        lastSeen: wallNow
                    )
                }
            }
        }

        previousTimes = newTimes

        let history = historyByName.map { key, value in
            AppHistoryEntry(
                name: key,
                bundleIdentifier: value.bundleId,
                totalCPUTimeSeconds: value.totalCPU,
                peakMemoryBytes: value.peakMem,
                lastSeen: value.lastSeen
            )
        }
        .sorted { $0.totalCPUTimeSeconds > $1.totalCPUTimeSeconds }

        return (entries, totalThreads, history)
    }

    private func ticksToNs(_ ticks: UInt64) -> UInt64 {
        let denom = UInt64(max(1, timebase.denom))
        let numer = UInt64(timebase.numer)
        return (ticks / denom) &* numer &+ ((ticks % denom) &* numer) / denom
    }

    private func lookupUser(uid: uid_t) -> String {
        if let cached = userCache[uid] { return cached }
        let name: String
        if let pw = getpwuid(uid), let cName = pw.pointee.pw_name {
            name = String(cString: cName)
        } else {
            name = "\(uid)"
        }
        userCache[uid] = name
        return name
    }

    static func terminateProcess(pid: Int32, force: Bool) -> Bool {
        kill(pid, force ? SIGKILL : SIGTERM) == 0
    }
}

