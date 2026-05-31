import SwiftUI

public struct HistoryListView: View {
    @Environment(\.satTheme) private var theme
    public let transcripts: [Transcript]
    @Binding public var selectedID: UUID?

    public init(transcripts: [Transcript], selectedID: Binding<UUID?>) {
        self.transcripts = transcripts
        self._selectedID = selectedID
    }

    public var body: some View {
        List(selection: $selectedID) {
            ForEach(grouped, id: \.0) { (bucket, items) in
                Section {
                    ForEach(items) { row in
                        HistoryRow(item: row)
                            .tag(row.id as UUID?)
                            .listRowBackground(theme.surface)
                    }
                } header: {
                    Text(bucket)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(theme.textMuted)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.background)
    }

    /// Buckets transcripts into "Today / Yesterday / This week / Older".
    private var grouped: [(String, [Transcript])] {
        let cal = Calendar(identifier: .gregorian)
        let now = Date()
        var today: [Transcript] = []
        var yest:  [Transcript] = []
        var week:  [Transcript] = []
        var older: [Transcript] = []
        for t in transcripts {
            if cal.isDateInToday(t.createdAt)        { today.append(t) }
            else if cal.isDateInYesterday(t.createdAt) { yest.append(t) }
            else if let d = cal.dateComponents([.day], from: t.createdAt, to: now).day, d < 7 { week.append(t) }
            else { older.append(t) }
        }
        var out: [(String, [Transcript])] = []
        if !today.isEmpty { out.append(("Today", today)) }
        if !yest.isEmpty  { out.append(("Yesterday", yest)) }
        if !week.isEmpty  { out.append(("This week", week)) }
        if !older.isEmpty { out.append(("Older (within 30 days)", older)) }
        return out
    }
}

private struct HistoryRow: View {
    @Environment(\.satTheme) private var theme
    let item: Transcript
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.english.isEmpty ? "(no translation)" : item.english)
                .font(.system(.body))
                .foregroundStyle(theme.text)
                .lineLimit(2)
            HStack(spacing: 8) {
                Text(item.sourceLang.uppercased())
                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(SatPalette.purple.opacity(0.18), in: Capsule())
                    .foregroundStyle(SatPalette.purple)
                Text(relative(item.createdAt))
                    .font(.caption)
                    .foregroundStyle(theme.textMuted)
                Spacer()
                Image(systemName: item.trigger == .wake ? "waveform" : "command")
                    .font(.caption)
                    .foregroundStyle(theme.textMuted)
            }
        }
        .padding(.vertical, 4)
    }

    private func relative(_ d: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: Date())
    }
}
