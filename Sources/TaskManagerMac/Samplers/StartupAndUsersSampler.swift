import Foundation
import AppKit

enum StartupSampler {
    static func loadItems() -> [StartupEntry] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let locations: [(path: String, scope: String, editable: Bool)] = [
            ("\(home)/Library/LaunchAgents", "User LaunchAgent", true),
            ("/Library/LaunchAgents", "System LaunchAgent", false),
            ("/Library/LaunchDaemons", "System Daemon", false)
        ]

        var items: [StartupEntry] = []

        for loc in locations {
            guard let files = try? fm.contentsOfDirectory(atPath: loc.path) else { continue }
            for file in files where file.hasSuffix(".plist") {
                let fullPath = "\(loc.path)/\(file)"
                guard let dict = NSDictionary(contentsOfFile: fullPath) as? [String: Any] else { continue }
                let label = (dict["Label"] as? String) ?? (file as NSString).deletingPathExtension
                let runAtLoad = (dict["RunAtLoad"] as? Bool) ?? false
                let disabled = (dict["Disabled"] as? Bool) ?? false
                let command: String
                if let prog = dict["Program"] as? String {
                    command = prog
                } else if let args = dict["ProgramArguments"] as? [String], !args.isEmpty {
                    command = args.joined(separator: " ")
                } else {
                    command = "—"
                }
                items.append(StartupEntry(
                    label: label,
                    scope: loc.scope,
                    command: command,
                    path: fullPath,
                    isEnabled: !disabled,
                    runAtLoad: runAtLoad,
                    isUserEditable: loc.editable
                ))
            }
        }

        return items.sorted { lhs, rhs in
            if lhs.isUserEditable != rhs.isUserEditable { return lhs.isUserEditable }
            return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
        }
    }

    static func toggleLaunchAgent(_ entry: StartupEntry) -> Bool {
        guard entry.isUserEditable else { return false }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        task.arguments = entry.isEnabled ? ["unload", "-w", entry.path] : ["load", "-w", entry.path]
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }
}

enum UsersSampler {
    static func build(from processes: [ProcessEntry]) -> [UserSessionEntry] {
        var byUser: [String: (count: Int, cpu: Double, mem: UInt64)] = [:]
        for proc in processes {
            var agg = byUser[proc.username] ?? (0, 0, 0)
            agg.count += 1
            agg.cpu += proc.cpuPercent
            agg.mem &+= proc.memoryBytes
            byUser[proc.username] = agg
        }

        let currentUser = NSUserName()
        return byUser.map { username, agg in
            UserSessionEntry(
                username: username,
                terminal: username == currentUser ? "console" : "system",
                status: username == currentUser ? "Active" : "Service",
                processCount: agg.count,
                cpuPercent: agg.cpu,
                memoryBytes: agg.mem
            )
        }
        .sorted { lhs, rhs in
            if (lhs.username == currentUser) != (rhs.username == currentUser) {
                return lhs.username == currentUser
            }
            return lhs.memoryBytes > rhs.memoryBytes
        }
    }
}

enum NewTaskLauncher {
    /// Launches an app name, bundle path, URL, or shell command entered in "Run new task".
    static func launch(_ rawInput: String) -> Result<String, Error> {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(NSError(domain: "TaskManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "Enter an app name, path, URL, or command."]))
        }

        if let url = URL(string: trimmed), let scheme = url.scheme, scheme == "http" || scheme == "https" {
            NSWorkspace.shared.open(url)
            return .success("Opened \(trimmed)")
        }

        let expanded = (trimmed as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: expanded) {
            let url = URL(fileURLWithPath: expanded)
            NSWorkspace.shared.open(url)
            return .success("Opened \(url.lastPathComponent)")
        }

        // Try opening as a macOS application name (e.g. "Safari", "Terminal").
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = ["-a", trimmed]
        try? proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus == 0 {
            return .success("Launched \(trimmed)")
        }

        // Fallback: execute via /bin/zsh -lc.
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/zsh")
        shell.arguments = ["-lc", trimmed]
        shell.standardOutput = Pipe()
        shell.standardError = Pipe()
        do {
            try shell.run()
            return .success("Started command: \(trimmed)")
        } catch {
            return .failure(error)
        }
    }
}

