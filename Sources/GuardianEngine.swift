import Cocoa
import Foundation

final class RestGuardianAppDelegate: NSObject, NSApplicationDelegate {
    private static let recoveryMultiplier = 5
    private static let edgeGlowLeadSeconds = 120
    private static let windDownKeystrokeIdleFastLaneSeconds: TimeInterval = 3.0

    private var config = GuardianConfig.fromArguments()
    private let dateFormatter = ISO8601DateFormatter()

    private var mode: GuardianMode = .work
    private var remainingSeconds = 0
    private var continuousWorkSeconds = 0
    private var currentWorkBaseSeconds = 0
    private var manualWorkExtensionSeconds = 0

    private var restElapsedSeconds = 0
    private var restPromptIndex = 0
    private var restUnlockedSoundPlayed = false

    private var windDownRemainingSeconds = 0
    private var pendingRestReason = "work_timer_finished"

    private var pauseElapsedSeconds = 0
    private var pauseRecoveredSeconds = 0

    private var isIdleRecovering = false
    private var idleRecoveredSessionSeconds = 0

    private var deferralReason: String?

    private var manualRestUndoSeconds = 0
    private var savedBeforeManualRest: (
        previousMode: GuardianMode,
        remaining: Int,
        continuous: Int,
        base: Int,
        extensionUsed: Int,
        pendingReason: String
    )?

    private var extensionNoteIndex = 0
    private var timer: Timer?

    private var menuBar: MenuBarController!
    private let edgeGlow = EdgeGlowController()
    private let windDown = WindDownController()
    private let restOverlay = RestOverlayController()
    private let toast = ToastController()
    private let settingsController = SettingsWindowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        menuBar = MenuBarController()
        menuBar.onAddOneMinute = { [weak self] in self?.addOneMinuteWork() }
        menuBar.onTogglePause = { [weak self] in self?.togglePause() }
        menuBar.onRestNow = { [weak self] in self?.startRestNow() }
        menuBar.onToggleSmartDefer = { [weak self] enabled in self?.setSmartDefer(enabled) }
        menuBar.onOpenSettings = { [weak self] in
            guard let self else { return }
            self.settingsController.show(settings: self.config.settings)
        }
        menuBar.onQuit = { [weak self] in
            self?.log("app_quit")
            NSApp.terminate(nil)
        }

        windDown.onAddOneMinute = { [weak self] in self?.addOneMinuteWork() }
        windDown.onRestNow = { [weak self] in
            guard let self else { return }
            self.enterRest(reason: self.pendingRestReason)
        }

        restOverlay.onReturnToWork = { [weak self] in self?.returnToWorkAfterRest() }
        restOverlay.onResumeFromPause = { [weak self] in self?.resumeFromPause() }
        restOverlay.onUndoManualRest = { [weak self] in self?.undoManualRest() }

        settingsController.onSave = { [weak self] updated in
            self?.applySavedSettings(updated)
        }

