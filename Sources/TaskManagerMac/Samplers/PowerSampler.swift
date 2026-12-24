import Foundation
import IOKit.ps

final class PowerSampler {
    func sample(
        cpuWatts: Double,
        gpuWatts: Double,
        aneWatts: Double,
        dramWatts: Double,
        packageWatts: Double,
        metricsAvailable: Bool
    ) -> PowerSnapshot {
        var snap = PowerSnapshot()
        snap.cpuWatts = cpuWatts
        snap.gpuWatts = gpuWatts
        snap.aneWatts = aneWatts
        snap.dramWatts = dramWatts
        snap.packageWatts = packageWatts
        snap.powerMetricsAvailable = metricsAvailable

        switch ProcessInfo.processInfo.thermalState {
        case .nominal: snap.thermalState = .nominal
        case .fair: snap.thermalState = .fair
        case .serious: snap.thermalState = .serious
        case .critical: snap.thermalState = .critical
        @unknown default: snap.thermalState = .nominal
        }

        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in sources {
                guard let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any] else {
                    continue
                }
                let type = (desc[kIOPSTypeKey as String] as? String) ?? ""
                if type == (kIOPSInternalBatteryType as String) {
                    snap.hasBattery = true
                    let cur = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0
                    let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int ?? 100
                    if maxCap > 0 {
                        snap.batteryPercent = min(100, max(0, Int((Double(cur) / Double(maxCap)) * 100.0)))
                    }
                    snap.isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
                    let state = (desc[kIOPSPowerSourceStateKey as String] as? String) ?? ""
                    snap.isPluggedIn = (state == (kIOPSACPowerValue as String))
                    snap.powerSource = snap.isPluggedIn ? "AC Power" : "Battery"
                    if let mins = desc[kIOPSTimeToEmptyKey as String] as? Int, mins > 0, !snap.isPluggedIn {
                        snap.timeRemainingMinutes = mins
                    } else if let mins = desc[kIOPSTimeToFullChargeKey as String] as? Int, mins > 0, snap.isCharging {
                        snap.timeRemainingMinutes = mins
                    }
                    break
                }
            }
        }
        return snap
    }
}

