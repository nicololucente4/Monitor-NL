import AppKit
import Darwin

/// One app (or macOS itself) with all of its processes added together.
struct AppUsage: Identifiable {
    enum Kind { case app, system, core, tool }

    var id: String { name }
    let name: String
    let kind: Kind
    let bundlePath: String?
    let cpuPercent: Double
    let memoryMB: Double
    let processCount: Int
    /// Heaviest processes only, for the expanded row.
    let processes: [ProcessUsage]

    var summary: String {
        let count = processCount == 1 ? "1 processo" : "\(processCount) processi"
        switch kind {
        case .app: return "App · \(count)"
        case .system: return "Servizi di sistema · \(count)"
        case .core: return "Processo di sistema · \(count)"
        case .tool: return "Programma senza finestra · \(count)"
        }
    }
}

enum AppGrouping {
    static let systemName = "macOS"

    static func group(_ processes: [ProcessUsage]) -> [AppUsage] {
        var buckets: [String: (kind: AppUsage.Kind, path: String?, items: [ProcessUsage])] = [:]
        for process in processes {
            let owner = owner(of: process)
            buckets[owner.name, default: (owner.kind, owner.path, [])].items.append(process)
        }
        return buckets.map { name, bucket in
            // Keep the heaviest processes by both CPU and RAM, so the expanded
            // row can be sorted either way without hiding a CPU-heavy process.
            var top: [Int32: ProcessUsage] = [:]
            for process in bucket.items.sorted(by: { $0.cpuPercent > $1.cpuPercent }).prefix(8) { top[process.id] = process }
            for process in bucket.items.sorted(by: { $0.memoryMB > $1.memoryMB }).prefix(8) { top[process.id] = process }
            return AppUsage(
                name: name, kind: bucket.kind, bundlePath: bucket.path,
                cpuPercent: bucket.items.reduce(0) { $0 + $1.cpuPercent },
                memoryMB: bucket.items.reduce(0) { $0 + $1.memoryMB },
                processCount: bucket.items.count,
                processes: Array(top.values))
        }
    }

    // Main Apple apps that live under /System/Library/CoreServices: they get
    // their own row instead of being swallowed by the generic macOS bucket.
    private static let coreSystemApps: Set<String> = ["Finder", "Dock", "ControlCenter", "NotificationCenter", "loginwindow"]

