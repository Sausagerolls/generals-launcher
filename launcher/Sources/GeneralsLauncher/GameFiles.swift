import Foundation

/// The player's own game folders, found inside whatever folder they picked.
struct GameFiles: Equatable {
    var generals: URL?
    var zeroHour: URL?

    /// Looks for the archive that only that game has, in the folder and up to three levels below it.
    static func find(in root: URL) -> GameFiles {
        var found = GameFiles()
        var level = [root]
        for _ in 0...3 {
            var next: [URL] = []
            for folder in level {
                let items = (try? FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
                let names = Set(items.map { $0.lastPathComponent.lowercased() })
                if names.contains("inizh.big") {
                    found.zeroHour = found.zeroHour ?? folder
                } else if names.contains("ini.big") {
                    found.generals = found.generals ?? folder
                }
                next += items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            }
            level = next.sorted { $0.path < $1.path }
        }
        return found
    }

    func has(_ game: Game) -> Bool { missing(for: game) == nil }

    /// What to tell the player, or nil if nothing is missing. Zero Hour also needs the original game's files.
    func missing(for game: Game) -> String? {
        if generals == nil && zeroHour == nil { return "Choose the folder that holds your game files." }
        if generals == nil { return "The original Generals files (INI.big) are missing. Both games need them." }
        if game != .generals && zeroHour == nil { return "The Zero Hour files (INIZH.big) are missing." }
        return nil
    }
}

enum Game: String, CaseIterable, Identifiable {
    case generals, zerohour, both
    var id: String { rawValue }
    var label: String {
        switch self {
        case .generals: "Generals"
        case .zerohour: "Zero Hour"
        case .both: "Both"
        }
    }
    var single: [Game] { self == .both ? [.generals, .zerohour] : [self] }
}

enum Target: String, CaseIterable, Identifiable {
    case ios, android, mac
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ios: "iPhone or iPad"
        case .android: "Android"
        case .mac: "This Mac"
        }
    }
}

struct Requirement: Identifiable, Equatable {
    let id: String
    let name: String
    let detail: String
    let isInstalled: Bool
    /// "auto", "settings" or a web address
    let fix: String

    /// Parses the output of `gx.sh doctor`.
    static func parse(_ output: String) -> [Requirement] {
        output.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 5, f[0] == "OK" || f[0] == "MISSING" else { return nil }
            return Requirement(id: f[1], name: f[2], detail: f[3], isInstalled: f[0] == "OK", fix: f[4])
        }
    }
}

struct Choice: Identifiable, Hashable {
    let id: String
    let name: String

    /// Parses `id|name` lines from `gx.sh devices` and `gx.sh teams`.
    static func parse(_ output: String) -> [Choice] {
        output.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "|", maxSplits: 1).map(String.init)
            return f.count == 2 ? Choice(id: f[0], name: f[1]) : nil
        }
    }
}
