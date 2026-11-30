import Cocoa
import Foundation

final class SettingsWindowController: NSObject, NSWindowDelegate {
    var onSave: ((GuardianStoredSettings) -> Void)?

    private var window: NSWindow?
    private var workField: NSTextField?
    private var restField: NSTextField?
    private var maxWorkField: NSTextField?
    private var windDownField: NSTextField?
    private var idleRecoverField: NSTextField?
    private var smartDeferCheckbox: NSButton?
    private var soundCheckbox: NSButton?

    func show(settings: GuardianStoredSettings) {
        if let existing = window {
            populate(settings: settings)
            existing.orderFrontRegardless()
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 390),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "Rest Guardian Settings"
        win.level = .floating
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()

        let root = NSVisualEffectView()
        root.material = .sidebar
        root.blendingMode = .behindWindow
        root.state = .active

        let title = NSTextField(labelWithString: "Preferences")
        title.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        title.textColor = .labelColor

        let subtitle = NSTextField(labelWithString: "Changes apply to upcoming sessions. Minimum rest is 5 min; continuous focus cap is fixed at 50 min max.")
        subtitle.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        subtitle.textColor = .secondaryLabelColor
        subtitle.maximumNumberOfLines = 2
        subtitle.preferredMaxLayoutWidth = 352

        workField = numberField(settings.workMinutes)
        restField = numberField(settings.restMinutes)
        maxWorkField = numberField(settings.maxWorkMinutes)
        windDownField = numberField(settings.windDownSeconds)
        idleRecoverField = numberField(settings.idleAutoRecoverMinutes)

        let deferCheck = NSButton(checkboxWithTitle: "Smart defer during calls & fullscreen media", target: nil, action: nil)
        deferCheck.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        deferCheck.state = settings.smartDeferEnabled ? .on : .off
        smartDeferCheckbox = deferCheck

        let soundCheck = NSButton(checkboxWithTitle: "Subtle sound cues on wind-down & rest unlock", target: nil, action: nil)
        soundCheck.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        soundCheck.state = settings.subtleSoundEnabled ? .on : .off
        soundCheckbox = soundCheck

        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(handleCancel))
        cancelBtn.bezelStyle = .rounded
        let saveBtn = NSButton(title: "Save", target: self, action: #selector(handleSave))
        saveBtn.bezelStyle = .rounded
        saveBtn.keyEquivalent = "\r"

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttonRow = NSStackView(views: [spacer, cancelBtn, saveBtn])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8

        let stack = NSStackView(views: [
            title,
            subtitle,
            row("Focus session", field: workField!, unit: "min"),
            row("Minimum rest", field: restField!, unit: "min"),
            row("Continuous cap", field: maxWorkField!, unit: "min"),
            row("Soft wind-down", field: windDownField!, unit: "sec"),
            row("Idle auto-recover after", field: idleRecoverField!, unit: "min"),
            deferCheck,
            soundCheck,
            buttonRow
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setCustomSpacing(4, after: title)
        stack.setCustomSpacing(16, after: subtitle)

        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            buttonRow.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])

        win.contentView = root
        window = win
        win.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }

    private func populate(settings: GuardianStoredSettings) {
        workField?.stringValue = "\(settings.workMinutes)"
        restField?.stringValue = "\(settings.restMinutes)"
        maxWorkField?.stringValue = "\(settings.maxWorkMinutes)"
        windDownField?.stringValue = "\(settings.windDownSeconds)"
        idleRecoverField?.stringValue = "\(settings.idleAutoRecoverMinutes)"
        smartDeferCheckbox?.state = settings.smartDeferEnabled ? .on : .off
        soundCheckbox?.state = settings.subtleSoundEnabled ? .on : .off
    }

    private func numberField(_ value: Int) -> NSTextField {
        let field = NSTextField(string: "\(value)")
        field.alignment = .right
        field.font = NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .medium)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 64).isActive = true
        return field
    }

    private func row(_ labelText: String, field: NSTextField, unit: String) -> NSStackView {
        let title = NSTextField(labelWithString: labelText)
        title.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        title.translatesAutoresizingMaskIntoConstraints = false
        title.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let unitLabel = NSTextField(labelWithString: unit)
        unitLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        unitLabel.textColor = .secondaryLabelColor

        let hStack = NSStackView(views: [title, field, unitLabel])
        hStack.orientation = .horizontal
        hStack.alignment = .centerY
        hStack.spacing = 8
        return hStack
    }

    private func readInt(_ field: NSTextField?) -> Int? {
        guard let text = field?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
              let value = Int(text), value >= 1 else {
            return nil
        }
        return value
    }

    private func showAlert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Invalid Settings"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        if let win = window {
            alert.beginSheetModal(for: win)
        } else {
            alert.runModal()
        }
    }

    @objc private func handleCancel() {
        window?.close()
    }

    @objc private func handleSave() {
        guard let work = readInt(workField),
              let rest = readInt(restField),
              let maxWork = readInt(maxWorkField),
              let windDown = readInt(windDownField),
              let idleRecover = readInt(idleRecoverField) else {
            showAlert("Please enter valid positive numbers.")
            return
        }

        guard work <= GuardianStoredSettings.hardMaxWorkMinutes,
              maxWork <= GuardianStoredSettings.hardMaxWorkMinutes else {
            showAlert("Focus session and continuous cap cannot exceed 50 minutes.")
            return
        }
        guard rest >= 5 else {
            showAlert("Minimum rest must be at least 5 minutes.")
            return
        }
        guard maxWork >= work else {
            showAlert("Continuous cap cannot be shorter than the focus session.")
            return
        }

        let updated = GuardianStoredSettings(
            workMinutes: work,
            restMinutes: rest,
            maxWorkMinutes: maxWork,
            windDownSeconds: windDown,
            idleAutoRecoverMinutes: idleRecover,
            smartDeferEnabled: smartDeferCheckbox?.state == .on,
            subtleSoundEnabled: soundCheckbox?.state == .on
        ).normalized

        onSave?(updated)
        window?.close()
    }
}
