import SwiftUI

func formatMemory(_ mb: Double) -> String {
    mb >= 1024 ? String(format: "%.1f GB", mb / 1024) : String(format: "%.0f MB", mb)
}

struct AppIcon: View {
    let app: AppUsage

    var body: some View {
        Group {
            if let icon = AppGrouping.icon(for: app) {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: (app.kind == .system || app.kind == .core) ? "apple.logo" : "terminal")
                    .font(.system(size: 13))
                    .foregroundColor(Monera.textSecondary)
            }
        }
        .frame(width: 20, height: 20)
    }
}

// MARK: - Memory

struct MemoryCard: View {
    let s: SystemSnapshot

    private var pressure: (text: String, color: Color) {
        switch s.memoryPressure {
        case 4: return ("Memoria quasi esaurita", Monera.crimson)
        case 2: return ("Memoria sotto sforzo", .orange)
        default: return ("Memoria sufficiente", Monera.emerald)
        }
    }

    var body: some View {
        MoneraCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Memoria")
                        .font(.system(size: 17, weight: .light, design: .rounded))
                        .foregroundColor(Monera.textPrimary)
                    MoneraPill(text: pressure.text, color: pressure.color)
                    Spacer()
                    Text(String(format: "%.1f GB in uso su %.0f", s.ramUsedGB, s.ramTotalGB))
                        .font(.system(size: 12))
                        .foregroundColor(Monera.textSecondary)
                }

                HStack(alignment: .top, spacing: 24) {
                    MoneraMemoryDonut(
                        appGB: s.ramAppGB, wiredGB: s.ramWiredGB, compressedGB: s.ramCompressedGB,
                        cachedGB: s.ramCachedGB, totalGB: s.ramTotalGB)
                        .frame(width: 116, height: 116)
                        .padding(9)

                    VStack(alignment: .leading, spacing: 9) {
                        MemoryRow(color: Monera.lime, title: "App e programmi", note: "App aperte e servizi di macOS", gb: s.ramAppGB)
                        MemoryRow(color: Monera.purple, title: "Riservata al sistema", note: "Nucleo di macOS e driver", gb: s.ramWiredGB)
                        MemoryRow(color: .white.opacity(0.45), title: "Compressa", note: "Dati poco usati, ristretti", gb: s.ramCompressedGB)
                        MemoryRow(color: .white.opacity(0.18), title: "Cache dei file", note: "Si libera da sola se serve", gb: s.ramCachedGB)
                    }
                    .frame(width: 255)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Chi la occupa di più")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Monera.textSecondary)
                        let top = Array(s.apps.sorted { $0.memoryMB > $1.memoryMB }.prefix(5))
                        let largest = max(top.first?.memoryMB ?? 1, 1)
                        ForEach(top) { app in
                            HStack(spacing: 8) {
                                AppIcon(app: app)
                                Text(app.name)
                                    .font(.system(size: 12))
                                    .foregroundColor(Monera.textPrimary)
                                    .lineLimit(1)
                                    .frame(width: 100, alignment: .leading)
                                GeometryReader { geo in
                                    Rectangle()
                                        .fill(Monera.lime.opacity(0.75))
                                        .frame(width: max(2, geo.size.width * CGFloat(app.memoryMB / largest)), height: 5)
                                        .frame(maxHeight: .infinity)
                                }
                                Text(formatMemory(app.memoryMB))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(Monera.textPrimary)
                                    .frame(width: 58, alignment: .trailing)
                            }
                            .frame(height: 20)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

private struct MemoryRow: View {
    let color: Color
    let title: String
    let note: String
    let gb: Double

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Rectangle().fill(color).frame(width: 8, height: 8).padding(.top, 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12)).foregroundColor(Monera.textPrimary)
                Text(note).font(.system(size: 10)).foregroundColor(Monera.textSecondary)
            }
            Spacer()
            Text(String(format: "%.1f GB", gb))
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(Monera.textPrimary)
        }
    }
}

// MARK: - Load per app

struct AppLoadCard: View {
    let apps: [AppUsage]
    @State private var byMemory = false
    @State private var expanded: Set<String> = []

    var body: some View {
        MoneraCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Carico per App")
                            .font(.system(size: 17, weight: .light, design: .rounded))
                            .foregroundColor(Monera.textPrimary)
                        Text("Clicca su un'app per vedere da cosa è composta. CPU: 100% = un core pieno.")
                            .font(.system(size: 11))
                            .foregroundColor(Monera.textSecondary)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        SegmentPill(title: "Top CPU", active: !byMemory) { byMemory = false }
                        SegmentPill(title: "Top RAM", active: byMemory) { byMemory = true }
                    }
                    .padding(3)
                    .background(Monera.bg)
                    .clipShape(Capsule())
                }

                HStack {
                    Text("App")
                    Spacer()
                    Text("RAM").frame(width: 80, alignment: .trailing)
                    Text("CPU").frame(width: 75, alignment: .trailing)
                }
                .font(.caption)
                .foregroundColor(Monera.textSecondary)
                .padding(.horizontal, 6)

                Divider().overlay(Monera.border)

                let sorted = apps.sorted { byMemory ? $0.memoryMB > $1.memoryMB : $0.cpuPercent > $1.cpuPercent }
                ForEach(sorted.prefix(8)) { app in
                    row(app)
                    if expanded.contains(app.id) { details(app) }
                }
            }
        }
    }

    private func row(_ app: AppUsage) -> some View {
        Button {
            if expanded.remove(app.id) == nil { expanded.insert(app.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: expanded.contains(app.id) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(Monera.textSecondary)
                    .frame(width: 10)
                AppIcon(app: app)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name).font(.system(size: 13)).foregroundColor(Monera.textPrimary).lineLimit(1)
                    Text(app.summary).font(.system(size: 10)).foregroundColor(Monera.textSecondary)
                }
                Spacer()
                Text(formatMemory(app.memoryMB))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(Monera.textPrimary)
                    .frame(width: 80, alignment: .trailing)
                MoneraPill(
                    text: String(format: "%.1f%%", app.cpuPercent),
                    color: app.cpuPercent > 100 ? Monera.crimson : (app.cpuPercent > 25 ? Monera.purple : Monera.emerald))
                    .frame(width: 75, alignment: .trailing)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func details(_ app: AppUsage) -> some View {
        // Follow the Top CPU / Top RAM toggle at the top of the card.
        let ordered = app.processes.sorted { byMemory ? $0.memoryMB > $1.memoryMB : $0.cpuPercent > $1.cpuPercent }
        return VStack(spacing: 5) {
            ForEach(ordered) { process in
                HStack {
                    Text(AppGrouping.describe(process, in: app))
                        .font(.system(size: 11))
                        .foregroundColor(Monera.textPrimary.opacity(0.85))
                    Text(verbatim: "\(process.name) · PID \(process.id)")
                        .font(.system(size: 10))
                        .foregroundColor(Monera.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(formatMemory(process.memoryMB))
                        .frame(width: 80, alignment: .trailing)
                    Text(String(format: "%.1f%%", process.cpuPercent))
                        .frame(width: 75, alignment: .trailing)
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(Monera.textSecondary)
            }
            if app.processCount > app.processes.count {
                Text("e altri \(app.processCount - app.processes.count) processi")
                    .font(.system(size: 10))
                    .foregroundColor(Monera.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.leading, 56)
        .padding(.trailing, 6)
        .padding(.bottom, 6)
    }
}
