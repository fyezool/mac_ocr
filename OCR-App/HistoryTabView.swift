import SwiftUI

// MARK: - History Tab

struct HistoryTabView: View {
    @Environment(OCRViewModel.self) private var app: OCRViewModel
    @State private var expandedID: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("History", systemImage: "clock.arrow.circlepath")
                        .font(.title2.bold())
                    Spacer()
                    if !app.history.isEmpty {
                        Button("Clear History", role: .destructive) {
                            app.clearHistory()
                            expandedID = nil
                        }
                        .buttonStyle(.borderless)
                    }
                }

                if app.history.isEmpty {
                    emptyState
                } else {
                    Text(
                        "Past OCR sessions are saved on this Mac (last 30). Expand a session to view or copy its text."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    historyList
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    // MARK: - Empty

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.badge.questionmark")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            Text("No OCR sessions yet")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Run OCR on some images and your history will appear here")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }

    // MARK: - List

    private var historyList: some View {
        LazyVStack(spacing: 8) {
            ForEach(app.history.reversed()) { entry in
                HistoryRow(
                    entry: entry,
                    isExpanded: expandedID == entry.id,
                    onToggle: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            expandedID = expandedID == entry.id ? nil : entry.id
                        }
                    }
                )
            }
        }
    }
}

// MARK: - History Row

private struct HistoryRow: View {
    let entry: HistoryEntry
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onToggle) {
                HStack(spacing: 12) {
                    Image(systemName: "doc.text.viewfinder")
                        .font(.title3)
                        .foregroundStyle(.tint)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(entry.fileCount) image(s)")
                            .font(.subheadline.bold())

                        HStack(spacing: 8) {
                            Label(
                                entry.date.formatted(date: .abbreviated, time: .shortened),
                                systemImage: "calendar"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)

                            Text("•")

                            Text(String(format: "%.1fs", entry.totalDuration))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)

                            if let mode = entry.mode {
                                Text("•")
                                Text(mode.capitalized)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Spacer()

                    if entry.hasErrors {
                        Text("⚠️")
                            .font(.caption)
                    }

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                ForEach(Array(entry.results.enumerated()), id: \.offset) { index, item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.filename)
                                .font(.caption.bold())
                                .lineLimit(1)
                            Spacer()
                            if let error = item.error, !error.isEmpty {
                                Text("⚠️ \(error)")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                            Button("Copy") {
                                copyItemText(item)
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                        Text(item.text.isEmpty ? "(no text recognized)" : item.text)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(Color(nsColor: .textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(.separator, lineWidth: 1)
                            )
                    }
                }
            }
        }
        .padding(12)
        .background(.fill.quinary)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(.separator, lineWidth: 1)
        )
    }

    private func copyItemText(_ item: OCRItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.text, forType: .string)
    }
}
