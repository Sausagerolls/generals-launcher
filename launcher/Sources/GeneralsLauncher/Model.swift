import AppKit
import SwiftUI

@MainActor
final class Model: ObservableObject {
    @AppStorage("gameFolder") var gameFolder = ""
    @AppStorage("workFolder") var workFolder = NSHomeDirectory() + "/Generals Launcher"
    @AppStorage("sourceFolder") var sourceFolder = ""
    @AppStorage("team") var team = ""
    @AppStorage("bundlePrefix") var bundlePrefix = ""
    @AppStorage("bundleGenerals") var bundleGenerals = ""
    @AppStorage("bundleZeroHour") var bundleZeroHour = ""
    @AppStorage("windowed") var windowed = false
    @AppStorage("copyFiles") var copyFiles = true
    @AppStorage("syncSaves") var syncSaves = true
    @AppStorage("renewal") var renewal = true

    @Published var game = Game.zerohour
    @Published var target = Target.ios
    @Published var device = ""
    @Published var files = GameFiles()
    @Published var scan = Scan.done
    @Published var requirements: [Requirement] = []
    @Published var devices: [Choice] = []
    @Published var teams: [Choice] = []
    @Published var isChecking = false
    @Published var activity: String?
    @Published var log = ""
    @Published var result: Result?

    enum Scan { case running, done, unreadable }
    struct Result: Equatable { let ok: Bool; let text: String }

    private var process: Process?
    private var cancelled = false
    private var unshown = "", showing = false      // output that is not in the log yet
    private var checkNumber = 0

    var missing: [Requirement] { requirements.filter { !$0.isInstalled } }
    var isBusy: Bool { activity != nil }
    private var source: String { sourceFolder.isEmpty ? workFolder + "/source" : sourceFolder }

