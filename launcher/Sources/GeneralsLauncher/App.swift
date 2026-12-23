import AppKit
import SwiftUI

@main
struct GeneralsLauncherApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        Window("Generals Launcher", id: "main") {
            MainView().environmentObject(model).frame(minWidth: 620, minHeight: 640)
        }
        .windowResizability(.contentMinSize)
        Settings { SettingsView().environmentObject(model) }
    }
}

struct MainView: View {
    @EnvironmentObject var model: Model
    @State private var showLog = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                filesSection
                Section("Install") {
                    Picker("Game", selection: $model.game) { ForEach(Game.allCases) { Text($0.label).tag($0) } }
                        .pickerStyle(.segmented)
                    Picker("Device type", selection: $model.target) { ForEach(Target.allCases) { Text($0.label).tag($0) } }
                        .pickerStyle(.segmented)
                    if model.target == .mac {
                        LabeledContent("Installs to", value: "Applications, with your game files inside")
                        Toggle("Play in a window", isOn: $model.windowed)
                    } else {
                        deviceRow
                        Toggle("Copy my game files to the device", isOn: $model.copyFiles)
                    }
                    if model.target == .ios {
                        Toggle(isOn: $model.renewal) {
                            Text("Keep it from expiring with Renewal")
                            if Model.hasRenewal { Text("Renewal gets a copy of the app and installs it again before it expires. If its library is on a server, it keeps your game files there too and can put them back.") } else { Text("Needs [Renewal](https://github.com/Sausagerolls/renewal), a free tool for this Mac. Install it, then open this window again.") }
                        }
                        .disabled(!Model.hasRenewal)
                    }
                    if model.target != .android {
                        Toggle(isOn: $model.syncSaves) {
                            Text("Sync saved games with iCloud")
                            Text("Between your iPhone, iPad and Mac. Needs a paid Apple developer account.")
                        }
                    }
                }
                .disabled(model.isBusy)
                if model.target == .ios || (model.target == .mac && model.syncSaves) { signingSection }
                if model.target != .mac { toolsSection }
            }
            .formStyle(.grouped)
            Divider()
            actionBar
        }
        .onAppear { model.scanFiles(); model.check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.scan == .unreadable { model.scanFiles() }
        }
        .onChange(of: model.target) { model.requirements = []; model.devices = []; model.check() }
        .onChange(of: model.team) { model.teamChanged() }
    }

    private var notFound: String { model.scan == .running ? "Looking…" : "Not found" }

    private var filesSection: some View {
        Section("Your game files") {
            LabeledContent {
                Button("Choose…", action: chooseFolder).disabled(model.isBusy)
            } label: {
                Text(model.gameFolder.isEmpty ? "No folder chosen" : model.gameFolder)
                    .lineLimit(1).truncationMode(.middle)
                Text("Pick the folder that holds your own copy of Generals and Zero Hour.")
            }
            if !model.gameFolder.isEmpty {
                StatusRow(name: "Generals", detail: model.files.generals?.lastPathComponent ?? notFound, ok: model.files.generals != nil)
                StatusRow(name: "Zero Hour", detail: model.files.zeroHour?.lastPathComponent ?? notFound, ok: model.files.zeroHour != nil)
            }
        }
    }

    private var deviceRow: some View {
        HStack {
            Picker("Device", selection: $model.device) {
                if model.devices.isEmpty { Text(model.isChecking ? "Looking…" : "None found").tag("") }
                ForEach(model.devices) { Text($0.name).tag($0.id) }
            }
            Button("Refresh") { model.check() }.disabled(model.isChecking)
        }
    }

    private var signingSection: some View {
        Section(model.target == .mac ? "iCloud: use the same app ID as on your iPhone or iPad" : "Apple signing") {
            if model.teams.isEmpty {
                TextField("Team ID", text: $model.team, prompt: Text("ABCDE12345"))
            } else {
                Picker("Team", selection: $model.team) {
                    if !model.teams.contains(where: { $0.id == model.team }) { Text("Choose…").tag(model.team) }
                    ForEach(model.teams) { Text("\($0.name) (\($0.id))").tag($0.id) }
                }
            }
            TextField("App ID", text: $model.bundlePrefix, prompt: Text("com.yourname.cnc")).onSubmit { model.check() }
        }
        .disabled(model.isBusy)
    }

    private var toolsSection: some View {
        Section {
            if model.requirements.isEmpty { ProgressView().controlSize(.small) }
            ForEach(model.requirements) { item in
                StatusRow(name: item.name, detail: item.detail, ok: item.isInstalled,
                          link: item.isInstalled ? nil : URL(string: item.fix).flatMap { $0.scheme == nil ? nil : $0 })
            }
        } header: {
            HStack {
                Text("Tools needed to build")
                Spacer()
                if model.missing.contains(where: { $0.fix == "auto" }) {
                    Button("Install Missing Tools", action: model.installMissing).disabled(model.isBusy)
                }
            }
        }
    }

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let result = model.result {
                Label(result.text, systemImage: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(result.ok ? .green : .red).textSelection(.enabled)
            }
            HStack {
                if let activity = model.activity {
                    ProgressView().controlSize(.small)
                    Text(activity)
                } else if let blocker = model.blocker {
                    Text(blocker).foregroundStyle(.secondary)
                }
                Spacer()
                if !model.log.isEmpty { Button(showLog ? "Hide Log" : "Show Log") { showLog.toggle() } }
                if model.isBusy {
                    Button("Stop", role: .cancel, action: model.cancel)
                } else {
                    if model.target == .mac {
                        ForEach(model.game.single) { game in
                            if model.installedApp(game) != nil { Button("Play \(game.label)") { model.play(game) } }
                        }
                    } else {
                        if model.target == .ios { Button("Save IPA…", action: model.saveIPA).disabled(model.buildBlocker != nil).help("Builds the app and saves it as an .ipa file") }
                        Button("Copy Files Only", action: model.copyOnly).disabled(model.blocker != nil)
                    }
                    Button("Build and Install", action: model.buildAndInstall)
                        .keyboardShortcut(.defaultAction).disabled(model.blocker != nil)
                }
            }
            if showLog && !model.log.isEmpty { LogView(text: model.log).frame(height: 180) }
        }
        .padding()
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            model.gameFolder = url.path
            model.scanFiles()
        }
    }
}

struct StatusRow: View {
    let name: String
    let detail: String
    let ok: Bool
    var link: URL?
    var body: some View {
        LabeledContent {
            if let link { Link("Get it", destination: link) } else { Text(detail).lineLimit(1).truncationMode(.middle) }
        } label: {
            Label { Text(name) } icon: {
                Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(ok ? .green : .red)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(ok ? "Ready" : "Missing")
    }
}

struct LogView: View {
    let text: String
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(text.suffix(20_000)).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                Color.clear.frame(height: 1).id("end")
            }
            .background(.background.secondary)
            .onChange(of: text) { proxy.scrollTo("end") }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: Model
    var body: some View {
        Form {
            Section("Folders") {
                TextField("Work folder", text: $model.workFolder)
                Text("Tools and builds go here. Allow about 40 GB for all targets; an external drive is fine if it is formatted as APFS.")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("Source code", text: $model.sourceFolder, prompt: Text("Inside the work folder"))
            }
            Section("Separate app IDs (optional)") {
                TextField("Generals", text: $model.bundleGenerals)
                TextField("Zero Hour", text: $model.bundleZeroHour)
            }
            Section {
                Button("Rebuild the Mac Version", action: model.rebuildMac).disabled(model.isBusy)
            }
        }
        .formStyle(.grouped).frame(width: 520).onDisappear { model.check() }
    }
}
