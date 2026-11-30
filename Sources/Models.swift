import Foundation

enum GuardianMode: String {
    case work
    case windingDown = "winding_down"
    case rest
    case pause
    case deferred
}

struct GuardianStoredSettings: Codable {
    static let hardMaxWorkMinutes = 50

    enum CodingKeys: String, CodingKey {
        case workMinutes
        case restMinutes
        case maxWorkMinutes
        case windDownSeconds
        case idleAutoRecoverMinutes
        case smartDeferEnabled
        case subtleSoundEnabled
    }

    var workMinutes: Int
    var restMinutes: Int
    var maxWorkMinutes: Int
    var windDownSeconds: Int
    var idleAutoRecoverMinutes: Int
    var smartDeferEnabled: Bool
    var subtleSoundEnabled: Bool

    static let defaults = GuardianStoredSettings(
        workMinutes: 25,
        restMinutes: 5,
        maxWorkMinutes: 50,
        windDownSeconds: 15,
        idleAutoRecoverMinutes: 2,
        smartDeferEnabled: true,
        subtleSoundEnabled: true
    )

    init(
        workMinutes: Int,
        restMinutes: Int,
        maxWorkMinutes: Int,
        windDownSeconds: Int = defaults.windDownSeconds,
        idleAutoRecoverMinutes: Int = defaults.idleAutoRecoverMinutes,
        smartDeferEnabled: Bool = defaults.smartDeferEnabled,
        subtleSoundEnabled: Bool = defaults.subtleSoundEnabled
    ) {
        self.workMinutes = workMinutes
        self.restMinutes = restMinutes
        self.maxWorkMinutes = maxWorkMinutes
        self.windDownSeconds = windDownSeconds
        self.idleAutoRecoverMinutes = idleAutoRecoverMinutes
        self.smartDeferEnabled = smartDeferEnabled
        self.subtleSoundEnabled = subtleSoundEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.defaults
        self.workMinutes = try container.decodeIfPresent(Int.self, forKey: .workMinutes) ?? d.workMinutes
        self.restMinutes = try container.decodeIfPresent(Int.self, forKey: .restMinutes) ?? d.restMinutes
        self.maxWorkMinutes = try container.decodeIfPresent(Int.self, forKey: .maxWorkMinutes) ?? d.maxWorkMinutes
        self.windDownSeconds = try container.decodeIfPresent(Int.self, forKey: .windDownSeconds) ?? d.windDownSeconds
        self.idleAutoRecoverMinutes = try container.decodeIfPresent(Int.self, forKey: .idleAutoRecoverMinutes) ?? d.idleAutoRecoverMinutes
        self.smartDeferEnabled = try container.decodeIfPresent(Bool.self, forKey: .smartDeferEnabled) ?? d.smartDeferEnabled
        self.subtleSoundEnabled = try container.decodeIfPresent(Bool.self, forKey: .subtleSoundEnabled) ?? d.subtleSoundEnabled
    }

    var normalized: GuardianStoredSettings {
        let work = min(Self.hardMaxWorkMinutes, max(1, workMinutes))
        let rest = min(120, max(5, restMinutes))
        let maxWork = min(Self.hardMaxWorkMinutes, max(work, maxWorkMinutes))
        let windDown = min(60, max(5, windDownSeconds))
        let idleRecover = min(15, max(1, idleAutoRecoverMinutes))
        return GuardianStoredSettings(
            workMinutes: work,
            restMinutes: rest,
            maxWorkMinutes: maxWork,
            windDownSeconds: windDown,
            idleAutoRecoverMinutes: idleRecover,
            smartDeferEnabled: smartDeferEnabled,
            subtleSoundEnabled: subtleSoundEnabled
        )
    }
}

struct GuardianConfig {
    let settings: GuardianStoredSettings
    let workMinutes: Int
    let restMinutes: Int
    let maxWorkMinutes: Int
    let workSeconds: Int
    let restSeconds: Int
    let maxWorkSeconds: Int
    let windDownSeconds: Int
    let idleAutoRecoverThresholdSeconds: Int
    let smartDeferEnabled: Bool
    let subtleSoundEnabled: Bool
    /// How long before rest the warm light starts to come in.
    let approachLeadSeconds: Int
    /// `--demo`: the whole arc in about a minute, nothing written to disk.
    let demo: Bool
    let logURL: URL
    let settingsURL: URL

