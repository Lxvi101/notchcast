import SwiftUI

/// The selected port's process: who runs it, where it is bound, and the command that started it.
struct OpenPortDetail: View {
    @Environment(\.metrics) private var metrics
    let port: OpenPort?

    var body: some View {
        if let port {
            ScrollView {
                VStack(alignment: .leading, spacing: metrics.spacing.lg) {
                    header(port)
                    InfoTable(rows: rows(for: port))
                    if let commandLine = port.process.commandLine {
                        VStack(alignment: .leading, spacing: metrics.spacing.sm) {
                            Text("Command Line")
                                .font(metrics.typography.sectionHeader)
                                .foregroundStyle(.secondary)
                            Text(verbatim: commandLine)
                                .font(metrics.typography.inlineCode)
                                .foregroundStyle(Theme.Colors.textSecondary)
                                .lineLimit(8)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, metrics.spacing.lg)
                .padding(.vertical, metrics.spacing.lg)
            }
            .hideNativeScrollers()
            .thinScrollbar()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
    }

    private func header(_ port: OpenPort) -> some View {
        HStack(spacing: metrics.spacing.lg) {
            ProcessIconView(process: port.process)
                .frame(width: Self.iconSize, height: Self.iconSize)
            VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                Text(verbatim: port.name.map { "\(port.port) · \($0)" } ?? String(port.port))
                    .font(metrics.typography.panelTitle)
                    .lineLimit(1)
                HStack(spacing: metrics.spacing.sm) {
                    ColorDot(color: port.exposure.color)
                    Text(port.exposure.title)
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
        }
    }

    private func rows(for port: OpenPort) -> [InfoTable.Row] {
        let process = port.process
        var rows = [
            InfoTable.Row(label: String(localized: "Process"), value: process.name),
            InfoTable.Row(label: String(localized: "PID"), value: String(process.pid)),
            InfoTable.Row(
                label: String(localized: "Address"),
                value: port.addresses.map { "\($0):\(port.port)" }.joined(separator: ", "))
        ]
        let user = process.user.map { "\($0) (\(process.uid))" } ?? String(process.uid)
        rows.append(InfoTable.Row(label: String(localized: "User"), value: user))
        let others = process.ports.filter { $0 != port.port }
        if !others.isEmpty {
            rows.append(
                InfoTable.Row(
                    label: String(localized: "Also Listening On"),
                    value: others.map(String.init).joined(separator: ", ")))
        }
        if let path = process.path {
            rows.append(InfoTable.Row(label: String(localized: "Path"), value: path))
        }
        if let parent = process.parent {
            let name = parent.name.map { "\($0) (\(parent.pid))" } ?? String(parent.pid)
            rows.append(InfoTable.Row(label: String(localized: "Parent"), value: name))
            if let path = parent.path {
                rows.append(InfoTable.Row(label: String(localized: "Parent Path"), value: path))
            }
        }
        return rows
    }

    /// Large enough to read as the subject of the pane, small enough to leave the table room.
    private static let iconSize: CGFloat = 40
}

private struct InfoTable: View {
    @Environment(\.metrics) private var metrics
    let rows: [Row]

    struct Row: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                if row.id != rows.first?.id { Divider() }
                HStack(alignment: .firstTextBaseline, spacing: metrics.spacing.sm) {
                    Text(verbatim: row.label).foregroundStyle(.secondary)
                    Spacer(minLength: metrics.spacing.lg)
                    Text(verbatim: row.value)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .font(metrics.typography.keyCap)
                .padding(.vertical, metrics.spacing.xs)
            }
        }
    }
}
