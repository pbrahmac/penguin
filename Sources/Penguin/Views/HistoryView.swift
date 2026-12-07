import SwiftUI
import PenguinCore

struct HistoryView: View {
    @Environment(AppState.self) private var state
    @State private var search = ""
    @State private var showClearConfirmation = false

    private var filtered: [HistoryEntry] {
        guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return state.history }
        let query = search.lowercased()
        return state.history.filter {
            $0.title.lowercased().contains(query) ||
            $0.host.lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if state.history.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(groups, id: \.title) { group in
                            VStack(alignment: .leading, spacing: 5) {
                                SectionHeader(title: group.title, value: nil)
                                VStack(spacing: 2) {
                                    ForEach(group.entries) { entry in
                                        HistoryRow(entry: entry)
                                            .padding(.vertical, 3)
                                        if entry.id != group.entries.last?.id {
                                            Divider().padding(.leading, 34)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(18)
                }
                Divider()
                footer
            }
        }
        .frame(minWidth: 480, minHeight: 420)
        .task { state.refreshHistory() }
        .onChange(of: state.history.count) { _, _ in
            // Keep the window honest if entries are cleared elsewhere.
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Recent Downloads")
                    .font(.system(.headline, design: .rounded))
                Text(state.history.isEmpty ? "Nothing downloaded yet" : "\(state.history.count) item\(state.history.count == 1 ? "" : "s")")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextField("Filter", text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .frame(width: 150)
                .padding(5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var footer: some View {
        HStack {
            Text("History is only a record. Files may have been moved or deleted.")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Clear History…") { showClearConfirmation = true }
                .controlSize(.small)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .confirmationDialog(
            "Clear all download history?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive) { state.clearHistory() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Downloaded files are not deleted. This only clears the list.")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            IconBadge(symbol: "clock.arrow.circlepath", tint: PenguinTheme.accent)
                .scaleEffect(1.6)
            Text("No downloads yet")
                .font(.system(.headline, design: .rounded))
            Text("Finished downloads appear here with a link back to the file.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private struct Group {
        var title: String
        var entries: [HistoryEntry]
    }

    private var groups: [Group] {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none

        var buckets: [(Date, [HistoryEntry])] = []
        for entry in filtered {
            let day = calendar.startOfDay(for: entry.completedAt)
            if let index = buckets.firstIndex(where: { $0.0 == day }) {
                buckets[index].1.append(entry)
            } else {
                buckets.append((day, [entry]))
            }
        }
        return buckets
            .sorted { $0.0 > $1.0 }
            .map { day, entries in
                let title: String
                if calendar.isDateInToday(day) { title = "Today" }
                else if calendar.isDateInYesterday(day) { title = "Yesterday" }
                else { title = formatter.string(from: day) }
                return Group(title: title, entries: entries.sorted { $0.completedAt > $1.completedAt })
            }
    }
}
