import SwiftUI
import PenguinCore

/// The window a `penguin://` link opens. It repeats the normal preview instead
/// of downloading directly, because any local app can open the scheme; the
/// person still confirms what will be downloaded.
struct IncomingLinkView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
            footer
        }
        .padding(14)
        .frame(width: 420)
        .onChange(of: state.pendingJob?.id) { _, pendingID in
            guard let tracked = state.incomingLinkJobID else { return }
            // Confirm, cancel, or replace the preview: this window has done its
            // job. The download itself continues in the queue.
            if pendingID != tracked {
                URLSchemeWindowController.shared.dismiss()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "link.badge.plus")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PenguinTheme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Link received")
                    .font(.system(size: 12, weight: .semibold))
                Text("Review it before anything downloads.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let error = state.incomingLinkError {
            message(error, systemImage: "exclamationmark.triangle", color: PenguinTheme.danger)
        } else if let pending = state.pendingJob, pending.id == state.incomingLinkJobID {
            PendingCard(job: pending)
        } else if let status = state.incomingLinkStatus {
            message(status, systemImage: "info.circle", color: .secondary)
        } else if state.incomingLinkJobID != nil {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking the link…")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            message("This link didn’t ask for anything.", systemImage: "info.circle", color: .secondary)
        }
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button("Close") {
                URLSchemeWindowController.shared.dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .controlSize(.small)
        }
    }

    private func message(_ text: String, systemImage: String, color: Color) -> some View {
        Label {
            Text(text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }
}
