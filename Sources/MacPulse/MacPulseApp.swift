import SwiftUI
import AppKit

enum SidebarSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case ai = "AI Locale"
    case widgets = "Widget Barra"
    case crash = "Crash Debug"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .ai: return "brain.head.profile"
        case .widgets: return "menubar.rectangle"
        case .crash: return "exclamationmark.shield"
        }
    }
}

// MARK: - Futuristic Minimal Menu Bar Popover
struct MenuBarView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var debugger: CrashDebugger
    let openDashboard: () -> Void

    @AppStorage("bar_cpu") private var showCPU = true
    @AppStorage("bar_gpu") private var showGPU = true
    @AppStorage("bar_ram") private var showRAM = true
    @AppStorage("bar_fans") private var showFans = false
    @AppStorage("bar_ai") private var showAI = true
    @AppStorage("bar_net") private var showNet = true

    var body: some View {
        let s = monitor.snapshot
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                Circle()
                    .fill(Monera.lime)
                    .frame(width: 8, height: 8)
                    .shadow(color: Monera.lime.opacity(0.8), radius: 4)
                Text("Monitor NL")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(Monera.textPrimary)
                Spacer()
                MoneraPill(text: "Up \(s.uptimeString)", color: Monera.lime)
            }

            if debugger.lastBootWasCrash, let msg = debugger.lastBootCrashSummary {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Monera.crimson)
                    Text(msg).font(.caption2).foregroundColor(Monera.textPrimary).lineLimit(2)
                }
                .padding(8)
                .background(Monera.crimson.opacity(0.14))
                .cornerRadius(10)
            }

            // Compact 2x2 KPI grid
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                MiniTile(label: "CPU", value: "\(Int(s.cpuTotal.rounded()))%", accent: Monera.purple)
                MiniTile(label: "GPU", value: "\(Int(s.gpu.deviceUtilization.rounded()))%", accent: Monera.lime)
                MiniTile(label: "RAM", value: String(format: "%.1f GB", s.ramUsedGB), accent: Monera.purple)
                MiniTile(
                    label: "VENTOLE",
                    value: s.fans.isEmpty ? "N/D" : "\(s.fans.map(\.currentRPM).max() ?? 0) RPM",
                    accent: Monera.lime
                )
            }

            // Internet & AI compact strip
            VStack(spacing: 6) {
                HStack {
                    Text("Internet").font(.caption).foregroundColor(Monera.textSecondary)
                    Spacer()
                    let ping = s.pingMs.map { String(format: "%.0fms", $0) } ?? "--"
                    Text("↓\(formatSpeed(s.netDownKBps))  ↑\(formatSpeed(s.netUpKBps))  ·  \(ping)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(Monera.textPrimary)
                }
                if !s.aiStatus.activeProcesses.isEmpty || !s.aiStatus.loadedOllamaModels.isEmpty {
                    HStack {
                        Text(s.aiStatus.isGenerating ? "AI ⚡ Generazione" : "AI Locale")
                            .font(.caption.bold())
                            .foregroundColor(s.aiStatus.isGenerating ? Monera.lime : Monera.purple)
                        Spacer()
                        Text(String(format: "%.1f GB", s.aiStatus.totalRAMGB))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(Monera.textPrimary)
                    }
                }
            }
            .padding(10)
            .background(Monera.card)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Monera.border, lineWidth: 1))

            // Quick Header Widget toggles
            VStack(alignment: .leading, spacing: 6) {
                Text("HEADER IN ALTO")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(Monera.textSecondary)
                HStack(spacing: 6) {
                    QuickChip(title: "CPU", isOn: $showCPU)
                    QuickChip(title: "GPU", isOn: $showGPU)
                    QuickChip(title: "RAM", isOn: $showRAM)
                    QuickChip(title: "FAN", isOn: $showFans)
                    QuickChip(title: "AI", isOn: $showAI)
                    QuickChip(title: "NET", isOn: $showNet)
                }
            }

            HStack {
                Button(action: openDashboard) {
                    Text("Apri Dashboard")
                        .font(.caption.bold())
                        .foregroundColor(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Monera.lime)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Button("Esci") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundColor(Monera.textSecondary)
            }
        }
        .padding(14)
        .frame(width: 315)
        .background(Monera.bg)
    }
}

