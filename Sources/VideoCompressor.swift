import AppKit
import Combine

enum CompressionQuality: String, CaseIterable, Identifiable {
    case tiny = "Tiny"
    case veryLow = "Very Low"
    case low = "Low"
    case medium = "Medium"
    case high = "High"
    case veryHigh = "Ultra"

    var id: String { rawValue }

    /// Short side of the output in pixels. Smaller videos are not enlarged.
    var shortSide: Int {
        switch self {
        case .tiny: return 240
        case .veryLow: return 360
        case .low: return 480
        case .medium: return 540
        case .high: return 720
        case .veryHigh: return 1080
        }
    }

    var label: String { "\(shortSide)p" }
}

/// Upper limit; videos with a lower frame rate keep their own.
enum FrameRateLimit: Int, CaseIterable, Identifiable {
    case fps15 = 15
    case fps30 = 30
    case fps60 = 60

    var id: Int { rawValue }
    var label: String { "\(rawValue) fps" }
}

struct EncodeSettings: Hashable {
    var quality: CompressionQuality
    var frameRate: FrameRateLimit
}

struct QueueItem: Identifiable {
    enum Status: Equatable {
        case waiting
        case compressing
        case done(output: URL, size: Int64)
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let url: URL
    let originalSize: Int64
    var duration: Double = 0
    var quality: CompressionQuality
    var status: Status = .waiting
    var progress: Double = 0

    /// Expected output size per settings; a nil value means it couldn't be calculated.
    var estimates: [EncodeSettings: Int64?] = [:]
}

@MainActor
final class VideoCompressorModel: ObservableObject {
    @Published private(set) var items: [QueueItem] = []
    /// Quality for newly added videos; see `setQualityForAll`.
    @Published private(set) var quality: CompressionQuality = .high
    @Published private(set) var isRunning = false

    @Published private(set) var frameRate: FrameRateLimit = .fps15

    private var encoder: Process?
    private var estimator: Process?
    @Published private(set) var isEstimating = false
    private var currentID: UUID?
    private var cancelCurrentRequested = false
    private var stopRequested = false
    private var quitObserver: AnyCancellable?

