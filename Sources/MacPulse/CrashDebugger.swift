import Foundation

enum CrashReportKind: String {
    case panic = "Il Mac si è bloccato"
    case resetCounter = "Riavvio di emergenza"
    case jetsam = "Memoria esaurita"
    case shutdownStall = "Spegnimento rallentato"
}

struct CrashReport: Identifiable {
    let id: String
    let fileURL: URL
    let filename: String
    let date: Date
    let kind: CrashReportKind
    let title: String
    /// Plain-language explanation shown above the technical details.
    let explanation: String
    let summary: String
    let decodedSOCD: String?
    let rawSnippet: String
}

final class CrashDebugger: ObservableObject {
    @Published var reports: [CrashReport] = []
    @Published var lastBootWasCrash: Bool = false
    @Published var lastBootCrashSummary: String? = nil

    private let reportsDir = URL(fileURLWithPath: "/Library/Logs/DiagnosticReports")

    // Archivio persistente: copia dei report di sistema, così la storia
    // resta anche quando macOS cancella gli originali (update, pulizie).
    private var archiveDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Monitor NL/CrashArchive", isDirectory: true)
    }
    var archivePath: String { archiveDir.path }

    private var archiveTimer: Timer?

    init() {
        refresh()
        // Ricontrolla periodicamente così un evento viene archiviato mentre
        // l'app è in esecuzione, prima che macOS possa cancellarlo.
        archiveTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func refresh() {
        DispatchQueue.global(qos: .userInitiated).async {
            let parsed = self.scanReports()
            let bootTime = self.getBootTime()

            // If a panic or ResetCounter was written within 2 minutes of last boot, flag last boot as crash
            var crashed = false
            var crashMsg: String? = nil
            if let newest = parsed.first(where: { $0.kind == .panic || $0.kind == .resetCounter }) {
                let delta = abs(newest.date.timeIntervalSince(bootTime))
                if delta < 180 {
                    crashed = true
                    crashMsg = "\(newest.title) (\(Self.shortDate(newest.date)))"
                }
            }

            DispatchQueue.main.async {
                self.reports = parsed
                self.lastBootWasCrash = crashed
                self.lastBootCrashSummary = crashMsg
            }
        }
    }

    private func isRelevant(_ name: String) -> Bool {
        name.hasSuffix(".panic") ||
        name.hasPrefix("ResetCounter") ||
        (name.hasPrefix("JetsamEvent") && name.hasSuffix(".ips")) ||
        name.hasSuffix(".shutdownStall")
    }

    private func relevantURLs(in dir: URL) -> [URL] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return urls.filter { isRelevant($0.lastPathComponent) }
    }

    private func archiveIfNeeded(_ url: URL) {
        let fm = FileManager.default
        let dest = archiveDir.appendingPathComponent(url.lastPathComponent)
        guard !fm.fileExists(atPath: dest.path) else { return }
        do {
            try fm.copyItem(at: url, to: dest)
            // Mantiene la data originale del report, non quella della copia.
            if let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                try? fm.setAttributes([.modificationDate: date], ofItemAtPath: dest.path)
            }
        } catch {
            // Permessi o file sparito nel frattempo: nessun problema, riprova alla prossima scansione.
        }
    }

    private func parseReport(at url: URL) -> CrashReport {
        let name = url.lastPathComponent
        let modDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
        // macOS can rewrite the system copy later, so the date inside the filename is the reliable one.
        let date = dateFromFilename(name) ?? modDate

        // Shutdown stall files are compressed: reading them as text is useless.
        if name.hasSuffix(".shutdownStall") {
            return parseShutdownStall(url: url, date: date)
        }

        let content = (try? String(contentsOf: url, encoding: .utf8)) ?? ""

        if name.hasSuffix(".panic") {
            return parsePanic(url: url, date: date, content: content)
        } else if name.hasPrefix("ResetCounter") {
            return parseResetCounter(url: url, date: date, content: content)
        } else {
            return parseJetsam(url: url, date: date, content: content)
        }
    }

    /// Reads `2026-12-22-175303` or `2026-12-22-104148` from the report filename.
    private func dateFromFilename(_ name: String) -> Date? {
        guard let match = name.range(of: #"\d{4}-\d{2}-\d{2}[-_]\d{6}"#, options: .regularExpression) else { return nil }
        let raw = String(name[match]).replacingOccurrences(of: "_", with: "-")
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd-HHmmss"
        return df.date(from: raw)
    }

    private func scanReports() -> [CrashReport] {
        let fm = FileManager.default
        try? fm.createDirectory(at: archiveDir, withIntermediateDirectories: true)

        let systemURLs = relevantURLs(in: reportsDir)
        for url in systemURLs {
            archiveIfNeeded(url)
        }

        // Unisce archivio e cartella di sistema, deduplicando per nome file.
        // Il file di sistema vince se presente; altrimenti resta la copia archiviata.
        var byName: [String: URL] = [:]
        for url in relevantURLs(in: archiveDir) {
            byName[url.lastPathComponent] = url
        }
        for url in systemURLs {
            byName[url.lastPathComponent] = url
        }

        return byName.values.map { parseReport(at: $0) }.sorted { $0.date > $1.date }
    }

    private func parsePanic(url: URL, date: Date, content: String) -> CrashReport {
        var technical = "Dettaglio tecnico non disponibile."
        var summaryLines: [String] = []
        var socdDecoded: String? = nil

        // macOS .panic files have a 1-line JSON header followed by a JSON body
        let lines = content.components(separatedBy: "\n")
        let bodyText = lines.count > 1 ? lines.dropFirst().joined(separator: "\n") : content

        if let data = bodyText.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let panicStr = json["panicString"] as? String {
                let firstLine = panicStr.components(separatedBy: "\n").first ?? panicStr
                technical = firstLine
                summaryLines.append("Dettaglio tecnico: \(firstLine)")
            }
            if let product = json["product"] as? String, let build = json["build"] as? String {
                summaryLines.append("Mac: \(product) • \(build)")
            }
            if let notes = json["notes"] as? [String], !notes.isEmpty {
                summaryLines.append("Note: \(notes.joined(separator: ", "))")
            }
            if let containers = json["SOCDContainers"] as? [[String: Any]],
               let first = containers.first,
               let b64 = first["SOCDContainer"] as? String,
               let decodedData = Data(base64Encoded: b64) {
                socdDecoded = extractPrintableASCII(from: decodedData)
            }
        }

        let summary = summaryLines.isEmpty ? technical : summaryLines.joined(separator: "\n")
        return CrashReport(
            id: url.lastPathComponent,
            fileURL: url,
            filename: url.lastPathComponent,
            date: date,
            kind: .panic,
            title: "Il Mac si è fermato e si è riavviato",
            explanation: "Il sistema operativo o l'hardware si è bloccato. macOS ha salvato questo report al riavvio successivo. Non indica da solo quale app era aperta un attimo prima.",
            summary: summary,
            decodedSOCD: socdDecoded,
            rawSnippet: String(content.prefix(3000))
        )
    }

    private func parseResetCounter(url: URL, date: Date, content: String) -> CrashReport {
        var faults = "Sconosciuto"
        var resetCount = "?"
        var bootFail = "?"

        for line in content.components(separatedBy: "\n") {
            if line.hasPrefix("Boot faults:") {
                faults = line.replacingOccurrences(of: "Boot faults:", with: "").trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("Reset count:") {
                resetCount = line.replacingOccurrences(of: "Reset count:", with: "").trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("Boot failure count:") {
                bootFail = line.replacingOccurrences(of: "Boot failure count:", with: "").trimmingCharacters(in: .whitespaces)
            }
        }

        return CrashReport(
            id: url.lastPathComponent,
            fileURL: url,
            filename: url.lastPathComponent,
            date: date,
            kind: .resetCounter,
            title: "Il Mac si è riavviato da solo",
            explanation: "Un controllo hardware ha riavviato il Mac perché il sistema non rispondeva più. Succede dopo un blocco, a volte senza un messaggio di errore a schermo.",
            summary: "Motivo registrato: \(faults)\nQuante volte è successo: \(resetCount)\nAvvii non riusciti: \(bootFail)",
            decodedSOCD: nil,
            rawSnippet: content
        )
    }

    private func parseJetsam(url: URL, date: Date, content: String) -> CrashReport {
        var title = "macOS ha chiuso un programma per mancanza di memoria"
        var linesOut: [String] = []
        var explanation = "La memoria del Mac era piena o un programma ne stava usando troppa. macOS ne ha chiuso uno per evitare che si bloccasse tutto. Il Mac di solito resta acceso."

        let lines = content.components(separatedBy: "\n")
        let bodyText = lines.count > 1 ? lines.dropFirst().joined(separator: "\n") : content

        if let data = bodyText.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let pageSize = Double((json["memoryStatus"] as? [String: Any])?["pageSize"] as? Int ?? 16384)
            func fmtRAM(_ rpages: Int) -> String {
                let mb = Double(rpages) * pageSize / 1_048_576.0
                return mb >= 1024 ? String(format: "%.2f GB", mb / 1024.0) : String(format: "%.0f MB", mb)
            }

            if let product = json["product"] as? String, let build = json["build"] as? String {
                linesOut.append("Mac: \(product) • \(build)")
            }
            if let largest = json["largestProcess"] as? String {
                linesOut.append("Programma che usava più memoria: \(friendlyProcess(largest))")
                title = "Memoria piena: il più pesante era \(friendlyProcess(largest))"
            }
            if let procs = json["processes"] as? [[String: Any]] {
                let killed = procs.filter { ($0["reason"] as? String) != nil }
                if !killed.isEmpty {
                    if let first = killed.first,
                       let name = first["name"] as? String {
                        title = "macOS ha chiuso \(friendlyProcess(name))"
                        explanation = "\(friendlyProcess(name)) è stato chiuso perché \(friendlyJetsamReason(first["reason"] as? String)). Il Mac di solito resta acceso."
                    }
                    let desc = killed.prefix(6).map { p -> String in
                        let n = friendlyProcess(p["name"] as? String ?? "?")
                        let r = friendlyJetsamReason(p["reason"] as? String)
                        let mem = fmtRAM(p["rpages"] as? Int ?? 0)
                        return "  • \(n): \(r) (\(mem))"
                    }.joined(separator: "\n")
                    linesOut.append("Programmi chiusi da macOS:\n\(desc)")
                }
                let top = procs
                    .sorted { ($0["rpages"] as? Int ?? 0) > ($1["rpages"] as? Int ?? 0) }
                    .prefix(5)
                    .map { p -> String in
                        let n = friendlyProcess(p["name"] as? String ?? "?")
                        let mem = fmtRAM(p["rpages"] as? Int ?? 0)
                        return "  • \(n): \(mem)"
                    }.joined(separator: "\n")
                if !top.isEmpty {
                    linesOut.append("Chi usava più memoria in quel momento:\n\(top)")
                }
            }
        }

        return CrashReport(
            id: url.lastPathComponent,
            fileURL: url,
            filename: url.lastPathComponent,
            date: date,
            kind: .jetsam,
            title: title,
            explanation: explanation,
            summary: linesOut.isEmpty ? "macOS ha registrato un problema di memoria." : linesOut.joined(separator: "\n"),
            decodedSOCD: nil,
            rawSnippet: String(content.prefix(3000))
        )
    }

    private func parseShutdownStall(url: URL, date: Date) -> CrashReport {
        let stalled = stalledProcesses(for: url)
        let names = stalled.map(friendlyProcess)
        let title: String
        let explanation: String
        if names.isEmpty {
            title = "Lo spegnimento ha richiesto più tempo del previsto"
            explanation = "Quando hai spento o riavviato il Mac, qualcosa non si è chiuso in tempo. macOS ha aspettato e poi ha registrato questo evento. Non è un crash: di solito il Mac si spegne comunque, solo con qualche secondo di ritardo."
        } else if names.count == 1 {
            title = "\(names[0]) non si è chiuso in tempo"
            explanation = "Quando hai spento o riavviato il Mac, \(names[0]) era ancora aperto. macOS ha aspettato e poi ha registrato questo evento. Non è un crash: di solito il Mac si spegne comunque, solo con qualche secondo di ritardo."
        } else {
            title = "\(names.count) programmi non si sono chiusi in tempo"
            explanation = "Quando hai spento o riavviato il Mac, questi programmi erano ancora aperti: \(names.joined(separator: ", ")). Non è un crash: di solito il Mac si spegne comunque, solo con qualche secondo di ritardo."
        }

        var details = ["Cosa significa: lo spegnimento è stato rallentato, il Mac non si è bloccato."]
        if !names.isEmpty {
            details.append("Ancora aperti allo spegnimento:\n" + names.map { "  • \($0)" }.joined(separator: "\n"))
        }
        return CrashReport(
            id: url.lastPathComponent,
            fileURL: url,
            filename: url.lastPathComponent,
            date: date,
            kind: .shutdownStall,
            title: title,
            explanation: explanation,
            summary: details.joined(separator: "\n"),
            decodedSOCD: nil,
            rawSnippet: ""
        )
    }

    /// Decodes a shutdown stall once and remembers the process names.
    /// The report itself is a compressed spindump, so it cannot be read as text.
    private func stalledProcesses(for url: URL) -> [String] {
        let cacheDir = archiveDir.appendingPathComponent(".decoded", isDirectory: true)
        let cache = cacheDir.appendingPathComponent(url.lastPathComponent + ".txt")
        if let cached = try? String(contentsOf: cache, encoding: .utf8) {
            return cached.split(separator: "\n").map(String.init).filter { $0.count > 1 }
        }

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("monitornl-\(UUID().uuidString).txt")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/spindump")
        task.arguments = ["-i", url.path, "-o", tmp.path]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return [] }
        task.waitUntilExit()
        defer { try? FileManager.default.removeItem(at: tmp) }

        guard task.terminationStatus == 0,
              let text = try? String(contentsOf: tmp, encoding: .utf8) else { return [] }

        // macOS adds a short heap dump for each process that delayed the shutdown.
        var names: [String] = []
        for line in text.split(separator: "\n") where line.hasPrefix("heap output for ") {
            let rest = line.dropFirst("heap output for ".count)
            let name = rest.split(separator: " ").first.map(String.init) ?? ""
            // Some system helpers show up with a placeholder name such as ".".
            if name.count > 1, name != "spindump", !names.contains(name) { names.append(name) }
        }

        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try? names.joined(separator: "\n").write(to: cache, atomically: true, encoding: .utf8)
        return names
    }

    private func friendlyProcess(_ raw: String) -> String {
        let name = raw.split(separator: "[").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? raw
        let known: [String: String] = [
            "ollama": "Ollama",
            "duetexpertd": "Suggerimenti di Siri",
            "cryptexd": "Componenti protetti di macOS",
            "maild": "Mail",
            "akd": "Accesso Apple ID",
            "WindowServer": "Finestre e schermo",
            "PromotedContentJetService": "Contenuti suggeriti di macOS",
            "iconservicesagent": "Icone di macOS"
        ]
        if let friendly = known[name] { return friendly }
        if name.contains("tailscale") { return "Tailscale" }
        return name
    }

    private func friendlyJetsamReason(_ raw: String?) -> String {
        switch raw {
        case "per-process-limit": return "aveva superato il suo limite di memoria"
        case "vm-pageshortage": return "la memoria del Mac era finita"
        case "highwater": return "stava usando troppa memoria"
        case "vnode-limit": return "aveva troppi file aperti"
        case "fc-thrashing": return "il Mac stava comprimendo troppa memoria"
        case "idle-exit": return "era inattivo e macOS lo ha chiuso"
        default: return "la memoria non bastava"
        }
    }

    private func extractPrintableASCII(from data: Data) -> String {
        var out = ""
        for byte in data {
            if (byte >= 32 && byte <= 126) || byte == 10 || byte == 13 || byte == 9 {
                out.append(Character(UnicodeScalar(byte)))
            }
        }
        // Clean up leading binary header noise before "iBoot" or "SOCD"
        if let range = out.range(of: "iBoot") {
            return String(out[range.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func getBootTime() -> Date {
        var tv = timeval()
        var size = MemoryLayout<timeval>.stride
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        if sysctl(&mib, 2, &tv, &size, nil, 0) == 0 {
            return Date(timeIntervalSince1970: Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000.0)
        }
        return Date()
    }

    static func shortDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateStyle = .short
        df.timeStyle = .medium
        return df.string(from: date)
    }
}