    private var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["GX_WORK"] = workFolder
        env["GX_SOURCE"] = source
        env["GX_TEAM_ID"] = team
        if target == .ios { env["GX_DEVICE"] = device }
        env["GX_BUNDLE_ID"] = bundlePrefix
        if !bundleGenerals.isEmpty { env["GX_BUNDLE_ID_GENERALS"] = bundleGenerals }
        if !bundleZeroHour.isEmpty { env["GX_BUNDLE_ID_ZEROHOUR"] = bundleZeroHour }
        if syncSaves && !bundlePrefix.isEmpty { env["GX_ICLOUD_CONTAINER"] = "iCloud." + bundlePrefix }
        env["GX_RENEWAL"] = renewal && target == .ios && Self.hasRenewal ? "1" : "0"
        env["CNC_GENERALS_PATH"] = files.generals?.path
        env["CNC_GENERALS_ZH_PATH"] = files.zeroHour?.path
        return env
    }

    /// Renewal is a separate tool: github.com/Sausagerolls/renewal
    static var hasRenewal: Bool { FileManager.default.isExecutableFile(atPath: NSHomeDirectory() + "/Library/Application Support/Renewal/renewal.py") }

    // MARK: Checks

    func scanFiles() {
        let folder = gameFolder
        guard !folder.isEmpty, !isBusy else { return }
        scan = .running
        Task {
            // The first read of an external drive waits here until the player answers macOS's question.
            let (found, readable) = await Task.detached {
                (GameFiles.find(in: URL(fileURLWithPath: folder)),
                 (try? FileManager.default.contentsOfDirectory(atPath: folder)) != nil)
            }.value
            guard folder == gameFolder else { return }
            files = found
            scan = readable ? .done : .unreadable
        }
    }

    /// Checks tools and devices for the chosen target. A later check replaces an earlier one.
    func check() {
        checkNumber += 1
        let number = checkNumber, target = target, env = environment
        isChecking = true
        Task {
            async let tools = Self.capture(["doctor", target.rawValue], env)
            async let found = target == .mac ? "" : Self.capture(["devices", target.rawValue], env)
            async let signers = target == .android ? "" : Self.capture(["teams"], env)
            let (toolsText, deviceText, teamText) = await (tools, found, signers)
            guard number == checkNumber else { return }
            requirements = Requirement.parse(toolsText)
            devices = Choice.parse(deviceText)
            if !devices.contains(where: { $0.id == device }) { device = devices.first?.id ?? "" }
            isChecking = false
            if target != .android {
                teams = Choice.parse(teamText)
                if team.isEmpty, teams.count == 1 { team = teams[0].id; teamChanged() }
            }
        }
    }

    /// App ids must be unique across Apple, so the suggested one contains the team id.
    func teamChanged() {
        if bundlePrefix.isEmpty && !team.isEmpty { bundlePrefix = "cnc.\(team.lowercased())" }
        check()
    }

    // MARK: Actions

    func installMissing() {
        run("Installing tools", missing.filter { $0.fix == "auto" }.map { ("Installing \($0.name)", ["fix", $0.id]) },
            done: "Tools installed.")
    }

    /// What stops a build and an install.
    var blocker: String? {
        if let buildBlocker { return buildBlocker }
        if target != .mac && device.isEmpty { return "Connect and unlock your device, then press Refresh." }
        return nil
    }

    /// What stops a build. Saving an .ipa needs no device.
    var buildBlocker: String? {
        if let text = files.missing(for: game) {
            switch scan {
            case .running: return "Looking for your game files. If macOS asks for access, choose Allow."
            case .unreadable: return "Can't open that folder. Connect the drive, or allow access in System Settings > Privacy & Security > Files and Folders."
            case .done: return text
            }
        }
        if target == .mac { return nil }   // the engines are already inside the launcher
        if isChecking && requirements.isEmpty { return "Checking tools…" }
        if missing.contains(where: { $0.id == "team" }) { return "Choose your Apple team and an app id." }
        if !missing.isEmpty { return "Install the missing tools first." }
        return nil
    }

    static let macFolder = "/Applications"

    func installedApp(_ game: Game) -> URL? {
        let url = URL(fileURLWithPath: Self.macFolder).appendingPathComponent("\(game.label).app")
        return Bundle(url: url)?.bundleIdentifier?.hasPrefix("io.github.sausagerolls.generals") == true ? url : nil
    }

    func buildAndInstall() {
        if target == .mac {
            run("Working", [("Building and installing \(game.label)", ["install", "mac", Self.macFolder, game.rawValue])],
                done: "Installed in Applications, with your game files inside. The original folder is no longer needed to play.")
            return
        }
        var steps: [(String, [String])] = [
            ("Building \(game.label)", ["build", target.rawValue, game.rawValue]),
            ("Installing on your device", ["install", target.rawValue, device, game.rawValue]),
        ]
        if copyFiles { steps += copySteps }
        run("Working", steps, done: target == .android
            ? "Installed. Open Generals & Zero Hour on your device and choose your game folder."
            : "Installed. You can play on your device now.")
    }

    func saveIPA() {
        guard let folder = Self.folderForIPAs(game.single.map { "\($0.label).ipa" }) else { return }
        run("Working", [("Building \(game.label)", ["build", "ios", game.rawValue]), ("Saving", ["export", "ios", folder.path, game.rawValue])], done: "Saved in \(folder.lastPathComponent). It installs on the devices registered with your Apple team, and your game files are not inside: copy them to the device as well.")
    }

    /// Asks where to save, and before replacing files.
    private static func folderForIPAs(_ names: [String]) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.message = "Where should \(names.joined(separator: " and ")) go?"
        panel.prompt = "Save Here"
        guard panel.runModal() == .OK, let folder = panel.url else { return nil }
        let there = names.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
        if there.isEmpty { return folder }
        let alert = NSAlert()
        alert.messageText = "Replace \(there.joined(separator: " and "))?"
        alert.informativeText = "\u{201C}\(folder.lastPathComponent)\u{201D} already has \(there.count == 1 ? "a file with that name" : "files with those names")."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? folder : nil
    }

    func copyOnly() { run("Working", copySteps, done: "Game files copied.") }

    func rebuildMac() {
        run("Working", [("Building for Mac", ["build", "mac"])],
            done: "New copy built: \(source)/build/macos-package/Generals Launcher.app")
    }

    private var copySteps: [(String, [String])] {
        game.single.map { ("Copying \($0.label) files", ["copy", target.rawValue, device, $0.rawValue]) }
    }

    func play(_ game: Game) {
        guard let app = installedApp(game) else { return }
        let options = NSWorkspace.OpenConfiguration()
        if windowed { options.arguments = ["-win", "-xres", "1280", "-yres", "720"] }
        NSWorkspace.shared.openApplication(at: app, configuration: options) { _, error in
            guard let error else { return }
            Task { @MainActor in self.result = Result(ok: false, text: error.localizedDescription) }
        }
    }

    func cancel() {
        cancelled = true
        if let process, process.isRunning { kill(-process.processIdentifier, SIGTERM) }
    }

    private func run(_ title: String, _ steps: [(String, [String])], done: String) {
        guard !isBusy, !steps.isEmpty else { return }
        activity = title
        log = ""
        unshown = ""
        result = nil
        cancelled = false
        let env = environment
        Task {
            var failed: String?
            for (name, arguments) in steps where failed == nil && !cancelled {
                activity = name
                append("\n— \(name) —\n")
                if await stream(arguments, env) != 0 { failed = name }
            }
            showLog()
            if cancelled {
                result = Result(ok: false, text: "Stopped.")
            } else if let failed {
                let reason = log.split(separator: "\n").last { $0.hasPrefix("ERROR:") }.map { " " + $0.dropFirst(7) } ?? ""
                result = Result(ok: false, text: "\(failed) failed.\(reason)")
            } else {
                let notes = log.split(separator: "\n").filter { $0.hasPrefix("NOTE:") }.map { String($0.dropFirst(6)) }
                result = Result(ok: true, text: ([done] + notes).joined(separator: "\n"))
            }
            activity = nil
            check()
        }
    }

    private func append(_ text: String) {
        unshown += text
        guard !showing else { return }
        showing = true
        Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            showLog()
        }
    }

    /// Each change of the log draws the window again, and a build can print thousands of lines a second.
    private func showLog() {
        showing = false
        guard !unshown.isEmpty else { return }
        let all = log + unshown
        unshown = ""
        log = all.utf8.count > 400_000 ? String(all.suffix(300_000)) : all
    }

    private func stream(_ arguments: [String], _ env: [String: String]) async -> Int32 {
        let process = Self.make(arguments, env)
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { append("ERROR: \(error.localizedDescription)\n"); return 1 }
        self.process = process
        do {
            for try await line in pipe.fileHandleForReading.bytes.lines { append(line + "\n") }
        } catch { append("ERROR: \(error.localizedDescription)\n") }
        return await Task.detached { process.waitUntilExit(); return process.terminationStatus }.value
    }

    /// Runs gx.sh in its own process group, so Stop also ends the compilers it started.
    private nonisolated static func make(_ arguments: [String], _ env: [String: String]) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", "setpgrp(0, 0); exec @ARGV or die", "/bin/bash",
                             Bundle.main.resourceURL!.appendingPathComponent("gx.sh").path] + arguments
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        return process
    }

    private nonisolated static func capture(_ arguments: [String], _ env: [String: String]) async -> String {
        await Task.detached {
            let process = make(arguments, env)
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return "" }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self)
        }.value
    }
}
