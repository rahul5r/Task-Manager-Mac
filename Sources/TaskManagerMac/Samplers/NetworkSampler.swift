import Foundation
import Darwin
import SystemConfiguration

final class NetworkSampler {
    private struct RawCounters {
        let rxBytes: UInt64
        let txBytes: UInt64
        let timestamp: TimeInterval
    }

    private var previous: [String: RawCounters] = [:]
    private let interfaceMeta: [String: (display: String, type: String)]

    init() {
        var map: [String: (String, String)] = [:]
        if let list = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] {
            for iface in list {
                guard let bsd = SCNetworkInterfaceGetBSDName(iface) as String? else { continue }
                let localized = (SCNetworkInterfaceGetLocalizedDisplayName(iface) as String?) ?? bsd
                let rawType = (SCNetworkInterfaceGetInterfaceType(iface) as String?) ?? ""
                let friendlyType: String
                if rawType == (kSCNetworkInterfaceTypeIEEE80211 as String) {
                    friendlyType = "Wi-Fi"
                } else if rawType == (kSCNetworkInterfaceTypeEthernet as String) {
                    friendlyType = "Ethernet"
                } else {
                    friendlyType = localized
                }
                map[bsd] = (localized, friendlyType)
            }
        }
        self.interfaceMeta = map
    }

    func sample() -> NetworkSnapshot {
        var ifaddrsPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrsPtr) == 0, let head = ifaddrsPtr else {
            return NetworkSnapshot()
        }
        defer { freeifaddrs(head) }

        var ipv4ByName: [String: String] = [:]
        var rxByName: [String: UInt64] = [:]
        var txByName: [String: UInt64] = [:]
        var upNames = Set<String>()

        var cursor: UnsafeMutablePointer<ifaddrs>? = head
        while let addr = cursor {
            let entry = addr.pointee
            let name = String(cString: entry.ifa_name)
            let flags = Int32(entry.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_LOOPBACK) == 0

            if isUp && shouldTrack(interfaceName: name) {
                upNames.insert(name)

                if let sa = entry.ifa_addr {
                    let family = Int32(sa.pointee.sa_family)
                    if family == AF_INET {
                        var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                        let sinPtr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0 }
                        var sinAddr = sinPtr.pointee.sin_addr
                        if inet_ntop(AF_INET, &sinAddr, &ipBuf, socklen_t(INET_ADDRSTRLEN)) != nil {
                            ipv4ByName[name] = String(cString: ipBuf)
                        }
                    } else if family == AF_LINK, let data = entry.ifa_data {
                        let ifData = data.assumingMemoryBound(to: if_data.self).pointee
                        rxByName[name] = UInt64(ifData.ifi_ibytes)
                        txByName[name] = UInt64(ifData.ifi_obytes)
                    }
                }
            }
            cursor = entry.ifa_next
        }

        let now = ProcessInfo.processInfo.systemUptime
        var results: [NetworkInterfaceSnapshot] = []

        for name in upNames.sorted() {
            guard let rx = rxByName[name], let tx = txByName[name] else { continue }
            let meta = interfaceMeta[name]
            let display = meta?.display ?? (name == "en0" ? "Wi-Fi" : name)
            let connType = meta?.type ?? (name == "en0" ? "Wi-Fi" : "Network")
            let ip = ipv4ByName[name] ?? "—"

            var rxBps: Double = 0
            var txBps: Double = 0
            if let prev = previous[name] {
                let dt = now - prev.timestamp
                if dt >= 0.05 {
                    let dRx = deltaUInt32Counter(prev: prev.rxBytes, cur: rx)
                    let dTx = deltaUInt32Counter(prev: prev.txBytes, cur: tx)
                    rxBps = Double(dRx * 8) / dt
                    txBps = Double(dTx * 8) / dt
                }
            }
            previous[name] = RawCounters(rxBytes: rx, txBytes: tx, timestamp: now)

            // Prefer interfaces with an IPv4 address or actual traffic.
            if ipv4ByName[name] != nil || rx > 0 || tx > 0 {
                results.append(NetworkInterfaceSnapshot(
                    name: name,
                    displayName: display,
                    connectionType: connType,
                    ipv4Address: ip,
                    sendBitsPerSec: txBps,
                    receiveBitsPerSec: rxBps,
                    totalSentBytes: tx,
                    totalReceivedBytes: rx
                ))
            }
        }

        // Choose primary active interface: one with IPv4 and highest activity, else en0, else first.
        let primary = results
            .filter { $0.ipv4Address != "—" }
            .max(by: { ($0.sendBitsPerSec + $0.receiveBitsPerSec) < ($1.sendBitsPerSec + $1.receiveBitsPerSec) })
            ?? results.first(where: { $0.name == "en0" })
            ?? results.first

        var snap = NetworkSnapshot()
        snap.interfaces = results
        if let p = primary {
            snap.activeInterface = p.name
            snap.displayName = p.connectionType
            snap.connectionType = p.displayName
            snap.ipv4Address = p.ipv4Address
            snap.sendBitsPerSec = p.sendBitsPerSec
            snap.receiveBitsPerSec = p.receiveBitsPerSec
            snap.totalSentBytes = p.totalSentBytes
            snap.totalReceivedBytes = p.totalReceivedBytes
        }
        return snap
    }

    private func deltaUInt32Counter(prev: UInt64, cur: UInt64) -> UInt64 {
        if cur >= prev {
            return cur - prev
        }
        let mod = UInt64(UInt32.max) + 1
        return mod > prev ? (mod - prev) + cur : 0
    }

    private func shouldTrack(interfaceName name: String) -> Bool {
        if name.hasPrefix("lo") ||
           name.hasPrefix("awdl") ||
           name.hasPrefix("llw") ||
           name.hasPrefix("gif") ||
           name.hasPrefix("stf") ||
           name.hasPrefix("anpi") ||
           name.hasPrefix("ap") {
            return false
        }
        return name.hasPrefix("en") || name.hasPrefix("bridge") || name.hasPrefix("pdp_ip")
    }
}

