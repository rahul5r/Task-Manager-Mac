# Task Manager for Mac

A lightweight, native **Swift + SwiftUI** system monitor for macOS that brings the **Windows 11 Task Manager** layout to Mac while staying native to macOS Light/Dark appearance, SF Pro typography, and system materials — with **zero Node.js, Electron, or WebView overhead**.

- **App Name:** Task Manager
- **Bundle ID:** `local.rahul.TaskManager`
- **Version:** `1.0.0` (single source of truth: [`VERSION`](VERSION))
- **Requirements:** macOS 14.0+ on Apple Silicon (`arm64`)
- **Footprint:** ~2.1 MB `.app` bundle (1.8 MB native `arm64` binary + 343 KB multi-resolution `.icns`), zero third-party packages, zero background daemons, no `sudo` required

---

## Features

### Navigation Rail (Windows 11 Layout)
Collapsible left icon rail (hamburger toggle) with active blue accent pill and Settings pinned to the bottom:

- **Performance** *(default landing view)*
  - Bordered live mini-sparklines on the left + hero 60-second scrolling grid charts and stat grids on the right
  - **CPU:** Overall `%` utilization, user/system split, dynamic cluster detection (e.g., `Super` + `Efficiency` cores on Apple M5), toggle between **Overall utilization** and **Logical processors** per-core grid, live clock speeds (GHz) and package power
  - **Memory:** Unified Memory used/total, stacked composition bar (**App**, **Wired**, **Compressed**, **Cached**), **Memory Pressure** status, swap usage, and page ins/outs
  - **Disk 0:** NVMe active time `%`, read/write throughput graph (solid/dashed), IOPS, average response time, capacity, and free space
  - **Wi-Fi / Network:** Active adapter auto-detection, live receive/send throughput (auto-scaled Kbps/Mbps), IPv4 address, session totals, and multi-interface breakdown
  - **NPU 0 (Apple Neural Engine):** Purple **Neural** utilization graph + **Shared memory** budget graph, live ANE power draw (mW/W) via `IOReport`, peak observed watts, and configurable reference peak in Settings
  - **GPU 0:** Utilization %, Renderer/Tiler %, shared GPU memory usage vs. Metal working set limit, clock speed (MHz), power (W), core count, and Metal metadata
  - **Power & Thermals:** Package power graph (CPU / GPU / ANE / DRAM watt breakdown bars), battery percentage/charging state/time remaining, and macOS thermal condition
- **Processes**
  - Grouped collapsible sections (**Apps** with native app icons and **Background processes**)
  - Search by name, PID, or user; sortable columns with heat-shaded CPU and Memory cells
  - Right-click or toolbar **End task (`SIGTERM`)** and confirmed **Force quit (`SIGKILL`)**, plus **Reveal in Finder**
- **App history:** Cumulative CPU time and peak RAM observed per app/active process during the session
- **Startup apps:** Lists user/system `LaunchAgents` and `LaunchDaemons` with scope, enabled status, Run at Load, **Reveal in Finder**, and safe **Enable/Disable** toggle for user LaunchAgents
- **Users:** Active macOS user sessions aggregated with process count, CPU %, and memory usage
- **Details:** Flat technical process table sorted by PID with full executable paths
- **Settings:** Update speed (`High 0.5s`, `Normal 1s`, `Low 2s`, `Paused`), **Always on top** window pinning, ANE peak power reference slider, and app/hardware info
- **Run new task** (top-right button): Launch any macOS app by name, file path, URL, or shell command

---

## Data Sources (No `sudo` Required)

All sampling runs on a dedicated background queue with fixed 60-sample ring buffers and pauses automatically when the window is minimized or hidden.

| Metric | macOS API / Source |
| --- | --- |
| **CPU** | Mach `host_processor_info` (`PROCESSOR_CPU_LOAD_INFO`, with explicit `vm_deallocate`), `sysctl` (`hw.perflevel*`), `IOReport` (`CPU Stats`) + `pmgr` DVFS tables (`voltage-states1-sram`, `voltage-states5-sram`) |
| **Memory** | Mach `host_statistics64` (`HOST_VM_INFO64`), `sysctl` (`vm.swapusage`, `kern.memorystatus_vm_pressure_level`) |
| **GPU** | `IOKit` (`IOAccelerator` → `PerformanceStatistics`), `Metal` (`MTLCreateSystemDefaultDevice`), `IOReport` (`Energy Model` → `GPU Energy [nJ]`, `GPU Stats` → `GPUPH`) + `pmgr` (`voltage-states9`) |
| **NPU (ANE)** | Private `IOReport` (`Energy Model` → `ANE [mJ]`, `ANE Stats` when available) |
| **Disk** | `IOKit` (`IOBlockStorageDriver` → `Statistics`), `statfs("/")` |
| **Network** | `getifaddrs` (`AF_LINK` / `if_data`, `AF_INET`) + `SystemConfiguration` (`SCNetworkInterfaceCopyAll`) |
| **Power & Thermals** | `IOReport` (`Energy Model`), `IOPowerSources`, `ProcessInfo.thermalState` |
| **Processes** | `libproc` (`proc_listallpids`, `proc_pidinfo`, `proc_pid_rusage`, `proc_pidpath`, `proc_name`) + `NSWorkspace` / `NSRunningApplication` |
| **Startup Apps** | `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons` plist inspection & `launchctl` |

