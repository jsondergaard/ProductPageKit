public import CoreGraphics
public import Foundation

public enum RunnerError: Error, CustomStringConvertible {
    case noXcodeProject
    case nothingToCapture
    case lock(String, String)
    case busy(String, holder: Int32?)
    case power(Int32)
    case noScreenRecording
    case screenLocked
    case noRuntime(String)
    case noDeviceType(String, runtime: String, available: [String])
    case noApp(String, String)
    case noDevice(String)
    case unreadablePreferences(String)
    case unexpectedOutput(String, String)
    case appExited(String, before: String)
    case timedOut(String)
    case sceneFailed(String, String)
    case leftFront(String, request: String, attempts: Int)
    case appMismatch([String])
    case noWindow(String)
    case windowNotFound(Int)
    case unreadableCapture
    case servicesNotSlimmed(String, missing: Int)
    case blankCapture(String, platform: String)
    case sameScreen(String, as: String, platform: String)
    case unstable(String, frames: Int, evidence: URL?)
    case testDidNotConnect(String, log: URL)
    case componentFailed(String, String)
    case componentWindowOffMac(String)
    case mismatchedBackdrops(String)
    case noAndroidApp
    case noAndroidSDK
    case noAndroidDevice(String)
    case noAVD(String, available: [String])
    case emulatorExited(String, log: URL)
    case noAPK(String)
    case noCapture(String, command: String, log: String)
    case captureSize(String, was: CGSize, not: CGSize)
    case malformedReady(String)
    case componentBounds(String, count: Int)
    case componentOffScreen(String)

    public var description: String {
        switch self {
        case .noXcodeProject:
            "The project has no Xcode project to capture from (Project.xcode)."
        case .nothingToCapture:
            "Nothing to capture: no frame or video on the selected platforms draws a capture or a component."
        case .lock(let path, let reason):
            "Could not lock \(path): \(reason)"
        case .busy(let purpose, let holder):
            "Another \(purpose) is running" + (holder.map { " (pid \($0))" } ?? "") + "."
        case .power(let result):
            "Could not keep the display awake (IOKit error \(result))."
        case .noScreenRecording:
            """
            Screen Recording is not allowed for this terminal, and Mac captures would come out black. \
            Allow it in System Settings › Privacy & Security › Screen & System Audio Recording, then run again.
            """
        case .screenLocked:
            "The screen is locked, so the Mac app cannot come to the front or be captured. Unlock it and run again."
        case .noRuntime(let os):
            "No \(os) simulator runtime is installed. Add one in Xcode › Settings › Components."
        case .noDeviceType(let name, let runtime, let available):
            "\(runtime) has no simulator for \(name)." + (available.isEmpty ? "" : " It has \(available.joined(separator: ", ")).")
        case .noApp(let bundleID, let folder):
            "The build has no app with the bundle id \(bundleID) in \(folder)."
        case .noDevice(let udid):
            "simctl lists no device \(udid)."
        case .unreadablePreferences(let path):
            "\(path) is not a preferences dictionary."
        case .unexpectedOutput(let command, let output):
            "Could not read what `\(command)` printed: \(output)"
        case .appExited(let app, let before):
            "\(app) ended before \(before)."
        case .timedOut(let what):
            "Gave up waiting for \(what)."
        case .sceneFailed(let request, let reason):
            "The app could not show \(request): \(reason)"
        case .leftFront(let app, let request, let attempts):
            "\(app) left the front before \(request) was photographed, \(attempts) times in a row."
        case .appMismatch(let problems):
            "The app does not match the project:\n" + problems.map { "  \($0)" }.joined(separator: "\n")
        case .noWindow(let request):
            "The app said \(request) was ready without naming its window."
        case .windowNotFound(let number):
            "Window \(number) is not on screen."
        case .unreadableCapture:
            "A capture could not be read as an image."
        case .servicesNotSlimmed(let udid, let missing):
            "Simulator \(udid) booted with \(missing) background services the run turns off still on, so each simulator takes several times the memory planned for. Run with --workers 1."
        case .blankCapture(let what, let platform):
            "\(what) on \(platform) came out one flat colour: the display was off or drew nothing. It was not kept."
        case .sameScreen(let what, let other, let platform):
            "\(what) on \(platform) shows the same screen as \(other): the app did not reach the scene and photographed the one before it, still up. It was not kept."
        case .unstable(let what, let frames, let evidence):
            "\(what) was still changing after \(frames) frames. Hold `.captureReady` false until it settles, or mark what moves on purpose `.captureMoving()`."
                + (evidence.map { " What changed between the last two frames is in red in \($0.path)." } ?? "")
        case .testDidNotConnect(let test, let log):
            "The test \(test) finished without connecting. Run it only when `CaptureHost.test.isControlled`, and give it a `CaptureDirector(host: .test)`. Its output is in \(log.path)"
        case .componentFailed(let component, let reason):
            "The app could not export the component \(component): \(reason)"
        case .componentWindowOffMac(let component):
            "The app showed the component \(component) in a window, which only a Mac app does."
        case .mismatchedBackdrops(let component):
            "The component \(component) came out a different size over black and over white."
        case .noAndroidApp:
            "The project has no Android app to capture from (Project.android)."
        case .noAndroidSDK:
            "No Android SDK with platform-tools: set ANDROID_HOME, or install it with Android Studio."
        case .noAndroidDevice(let serial):
            "adb has no device \(serial) online."
        case .noAVD(let name, let available):
            "There is no Android Virtual Device \(name)." + (available.isEmpty ? "" : " There are \(available.joined(separator: ", ")).")
        case .emulatorExited(let name, let log):
            "The emulator \(name) ended before it booted. Its output is in \(log.path)"
        case .noCapture(let what, let command, let log):
            "`\(command)` left no capture of \(what). Its output is in \(log)."
        case .captureSize(let what, let was, let size):
            "The capture of \(what) is \(Int(was.width)) × \(Int(was.height)), and \(Int(size.width)) × \(Int(size.height)) was asked for."
        case .noAPK(let path):
            "The Android build wrote no APK at \(path)."
        case .malformedReady(let line):
            "The app logged `\(line)`, which is not `ready <scene>` followed by rects as left,top,right,bottom in the screen's pixels."
        case .componentBounds(let component, let count):
            "The app said the component \(component) was ready with \(count) rects, and it gives exactly one: the component's."
        case .componentOffScreen(let component):
            "The app said the component \(component) was ready at a rect off the screen."
        }
    }
}