struct MiniTile: View {
    let label: String
    let value: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(Monera.textSecondary)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundColor(accent)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Monera.card)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Monera.border, lineWidth: 1))
    }
}

struct QuickChip: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Text(title)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundColor(isOn ? .black : Monera.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(isOn ? Monera.purple : Monera.card)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Main Dashboard (Monera Layout)
struct ContentView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var debugger: CrashDebugger
    @State private var section: SidebarSection = .overview

    var body: some View {
        HStack(spacing: 0) {
            // Left Sidebar
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("Monitor")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundColor(Monera.textPrimary)
                        Text("NL")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [Monera.lime, Monera.purple],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    }
                    Text("SYSTEM TELEMETRY")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .tracking(1.4)
                        .foregroundColor(Monera.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.top, 26)
                .padding(.bottom, 18)

                ForEach(SidebarSection.allCases) { item in
                    let active = section == item
                    Button {
                        section = item
                    } label: {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(active ? Monera.purple : .clear)
                                .frame(width: 3, height: 18)
                            Image(systemName: item.icon)
                                .font(.system(size: 13))
                                .foregroundColor(active ? Monera.textPrimary : Monera.textSecondary)
                            Text(item.rawValue)
                                .font(.system(size: 13, weight: active ? .semibold : .regular))
                                .foregroundColor(active ? Monera.textPrimary : Monera.textSecondary)
                            Spacer()
                            if item == .crash && debugger.lastBootWasCrash {
                                Circle().fill(Monera.crimson).frame(width: 7, height: 7)
                            }
                        }
                        .padding(.vertical, 8)
                        .padding(.trailing, 12)
                        .background(active ? Color.white.opacity(0.05) : .clear)
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)
                }

                Spacer()

                // Bottom status card
                VStack(alignment: .leading, spacing: 6) {
                    Text("Stato Sistema")
                        .font(.caption.bold())
                        .foregroundColor(Monera.textPrimary)
                    Text(debugger.lastBootWasCrash ? "Crash ultimo riavvio rilevato" : "Tutti i sensori nominali")
                        .font(.caption2)
                        .foregroundColor(Monera.textSecondary)
                    MoneraPill(
                        text: thermalLabel(monitor.snapshot.thermalState),
                        color: thermalColor(monitor.snapshot.thermalState)
                    )
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Monera.card)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Monera.border, lineWidth: 1))
                .padding(12)
            }
            .frame(width: 190)
            .background(Monera.sidebar)

            Rectangle().fill(Monera.border).frame(width: 1)

            // Main Content
            VStack(spacing: 0) {
                switch section {
                case .overview:
                    OverviewDashboard(monitor: monitor, debugger: debugger)
                case .ai:
                    AILocalView(monitor: monitor)
                case .widgets:
                    MenuBarWidgetsSettingsView(monitor: monitor)
                case .crash:
                    CrashDebugView(debugger: debugger, bootTime: monitor.snapshot.bootTime)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Monera.bg)
        }
    }
}