    private static func owner(of process: ProcessUsage) -> (name: String, kind: AppUsage.Kind, path: String?) {
        let path = process.path

        // WindowServer draws every window: show it on its own instead of
        // hiding its CPU inside the generic macOS total.
        if process.name == "WindowServer" { return ("WindowServer", .core, nil) }

        // Helpers live inside the main bundle, so the outermost ".app" is the app the user knows.
        var bundleInfo: (name: String, bundle: String)? = nil
        if let range = path.range(of: ".app/") {
            let bundle = String(path[..<range.lowerBound]) + ".app"
            let name = ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
            bundleInfo = (name, bundle)
            if coreSystemApps.contains(name) { return (name, .app, bundle) }
        }

        let systemPrefixes = ["/System/Library/", "/System/Volumes/", "/System/Cryptexes/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]
        if systemPrefixes.contains(where: path.hasPrefix) { return (systemName, .system, nil) }

        if let bundleInfo { return (bundleInfo.name, .app, bundleInfo.bundle) }
        // Background agents that Cursor installs outside its bundle.
        if path.contains("/Application Support/Cursor/") {
            return ("Cursor", .app, "/Applications/Cursor.app")
        }
        return (process.name, .tool, nil)
    }

    /// Same figure as Activity Monitor's "Memory" column; nil for processes of other users.
    static func footprintMB(pid: Int32) -> Double? {
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        return result == 0 ? Double(info.ri_phys_footprint) / 1_048_576 : nil
    }

    private static var protectedCache: (time: Date, values: [Int32: Double]) = (.distantPast, [:])

    /// Memory of every process, including other users', via `top`. Costs about 0.2 s of CPU, so it is
    /// cached for 30 s. Called only from the single process-reading task.
    static func protectedFootprints() -> [Int32: Double] {
        guard Date().timeIntervalSince(protectedCache.time) > 30 else { return protectedCache.values }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        task.arguments = ["-l", "1", "-stats", "pid,mem"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return protectedCache.values }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        task.waitUntilExit()

        let units: [Character: Double] = ["B": 1 / 1_048_576, "K": 1 / 1024, "M": 1, "G": 1024]
        var values: [Int32: Double] = [:]
        for line in output.split(separator: "\n") {
            let columns = line.split(separator: " ")
            guard columns.count == 2, let pid = Int32(columns[0]) else { continue }
            let text = columns[1].trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
            guard let unit = text.last.flatMap({ units[$0] }), let number = Double(text.dropLast()) else { continue }
            values[pid] = number * unit
        }
        protectedCache = (Date(), values)
        return values
    }

    /// Full path for processes that `ps` lists by bare name.
    static func executablePath(pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    // MARK: Plain-language descriptions

    private static let known: [String: String] = [
        "WindowServer": "Disegna finestre e schermo",
        "TGOnDeviceInferenceProviderService": "Modelli AI di Apple sul Mac",
        "mediaanalysisd": "Analizza foto e video",
        "photoanalysisd": "Analizza la libreria Foto",
        "photolibraryd": "Libreria Foto",
        "mds": "Ricerca Spotlight", "mds_stores": "Indice di Spotlight",
        "corespotlightd": "Indice di Spotlight", "mdworker_shared": "Indicizza file per Spotlight",
        "logd": "Registro di sistema", "logd_helper": "Registro di sistema",
        "spindump": "Diagnostica app bloccate",
        "mobileassetd": "Scarica componenti di macOS", "softwareupdated": "Aggiornamenti di macOS",
        "MTLCompilerService": "Prepara la grafica per la GPU",
        "ANECompilerService": "Prepara modelli AI per il Neural Engine", "aned": "Gestisce il Neural Engine",
        "duetexpertd": "Suggerimenti di Siri", "siriactionsd": "Comandi Rapidi",
        "loginwindow": "Sessione utente", "Finder": "File e cartelle", "Dock": "App aperte e finestre", "ControlCenter": "Centro di Controllo",
        "NotificationCenter": "Notifiche e widget", "chronod": "Widget",
        "sharingd": "AirDrop e Handoff", "contactsd": "Contatti", "cloudd": "Sincronizzazione iCloud",
        "bird": "iCloud Drive", "coreaudiod": "Audio", "bluetoothd": "Bluetooth",
        "homed": "App Casa", "syspolicyd": "Controlli di sicurezza", "trustd": "Certificati di sicurezza",
        "node": "Programma JavaScript", "python": "Programma Python", "Python": "Programma Python",
        "zsh": "Terminale", "ollama": "Motore dei modelli Ollama", "cursor-agent": "Agente AI di Cursor",
        "grok-agents": "Agenti AI di Grok Build"
    ]

    static func describe(_ process: ProcessUsage, in app: AppUsage) -> String {
        if let text = known[process.name] { return text }
        let name = process.name
        if name.contains("Renderer") {
            return app.name.contains("Chrome") ? "Scheda o estensione del browser" : "Finestra o pannello dell'app"
        }
        if name.contains("Helper") { return "Supporto interno (grafica, rete, plugin)" }
        if name == app.name { return "Processo principale" }
        return app.kind == .system ? "Servizio di macOS" : "Componente di \(app.name)"
    }

    private static var icons: [String: NSImage] = [:]

    /// Main thread only.
    static func icon(for app: AppUsage) -> NSImage? {
        guard let path = app.bundlePath else { return nil }
        if let cached = icons[path] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 20, height: 20)
        icons[path] = icon
        return icon
    }
}