        startWork(seconds: config.workSeconds, reason: "app_started")
        log("app_started")
    }

    private func startWork(seconds: Int, reason: String) {
        windDown.hide()
        restOverlay.hide()

        let allowed = max(0, config.maxWorkSeconds - continuousWorkSeconds)
        guard allowed > 0 else {
            beginWindDownOrDefer(reason: "max_work_reached")
            return
        }

        let actual = min(seconds, allowed)
        guard actual > 0 else {
            beginWindDownOrDefer(reason: "work_timer_finished")
            return
        }

        if reason != "manual_rest_undo" {
            currentWorkBaseSeconds = actual
            manualWorkExtensionSeconds = 0
        }

        deferralReason = nil
        isIdleRecovering = false
        idleRecoveredSessionSeconds = 0
        mode = .work
        remainingSeconds = actual
        startTicker()
        refreshUI()
        log("work_started", details: ["reason": reason, "seconds": "\(actual)"])
    }

    private func beginWindDownOrDefer(reason: String) {
        restOverlay.hide()
        pendingRestReason = reason
        if config.smartDeferEnabled, let busyReason = SystemSensors.activeDeferralReason() {
            mode = .deferred
            deferralReason = busyReason
            edgeGlow.setVisible(false)
            windDown.hide()
            toast.show("Rest deferred — \(busyReason)")
            startTicker()
            refreshUI()
            log("rest_deferred", details: ["reason": busyReason])
            return
        }

        mode = .windingDown
        deferralReason = nil
        windDownRemainingSeconds = config.windDownSeconds
        edgeGlow.setVisible(true)
        playSubtleSound("Tink")
        windDown.show(
            remainingSeconds: windDownRemainingSeconds,
            totalSeconds: config.windDownSeconds,
            canExtend: workExtensionHeadroom >= 60
        )
        startTicker()
        refreshUI()
        log("wind_down_started", details: ["reason": reason, "seconds": "\(config.windDownSeconds)"])
    }

    private func enterRest(reason: String) {
        let isManual = (reason == "manual")
        if isManual {
            savedBeforeManualRest = (
                previousMode: mode,
                remaining: remainingSeconds,
                continuous: continuousWorkSeconds,
                base: currentWorkBaseSeconds,
                extensionUsed: manualWorkExtensionSeconds,
                pendingReason: pendingRestReason
            )
            manualRestUndoSeconds = 10
        } else {
            savedBeforeManualRest = nil
            manualRestUndoSeconds = 0
        }

        edgeGlow.setVisible(false)
        windDown.hide()
        deferralReason = nil
        isIdleRecovering = false
        idleRecoveredSessionSeconds = 0
        restElapsedSeconds = 0
        restUnlockedSoundPlayed = false
        restPromptIndex = Int.random(in: 0..<GuardianCopy.restPrompts.count)
        continuousWorkSeconds = 0
        remainingSeconds = 0
        mode = .rest

        restOverlay.show(snapshot: makeSnapshot(), promptText: currentRestPrompt)
        startTicker()
        refreshUI()
        log("rest_started", details: ["reason": reason])
    }

    private func startRestNow() {
        enterRest(reason: "manual")
    }

    private func togglePause() {
        if mode == .pause {
            resumeFromPause()
            return
        }
        guard mode == .work else { return }

        edgeGlow.setVisible(false)
        windDown.hide()
        isIdleRecovering = false
        idleRecoveredSessionSeconds = 0
        pauseElapsedSeconds = 0
        pauseRecoveredSeconds = 0
        mode = .pause
        restOverlay.show(snapshot: makeSnapshot(), promptText: "")
        startTicker()
        refreshUI()
        log("work_paused")
    }

    private func resumeFromPause() {
        guard mode == .pause else { return }
        restOverlay.hide()
        mode = .work
        startTicker()
        refreshUI()
        log("work_resumed_from_pause", details: [
            "pauseElapsedSeconds": "\(pauseElapsedSeconds)",
            "pauseRecoveredSeconds": "\(pauseRecoveredSeconds)"
        ])
    }

    private func returnToWorkAfterRest() {
        guard mode == .rest, restElapsedSeconds >= config.restSeconds else { return }
        log("rest_completed", details: ["restElapsedSeconds": "\(restElapsedSeconds)"])
        startWork(seconds: config.workSeconds, reason: "rest_completed")
    }

    private func undoManualRest() {
        guard manualRestUndoSeconds > 0, let saved = savedBeforeManualRest else { return }
        continuousWorkSeconds = saved.continuous
        currentWorkBaseSeconds = saved.base
        manualWorkExtensionSeconds = saved.extensionUsed
        savedBeforeManualRest = nil
        manualRestUndoSeconds = 0
        restOverlay.hide()
        log("manual_rest_undone", details: ["previousMode": saved.previousMode.rawValue])

        if saved.previousMode == .deferred || saved.previousMode == .windingDown {
            remainingSeconds = saved.remaining
            beginWindDownOrDefer(reason: saved.pendingReason)
            return
        }

        startWork(seconds: saved.remaining, reason: "manual_rest_undo")
    }

    private func addOneMinuteWork() {
        guard mode == .work || mode == .windingDown else { return }
        guard workExtensionHeadroom >= 60 else {
            toast.show("Extension limit reached — time to rest.")
            return
        }

        if mode == .windingDown {
            windDown.hide()
            mode = .work
        }
        remainingSeconds += 60
        manualWorkExtensionSeconds += 60

        let note = GuardianCopy.extensionNotes[extensionNoteIndex % GuardianCopy.extensionNotes.count]
        extensionNoteIndex += 1
        toast.show(note)
        refreshUI()
        log("work_extended_1m", details: ["remainingSeconds": "\(remainingSeconds)"])
    }

    private func setSmartDefer(_ enabled: Bool) {
        var updated = config.settings
        updated.smartDeferEnabled = enabled
        applySavedSettings(updated)
    }

    private func applySavedSettings(_ updated: GuardianStoredSettings) {
        do {
            try GuardianConfig.saveSettings(updated, to: config.settingsURL)
        } catch {
            NSLog("Failed to save settings: \(error.localizedDescription)")
        }
        config = GuardianConfig(settings: updated, logURL: config.logURL, settingsURL: config.settingsURL)
        refreshUI()
        log("settings_saved")

        if mode == .work && continuousWorkSeconds >= config.maxWorkSeconds {
            beginWindDownOrDefer(reason: "settings_saved_max_reached")
        }
    }

    private func startTicker() {
        timer?.invalidate()
        timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func tick() {
        switch mode {
        case .work:
            tickWork()
        case .windingDown:
            tickWindDown()
        case .rest:
            tickRest()
        case .pause:
            tickPause()
        case .deferred:
            tickDeferred()
        }
    }

    private func tickWork() {
        let idleSeconds = SystemSensors.hidIdleSeconds()
        let isEngagedAtScreen = SystemSensors.activeDeferralReason() != nil

        // Do not treat watching fullscreen media or being in a call as stepping away from the screen.
        if !isEngagedAtScreen && idleSeconds >= TimeInterval(config.idleAutoRecoverThresholdSeconds) {
            if !isIdleRecovering {
                isIdleRecovering = true
                idleRecoveredSessionSeconds = 0
                edgeGlow.setVisible(false)
                log("idle_auto_recovery_started")
            }
            let recovered = applyRecoveryStep()
            idleRecoveredSessionSeconds += recovered
            refreshUI()
            return
        } else if isIdleRecovering {
            let recoveredMinutes = idleRecoveredSessionSeconds / 60
            isIdleRecovering = false
            idleRecoveredSessionSeconds = 0
            if recoveredMinutes >= 1 {
                toast.show("Welcome back · +\(recoveredMinutes)m recovered while away")
                log("idle_auto_recovery_finished", details: ["recoveredMinutes": "\(recoveredMinutes)"])
            }
        }

        continuousWorkSeconds = min(config.maxWorkSeconds, continuousWorkSeconds + 1)
        remainingSeconds = max(0, remainingSeconds - 1)

        edgeGlow.setVisible(isApproachingRest)
        refreshUI()

        if continuousWorkSeconds >= config.maxWorkSeconds {
            beginWindDownOrDefer(reason: "max_work_reached")
        } else if remainingSeconds == 0 {
            beginWindDownOrDefer(reason: "work_timer_finished")
        }
    }

    private func tickWindDown() {
        windDownRemainingSeconds = max(0, windDownRemainingSeconds - 1)
        windDown.update(
            remainingSeconds: windDownRemainingSeconds,
            totalSeconds: config.windDownSeconds,
            canExtend: workExtensionHeadroom >= 60
        )
        refreshUI()

        let elapsedWindDown = config.windDownSeconds - windDownRemainingSeconds
        let keystrokeIdle = SystemSensors.secondsSinceLastKeystroke()
        if windDownRemainingSeconds == 0 || (elapsedWindDown >= 3 && keystrokeIdle >= Self.windDownKeystrokeIdleFastLaneSeconds) {
            enterRest(reason: pendingRestReason)
        }
    }

    private func tickRest() {
        restElapsedSeconds += 1
        if manualRestUndoSeconds > 0 {
            manualRestUndoSeconds -= 1
            if manualRestUndoSeconds == 0 {
                savedBeforeManualRest = nil
            }
        }
        if restElapsedSeconds > 0 && restElapsedSeconds % 12 == 0 {
            restPromptIndex = (restPromptIndex + 1) % GuardianCopy.restPrompts.count
        }
        if !restUnlockedSoundPlayed && restElapsedSeconds >= config.restSeconds {
            restUnlockedSoundPlayed = true
            playSubtleSound("Glass")
        }

        restOverlay.update(snapshot: makeSnapshot(), promptText: currentRestPrompt)
        refreshUI()
    }

    private func tickPause() {
        pauseElapsedSeconds += 1
        pauseRecoveredSeconds += applyRecoveryStep()
        restOverlay.update(snapshot: makeSnapshot(), promptText: "")
        refreshUI()
    }

    private func tickDeferred() {
        guard config.smartDeferEnabled else {
            beginWindDownOrDefer(reason: pendingRestReason)
            return
        }
        if let busyReason = SystemSensors.activeDeferralReason() {
            deferralReason = busyReason
            refreshUI()
        } else {
            deferralReason = nil
            beginWindDownOrDefer(reason: pendingRestReason)
        }
    }

    private func applyRecoveryStep() -> Int {
        let headroom = max(0, config.maxWorkSeconds - remainingSeconds)
        let countdownDelta = min(Self.recoveryMultiplier, headroom)
        remainingSeconds += countdownDelta

        let continuousDelta = min(Self.recoveryMultiplier, continuousWorkSeconds)
        continuousWorkSeconds -= continuousDelta
        return countdownDelta
    }

    private var manualWorkExtensionLimit: Int {
        max(0, config.maxWorkSeconds - currentWorkBaseSeconds)
    }

    private var workExtensionHeadroom: Int {
        let remainingAllowance = max(0, manualWorkExtensionLimit - manualWorkExtensionSeconds)
        return min(max(0, config.maxWorkSeconds - remainingSeconds), remainingAllowance)
    }

    private var isApproachingRest: Bool {
        mode == .work && !isIdleRecovering && remainingSeconds > 0 && remainingSeconds <= Self.edgeGlowLeadSeconds
    }

    private var currentRestPrompt: String {
        GuardianCopy.restPrompts[restPromptIndex % GuardianCopy.restPrompts.count]
    }

    private func makeSnapshot() -> GuardianSnapshot {
        GuardianSnapshot(
            mode: mode,
            remainingSeconds: remainingSeconds,
            continuousWorkSeconds: continuousWorkSeconds,
            maxWorkSeconds: config.maxWorkSeconds,
            restElapsedSeconds: restElapsedSeconds,
            minimumRestSeconds: config.restSeconds,
            windDownRemainingSeconds: windDownRemainingSeconds,
            pauseRecoveredSeconds: pauseRecoveredSeconds,
            workExtensionHeadroomSeconds: workExtensionHeadroom,
            manualRestUndoSeconds: manualRestUndoSeconds,
            deferralReason: deferralReason,
            isIdleRecovering: isIdleRecovering,
            idleRecoveredSessionSeconds: idleRecoveredSessionSeconds,
            isApproachingRest: isApproachingRest
        )
    }

    private func refreshUI() {
        menuBar.update(snapshot: makeSnapshot(), smartDeferEnabled: config.smartDeferEnabled)
    }

    private func playSubtleSound(_ name: String) {
        guard config.subtleSoundEnabled else { return }
        if let sound = NSSound(named: NSSound.Name(name)) {
            sound.volume = 0.25
            sound.play()
        }
    }

    private func log(_ event: String, details: [String: String] = [:]) {
        let entry = GuardianLogEvent(
            timestamp: dateFormatter.string(from: Date()),
            event: event,
            mode: mode.rawValue,
            remainingSeconds: remainingSeconds,
            details: details
        )
        do {
            let data = try JSONEncoder().encode(entry)
            try FileManager.default.createDirectory(at: config.logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: config.logURL.path) {
                FileManager.default.createFile(atPath: config.logURL.path, contents: nil)
            }
            let handle = try FileHandle(forWritingTo: config.logURL)
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            try handle.write(contentsOf: Data("\n".utf8))
            try handle.close()
        } catch {
            NSLog("Rest Guardian log error: \(error.localizedDescription)")
        }
    }
}
