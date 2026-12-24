import SwiftUI
import AppKit

/// Windows 11 Task Manager–inspired chart palette adapted for both macOS Light & Dark mode.
enum TMPalette {
    static let accent = Color(red: 0.00, green: 0.40, blue: 0.75)          // Windows rail blue indicator
    static let cpu = Color(red: 0.07, green: 0.56, blue: 0.72)             // Teal-cyan blue (CPU)
    static let memory = Color(red: 0.19, green: 0.47, blue: 0.85)          // Crisp blue (Memory)
    static let disk = Color(red: 0.30, green: 0.57, blue: 0.16)            // Olive green (Disk)
    static let network = Color(red: 0.65, green: 0.16, blue: 0.30)         // Crimson rose (Wi-Fi)
    static let npu = Color(red: 0.54, green: 0.25, blue: 0.88)             // Purple (NPU 0 — matches screenshot!)
    static let gpu = Color(red: 0.64, green: 0.30, blue: 0.84)             // Violet-magenta (GPU 0)
    static let power = Color(red: 0.80, green: 0.47, blue: 0.05)           // Warm amber (Power)

    static func color(for category: PerformanceCategory) -> Color {
        switch category {
        case .cpu: return cpu
        case .memory: return memory
        case .disk: return disk
        case .network: return network
        case .npu: return npu
        case .gpu: return gpu
        case .power: return power
        }
    }

    static var chartBackground: Color {
        Color(nsColor: .textBackgroundColor)
    }

    static var contentBackground: Color {
        Color(nsColor: .windowBackgroundColor)
    }

    static var railBackground: Color {
        Color(nsColor: .controlBackgroundColor).opacity(0.65)
    }

    static var selectedCardBackground: Color {
        Color.primary.opacity(0.065)
    }

    static var cardBorder: Color {
        Color.primary.opacity(0.22)
    }

    static var gridLine: Color {
        Color.primary.opacity(0.085)
    }

    static var chartBorderStrong: Color {
        Color.primary.opacity(0.32)
    }
}

