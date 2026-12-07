import SwiftUI
import PenguinCore

struct PopoverView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    URLInputView()

                    if let version = UpdateController.shared.updateAvailable {
                        updateBanner(version)
                    }

                    if let notice = state.notice {
                        NoticeBanner(text: notice)
                    }

                    if !state.dependencies.status(.ytDlp).isUsable {
                        ToolWarningBanner()
                    }

                    if let pending = state.pendingJob {
                        pendingCard(pending)
                    }

                    if let active = activeDisplayJob {
                        ActiveDownloadCard(job: active.job, parent: active.parent)
                    }

                    ForEach(state.recentFailures) { job in
                        FailureCard(job: job)
                    }

                    queueSection

                    if !state.history.isEmpty {
                        historySection
                    } else if isEmpty {
                        emptyState
                    }
                }
                .padding(14)
            }
            Divider()
            footer
        }
        .frame(width: 404, height: 624)
        .task {
            state.refreshClipboardSuggestion()
            state.refreshHistory()
        }
    }

    private var isEmpty: Bool {
        state.pendingJob == nil && state.activeJob == nil &&
        state.queuedTopLevel.isEmpty && state.recentFailures.isEmpty && state.history.isEmpty
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            PenguinLogo(size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("Penguin")
                    .font(.system(.headline, design: .rounded))
                Text(headerSubtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                state.showHistory()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .buttonStyle(.plain)
            .help("Download history")

            Button {
                state.showSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var headerSubtitle: String {
        if !state.isReady { return "Starting…" }
        if let active = state.activeJob {
            return active.state.title
        }
        if state.jobs.contains(where: { $0.state == .queued }) {
            return "\(state.jobs.filter { $0.state == .queued }.count) queued"
        }
        return "Ready"
    }

    // MARK: - Update

    private func updateBanner(_ version: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PenguinTheme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Penguin \(version) is available")
                    .font(.system(size: 11, weight: .semibold))
                Text("Download the new version, then replace the app in Applications.")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Download") { state.openAvailableUpdate() }
                .buttonStyle(.borderedProminent)
                .tint(PenguinTheme.accent)
                .controlSize(.small)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(PenguinTheme.accent.opacity(0.10))
        )
    }

    // MARK: - Pending cards

    @ViewBuilder
    private func pendingCard(_ job: Job) -> some View {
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

    // MARK: - Active

    private struct ActiveDisplay {
        var job: Job
        var parent: Job?
    }

    private var activeDisplayJob: ActiveDisplay? {
        if let active = state.activeJob {
            let parent = active.parentID.flatMap { id in state.jobs.first { $0.id == id } }
            return ActiveDisplay(job: active, parent: parent)
        }
        if let collection = state.jobs.first(where: { $0.kind == .collection && $0.state == .downloading }) {
            return ActiveDisplay(job: collection, parent: nil)
        }
        return nil
    }

    // MARK: - Queue

    @ViewBuilder
    private var queueSection: some View {
        if !state.queuedTopLevel.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Queue", value: "\(state.queuedTopLevel.count)")
                VStack(spacing: 6) {
                    ForEach(state.queuedTopLevel) { job in
                        QueueRow(job: job)
                    }
                }
            }
        }
    }

    // MARK: - History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionHeader(title: "Recent", value: nil)
                Spacer()
                Button("View All") { state.showHistory() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(PenguinTheme.accent)
            }
            VStack(spacing: 4) {
                ForEach(state.history.prefix(4)) { entry in
                    HistoryRow(entry: entry, compact: true)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            PenguinLogo(size: 46)
                .padding(.top, 16)
            Text("Ready when you are")
                .font(.system(.headline, design: .rounded))
            Text("Paste a link above to see a preview before downloading.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                state.openDestination()
            } label: {
                Label(shortDestination, systemImage: "folder")
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(state.settings.destinationFolder)

            Spacer()

            Button {
                state.showSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Settings")

            Button {
                state.quit()
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Quit Penguin")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var shortDestination: String {
        let path = state.settings.destinationFolder
        return (path as NSString).lastPathComponent
    }
}

// MARK: - URL input

struct URLInputView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                TextField("Paste a link", text: $state.urlText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onSubmit { state.submitURL() }
                    .accessibilityLabel("Media link")

                Button {
                    state.pasteFromClipboard()
                } label: {
                    Image(systemName: "doc.on.clipboard")
                }
                .buttonStyle(.borderless)
                .help("Paste from clipboard")

                Button("Preview") {
                    state.submitURL()
                }
                .buttonStyle(.borderedProminent)
                .tint(PenguinTheme.accent)
                .controlSize(.regular)
                .disabled(state.urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.defaultAction)
            }

            if let suggestion = state.clipboardSuggestion {
                Button {
                    state.useClipboardSuggestion()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.clipboard.fill")
                        Text("Use link from clipboard")
                        Text(suggestionLabel(suggestion))
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 10))
                    .lineLimit(1)
                }
                .buttonStyle(.plain)
                .foregroundStyle(PenguinTheme.accent)
            }

            if let error = state.inlineError {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(PenguinTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func suggestionLabel(_ raw: String) -> String {
        guard let components = URLComponents(string: raw) else { return "" }
        let host = components.host ?? ""
        let path = components.path
        return path.isEmpty || path == "/" ? host : "\(host)\(path)"
    }
}

struct NoticeBanner: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "info.circle")
                .foregroundStyle(PenguinTheme.accent)
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(PenguinTheme.accent.opacity(0.08))
        )
    }
}

struct ToolWarningBanner: View {
    @Environment(AppState.self) private var state

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "wrench.and.screwdriver")
                .foregroundStyle(PenguinTheme.warning)
            VStack(alignment: .leading, spacing: 3) {
                Text("Penguin needs yt-dlp")
                    .font(.system(size: 11, weight: .semibold))
                Text(state.ytDlpStatus.issue ?? "Choose a working executable in Settings.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Fix") { state.showSettings() }
                .buttonStyle(.link)
                .font(.system(size: 10))
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(PenguinTheme.warning.opacity(0.10))
        )
    }
}