// MARK: - Overview Dashboard (Monera-inspired)
struct OverviewDashboard: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var debugger: CrashDebugger
    @State private var chartMode = 0 // 0 = CPU, 1 = GPU
    @AppStorage("chart_bars") private var chartBars = false

    var body: some View {
        let s = monitor.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header
                HStack {
                    Text("Overview")
                        .font(.system(size: 26, weight: .light, design: .rounded))
                        .foregroundColor(Monera.textPrimary)
                    Spacer()
                    MoneraPill(text: "Up \(s.uptimeString)", color: Monera.lime)
                    if let batt = s.batteryPercent {
                        MoneraPill(text: "\(batt)%" + (s.isPluggedIn ? " AC" : ""), color: Monera.purple)
                    }
                }
                .padding(.top, 12)

                // Top 4 KPI Cards
                HStack(spacing: 12) {
                    KPICard(
                        title: "CPU (\(s.coreCount) core)",
                        value: String(format: "%.1f%%", s.cpuTotal),
                        badge: String(format: "Sys %.0f%%", s.cpuSystem),
                        badgeColor: s.cpuTotal > 80 ? Monera.crimson : Monera.emerald
                    )
                    KPICard(
                        title: "GPU Apple Silicon",
                        value: String(format: "%.0f%%", s.gpu.deviceUtilization),
                        badge: String(format: "%.1f GB", s.gpu.inUseMemoryGB),
                        badgeColor: Monera.lime
                    )
                    KPICard(
                        title: "Ventole",
                        value: s.fans.isEmpty ? "N/D" : "\(s.fans.map(\.currentRPM).max() ?? 0) RPM",
                        badge: thermalLabel(s.thermalState),
                        badgeColor: thermalColor(s.thermalState)
                    )
                    // Internet KPI Card with live test button
                    MoneraCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Internet Reale")
                                    .font(.caption)
                                    .foregroundColor(Monera.textSecondary)
                                Spacer()
                                Button(s.isRunningSpeedTest ? "..." : "Test") {
                                    monitor.runQuickSpeedTest()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Monera.lime)
                                .clipShape(Capsule())
                                .disabled(s.isRunningSpeedTest)
                            }
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("↓\(formatSpeed(s.netDownKBps))")
                                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                                    .foregroundColor(Monera.textPrimary)
                                    .monospacedDigit()
                                if let mbps = s.lastSpeedTestMbps {
                                    MoneraPill(text: String(format: "%.0f Mbps", mbps), color: Monera.lime)
                                } else if let ping = s.pingMs {
                                    MoneraPill(text: String(format: "%.0fms", ping), color: Monera.emerald)
                                }
                            }
                        }
                    }
                }

                    MoneraCard {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text(chartMode == 0 ? "Carico CPU Live" : "Carico GPU Live")
                                    .font(.system(size: 17, weight: .light, design: .rounded))
                                    .foregroundColor(Monera.textPrimary)
                                MoneraPill(
                                    text: chartMode == 0
                                        ? String(format: "%.1f%%", s.cpuTotal)
                                        : String(format: "%.0f%%", s.gpu.deviceUtilization),
                                    color: chartMode == 0 ? Monera.purple : Monera.lime
                                )
                                Spacer()
                                HStack(spacing: 4) {
                                    SegmentPill(title: "Linea", active: !chartBars) { chartBars = false }
                                    SegmentPill(title: "Barre", active: chartBars) { chartBars = true }
                                }
                                .padding(3)
                                .background(Monera.bg)
                                .clipShape(Capsule())
                                HStack(spacing: 4) {
                                    SegmentPill(title: "CPU", active: chartMode == 0) { chartMode = 0 }
                                    SegmentPill(title: "GPU", active: chartMode == 1) { chartMode = 1 }
                                }
                                .padding(3)
                                .background(Monera.bg)
                                .clipShape(Capsule())
                            }

                            MoneraLoadChart(
                                values: chartMode == 0 ? monitor.cpuHistory : monitor.gpuHistory,
                                accent: chartMode == 0 ? Monera.purple : Monera.lime,
                                bars: chartBars
                            )
                            .frame(height: 155)
                        }
                    }

                MemoryCard(s: s)

                AppLoadCard(apps: s.apps)
            }
            .padding(20)
        }
    }
}

// MARK: - Local AI View
struct AILocalView: View {
    @ObservedObject var monitor: SystemMonitor
    @AppStorage("chart_bars") private var chartBars = false

