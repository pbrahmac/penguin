import SwiftUI
import PenguinCore

// MARK: - Pending

/// The confirmation step waiting on a job. Shared by the popover and by the
/// window a `penguin://` link opens so both show exactly the same card.
struct PendingCard: View {
    let job: Job

    var body: some View {
        switch job.pendingConfirmation {
        case .preview:
            PreviewCard(job: job).id(job.id)
        case .collection:
            CollectionConfirmCard(job: job).id(job.id)
        case .duplicate:
            DuplicateConfirmCard(job: job).id(job.id)
        case .lowDiskSpace:
            DiskSpaceConfirmCard(job: job).id(job.id)
        case .playlistContainer, .none:
            EmptyView()
        }
    }
}

// MARK: - Destination

/// Shown when a job carries an explicit `destination=` folder from a
/// `penguin://` link. The preview is the consent step for a link-named
/// folder, so the exact path must be visible before confirming.
private struct DestinationRow: View {
    let folder: String

    var body: some View {
        let exists = FileManager.default.fileExists(atPath: folder)
        HStack(spacing: 5) {
            Image(systemName: "folder")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            Text(displayPath)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if !exists {
                Text("(new folder)")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityLabel("Download folder: \(folder)\(exists ? "" : ", will be created")")
    }

    private var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if folder == home { return "~" }
        if folder.hasPrefix(home + "/") { return "~" + String(folder.dropFirst(home.count)) }
        return folder
    }
}

// MARK: - Preview

struct PreviewCard: View {
    @Environment(AppState.self) private var state
    let job: Job

    @State private var probe: ProbeResult?
    @State private var clipEnabled = false
    @State private var clipStart = ""
    @State private var clipEnd = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ThumbnailView(urlString: job.thumbnailURLString ?? probe?.thumbnailURLString, width: 104, height: 70)
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let uploader = job.uploader ?? probe?.uploader, !uploader.isEmpty {
                        Text(uploader)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    metadataLine
                }
                Spacer(minLength: 0)
            }

            if let destination = job.destinationFolder {
                DestinationRow(folder: destination)
            }

            options
            clipEditor

