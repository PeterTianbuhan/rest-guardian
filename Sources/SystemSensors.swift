import Cocoa
import CoreAudio
import Foundation

enum SystemSensors {
    private static let mediaAndMeetingBundleIDs: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.microsoft.teams2",
        "com.tencent.meeting",
        "com.electron.lark",
        "com.bytedance.feishu",
        "com.apple.FaceTime",
        "com.apple.iWork.Keynote",
        "com.microsoft.Powerpoint",
        "com.colliderli.iina",
        "org.videolan.vlc",
        "com.apple.QuickTimePlayerX",
        "com.apple.TV",
        "com.firecore.infuse"
    ]

    private static let allInputEvents: [CGEventType] = [
        .keyDown,
        .flagsChanged,
        .mouseMoved,
        .leftMouseDown,
        .rightMouseDown,
        .scrollWheel
    ]

    private static let keystrokeEvents: [CGEventType] = [
        .keyDown,
        .flagsChanged
    ]

    /// Seconds since the last keyboard, mouse, or trackpad input.
    static func hidIdleSeconds() -> TimeInterval {
        var minimum: TimeInterval = .greatestFiniteMagnitude
        for eventType in allInputEvents {
            let elapsed = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: eventType)
            if elapsed >= 0, elapsed < minimum {
                minimum = elapsed
            }
        }
        return minimum == .greatestFiniteMagnitude ? 0 : minimum
    }

    /// Seconds since the last keyboard press (used for soft-landing pause detection).
    static func secondsSinceLastKeystroke() -> TimeInterval {
        var minimum: TimeInterval = .greatestFiniteMagnitude
        for eventType in keystrokeEvents {
            let elapsed = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: eventType)
            if elapsed >= 0, elapsed < minimum {
                minimum = elapsed
            }
        }
        return minimum == .greatestFiniteMagnitude ? 999 : minimum
    }

    /// Returns a human-readable deferral reason if the user is in a call or fullscreen presentation/media.
    static func activeDeferralReason() -> String? {
        if isAnyAudioInputRunning() {
            return "Mic active"
        }
        if let appName = activeFullscreenMediaOrPresentationApp() {
            return "Fullscreen (\(appName))"
        }
        return nil
    }

    /// Checks CoreAudio devices without requesting microphone permission.
    private static func isAnyAudioInputRunning() -> Bool {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        let sizeStatus = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize
        )
        guard sizeStatus == noErr, dataSize > 0 else {
            return false
        }

        let deviceCount = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)
        let dataStatus = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize,
            &deviceIDs
        )
        guard dataStatus == noErr else {
            return false
        }

        for deviceID in deviceIDs {
            if hasInputChannels(deviceID: deviceID) && isDeviceRunningSomewhere(deviceID: deviceID) {
                return true
            }
        }
        return false
    }

    private static func hasInputChannels(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return false
        }

        let rawPointer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(dataSize),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawPointer.deallocate() }

        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, rawPointer) == noErr else {
            return false
        }

        let bufferList = rawPointer.assumingMemoryBound(to: AudioBufferList.self)
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        for buffer in buffers {
            if buffer.mNumberChannels > 0 {
                return true
            }
        }
        return false
    }

    private static func isDeviceRunningSomewhere(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var isRunning: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &isRunning)
        return status == noErr && isRunning != 0
    }

    /// Detects fullscreen video players or presentation/meeting apps without blocking fullscreen IDEs.
    private static func activeFullscreenMediaOrPresentationApp() -> String? {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontApp.bundleIdentifier,
              mediaAndMeetingBundleIDs.contains(bundleID) else {
            return nil
        }

        let targetPID = frontApp.processIdentifier
        guard let windowInfoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        let screenRects = NSScreen.screens.map(\.frame)
        for info in windowInfoList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == targetPID,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }

            for screenRect in screenRects {
                if bounds.width >= screenRect.width * 0.98 && bounds.height >= screenRect.height * 0.98 {
                    return frontApp.localizedName ?? "Media"
                }
            }
        }
        return nil
    }
}