    var body: some View {
        let s = monitor.snapshot
        let ai = s.aiStatus
        let cores = max(s.coreCount, 1)
        let aiShare = min(100, ai.totalCPU / Double(cores))
        let loaded = !ai.activeProcesses.isEmpty || !ai.loadedOllamaModels.isEmpty

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("AI Locale")
                            .font(.system(size: 26, weight: .light, design: .rounded))
                            .foregroundColor(Monera.textPrimary)
                        Text(snapshotLine(ai))
                            .font(.system(size: 12))
                            .foregroundColor(Monera.textSecondary)
                    }
                    Spacer()
                    MoneraPill(
                        text: ai.isGenerating ? "SOTTO SFORZO" : (loaded ? "IN MEMORIA" : "FERMO"),
                        color: ai.isGenerating ? Monera.lime : (loaded ? Monera.purple : Monera.textSecondary)
                    )
                }
                .padding(.top, 12)

                HStack(spacing: 12) {
                    KPICard(
                        title: "CPU dell'AI",
                        value: String(format: "%.0f%%", aiShare),
                        badge: String(format: "%.1f core", ai.totalCPU / 100),
                        badgeColor: aiShare > 60 ? Monera.crimson : Monera.emerald
                    )
                    KPICard(
                        title: "Memoria dell'AI",
                        value: String(format: "%.1f GB", ai.totalRAMGB),
                        badge: String(format: "su %.0f GB", s.ramTotalGB),
                        badgeColor: Monera.purple
                    )
                    KPICard(
                        title: "GPU del Mac",
                        value: String(format: "%.0f%%", s.gpu.deviceUtilization),
                        badge: String(format: "%.1f GB", s.gpu.inUseMemoryGB),
                        badgeColor: Monera.lime
                    )
                    KPICard(
                        title: "Modelli caricati",
                        value: "\(ai.loadedOllamaModels.count)",
                        badge: ai.loadedOllamaModels.isEmpty ? "Nessuno" : "In memoria",
                        badgeColor: ai.loadedOllamaModels.isEmpty ? Monera.textSecondary : Monera.lime
                    )
                }

                MoneraCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Sforzo dell'AI")
                                .font(.system(size: 17, weight: .light, design: .rounded))
                                .foregroundColor(Monera.textPrimary)
                            MoneraPill(text: String(format: "%.0f%% del Mac", aiShare), color: Monera.purple)
                            Spacer()
                            if loaded {
                                HStack(spacing: 4) {
                                    SegmentPill(title: "Linea", active: !chartBars) { chartBars = false }
                                    SegmentPill(title: "Barre", active: chartBars) { chartBars = true }
                                }
                                .padding(3)
                                .background(Monera.bg)
                                .clipShape(Capsule())
                            }
                        }
                        if loaded {
                            MoneraLoadChart(values: monitor.aiHistory, accent: Monera.purple, bars: chartBars)
                                .frame(height: 155)
                            Text("Quanto del Mac sta usando l'AI. 100% = tutti i \(cores) core.")
                                .font(.system(size: 11))
                                .foregroundColor(Monera.textSecondary)
                        } else {
                            Text("Il grafico resta fermo finché non c'è un modello in esecuzione.")
                                .font(.system(size: 12))
                                .foregroundColor(Monera.textSecondary)
                                .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                        }
                    }
                }

                HStack(alignment: .top, spacing: 12) {
                    MoneraCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Modelli in memoria")
                                .font(.system(size: 17, weight: .light, design: .rounded))
                                .foregroundColor(Monera.textPrimary)
                            if ai.loadedOllamaModels.isEmpty {
                                Text(loaded
                                     ? "C'è un programma AI aperto, ma Ollama non ha un modello caricato in questo momento."
                                     : "Nessun modello caricato. Quando ne apri uno, compare qui.")
                                    .font(.system(size: 12))
                                    .foregroundColor(Monera.textSecondary)
                            } else {
                                ForEach(ai.loadedOllamaModels, id: \.self) { model in
                                    HStack(spacing: 8) {
                                        Circle().fill(Monera.lime).frame(width: 7, height: 7)
                                        Text(model)
                                            .font(.system(size: 13))
                                            .foregroundColor(Monera.textPrimary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    MoneraCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Chi sta lavorando")
                                .font(.system(size: 17, weight: .light, design: .rounded))
                                .foregroundColor(Monera.textPrimary)
                            if ai.activeProcesses.isEmpty {
                                Text("Nessun programma AI locale è aperto.")
                                    .font(.system(size: 12))
                                    .foregroundColor(Monera.textSecondary)
                            } else {
                                ForEach(ai.activeProcesses.prefix(6)) { proc in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(aiProcessTitle(proc))
                                                .font(.system(size: 13))
                                                .foregroundColor(Monera.textPrimary)
                                            Text(proc.name)
                                                .font(.system(size: 10))
                                                .foregroundColor(Monera.textSecondary)
                                        }
                                        Spacer()
                                        Text(formatMemory(proc.memoryMB))
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundColor(Monera.textPrimary)
                                        MoneraPill(
                                            text: String(format: "%.0f%%", proc.cpuPercent),
                                            color: proc.cpuPercent > 100 ? Monera.crimson : Monera.emerald
                                        )
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(20)
        }
    }

    private func snapshotLine(_ ai: AIModelStatus) -> String {
        if ai.isGenerating {
            return "L'AI sta lavorando: CPU o GPU sono alte mentre un modello è in memoria."
        }
        if !ai.loadedOllamaModels.isEmpty {
            return "Un modello è caricato e pronto. In questo momento non sta generando."
        }
        if !ai.activeProcesses.isEmpty {
            return "Un programma AI è aperto, ma non risulta un modello in memoria."
        }
        return "Nessun modello locale in esecuzione."
    }

    private func aiProcessTitle(_ proc: ProcessUsage) -> String {
        let key = (proc.name + " " + proc.path).lowercased()
        if key.contains("ollama") { return "Ollama" }
        if key.contains("comfy") { return "ComfyUI" }
        if key.contains("lm studio") || key.contains("lmstudio") { return "LM Studio" }
        if key.contains("whisper") { return "Whisper" }
        if key.contains("mlx") { return "MLX" }
        if key.contains("llama") { return "llama.cpp" }
        if key.contains("diffusion") { return "Generazione immagini" }
        return proc.name
    }
}

// MARK: - Menu Bar Widgets Settings
struct MenuBarWidgetsSettingsView: View {
    @ObservedObject var monitor: SystemMonitor

    @AppStorage("bar_cpu") private var showCPU = true
    @AppStorage("bar_gpu") private var showGPU = true
    @AppStorage("bar_ram") private var showRAM = true
    @AppStorage("bar_fans") private var showFans = false
    @AppStorage("bar_ai") private var showAI = true
    @AppStorage("bar_net") private var showNet = true
    @AppStorage("bar_topapp") private var showTopApp = false
    @AppStorage("bar_graphs") private var showGraphs = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Widget Header in Alto")
                    .font(.system(size: 26, weight: .light, design: .rounded))
                    .foregroundColor(Monera.textPrimary)
                    .padding(.top, 12)

                Text("Scegli quali micro-indicatori tenere sempre visibili nella barra di macOS anche quando chiudi questa finestra.")
                    .font(.callout)
                    .foregroundColor(Monera.textSecondary)

                MoneraCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Mini grafici accanto ai numeri (spegni per occupare meno spazio)", isOn: $showGraphs)
                        Divider().overlay(Monera.border)
                        Toggle("CPU (% utilizzo)", isOn: $showCPU)
                        Toggle("GPU Apple Silicon (% utilizzo)", isOn: $showGPU)
                        Toggle("RAM / Memoria Unificata (%)", isOn: $showRAM)
                        Toggle("Ventole (RPM massimi)", isOn: $showFans)
                        Toggle("Modelli AI Locali (visibile solo quando attivi)", isOn: $showAI)
                        Toggle("Internet Reale (↓ Download / ↑ Upload)", isOn: $showNet)
                        Toggle("Top App (processo più pesante)", isOn: $showTopApp)
                    }
                    .tint(Monera.lime)
                }

                HStack(spacing: 10) {
                    Button {
                        showCPU = true; showGPU = true; showRAM = true
                        showFans = true; showAI = true; showNet = true; showTopApp = true
                    } label: {
                        Text("Attiva tutti")
                            .font(.caption.bold())
                            .foregroundColor(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Monera.lime)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        showCPU = true; showGPU = true; showRAM = true
                        showFans = false; showAI = true; showNet = false; showTopApp = false
                    } label: {
                        Text("Minimal (CPU · GPU · RAM)")
                            .font(.caption.bold())
                            .foregroundColor(Monera.textPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Monera.cardElevated)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
    }
}

// MARK: - Crash Debug View
struct CrashDebugView: View {
    @ObservedObject var debugger: CrashDebugger
    let bootTime: Date
    @State private var selectedID: String?

    var selectedReport: CrashReport? {
        debugger.reports.first(where: { $0.id == selectedID }) ?? debugger.reports.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Problemi del Mac")
                        .font(.system(size: 22, weight: .light, design: .rounded))
                        .foregroundColor(Monera.textPrimary)
                    Text("Ultimo avvio: \(CrashDebugger.shortDate(bootTime))" + (debugger.lastBootCrashSummary.map { " · \($0)" } ?? ""))
                        .font(.caption)
                        .foregroundColor(Monera.textSecondary)
                    Text("Questi eventi restano salvati anche se macOS cancella i file originali.")
                        .font(.caption2)
                        .foregroundColor(Monera.textSecondary)
                }
                Spacer()
                MoneraPill(
                    text: debugger.lastBootWasCrash ? "RIAVVIO DOPO UN BLOCCO" : "AVVIO REGOLARE",
                    color: debugger.lastBootWasCrash ? Monera.crimson : Monera.lime
                )
                Button("Aggiorna") { debugger.refresh() }
                    .buttonStyle(.plain)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Monera.cardElevated)
                    .clipShape(Capsule())
            }
            .padding(20)

            Divider().overlay(Monera.border)

            if debugger.reports.isEmpty {
                Spacer()
                Text("Nessun problema registrato finora.\nQui compaiono i blocchi del Mac, i riavvii di emergenza,\nla memoria esaurita e gli spegnimenti rallentati.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(Monera.textSecondary)
                Spacer()
            } else {
                HSplitView {
                    List(debugger.reports, selection: $selectedID) { report in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Circle()
                                    .fill(report.kind == .panic ? Monera.crimson : (report.kind == .jetsam ? Monera.lime : Monera.purple))
                                    .frame(width: 7, height: 7)
                                Text(report.kind.rawValue).font(.caption.bold())
                                Spacer()
                                Text(CrashDebugger.shortDate(report.date)).font(.caption2).foregroundColor(Monera.textSecondary)
                            }
                            Text(report.title).font(.callout).lineLimit(2)
                        }
                        .padding(.vertical, 4)
                        .tag(report.id)
                    }
                    .frame(minWidth: 260, maxWidth: 320)

                    if let report = selectedReport {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(report.title).font(.headline).foregroundColor(Monera.textPrimary)
                                        Text(CrashDebugger.shortDate(report.date)).font(.caption).foregroundColor(Monera.textSecondary)
                                    }
                                    Spacer()
                                    Button("Copia dettagli") {
                                        var clip = "\(report.kind.rawValue)\n\(report.title)\n\(report.explanation)\nData: \(CrashDebugger.shortDate(report.date))\n\(report.summary)"
                                        if let socd = report.decodedSOCD { clip += "\n\nDettaglio tecnico del riavvio:\n\(socd)" }
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(clip, forType: .string)
                                    }
                                    Button("Finder") {
                                        NSWorkspace.shared.activateFileViewerSelecting([report.fileURL])
                                    }
                                }

                                MoneraCard {
                                    Text(report.explanation)
                                        .font(.system(size: 13))
                                        .foregroundColor(Monera.textPrimary)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }

                                MoneraCard {
                                    Text(report.summary)
                                        .font(.system(size: 12))
                                        .foregroundColor(Monera.textSecondary)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }

                                if let socd = report.decodedSOCD {
                                    MoneraCard {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text("Dettaglio tecnico del riavvio").font(.caption.bold()).foregroundColor(Monera.lime)
                                            Text(socd)
                                                .font(.system(.caption, design: .monospaced))
                                                .textSelection(.enabled)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                }
                            }
                            .padding(16)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Helpers
struct KPICard: View {
    let title: String
    let value: String
    let badge: String
    let badgeColor: Color

    var body: some View {
        MoneraCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.caption)
                    .foregroundColor(Monera.textSecondary)
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(value)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundColor(Monera.textPrimary)
                        .monospacedDigit()
                        .lineLimit(1)
                    MoneraPill(text: badge, color: badgeColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SegmentPill: View {
    let title: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(active ? Monera.textPrimary : Monera.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(active ? Monera.cardElevated : .clear)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct LegendDot: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 10)).foregroundColor(Monera.textSecondary)
        }
    }
}

func thermalLabel(_ state: ProcessInfo.ThermalState) -> String {
    switch state {
    case .nominal: return "Nominale"
    case .fair: return "Discreto"
    case .serious: return "Alto"
    case .critical: return "Critico"
    @unknown default: return "N/D"
    }
}

func thermalColor(_ state: ProcessInfo.ThermalState) -> Color {
    switch state {
    case .nominal: return Monera.emerald
    case .fair: return Monera.lime
    case .serious: return .orange
    case .critical: return Monera.crimson
    @unknown default: return Monera.textSecondary
    }
}

func formatSpeed(_ kbps: Double) -> String {
    if kbps >= 1024 { return String(format: "%.1f MB/s", kbps / 1024.0) }
    return String(format: "%.0f KB/s", kbps)
}

func formatCompactSpeed(_ kbps: Double) -> String {
    if kbps >= 1024 { return String(format: "%.1fM", kbps / 1024.0) }
    return String(format: "%.0fK", kbps)
}