    static func fromArguments() -> GuardianConfig {
        let settingsURL = defaultSettingsURL()
        var stored = loadStoredSettings(from: settingsURL)
        if let work = argumentInt(named: "--work-minutes") {
            stored.workMinutes = work
        }
        if let rest = argumentInt(named: "--rest-minutes") {
            stored.restMinutes = rest
        }
        if let maxWork = argumentInt(named: "--max-work-minutes") {
            stored.maxWorkMinutes = maxWork
        }
        if let windDown = argumentInt(named: "--wind-down-seconds") {
            stored.windDownSeconds = windDown
        }
        return GuardianConfig(
            settings: stored,
            logURL: defaultLogURL(),
            settingsURL: settingsURL,
            demo: CommandLine.arguments.contains("--demo")
        )
    }

    init(settings: GuardianStoredSettings, logURL: URL, settingsURL: URL, demo: Bool = false) {
        let normalized = settings.normalized
        self.settings = normalized
        self.workMinutes = normalized.workMinutes
        self.restMinutes = normalized.restMinutes
        self.maxWorkMinutes = normalized.maxWorkMinutes
        self.workSeconds = demo ? 40 : normalized.workMinutes * 60
        self.restSeconds = demo ? 20 : normalized.restMinutes * 60
        self.maxWorkSeconds = normalized.maxWorkMinutes * 60
        self.windDownSeconds = demo ? 12 : normalized.windDownSeconds
        self.approachLeadSeconds = demo ? 30 : 120
        self.demo = demo
        self.idleAutoRecoverThresholdSeconds = normalized.idleAutoRecoverMinutes * 60
        self.smartDeferEnabled = normalized.smartDeferEnabled
        self.subtleSoundEnabled = normalized.subtleSoundEnabled
        self.logURL = logURL
        self.settingsURL = settingsURL
    }

    private static func argumentInt(named name: String) -> Int? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: name), index + 1 < args.count else {
            return nil
        }
        return Int(args[index + 1])
    }

    static func saveSettings(_ settings: GuardianStoredSettings, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings.normalized)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private static func loadStoredSettings(from url: URL) -> GuardianStoredSettings {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(GuardianStoredSettings.self, from: data) else {
            return GuardianStoredSettings.defaults
        }
        return decoded.normalized
    }

    private static func defaultLogURL() -> URL {
        localDataDirectory().appendingPathComponent("rest-guardian-log.jsonl")
    }

    private static func defaultSettingsURL() -> URL {
        localDataDirectory().appendingPathComponent("rest-guardian-settings.json")
    }

    private static func localDataDirectory() -> URL {
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension == "app" {
            let projectDir = bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            if projectDir.lastPathComponent == "rest-guardian" {
                return projectDir
            }
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Rest Guardian", isDirectory: true)
    }
}

struct GuardianLogEvent: Codable {
    let timestamp: String
    let event: String
    let mode: String
    let remainingSeconds: Int
    let details: [String: String]
}

struct GuardianSnapshot {
    let mode: GuardianMode
    let remainingSeconds: Int
    let continuousWorkSeconds: Int
    let maxWorkSeconds: Int
    let restElapsedSeconds: Int
    let minimumRestSeconds: Int
    let windDownRemainingSeconds: Int
    let pauseRecoveredSeconds: Int
    let workExtensionHeadroomSeconds: Int
    let manualRestUndoSeconds: Int
    let deferralReason: String?
    let isIdleRecovering: Bool
    let idleRecoveredSessionSeconds: Int
    let isApproachingRest: Bool
    /// Length of the current focus session including minutes added by hand.
    let sessionSeconds: Int
}

enum GuardianCopy {
    static let restPrompts: [String] = [
        "Look 20 feet away and let your focus soften.",
        "Drop your shoulders. Unclench your jaw.",
        "Step away for water — the screen can wait.",
        "Stand up and walk a slow loop around the room.",
        "Rest your hands off the keyboard for a few minutes.",
        "Let your eyes focus on something in natural light.",
        "Do nothing for a moment. Give your mind room to settle.",
        "Stretch your neck gently and take three slow breaths.",
        "The best next thought usually arrives away from the screen."
    ]

    static let extensionNotes: [String] = [
        "+1 min borrowed — wrap up this thought.",
        "+1 min added — land the plane gently.",
        "+1 min granted — save your place and step away soon.",
        "+1 min left on this pass — your eyes will thank you."
    ]
}

func formatClock(_ seconds: Int) -> String {
    let clamped = max(0, seconds)
    let minutes = clamped / 60
    let secs = clamped % 60
    return String(format: "%02d:%02d", minutes, secs)
}
