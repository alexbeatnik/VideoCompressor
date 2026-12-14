import SwiftUI
import UniformTypeIdentifiers
import AVKit

struct ContentView: View {
    @StateObject private var model = VideoCompressorModel()
    @State private var isDragOver = false
    @State private var dropPulse = false

    private let accentGradient = LinearGradient(
        colors: [Color(red: 0.35, green: 0.5, blue: 1.0), Color(red: 0.6, green: 0.35, blue: 1.0)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        VStack(spacing: 0) {
            dropZone
            if model.inputURL != nil {
                settingsPanel
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(24)
        .frame(width: 540)
        .fixedSize(horizontal: true, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: model.inputURL != nil)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isDragOver)
    }

    // MARK: - Drop Zone

    @ViewBuilder
    private var dropZone: some View {
        Group {
            if let url = model.inputURL {
                videoInfo(url: url)
            } else {
                emptyDropZone
            }
        }
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(
                            isDragOver ? AnyShapeStyle(accentGradient) : AnyShapeStyle(Color.white.opacity(0.1)),
                            style: model.inputURL == nil
                                ? StrokeStyle(lineWidth: isDragOver ? 2.5 : 1.5, dash: [10, 6])
                                : StrokeStyle(lineWidth: 1)
                        )
                )
                .shadow(color: isDragOver ? Color.blue.opacity(0.2) : .clear, radius: 20)
        )
        .scaleEffect(isDragOver ? 1.02 : 1.0)
        .onDrop(of: [.fileURL], isTargeted: $isDragOver) { providers in
            handleDrop(providers)
        }
    }

    private var emptyDropZone: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(accentGradient.opacity(0.12))
                    .frame(width: 72, height: 72)

                Image(systemName: "film.stack")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(accentGradient)
                    .symbolEffect(.pulse, options: .repeating, isActive: isDragOver)
            }

            VStack(spacing: 6) {
                Text("Drop your video here")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)

                Text("or pick a file from folder")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            Button {
                pickFile()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12))
                    Text("Choose File")
                        .font(.system(size: 13, weight: .medium))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.15)))
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 40)
        .padding(.horizontal, 24)
    }

    // MARK: - Video Info

    @ViewBuilder
    private func videoInfo(url: URL) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(accentGradient.opacity(0.15))
                    .frame(width: 44, height: 44)

                Image(systemName: "film.fill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(accentGradient)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(url.lastPathComponent)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 10) {
                    HStack(spacing: 4) {
                        Image(systemName: "externaldrive.fill")
                            .font(.system(size: 9))
                        Text(model.originalSizeFormatted)
                    }
                    if model.duration > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "clock.fill")
                                .font(.system(size: 9))
                            Text(formatDuration(model.duration))
                        }
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                pickFile()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(.ultraThinMaterial))
            }
            .buttonStyle(.plain)
            .help("Choose another file")
        }
        .padding(16)
    }

    // MARK: - Settings

    private var settingsPanel: some View {
        VStack(spacing: 20) {
            qualityCards
            if model.originalSize > 0 {
                sizeComparison
            }
            actionArea
        }
        .padding(.top, 20)
    }

    // MARK: - Quality Cards

    private var qualityCards: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quality")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(0.5)

            HStack(spacing: 8) {
                ForEach(CompressionQuality.allCases) { q in
                    qualityCard(q)
                }
            }
        }
    }

    private func qualityCard(_ q: CompressionQuality) -> some View {
        let isSelected = model.quality == q
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                model.quality = q
                model.updateEstimatedSize()
            }
        } label: {
            VStack(spacing: 6) {
                Text(q.label)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(isSelected ? .white : .primary)

                Text(q.rawValue)
                    .font(.system(size: 10))
                    .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? AnyShapeStyle(accentGradient) : AnyShapeStyle(Color.white.opacity(0.05)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(
                                isSelected ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Color.white.opacity(0.08)),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: isSelected ? Color.blue.opacity(0.3) : .clear, radius: 8, y: 2)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Size Comparison

    private var sizeComparison: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Original")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(model.originalSizeFormatted)
                        .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                }

                Spacer()

                VStack(spacing: 2) {
                    Image(systemName: "chevron.right.2")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accentGradient)
                    if !model.compressionRatio.isEmpty {
                        Text(savingsText)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.green)
                    }
                }
                .padding(.top, 8)

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("Compressed")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(model.estimatedSizeFormatted)
                        .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.green)
                }
            }

            savingsBar
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.white.opacity(0.06))
                )
        )
    }

    private var savingsText: String {
        guard model.originalSize > 0, model.estimatedSize > 0 else { return "" }
        let saved = 100 - (Double(model.estimatedSize) / Double(model.originalSize) * 100)
        return String(format: "-%.0f%%", saved)
    }

    private var savingsBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 6)

                RoundedRectangle(cornerRadius: 4)
                    .fill(
                        LinearGradient(
                            colors: [.green, .green.opacity(0.6)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: estimatedRatioWidth(total: geo.size.width), height: 6)
                    .animation(.spring(response: 0.5, dampingFraction: 0.8), value: model.quality)
            }
        }
        .frame(height: 6)
    }

    private func estimatedRatioWidth(total: CGFloat) -> CGFloat {
        guard model.originalSize > 0, model.estimatedSize > 0 else { return total }
        let ratio = CGFloat(model.estimatedSize) / CGFloat(model.originalSize)
        return max(total * ratio, 8)
    }

    // MARK: - Action

    @ViewBuilder
    private var actionArea: some View {
        if model.isCompressing {
            compressingView
        } else {
            compressButton
        }

        statusMessages
    }

    private var compressButton: some View {
        Button {
            model.compress()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 14))
                Text("Compress")
                    .font(.system(size: 15, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(accentGradient)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(color: Color.blue.opacity(0.3), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.return, modifiers: .command)
    }

    private var compressingView: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 10)

                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 6)
                        .fill(accentGradient)
                        .frame(width: geo.size.width * model.progress, height: 10)
                        .animation(.linear(duration: 0.1), value: model.progress)
                }
                .frame(height: 10)
            }
            .frame(height: 10)

            HStack {
                Text("\(Int(model.progress * 100))%")
                    .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)

                Spacer()

                Button {
                    model.cancel()
                } label: {
                    Text("Cancel")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(.ultraThinMaterial))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var statusMessages: some View {
        if let error = model.errorMessage {
            HStack(spacing: 8) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.red.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.red.opacity(0.15)))
            )
        }

        if let success = model.successMessage {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(success)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.green.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.green.opacity(0.15)))
            )
        }
    }

    // MARK: - Helpers

    private func pickFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video, .mpeg4Movie, .quickTimeMovie, .avi]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a video to compress"

        if panel.runModal() == .OK, let url = panel.url {
            model.loadVideo(url: url)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }

            let videoTypes: Set<String> = ["mp4", "mov", "m4v", "avi", "mkv", "webm", "wmv", "flv"]
            guard videoTypes.contains(url.pathExtension.lowercased()) else { return }

            Task { @MainActor in
                model.loadVideo(url: url)
            }
        }
        return true
    }

    private func formatDuration(_ seconds: Double) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
