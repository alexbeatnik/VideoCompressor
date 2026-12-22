import Foundation

/// Runs the command line ffmpeg. Its x264 encoder gives far better quality per megabyte than
/// AVFoundation's presets, which use high fixed bitrates (measured on screen recordings).
@MainActor
enum FFmpeg {
    struct VideoInfo {
        var duration: Double
        var frameRate: Double
        var audioTracks: Int
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    static let audioBitrate = 96_000
    static let keyframeInterval = 250

    static func videoArguments(_ settings: EncodeSettings) -> [String] {
        let side = settings.quality.shortSide
        // Limits the short side, never enlarges, and keeps both dimensions even.
        let scale = "scale=w='if(gt(iw,ih),-2,trunc(min(\(side),iw)/2)*2)'"
            + ":h='if(gt(iw,ih),trunc(min(\(side),ih)/2)*2,-2)'"
        return ["-vf", scale, "-fpsmax", "\(settings.frameRate.rawValue)",
                "-c:v", "libx264", "-preset", "medium", "-crf", "27",
                "-g", "\(keyframeInterval)", "-pix_fmt", "yuv420p"]
    }

    static func probe(_ url: URL) async throws -> VideoInfo {
        var info = VideoInfo(duration: 0, frameRate: 0, audioTracks: 0)
        var hasVideo = false
        try await run("ffprobe", [
            "-show_entries", "stream=codec_type,avg_frame_rate:format=duration",
            "-of", "default=noprint_wrappers=1", url.path
        ]) { line in
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return }
            switch parts[0] {
            case "codec_type":
                if parts[1] == "video" { hasVideo = true }
                if parts[1] == "audio" { info.audioTracks += 1 }
            case "avg_frame_rate":
                let ratio = parts[1].split(separator: "/").compactMap { Double($0) }
                if info.frameRate == 0, ratio.count == 2, ratio[1] > 0 { info.frameRate = ratio[0] / ratio[1] }
            case "duration":
                info.duration = Double(parts[1]) ?? 0
            default:
                break
            }
        }
        guard hasVideo else { throw Failure(errorDescription: "No video track found") }
        return info
    }

    /// Passes each line of standard output to `onLine`; throws with ffmpeg's own message on failure.
    static func run(
        _ tool: String,
        _ arguments: [String],
        started: (Process) -> Void = { _ in },
        onLine: (String) -> Void
    ) async throws {
        // build-app.sh puts ffmpeg inside the app; Homebrew's is for running from the sources.
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/").path + "/"
        guard let path = [bundled, "/opt/homebrew/bin/", "/usr/local/bin/"].map({ $0 + tool })
            .first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw Failure(errorDescription: "ffmpeg not found. Install it with: brew install ffmpeg")
        }

        let process = Process()
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["-v", "error"] + (tool == "ffmpeg" ? ["-nostdin"] : []) + arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        started(process)

        // Drained in parallel so that a full pipe can't block ffmpeg.
        let errorHandle = errors.fileHandleForReading
        let errorText = Task.detached { () -> String in
            let data = (try? errorHandle.readToEnd()) ?? Data()
            return String(decoding: data, as: UTF8.self)
        }
        for try await line in output.fileHandleForReading.bytes.lines {
            onLine(line)
        }
        let message = await errorText.value
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let lastLine = message.split(whereSeparator: \.isNewline).last.map(String.init)
            throw Failure(errorDescription: lastLine ?? "Compression failed")
        }
    }
}