> **About NPU 0 utilization %:** Apple does not publish a native `0–100%` Neural Engine utilization counter to unprivileged apps on macOS. **NPU 0** reads real-time Apple Neural Engine power draw via `IOReport` (no root required) and calculates a clearly labeled estimated `%` against an adjustable reference peak (default `8.0 W` in **Settings**).

---

## Architecture

Single native macOS process — no web server, no localhost ports, no database, and no external dependencies:

```text
Task Manager/
├── Package.swift                      # SwiftPM manifest (macOS 14+, Swift tools 5.10)
├── VERSION                            # Base version (1.0.0)
├── Sources/
│   ├── IOReportBridge/                # C bridge to libIOReport & pmgr DVFS tables
│   └── TaskManagerMac/
│       ├── TaskManagerApp.swift       # @main SwiftUI app + visibility lifecycle
│       ├── Models/                    # Immutable snapshots, RingBuffer<T>, formatters
│       ├── Samplers/                  # CPU, Memory, GPU, Disk, Network, Power, Processes, Startup
│       ├── Store/                     # @MainActor @Observable MetricsStore
│       └── Views/                     # Rail, Performance, Processes, Charts, Secondary tabs
├── scripts/
│   ├── generate-icon.swift            # Pure Swift multi-resolution AppIcon.icns generator
│   ├── build-dmg.sh                   # Release build → .app → ad-hoc sign → .dmg + SHA256
│   └── run-local.sh                   # Build and open Task Manager.app locally
└── .github/workflows/release.yml      # Auto-version & GitHub Release .dmg pipeline
```

---

## Local Build & Run

Requires macOS 14+ and Xcode Command Line Tools (or Xcode).

```bash
# Build release bundle + .dmg and launch immediately
./scripts/run-local.sh
```

Or build only the `.app` and `.dmg`:

```bash
./scripts/build-dmg.sh 1.0.0
```

Outputs are generated in `dist/` (git-ignored):
- `dist/Task Manager.app`
- `dist/TaskManager-v1.0.0-arm64.dmg`
- `dist/SHA256SUMS.txt`

---

## Installing from GitHub Releases

1. Download `TaskManager-v<version>-arm64.dmg` from the [Releases](https://github.com/rahul5r/Task-Manager-Mac/releases) page.
2. Open the `.dmg` and drag **Task Manager** into **Applications**.
3. Because releases are **ad-hoc signed** (no paid Apple Developer ID notarization), macOS Gatekeeper may show a warning on first launch. Right-click **Task Manager** → **Open** once, or run:
   ```bash
   xattr -cr "/Applications/Task Manager.app"
   ```

---

## Versioning & Automatic Release Pipeline

Every push to `main` triggers [`.github/workflows/release.yml`](.github/workflows/release.yml) on a native Apple Silicon `macos-latest` (macOS 26 `arm64`) runner:

- **First release:** When tag `v1.0.0` does not exist yet, publishes **`v1.0.0`**.
- **Subsequent pushes to `main`:** Automatically increments the patch version (`v1.0.1`, `v1.0.2`, ...) from existing git tags — without committing back to `main` (zero infinite loops).
- **Minor / major bumps:** Update [`VERSION`](VERSION) (e.g., `1.1.0` or `2.0.0`) and push to `main`; the workflow publishes that exact tag immediately.
- **Manual release:** Run **Actions → Build and Release DMG → Run workflow** with an optional explicit version input.

Each GitHub Release attaches:
- `TaskManager-v<version>-arm64.dmg`
- `SHA256SUMS.txt`
- Auto-generated release notes

---

## Privacy & Permissions

- **100% offline & local:** Zero network calls, zero telemetry, zero analytics.
- **No `sudo` / no root helpers:** Runs completely as your standard user account.
- **No persistence when closed:** Quitting the window stops the process completely.

---

## Changelog

### v1.0.0
- Initial release of **Task Manager for Mac** (`local.rahul.TaskManager`)
- Windows 11 Task Manager–style UI with native macOS Light/Dark theming
- Full real-time monitoring for CPU (with P/E/Super cluster + per-core view), Unified Memory, Disk, Network, NPU (Apple Neural Engine), GPU, and Power/Thermals
- `IOReport` C bridge with dynamic `pmgr` DVFS clock-frequency tables and non-double-counted energy rails
- Processes, App history, Startup apps, Users, Details, Settings, and Run new task launcher
- Pure-Swift `.icns` icon generator, ad-hoc signed `.app` + `.dmg` packaging script, and automatic GitHub Actions `.dmg` release pipeline
