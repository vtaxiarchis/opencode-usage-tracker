import AppKit
import Darwin
import Foundation
import SwiftUI
import OpenCodeUsageCore

if CommandLine.arguments.contains("--selftest") {
    Task {
        do {
            let snapshot = try await OpenCodeClient.loadSnapshot(range: "30d")
            print(SelfTest.describe(snapshot))
            exit(0)
        } catch {
            let message = "selftest failed: \(error.localizedDescription)\n"
            FileHandle.standardError.write(Data(message.utf8))
            exit(1)
        }
    }
    dispatchMain()
} else if CommandLine.arguments.contains("--snapshot") {
    let index = CommandLine.arguments.firstIndex(of: "--snapshot")!
    let prefix = CommandLine.arguments.count > index + 1
        ? CommandLine.arguments[index + 1]
        : "/tmp/panel"

    let isDemo = CommandLine.arguments.contains("--demo")
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    Task { @MainActor in
        let store = isDemo ? UsageStore(preview: DemoData.snapshot()) : UsageStore()
        if !isDemo {
            await store.refresh()
        }
        let previous = UserDefaults.standard.string(forKey: "appearance")
        for appearance in ["light", "dark"] {
            UserDefaults.standard.set(appearance, forKey: "appearance")
            let hosting = NSHostingView(rootView: UsageMenuView(store: store))
            let fitting = hosting.fittingSize
            hosting.frame = NSRect(x: 0, y: 0, width: 380, height: max(200, fitting.height))
            hosting.layoutSubtreeIfNeeded()
            guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
                FileHandle.standardError.write(Data("snapshot: no bitmap\n".utf8))
                exit(1)
            }
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                FileHandle.standardError.write(Data("snapshot: no png\n".utf8))
                exit(1)
            }
            try? png.write(to: URL(fileURLWithPath: "\(prefix)-\(appearance).png"))
            FileHandle.standardError.write(Data("snapshot: \(appearance) \(Int(hosting.frame.width))x\(Int(hosting.frame.height))\n".utf8))
        }
        if let previous {
            UserDefaults.standard.set(previous, forKey: "appearance")
        } else {
            UserDefaults.standard.removeObject(forKey: "appearance")
        }
        exit(0)
    }

    app.run()
} else if CommandLine.arguments.contains("--help") {
    print(
        """
        OpenCode Usage — macOS menu bar usage tracker

          --selftest        Fetch usage and print a summary, then exit
          --snapshot PREFIX [--demo] Render the panel to PREFIX-light.png and
                                    PREFIX-dark.png (--demo uses fictional data)
          --help            Show this help
        """
    )
    exit(0)
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

enum SelfTest {
    static func describe(_ snapshot: Snapshot) -> String {
        var lines: [String] = []
        lines.append("workspace: \(snapshot.workspace.name ?? "(unnamed)") (\(snapshot.workspace.id))")
        lines.append("console: \(snapshot.workspace.usageURL ?? "-")")

        if let account = snapshot.account {
            lines.append("account: \(account.email ?? "-") role=\(account.role ?? "-")")
        }

        if let go = snapshot.limits?.go {
            lines.append(
                "go: rolling=\(Int(go.rolling.percent))% weekly=\(Int(go.weekly.percent))% monthly=\(Int(go.monthly.percent))%"
            )
        } else {
            lines.append("go: unavailable (start OpenCode to read local usage limits)")
        }

        lines.append(
            "today: \(Format.usd(snapshot.today.cost)), \(snapshot.today.requests) req, \(Format.tokens(snapshot.today.tokens)) tok"
        )
        lines.append("7d: \(Format.usd(snapshot.last7.cost)), \(snapshot.last7.requests) req")
        lines.append("30d: \(Format.usd(snapshot.last30.cost)), \(snapshot.last30.requests) req")

        for model in snapshot.topModels.prefix(3) {
            lines.append("model: \(model.provider)/\(model.model) \(Format.usd(model.totals.cost))")
        }

        if let error = snapshot.usageError {
            lines.append("warning: \(error)")
        }

        lines.append("rows: \(snapshot.rows.count)")
        return lines.joined(separator: "\n")
    }
}
