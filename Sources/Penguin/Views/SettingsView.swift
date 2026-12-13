import SwiftUI
import PenguinCore

struct SettingsView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    downloadsSection
                    formatSection
                    cookiesSection
                    networkSection
                    toolsSection
                    generalSection
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 620, minHeight: 520)
        .onAppear {
            state.loadYabSpaces()
            state.refreshPartialDownloads()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            PenguinLogo(size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("Penguin Settings")
                    .font(.system(.headline, design: .rounded))
                Text("Changes save automatically")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Downloads

    private var downloadsSection: some View {
        SettingsSection(title: "Downloads", subtitle: "Where finished files appear.") {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(PenguinTheme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text((state.settings.destinationFolder as NSString).lastPathComponent)
                            .font(.system(size: 11, weight: .medium))
                        Text(state.settings.destinationFolder)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("Change…") { state.chooseDestinationFolder() }
                        .controlSize(.small)
                    Button {
                        state.openDestination()
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .buttonStyle(.borderless)
                    .help("Open the destination folder")
                }

                Divider()

                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.dotted")
                        .foregroundStyle(PenguinTheme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Partial downloads")
                            .font(.system(size: 11, weight: .medium))
                        Text(partialDownloadsDescription)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(state.isFlushingPartials ? "Clearing…" : "Clear…") {
                        state.flushPartialDownloads()
                    }
                    .controlSize(.small)
                    .disabled(state.partialDownloads.isEmpty || state.isFlushingPartials)
                    .help("Remove stored partial downloads. Finished files are not affected.")
                }
            }
        }
    }

    private var partialDownloadsDescription: String {
        guard !state.partialDownloads.isEmpty else {
            return "None stored. Unfinished downloads are kept for 7 days so they can resume."
        }
        let bytes = ByteCountFormatter.string(fromByteCount: state.partialDownloads.bytes, countStyle: .file)
        let count = state.partialDownloads.count
        return "\(count) unfinished download\(count == 1 ? "" : "s") using \(bytes). Kept for 7 days."
    }

    // MARK: - Format

    private var formatSection: some View {
        SettingsSection(title: "Default Format", subtitle: "You can change this for each link before downloading.") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Mode", selection: binding(\.mediaMode)) {
                    ForEach(MediaMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if state.settings.mediaMode == .video {
                    HStack(spacing: 12) {
                        Picker("Quality", selection: binding(\.videoPreset)) {
                            ForEach(VideoPreset.allCases) { preset in
                                Text(preset.title).tag(preset)
                            }
                        }
                        .frame(maxWidth: 260)

                        Picker("Up to", selection: Binding(
                            get: { state.settings.maxHeight ?? 1080 },
                            set: { value in state.mutateSettings { $0.maxHeight = value } }
                        )) {
                            ForEach([2160, 1440, 1080, 720, 480, 360], id: \.self) { height in
                                Text("\(height)p").tag(height)
                            }
                        }
                        .frame(width: 130)
                        .disabled(state.settings.videoPreset == .best)
                    }
                    Text(state.settings.videoPreset.explanation)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Picker("Audio format", selection: binding(\.audioFormat)) {
                        ForEach(AudioFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .frame(maxWidth: 260)
                    Text(state.settings.audioFormat.explanation)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Cookies

    private var cookiesSection: some View {
        SettingsSection(
            title: "Cookies",
            subtitle: "Only for content you are allowed to access. Penguin never bypasses DRM or paywalls."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Source", selection: binding(\.cookieMode)) {
                    ForEach(CookieMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(state.settings.cookieMode.explanation)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Group {
                    switch state.settings.cookieMode {
                    case .manualFile:
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text")
                                .foregroundStyle(PenguinTheme.accent)
                            Text(state.settings.manualCookieFile.map { ($0 as NSString).lastPathComponent } ?? "No file chosen")
                                .font(.system(size: 10))
                                .foregroundStyle(state.settings.manualCookieFile == nil ? .secondary : .primary)
                                .lineLimit(1)
                            Spacer()
                            Button("Choose…") { state.chooseCookieFile() }
                                .controlSize(.small)
                        }
                    case .browser:
                        HStack(spacing: 10) {
                            Picker("Browser", selection: Binding(
                                get: { state.settings.browserCookies.browser },
                                set: { browser in state.mutateSettings { $0.browserCookies.browser = browser } }
                            )) {
                                ForEach(SupportedBrowser.allCases) { browser in
                                    Text(browser.title).tag(browser)
                                }
                            }
                            .frame(maxWidth: 220)
                            TextField("Profile (optional)", text: Binding(
                                get: { state.settings.browserCookies.profile ?? "" },
                                set: { value in
                                    state.mutateSettings {
                                        $0.browserCookies.profile = value.isEmpty ? nil : value
                                    }
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 10))
                        }
                        Text(state.settings.browserCookies.browser == .safari
                             ? "Safari cookies require Full Disk Access for Penguin (System Settings › Privacy & Security). macOS may also ask for your login password."
                             : "macOS may ask for your login password when yt-dlp reads browser cookies.")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    case .yab:
                        HStack(spacing: 10) {
                            Picker("Space", selection: Binding(
                                get: { state.settings.yabSpaceID ?? "" },
                                set: { value in
                                    state.mutateSettings { $0.yabSpaceID = value.isEmpty ? nil : value }
                                }
                            )) {
                                Text("Most recent").tag("")
                                ForEach(state.yabSpaces) { space in
                                    Text(space.name).tag(space.id)
                                }
                            }
                            .frame(maxWidth: 260)
                            Button("Refresh") { state.loadYabSpaces() }
                                .controlSize(.small)
                            Button("Check Access") { state.checkYabAccess() }
                                .controlSize(.small)
                        }
                        Text("Yab must be installed and running in Chromium mode for its cookies to be available. WebKit-tab sign-ins are not visible. macOS asks once for permission to read Yab’s key; choose “Always Allow”.")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let status = state.yabAccessStatus {
                            Text(status)
                                .font(.system(size: 9))
                                .foregroundStyle(state.yabAccessFailed ? PenguinTheme.danger : PenguinTheme.success)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    case .none:
                        EmptyView()
                    }
                }
            }
        }
    }

    // MARK: - Network

    private var networkSection: some View {
        SettingsSection(title: "Network", subtitle: "Proxy and speed limits.") {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Picker("Proxy", selection: binding(\.proxyMode)) {
                        ForEach(ProxyMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .frame(maxWidth: 260)

                    if state.settings.proxyMode == .manual {
                        TextField("host:port or http://host:port", text: Binding(
                            get: { state.settings.manualProxy ?? "" },
                            set: { value in
                                state.mutateSettings { $0.manualProxy = value.isEmpty ? nil : value }
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10))
                    }
                }
                if state.settings.proxyMode == .automatic {
                    Text("Penguin reads a simple HTTP, HTTPS, or SOCKS proxy from macOS. Automatic (PAC) proxy configuration is not supported.")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 10) {
                    TextField("Speed limit, e.g. 2M (leave empty for unlimited)", text: Binding(
                        get: { state.settings.rateLimit ?? "" },
                        set: { value in
                            state.mutateSettings { $0.rateLimit = value.isEmpty ? nil : value }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10))
                }
            }
        }
    }

    // MARK: - Tools

    private var toolsSection: some View {
        SettingsSection(title: "Tools", subtitle: "Bundled with Penguin. Choose your own builds if you prefer.") {
            VStack(spacing: 0) {
                ForEach(ToolKind.allCases) { kind in
                    toolRow(kind)
                    if kind != ToolKind.allCases.last {
                        Divider().padding(.leading, 30)
                    }
                }
                HStack(spacing: 8) {
                    Text("Re-scan after installing, moving, or removing a tool.")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Check Again") { state.recheckTools() }
                        .controlSize(.small)
                }
                .padding(.top, 8)
            }
        }
    }

    private func toolRow(_ kind: ToolKind) -> some View {
        let status = state.dependencies.status(kind)
        return HStack(spacing: 9) {
            StatusDot(color: status.isUsable ? PenguinTheme.success : PenguinTheme.danger)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(kind.title)
                        .font(.system(size: 11, weight: .medium))
                    Text(status.source.title)
                        .font(.system(size: 8, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                        .foregroundStyle(.secondary)
                }
                Text(status.url?.path ?? status.issue ?? "Not found")
                    .font(.system(size: 9))
                    .foregroundStyle(status.isUsable ? .secondary : PenguinTheme.danger)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if let version = status.version {
                Text(version)
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Button("Choose…") { state.chooseTool(kind) }
                .controlSize(.small)
            if status.source == .override {
                Button("Reset") { state.resetTool(kind) }
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 5)
    }

    // MARK: - General

    private var generalSection: some View {
        SettingsSection(title: "General", subtitle: "Penguin lives in the menu bar.") {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Suggest links from the clipboard", isOn: binding(\.clipboardSuggestion))
                Toggle("Let penguin:// links download without review", isOn: binding(\.allowURLSchemeAutoDownload))
                Text("Only when a link carries auto=1. Any app on this Mac can open the scheme, so a script using it could start downloads without asking. Collections, duplicates, and low-disk warnings still pause for confirmation.")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Notify when a download finishes", isOn: Binding(
                    get: { state.settings.notificationsEnabled },
                    set: { state.setNotificationPreference($0) }
                ))
                Toggle("Notify when a Penguin update is available", isOn: binding(\.notifyForUpdates))
                if state.notificationsDenied {
                    Text("Notifications are turned off for Penguin in System Settings. Downloads still work.")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                Toggle("Open Penguin at login", isOn: Binding(
                    get: { state.settings.launchAtLogin },
                    set: { state.setLaunchAtLogin($0) }
                ))
                if let error = state.launchAtLoginError {
                    Text(error)
                        .font(.system(size: 9))
                        .foregroundStyle(PenguinTheme.danger)
                }
                Toggle("Check for Penguin updates automatically", isOn: binding(\.automaticUpdateChecks))
                if UpdateController.shared.isConfigured {
                    Toggle("Install updates automatically", isOn: binding(\.automaticallyInstallUpdates))
                    Text("Downloads an update in the background and installs it when Penguin quits. A running download is never interrupted.")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Button(UpdateController.shared.isChecking ? "Checking…" : "Check Now") {
                        state.checkForUpdates()
                    }
                    .controlSize(.small)
                    .disabled(UpdateController.shared.isChecking)

                    if UpdateController.shared.isChecking {
                        ProgressView()
                            .controlSize(.small)
                    } else if !UpdateController.shared.isConfigured,
                              let repository = UpdateController.shared.githubRepository {
                        Text("Uses github.com/\(repository)/releases.")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }
                if !UpdateController.shared.isChecking,
                   let message = UpdateController.shared.statusMessage {
                    Text(message)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                if let version = UpdateController.shared.updateAvailable,
                   UpdateController.shared.downloadURL != nil || UpdateController.shared.releasePageURL != nil {
                    Button("Download Penguin \(version)") {
                        state.openAvailableUpdate()
                    }
                    .controlSize(.small)
                }

                Divider().padding(.vertical, 2)

                HStack(spacing: 8) {
                    Button("Export Diagnostics…") { state.exportDiagnostics() }
                        .controlSize(.small)
                    Button("Show Logs") { state.revealLogs() }
                        .controlSize(.small)
                    Spacer()
                    Button("About Penguin") { state.showAbout() }
                        .controlSize(.small)
                    Button("Third-Party Notices") { state.showThirdPartyNotices() }
                        .controlSize(.small)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.system(size: 11))
        }
    }

    // MARK: - Binding helper

    private func binding<Value>(_ keyPath: WritableKeyPath<PenguinCore.Settings, Value>) -> Binding<Value> {
        Binding(
            get: { state.settings[keyPath: keyPath] },
            set: { newValue in
                state.mutateSettings { $0[keyPath: keyPath] = newValue }
            }
        )
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )
        }
    }
}
