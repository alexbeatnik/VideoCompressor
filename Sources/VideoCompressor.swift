import AVFoundation
import Combine

enum CompressionQuality: String, CaseIterable, Identifiable {
    case low = "Low"
    case medium = "Medium"
    case high = "High"
    case veryHigh = "Ultra"

    var id: String { rawValue }

    var preset: String {
        switch self {
        case .low: return AVAssetExportPreset640x480
        case .medium: return AVAssetExportPreset960x540
        case .high: return AVAssetExportPreset1280x720
        case .veryHigh: return AVAssetExportPreset1920x1080
        }
    }

    var estimatedBitrateMultiplier: Double {
        switch self {
        case .low: return 0.08
        case .medium: return 0.15
        case .high: return 0.30
        case .veryHigh: return 0.55
        }
    }

    var label: String {
        switch self {
        case .low: return "480p"
        case .medium: return "540p"
        case .high: return "720p"
        case .veryHigh: return "1080p"
        }
    }
}

@MainActor
final class VideoCompressorModel: ObservableObject {
    @Published var inputURL: URL?
    @Published var quality: CompressionQuality = .high
    @Published var isCompressing = false
    @Published var progress: Double = 0
    @Published var errorMessage: String?
    @Published var successMessage: String?
    @Published var originalSize: Int64 = 0
    @Published var estimatedSize: Int64 = 0
    @Published var duration: Double = 0

    private var exportSession: AVAssetExportSession?
    private var progressTimer: Timer?

    var originalSizeFormatted: String {
        ByteCountFormatter.string(fromByteCount: originalSize, countStyle: .file)
    }

    var estimatedSizeFormatted: String {
        ByteCountFormatter.string(fromByteCount: estimatedSize, countStyle: .file)
    }

    var compressionRatio: String {
        guard originalSize > 0, estimatedSize > 0 else { return "" }
        let ratio = Double(estimatedSize) / Double(originalSize) * 100
        return String(format: "≈ %.0f%% of original", ratio)
    }

    func loadVideo(url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }

        inputURL = url
        errorMessage = nil
        successMessage = nil

        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            originalSize = (attrs[.size] as? Int64) ?? 0
        } catch {
            originalSize = 0
        }

        let asset = AVURLAsset(url: url)
        Task {
            do {
                let durationValue = try await asset.load(.duration)
                self.duration = durationValue.seconds
            } catch {
                self.duration = 0
            }
            updateEstimatedSize()
        }
    }

    func updateEstimatedSize() {
        guard originalSize > 0 else {
            estimatedSize = 0
            return
        }
        estimatedSize = Int64(Double(originalSize) * quality.estimatedBitrateMultiplier)
    }

    func compress() {
        guard let inputURL else { return }

        let accessing = inputURL.startAccessingSecurityScopedResource()

        isCompressing = true
        progress = 0
        errorMessage = nil
        successMessage = nil

        let asset = AVURLAsset(url: inputURL)

        guard let session = AVAssetExportSession(asset: asset, presetName: quality.preset) else {
            errorMessage = "Failed to create export session"
            isCompressing = false
            if accessing { inputURL.stopAccessingSecurityScopedResource() }
            return
        }

        let outputName = inputURL.deletingPathExtension().lastPathComponent + "_compressed.mp4"
        let outputURL = inputURL.deletingLastPathComponent().appendingPathComponent(outputName)

        try? FileManager.default.removeItem(at: outputURL)

        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true

        self.exportSession = session

        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.progress = Double(session.progress)
            }
        }

        Task {
            await session.export()
            progressTimer?.invalidate()
            progressTimer = nil
            progress = 1.0

            if accessing { inputURL.stopAccessingSecurityScopedResource() }

            switch session.status {
            case .completed:
                if let attrs = try? FileManager.default.attributesOfItem(atPath: outputURL.path),
                   let size = attrs[.size] as? Int64 {
                    let sizeStr = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
                    successMessage = "Done! Saved: \(outputURL.lastPathComponent) (\(sizeStr))"
                } else {
                    successMessage = "Done! Saved: \(outputURL.lastPathComponent)"
                }
            case .cancelled:
                errorMessage = "Compression cancelled"
            default:
                errorMessage = session.error?.localizedDescription ?? "Compression failed"
            }

            isCompressing = false
            exportSession = nil
        }
    }

    func cancel() {
        exportSession?.cancelExport()
    }
}