            if let probe, probe.liveState.blocksDownload {
                Label(liveMessage(probe.liveState), systemImage: "dot.radiowaves.left.and.right")
                    .font(.system(size: 10))
                    .foregroundStyle(PenguinTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let error = job.error {
                Text(error.message)
                    .font(.system(size: 10))
                    .foregroundStyle(PenguinTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("Cancel") { state.remove(job) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    state.confirmPreview(clip: confirmedClip)
                } label: {
                    Label(job.mode == .audio ? "Download Audio" : "Download", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(PenguinTheme.accent)
                .controlSize(.regular)
                .disabled(probe?.liveState.blocksDownload == true || (clipEnabled && confirmedClip == nil))
            }
        }
        .penguinCard(padding: 12)
        .task(id: job.id) {
            probe = await state.probeResult(for: job.id)
            if let clip = job.clip {
                clipEnabled = true
                if clipStart.isEmpty { clipStart = ClipTime.format(clip.start) }
                if clipEnd.isEmpty { clipEnd = ClipTime.format(clip.end) }
            } else if clipStart.isEmpty, clipEnd.isEmpty {
                clipStart = "0:00"
                if let duration = probe?.duration ?? job.duration {
                    clipEnd = ClipTime.format(duration, includeMilliseconds: false)
                }
            }
        }
    }

    private var metadataLine: some View {
        HStack(spacing: 6) {
            if let duration = job.duration ?? probe?.duration, let text = ByteFormat.duration(duration) {
                Text(text)
            }
            let estimate = clipEnabled ? clipEstimatedBytes : fullEstimatedBytes
            if let size = ByteFormat.bytes(estimate), estimate ?? 0 > 0 {
                Text("·")
                Text("~\(size)")
            }
            if let extractor = job.extractor ?? probe?.extractor, !extractor.isEmpty {
                Text("·")
                Text(extractor)
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    @ViewBuilder
    private var options: some View {
        VStack(alignment: .leading, spacing: 7) {
            Picker("", selection: Binding(
                get: { job.mode },
                set: { state.updatePending(mode: $0) }
            )) {
                ForEach(MediaMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if job.mode == .audio {
                Picker("Format", selection: Binding(
                    get: { job.audioFormat },
                    set: { state.updatePending(audioFormat: $0) }
                )) {
                    ForEach(AudioFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .font(.system(size: 10))
                Text(job.audioFormat.explanation)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 8) {
                    Picker("Quality", selection: Binding(
                        get: { job.preset },
                        set: { state.updatePending(preset: $0, maxHeight: $0 == .best ? nil : (job.maxHeight ?? 1080)) }
                    )) {
                        ForEach(VideoPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    .font(.system(size: 10))

                    if job.preset == .compatible {
                        Picker("Up to", selection: Binding(
                            get: { job.maxHeight ?? 1080 },
                            set: { state.updatePending(maxHeight: $0) }
                        )) {
                            ForEach(heightChoices, id: \.self) { height in
                                Text("\(height)p").tag(height)
                            }
                        }
                        .font(.system(size: 10))
                        .frame(width: 92)
                    }
                }
                Text(job.preset.explanation)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var clipEditor: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Toggle("Clip", isOn: $clipEnabled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10))

                if clipEnabled {
                    TextField("0:00", text: $clipStart)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10).monospacedDigit())
                        .frame(width: 64)
                        .onSubmit { normalizeClipFields() }
                    Text("to")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    TextField("end", text: $clipEnd)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10).monospacedDigit())
                        .frame(width: 64)
                        .onSubmit { normalizeClipFields() }
                    Spacer(minLength: 0)
                    if let range = confirmedClip {
                        if let bytes = clipEstimatedBytes, let size = ByteFormat.bytes(bytes) {
                            Text("~\(size) · \(range.displayLength)")
                                .font(.system(size: 9).monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else {
                            Text(range.displayLength)
                                .font(.system(size: 9).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Spacer(minLength: 0)
                }
            }

            if clipEnabled {
                if case .failure(let error) = clipResult {
                    Text(error.message)
                        .font(.system(size: 9))
                        .foregroundStyle(PenguinTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let duration = probe?.duration ?? job.duration, let range = confirmedClip {
                    Text("Cut \(range.displayRange) from a \(ClipTime.format(duration, includeMilliseconds: false)) \(job.mode == .audio ? "audio item" : "video"). The cut edges are re-encoded for frame accuracy.")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Time formats: 90, 1:30, or 0:01:30.")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: clipEnabled) { _, enabled in
            if enabled, clipEnd.isEmpty, let duration = probe?.duration ?? job.duration {
                clipEnd = ClipTime.format(duration, includeMilliseconds: false)
            }
        }
    }

    private var clipResult: Result<ClipRange?, ClipValidationError> {
        guard clipEnabled else { return .success(nil) }
        return ClipRange.resolve(
            startText: clipStart,
            endText: clipEnd,
            duration: probe?.duration ?? job.duration
        ).map { Optional($0) }
    }

    private var confirmedClip: ClipRange? {
        if case .success(let range) = clipResult { return range }
        return nil
    }

    /// Proportional preview estimate. The actual clipped size is always
    /// approximate because the cut edges are re-encoded.
    private var clipEstimatedBytes: Int64? {
        guard let range = confirmedClip,
              let duration = probe?.duration ?? job.duration,
              let full = fullEstimatedBytes, full > 0,
              let fraction = range.fraction(of: duration) else { return nil }
        return Int64((Double(full) * fraction).rounded())
    }

    /// The unscaled size of the whole item. A restored clip job already stores
    /// a scaled estimate on the job, so ask the probe instead of scaling twice.
    private var fullEstimatedBytes: Int64? {
        if let probe {
            return probe.estimatedBytes(
                mode: job.mode,
                preset: job.preset,
                maxHeight: job.maxHeight,
                audioFormat: job.audioFormat
            )
        }
        return job.clip == nil ? job.estimatedBytes : nil
    }

    private func normalizeClipFields() {
        if let start = ClipTime.parse(clipStart) { clipStart = ClipTime.format(start) }
        if let end = ClipTime.parse(clipEnd) { clipEnd = ClipTime.format(end) }
    }

    private var heightChoices: [Int] {
        let available = probe?.availableHeights ?? []
        let standard = [2160, 1440, 1080, 720, 480, 360]
        let merged = Set(standard + available + [job.maxHeight ?? 1080])
        return merged.sorted(by: >).filter { $0 >= 144 }
    }

    private func liveMessage(_ live: LiveState) -> String {
        switch live {
        case .live: return "This is a live stream. Penguin downloads finished videos, not live broadcasts."
        case .upcoming: return "This video hasn’t premiered yet. Try again after it starts."
        case .postLive: return "This live stream is still being processed. Try again in a few minutes."
        default: return "This video cannot be downloaded right now."
        }
    }
}

// MARK: - Collection

struct CollectionConfirmCard: View {
    @Environment(AppState.self) private var state
    let job: Job

    @State private var limit = 10
    @State private var entries: [ProbeEntry] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ThumbnailView(urlString: job.thumbnailURLString, width: 84, height: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(2)
                    Text(collectionSummary)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if !tasks.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(tasks.prefix(3))) { entry in
                        HStack(spacing: 5) {
                            Image(systemName: "play.rectangle")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                            Text(entry.title ?? entry.id)
                                .font(.system(size: 10))
                                .lineLimit(1)
                        }
                    }
                    if tasks.count > 3 {
                        Text("and \(tasks.count - 3) more")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
            }

            if let destination = job.destinationFolder {
                DestinationRow(folder: destination)
            }

            HStack(spacing: 8) {
                Text("Download")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Picker("", selection: $limit) {
                    ForEach(CollectionLimit.allCases) { option in
                        Text(option.title).tag(option.count)
                    }
                }
                .labelsHidden()
                .font(.system(size: 10))
                .frame(width: 108)
                Spacer()
            }

            HStack {
                Button("Cancel") { state.remove(job) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    state.confirmPending(collectionLimit: limit)
                } label: {
                    Label("Download \(limit) Items", systemImage: "square.stack.3d.down.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(PenguinTheme.accent)
                .controlSize(.regular)
            }
        }
        .penguinCard(padding: 12)
        .task(id: job.id) {
            entries = await state.probeResult(for: job.id)?.entries ?? []
            if let plan = job.collection, plan.requestedLimit > 0 {
                limit = plan.requestedLimit
            } else if let available = job.collection?.detectedEntryCount {
                limit = min(available, 10)
            }
        }
    }

    private var tasks: [ProbeEntry] { entries }

    private var collectionSummary: String {
        guard let plan = job.collection else { return "This link is a collection." }
        let detected = plan.detectedEntryCount.map { "\($0) items detected. " } ?? ""
        if plan.truncated {
            return "\(detected)Penguin downloads one item at a time and asks before starting a large playlist."
        }
        return "\(detected)Each item is downloaded separately so one failure doesn’t stop the rest."
    }
}

// MARK: - Duplicate

struct DuplicateConfirmCard: View {
    @Environment(AppState.self) private var state
    let job: Job

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Already downloaded", systemImage: "checkmark.circle")
                .font(.system(size: 11, weight: .semibold))
            Text(duplicateMessage)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel") { state.remove(job) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Download Again") { state.confirmPending() }
                    .buttonStyle(.borderedProminent)
                    .tint(PenguinTheme.accent)
                    .controlSize(.regular)
                    .font(.system(size: 11, weight: .semibold))
            }
        }
        .penguinCard(padding: 12)
    }

    private var duplicateMessage: String {
        if let clip = job.clip {
            return "“\(job.displayTitle)” \(clip.displayRange) is already in your recent downloads."
        }
        return "“\(job.displayTitle)” is already in your recent downloads."
    }
}

// MARK: - Disk space

struct DiskSpaceConfirmCard: View {
    @Environment(AppState.self) private var state
    let job: Job

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Not enough free space", systemImage: "externaldrive.badge.exclamationmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(PenguinTheme.warning)
            Text(state.diskCheck(for: job.id)?.message ?? "Free disk space is low. The download may not fit.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel") { state.remove(job) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Folder") { state.openDestination() }
                    .buttonStyle(.link)
                    .font(.system(size: 10))
                Button("Download Anyway") { state.confirmPending() }
                    .buttonStyle(.borderedProminent)
                    .tint(PenguinTheme.warning)
                    .controlSize(.regular)
                    .font(.system(size: 11, weight: .semibold))
            }
        }
        .penguinCard(padding: 12)
    }
}

// MARK: - Active

struct ActiveDownloadCard: View {
    @Environment(AppState.self) private var state
    let job: Job
    var parent: Job?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                ThumbnailView(urlString: job.thumbnailURLString, width: 78, height: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(2)
                    Text(statusLine)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let parent, parent.kind == .collection {
                        Text(parent.displayTitle)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Button {
                    state.cancel(job)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Cancel this download")
                .disabled(job.state == .cancelling)
            }

            ProgressTrack(fraction: job.progress?.fraction)

            HStack(spacing: 8) {
                if let detail = job.progress?.detail, !detail.isEmpty {
                    Text(detail)
                        .lineLimit(1)
                }
                Spacer()
                if let speed = ByteFormat.speed(job.progress?.speedBytesPerSecond) {
                    Text(speed).monospacedDigit()
                }
                if let seconds = job.progress?.etaSeconds, seconds > 0 {
                    Text("· \(shortEta(seconds)) left")
                }
            }
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
        }
        .penguinCard(padding: 12)
    }

    private var statusLine: String {
        let prefix = job.clip.map { "Clip \($0.displayRange) · " } ?? ""
        switch job.state {
        case .probing: return "Checking the link…"
        case .processing: return prefix + (job.progress?.detail ?? "Finishing up…")
        case .cancelling: return "Cancelling…"
        case .downloading:
            if job.progress?.stage == .cutting {
                if let fraction = job.progress?.fraction {
                    return prefix + "Cutting \(Int((fraction * 100).rounded()))%"
                }
                return prefix + "Cutting…"
            }
            if let progress = job.progress {
                let downloaded = ByteFormat.bytes(progress.downloadedBytes) ?? "…"
                if let total = ByteFormat.bytes(progress.totalBytes) {
                    return prefix + "\(downloaded) of \(total)"
                }
                return prefix + downloaded
            }
            return prefix + (job.clip != nil ? "Cutting…" : "Starting…")
        default: return job.state.title
        }
    }

    private func shortEta(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        return "\(seconds / 3600)h \((seconds % 3600) / 60)m"
    }
}

// MARK: - Failure

struct FailureCard: View {
    @Environment(AppState.self) private var state
    let job: Job

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(PenguinTheme.danger)
                Text(job.displayTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(2)
                Spacer(minLength: 0)
                Button {
                    state.remove(job)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove from the list")
            }
            Text(job.error?.message ?? "The download didn’t finish.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if job.error?.kind == .extractorBroken {
                    Button("Check for Update") { state.checkForUpdates() }
                        .buttonStyle(.link)
                        .font(.system(size: 10))
                }
                if let action = job.error?.action, action == .useCookies {
                    Button(action.title) { state.showSettings() }
                        .buttonStyle(.link)
                        .font(.system(size: 10))
                }
                Spacer()
                if job.error?.isRetryable != false {
                    Button("Retry") { state.retry(job) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .font(.system(size: 10, weight: .medium))
                }
            }
        }
        .penguinCard(padding: 10)
    }
}

// MARK: - Queue row

struct QueueRow: View {
    @Environment(AppState.self) private var state
    let job: Job

    var body: some View {
        HStack(spacing: 9) {
            IconBadge(symbol: job.mode == .audio ? "music.note" : "film", tint: PenguinTheme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(job.displayTitle)
                    .font(.system(size: 11))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                state.remove(job)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove from the queue")
        }
        .padding(.vertical, 3)
    }

    private var subtitle: String {
        if let plan = job.collection {
            return "Collection · \(plan.totalChildren) items"
        }
        var parts = [job.state == .queued ? "Waiting" : job.state.title]
        if let clip = job.clip { parts.append("clip \(clip.displayRange)") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - History row

struct HistoryRow: View {
    @Environment(AppState.self) private var state
    let entry: HistoryEntry
    var compact = false

    var body: some View {
        HStack(spacing: 9) {
            IconBadge(
                symbol: entry.outcome == .completed || entry.outcome == .completedWithFailures
                    ? (entry.mode == .audio ? "music.note" : "film")
                    : "exclamationmark",
                tint: tint
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title)
                    .font(.system(size: compact ? 10 : 11))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if !compact {
                Button {
                    state.revealHistory(entry)
                } label: {
                    Image(systemName: entry.fileExists ? "folder" : "questionmark.folder")
                        .font(.system(size: 10))
                        .foregroundStyle(entry.fileExists ? .secondary : PenguinTheme.warning)
                }
                .buttonStyle(.plain)
                .help(entry.fileExists ? "Show in Finder" : "The file is no longer at this location")
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { state.revealHistory(entry) }
    }

    private var subtitle: String {
        var parts: [String] = [entry.host]
        if let clip = entry.clip { parts.append("clip \(clip.displayRange)") }
        if let size = ByteFormat.bytes(entry.fileBytes) { parts.append(size) }
        parts.append(relativeDate)
        if !entry.fileExists { parts.append("file missing") }
        return parts.joined(separator: " · ")
    }

    private var relativeDate: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: entry.completedAt, relativeTo: Date())
    }

    private var tint: Color {
        switch entry.outcome {
        case .completed: return PenguinTheme.success
        case .completedWithFailures: return PenguinTheme.warning
        case .failed: return PenguinTheme.danger
        case .cancelled, .interrupted: return .secondary
        }
    }
}
