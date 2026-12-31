import CoreGraphics
import Foundation
import ProductPageKitCore

extension ScreenshotRunner {
    /// Bumped when what a command is asked for changes, which takes every
    /// capture again.
    static let commandContract = "command 1"

    /// One platform's captures by the project's own command, which takes
    /// every scene in every locale in one run.
    func captureByCommand(_ target: CapturePlan.Target, command: CaptureCommand, files: [URL], force: Bool) async throws -> CaptureReport {
        let platform = target.platform
        let size = command.size ?? platform.kind.screenshotSize
        let version: Data? = if let version = command.version { try await Shell.run(version, in: root) } else { nil }
        let inputs = CaptureFingerprints.inputs(
            for: platform, contract: Self.commandContract, build: version.map { String(decoding: $0, as: UTF8.self) } ?? "",
            device: "\(command.run) at \(Int(size.width)) × \(Int(size.height))", project: project, files: files, force: force || version == nil)
        let pending = pending(in: target, inputs: inputs)
        var report = CaptureReport(unchanged: pending.unchanged)
        guard !pending.locales.isEmpty else {
            log("\(platform.name): \(counted(pending.unchanged, "capture")) up to date")
            return report
        }
        let wanted = pending.locales.map { locale in
            (locale: locale, shots: stale(in: target, locale: locale, ledger: inputs.ledger(in: cache, platform: platform, scope: locale.code)).shots)
        }
        let work = FileManager.default.temporaryDirectory.appending(path: "ProductPageKit-\(UUID().uuidString)")
        let captures = work.appending(path: "captures")
        try FileManager.default.createDirectory(at: captures, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let asked = work.appending(path: "request.json")
        try JSONEncoder().encode(CaptureCommand.Request(platform, size: size, appearance: project.appearance, filesPort: project.files?.port,
                                                        locales: wanted)).write(to: asked)
        log("\(platform.name): running \(command.run)")
        let output = cache.logs.appending(path: "\(platform.id)-capture.log")
        _ = try await Shell.run("/bin/zsh", ["-c", command.run], in: root,
                                environment: ["PRODUCTPAGE_REQUEST": asked.path, "PRODUCTPAGE_CAPTURES": captures.path], log: output,
                                describedAs: command.run)
        for (locale, shots) in wanted {
            var ledger = inputs.ledger(in: cache, platform: platform, scope: locale.code)
            try FileManager.default.createDirectory(at: cache.raw(platform, locale), withIntermediateDirectories: true)
            for shot in shots {
                let what = "\(shot) in \(locale.code)"
                let file = cache.capture(platform, locale, shot)
                let taken = captures.appending(path: "\(locale.code)/\(file.lastPathComponent)")
                guard let png = try? Data(contentsOf: taken) else { throw RunnerError.noCapture(what, command: command.run, log: output.path) }
                let frame = try Frame(png: png)
                let was = CGSize(width: frame.image.width, height: frame.image.height)
                guard was == size else { throw RunnerError.captureSize(what, was: was, not: size) }
                try frame.check(what, on: platform)
                try checkDistinct(frame, of: shot, in: target, locale: locale, ledger: ledger)
                try png.write(to: file, options: .atomic)
                try Highlights([]).write(for: file)
                try ledger.record(CaptureLedger.shotKey(file.lastPathComponent))
                report.shots.append(file)
                log("  \(platform.id) \(locale.code)  \(file.lastPathComponent)")
            }
        }
        return report
    }
}