    init() {
        // Child processes would otherwise outlive the app.
        quitObserver = NotificationCenter.default
            .publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.encoder?.terminate()
                    self?.estimator?.terminate()
                }
            }
    }

    var waitingItems: [QueueItem] { items.filter { $0.status == .waiting } }

    var hasFinishedItems: Bool {
        items.contains { $0.status != .waiting && $0.status != .compressing }
    }

    // MARK: - Queue editing

    func add(urls: [URL]) {
        for url in urls {
            let accessing = url.startAccessingSecurityScopedResource()
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            if accessing { url.stopAccessingSecurityScopedResource() }

            let item = QueueItem(url: url, originalSize: (attrs?[.size] as? Int64) ?? 0, quality: quality)
            items.append(item)
        }
        updateEstimates()
    }

    func estimatedSize(of item: QueueItem) -> Int64? {
        item.estimates[settings(for: item)] ?? nil
    }

    func setFrameRate(_ frameRate: FrameRateLimit) {
        self.frameRate = frameRate
        updateEstimates()
    }

    private func settings(for item: QueueItem) -> EncodeSettings {
        EncodeSettings(quality: item.quality, frameRate: frameRate)
    }

    /// Applies to every waiting video and to the ones added later.
    func setQualityForAll(_ quality: CompressionQuality) {
        self.quality = quality
        for index in items.indices where items[index].status == .waiting {
            items[index].quality = quality
        }
        updateEstimates()
    }

    func setQuality(_ quality: CompressionQuality, for id: UUID) {
        update(id) { if $0.status == .waiting { $0.quality = quality } }
        updateEstimates()
    }

    /// Cancels the video if it is being compressed, otherwise takes it off the list.
    func cancelOrRemove(_ id: UUID) {
        if id == currentID {
            cancelCurrent()
        } else {
            items.removeAll { $0.id == id }
        }
    }

    func retry(_ id: UUID) {
        update(id) {
            $0.status = .waiting
            $0.progress = 0
        }
        updateEstimates()
    }

    func clearFinished() {
        items.removeAll { $0.status != .waiting && $0.status != .compressing }
    }

    // MARK: - Processing

    /// Compresses waiting videos one at a time, including any added meanwhile.
    func start() {
        guard !isRunning else { return }
        isRunning = true
        stopRequested = false
        estimator?.terminate()

        Task {
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Compressing videos"
            )
            defer { ProcessInfo.processInfo.endActivity(activity) }

            while !stopRequested, let next = items.first(where: { $0.status == .waiting }) {
                currentID = next.id
                cancelCurrentRequested = false
                update(next.id) {
                    $0.status = .compressing
                    $0.progress = 0
                }
                let status = await compress(next)
                update(next.id) { $0.status = status }
                currentID = nil
            }
            isRunning = false
            updateEstimates()
        }
    }

    /// Cancels the current video; the remaining ones stay waiting.
    func stop() {
        stopRequested = true
        cancelCurrent()
    }

    private func cancelCurrent() {
        cancelCurrentRequested = true
        encoder?.terminate()
    }

    private func update(_ id: UUID, _ change: (inout QueueItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    private func compress(_ item: QueueItem) async -> QueueItem.Status {
        let info: FFmpeg.VideoInfo
        do {
            info = try await FFmpeg.probe(item.url)
        } catch {
            return .failed(error.localizedDescription)
        }
        if cancelCurrentRequested { return .cancelled }
        update(item.id) { $0.duration = info.duration }

        let outputURL = Self.availableOutputURL(for: item.url)
        let arguments = ["-n", "-i", item.url.path, "-map", "0:v:0", "-map", "0:a?"]
            + FFmpeg.videoArguments(settings(for: item))
            + ["-c:a", "aac", "-b:a", "\(FFmpeg.audioBitrate)", "-ac", "2",
               "-movflags", "+faststart", "-progress", "pipe:1", outputURL.path]

        do {
            try await FFmpeg.run("ffmpeg", arguments, started: { self.encoder = $0 }) { line in
                guard info.duration > 0, line.hasPrefix("out_time_us="),
                      let microseconds = Double(line.dropFirst("out_time_us=".count)) else { return }
                self.update(item.id) { $0.progress = min(max(microseconds / 1_000_000 / info.duration, 0), 1) }
            }
            encoder = nil
            if cancelCurrentRequested { throw CancellationError() }
            let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
            return .done(output: outputURL, size: (attrs[.size] as? Int64) ?? 0)
        } catch {
            encoder = nil
            try? FileManager.default.removeItem(at: outputURL)
            return cancelCurrentRequested ? .cancelled : .failed(error.localizedDescription)
        }
    }

    // MARK: - Estimates

    /// Fills in missing estimates one video at a time while nothing is being compressed.
    private func updateEstimates() {
        guard !isEstimating, !isRunning else { return }
        isEstimating = true

        Task {
            while !isRunning, let item = items.first(where: {
                $0.status == .waiting && $0.estimates[settings(for: $0)] == nil
            }) {
                let settings = settings(for: item)
                let size = await estimate(item, settings: settings)
                // Starting the queue interrupts the estimate, so its result means nothing.
                if !isRunning { update(item.id) { $0.estimates[settings] = .some(size) } }
            }
            isEstimating = false
        }
    }

    /// With constant quality the size depends on the content, so short samples are encoded for real.
    private func estimate(_ item: QueueItem, settings: EncodeSettings) async -> Int64? {
        guard let info = try? await FFmpeg.probe(item.url), info.duration > 0 else { return nil }
        update(item.id) { $0.duration = info.duration }

        let sampleLength = 4.0
        let sampleCount = info.duration > sampleLength * 6 ? 6 : 1
        var keyframeBytes = 0.0
        var otherBytes = 0.0
        var sampledSeconds = 0.0

        for index in 0..<sampleCount {
            if isRunning { return nil }
            let start = max(0, info.duration * (Double(index) + 0.5) / Double(sampleCount) - sampleLength / 2)
            let arguments = ["-ss", "\(start)", "-t", "\(sampleLength)", "-i", item.url.path, "-map", "0:v:0"]
                + FFmpeg.videoArguments(settings) + ["-f", "framecrc", "-"]
            var sizes: [Double] = []
            do {
                try await FFmpeg.run("ffmpeg", arguments, started: { self.estimator = $0 }) { line in
                    // "stream, dts, pts, duration, size, checksum"
                    let fields = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    if !line.hasPrefix("#"), fields.count >= 6, let size = Double(fields[4]) { sizes.append(size) }
                }
            } catch {
                estimator = nil
                return nil
            }
            estimator = nil
            keyframeBytes += sizes.first ?? 0
            otherBytes += sizes.dropFirst().reduce(0, +)
            sampledSeconds += min(sampleLength, info.duration)
        }

        // Each sample starts with a keyframe, while the real output has one per keyframe interval.
        let outputRate = min(info.frameRate, Double(settings.frameRate.rawValue))
        let keyframes = max(1, info.duration * outputRate / Double(FFmpeg.keyframeInterval))
        let video = keyframeBytes / Double(sampleCount) * keyframes + otherBytes / sampledSeconds * info.duration
        let audio = Double(info.audioTracks * FFmpeg.audioBitrate) / 8 * info.duration
        return Int64(video + audio)
    }

    /// Never points at an existing file, so queued videos can't overwrite each other's results.
    private static func availableOutputURL(for input: URL) -> URL {
        let folder = input.deletingLastPathComponent()
        let base = input.deletingPathExtension().lastPathComponent + "_compressed"
        var candidate = folder.appendingPathComponent(base + ".mp4")
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(number).mp4")
            number += 1
        }
        return candidate
    }
}
