import Cocoa
import Foundation

let startupConfig = GuardianConfig.fromArguments()

if CommandLine.arguments.contains("--print-config") {
    print("workSeconds=\(startupConfig.workSeconds)")
    print("restSeconds=\(startupConfig.restSeconds)")
    print("maxWorkSeconds=\(startupConfig.maxWorkSeconds)")
    print("windDownSeconds=\(startupConfig.windDownSeconds)")
    print("idleAutoRecoverThresholdSeconds=\(startupConfig.idleAutoRecoverThresholdSeconds)")
    print("smartDeferEnabled=\(startupConfig.smartDeferEnabled)")
    print("logURL=\(startupConfig.logURL.path)")
    print("settingsURL=\(startupConfig.settingsURL.path)")
} else if let flag = CommandLine.arguments.firstIndex(of: "--render-previews"), flag + 1 < CommandLine.arguments.count {
    _ = NSApplication.shared
    Previews.renderAll(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1]))
} else {
    let app = NSApplication.shared
    let delegate = RestGuardianAppDelegate()
    app.delegate = delegate
    app.run()
}
