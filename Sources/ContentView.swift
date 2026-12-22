import SwiftUI
import UniformTypeIdentifiers
import AVKit

struct ContentView: View {
    @StateObject private var model = VideoCompressorModel()
    @State private var isDragOver = false

    private let rowHeight: CGFloat = 54

    private let accentGradient = LinearGradient(
        colors: [Color(red: 0.35, green: 0.5, blue: 1.0), Color(red: 0.6, green: 0.35, blue: 1.0)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        VStack(spacing: 0) {
            dropZone
            if !model.items.isEmpty {
                settingsPanel
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(24)
        .frame(width: 540)
        .fixedSize(horizontal: true, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: !model.items.isEmpty)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isDragOver)
    }

    // MARK: - Drop Zone

    @ViewBuilder
    private var dropZone: some View {
        Group {
            if model.items.isEmpty {
                emptyDropZone
            } else {
                queueList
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
                            style: model.items.isEmpty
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
                Text("Drop your videos here")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)

                Text("or pick files from folder")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            Button {
                pickFiles()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12))
                    Text("Choose Files")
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

    // MARK: - Queue

    private var queueList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Queue (\(model.items.count))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.5)

                Spacer()

                if model.hasFinishedItems {
                    Button("Clear finished") { model.clearFinished() }
                }
                Button {
                    pickFiles()
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .help("Add more videos")
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.items) { item in
                        queueRow(item)
                    }
                }
            }
            .frame(height: min(CGFloat(model.items.count), 4.5) * rowHeight)
        }
    }

    private func queueRow(_ item: QueueItem) -> some View {
        HStack(spacing: 12) {
            statusIcon(item.status)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.url.lastPathComponent)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.url.path)

                if item.status == .compressing {
                    progressBar(item.progress)
                } else {
                    Text(detailText(item))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(detailText(item))
                }
            }

            Spacer(minLength: 0)

            if item.status == .compressing {
                Text("\(Int(item.progress * 100))%")
                    .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
            }
            rowControls(item)
        }
        .padding(.horizontal, 16)
        .frame(height: rowHeight)
    }

    private func progressBar(_ progress: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.06))
                Capsule()
                    .fill(accentGradient)
                    .frame(width: geo.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 6)
    }

    @ViewBuilder
    private func statusIcon(_ status: QueueItem.Status) -> some View {
        switch status {
        case .waiting:
            Image(systemName: "film.fill").foregroundStyle(accentGradient)
        case .compressing:
            Image(systemName: "bolt.fill").foregroundStyle(accentGradient)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func rowControls(_ item: QueueItem) -> some View {
        switch item.status {
        case .waiting:
            Picker("Quality", selection: Binding(
                get: { item.quality },
                set: { model.setQuality($0, for: item.id) }
            )) {
                ForEach(CompressionQuality.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
        case .compressing:
            Text(item.quality.label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .done(let output, _):
            rowButton("magnifyingglass", help: "Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([output])
            }
        case .failed, .cancelled:
            rowButton("arrow.clockwise", help: "Return to queue") { model.retry(item.id) }
        }

        rowButton("xmark", help: item.status == .compressing ? "Cancel" : "Remove from list") {
            model.cancelOrRemove(item.id)
        }
    }

    private func rowButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .background(Circle().fill(.ultraThinMaterial))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func detailText(_ item: QueueItem) -> String {
        switch item.status {
        case .waiting, .compressing:
            let size = formatSize(item.originalSize)
            return item.duration > 0 ? "\(size) · \(formatDuration(item.duration))" : size
        case .done(let output, let size):
            return "\(formatSize(item.originalSize)) → \(formatSize(size)) · \(output.lastPathComponent)"
        case .failed(let message):
            return message
        case .cancelled:
            return "Cancelled"
        }
    }

    // MARK: - Settings

    private var settingsPanel: some View {
        VStack(spacing: 20) {
            qualityCards
            if waitingSize > 0 {
                sizeComparison
            } else if model.isEstimating {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Estimating size…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            actionArea
        }
        .padding(.top, 20)
    }

    // MARK: - Quality Cards

    private var qualityCards: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quality for all waiting")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(0.5)

            HStack(spacing: 8) {
                ForEach(CompressionQuality.allCases) { q in
                    qualityCard(q)
                }
            }

            Picker("Frame rate, up to", selection: Binding(
                get: { model.frameRate },
                set: { model.setFrameRate($0) }
            )) {
                ForEach(FrameRateLimit.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .font(.system(size: 12))
            .disabled(model.isRunning)
            .help("15 fps is best for screen recordings, 30 or 60 for camera video")
        }
    }

    private func qualityCard(_ q: CompressionQuality) -> some View {
        let isSelected = model.quality == q
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                model.setQualityForAll(q)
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
                    Text(formatSize(waitingSize))
                        .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                }

                Spacer()

                VStack(spacing: 2) {
                    Image(systemName: "chevron.right.2")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accentGradient)
                    if !savingsText.isEmpty {
                        Text(savingsText)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(estimateColor)
                    }
                }
                .padding(.top, 8)

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("Compressed (estimate)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("≈ " + formatSize(waitingEstimate))
                        .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(estimateColor)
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

    /// Waiting videos whose output size is known, so both totals cover the same files.
    private var estimatedItems: [QueueItem] {
        model.waitingItems.filter { model.estimatedSize(of: $0) != nil }
    }

    private var waitingSize: Int64 {
        estimatedItems.reduce(0) { $0 + $1.originalSize }
    }

    private var waitingEstimate: Int64 {
        estimatedItems.reduce(0) { $0 + (model.estimatedSize(of: $1) ?? 0) }
    }

    /// Re-encoding an already well compressed video can make it larger.
    private var estimateColor: Color {
        waitingEstimate > waitingSize ? .orange : .green
    }

    private var savingsText: String {
        guard waitingSize > 0, waitingEstimate > 0 else { return "" }
        let change = Int((Double(waitingEstimate) / Double(waitingSize) * 100 - 100).rounded())
        return change > 0 ? "+\(change)%" : "\(change)%"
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
                            colors: [estimateColor, estimateColor.opacity(0.6)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: estimatedRatioWidth(total: geo.size.width), height: 6)
                    .animation(.spring(response: 0.5, dampingFraction: 0.8), value: waitingEstimate)
            }
        }
        .frame(height: 6)
    }

    private func estimatedRatioWidth(total: CGFloat) -> CGFloat {
        guard waitingSize > 0, waitingEstimate > 0 else { return total }
        let ratio = CGFloat(waitingEstimate) / CGFloat(waitingSize)
        return min(max(total * ratio, 8), total)
    }

    // MARK: - Action

    @ViewBuilder
    private var actionArea: some View {
        if model.isRunning {
            stopButton
        } else if !model.waitingItems.isEmpty {
            compressButton
        }
    }

    private var compressButton: some View {
        Button {
            model.start()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 14))
                Text(model.waitingItems.count > 1 ? "Compress \(model.waitingItems.count) videos" : "Compress")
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

    private var stopButton: some View {
        Button {
            model.stop()
        } label: {
            Text("Stop queue")
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(.ultraThinMaterial))
        }
        .buttonStyle(.plain)
        .help("Cancel the current video and keep the rest waiting")
    }

    // MARK: - Helpers

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video, .mpeg4Movie, .quickTimeMovie, .avi]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choose videos to compress"

        if panel.runModal() == .OK {
            model.add(urls: panel.urls)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let videoTypes: Set<String> = ["mp4", "mov", "m4v", "avi", "mkv", "webm", "wmv", "flv"]
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil),
                      videoTypes.contains(url.pathExtension.lowercased()) else { return }

                Task { @MainActor in
                    model.add(urls: [url])
                }
            }
        }
        return !providers.isEmpty
    }

    private func formatSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func formatDuration(_ seconds: Double) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
