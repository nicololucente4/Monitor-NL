import Foundation
import Darwin
import IOKit.ps

struct ProcessUsage: Identifiable {
    let id: Int32
    let name: String
    let path: String
    let cpuPercent: Double
    let memoryMB: Double
}

struct AIModelStatus {
    var activeProcesses: [ProcessUsage] = []
    var loadedOllamaModels: [String] = []
    var totalCPU: Double = 0
    var totalRAMGB: Double = 0
    var isGenerating: Bool = false
}

struct SystemSnapshot {
    var cpuTotal: Double = 0
    var cpuUser: Double = 0
    var cpuSystem: Double = 0
    var cpuIdle: Double = 100
    var coreCount: Int = ProcessInfo.processInfo.processorCount

    var gpu = GPUStats()
    var fans: [FanReading] = []

    var ramTotalGB: Double = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
    var ramUsedGB: Double = 0
    var ramAppGB: Double = 0
    var ramWiredGB: Double = 0
    var ramCompressedGB: Double = 0
    var ramCachedGB: Double = 0
    /// Kernel level: 1 normal, 2 warning, 4 critical.
    var memoryPressure: Int32 = 1
    var ramPercent: Double = 0

    var thermalState: ProcessInfo.ThermalState = .nominal
    var batteryPercent: Int? = nil
    var isCharging: Bool = false
    var isPluggedIn: Bool = false

    var diskUsedGB: Double = 0
    var diskTotalGB: Double = 0
    var diskFreeGB: Double = 0

    var netDownKBps: Double = 0
    var netUpKBps: Double = 0
    var pingMs: Double? = nil
    var lastSpeedTestMbps: Double? = nil
    var isRunningSpeedTest: Bool = false

    var bootTime: Date = Date()
    var uptimeString: String = ""
    var apps: [AppUsage] = []
    var aiStatus = AIModelStatus()
}

final class SystemMonitor: ObservableObject {
    // Not @Published: views are notified by hand, and only while one is on screen.
    private(set) var snapshot = SystemSnapshot()
    private(set) var cpuHistory: [Double] = []
    private(set) var gpuHistory: [Double] = []
    private(set) var netHistory: [Double] = []
    /// AI CPU as a share of the whole Mac, 0-100, so it fits the same chart as Overview.
    private(set) var aiHistory: [Double] = []

    /// Called after each change, for the menu bar item.
    var onUpdate: (() -> Void)?

    /// True while the dashboard or popover can be seen; enables the expensive readings.
    var uiVisible = false {
        didSet { if uiVisible && !oldValue { refreshDetails(force: true) } }
    }

    private static let interval: TimeInterval = 2
    private var timer: Timer?
    private var readingProcesses = false
    private var readingPing = false
    private var prevCPUInfo: host_cpu_load_info?
    private var prevNetBytes: (rx: UInt32, tx: UInt32, time: Date)?
    private var tickCount: Int = 0

    func start() {
        update()
        let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.update() }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func mutate(_ change: (inout SystemSnapshot) -> Void) {
        if uiVisible { objectWillChange.send() }
        change(&snapshot)
        onUpdate?()
    }

    private func append(_ value: Double, to history: inout [Double]) {
        history.append(value)
        if history.count > 60 { history.removeFirst() }
    }

    private func update() {
        let firstRun = tickCount == 0
        tickCount += 1
        let defaults = UserDefaults.standard

        var s = snapshot
        let cpu = readCPU()
        if let cpu {
            s.cpuTotal = cpu.total
            s.cpuUser = cpu.user
            s.cpuSystem = cpu.system
            s.cpuIdle = cpu.idle
        }
        s.gpu = HardwareSensors.readGPU()
        readRAM(into: &s)
        readNetwork(into: &s)
        s.thermalState = ProcessInfo.processInfo.thermalState
        if uiVisible || defaults.bool(forKey: "bar_fans") {
            s.fans = HardwareSensors.readFans()
        }
        if firstRun { s.bootTime = readBootTime() }
        s.uptimeString = formatUptime(Date().timeIntervalSince(s.bootTime))
        if firstRun || (uiVisible && tickCount % 15 == 0) {
            readBattery(into: &s)
            readDisk(into: &s)
        }

        mutate { current in
            current = s
            if cpu != nil { append(s.cpuTotal, to: &cpuHistory) }
            append(s.gpu.deviceUtilization, to: &gpuHistory)
            append(s.netDownKBps, to: &netHistory)
            // Record AI effort only while a model or AI process is actually present.
            let aiActive = !s.aiStatus.activeProcesses.isEmpty || !s.aiStatus.loadedOllamaModels.isEmpty
            if aiActive {
                let cores = Double(max(s.coreCount, 1))
                append(min(100, s.aiStatus.totalCPU / cores), to: &aiHistory)
            } else if !aiHistory.isEmpty {
                aiHistory.removeAll(keepingCapacity: true)
            }
        }
        refreshDetails(force: false)
    }

    /// Process list and ping spawn helper tools, so they run rarely unless someone is looking.
    private func refreshDetails(force: Bool) {
        let defaults = UserDefaults.standard
        let barNeedsProcesses = defaults.bool(forKey: "bar_ai") || defaults.bool(forKey: "bar_topapp")
        let processDue = uiVisible ? tickCount % 2 == 0 : (barNeedsProcesses && tickCount % 8 == 0)

        if (force || processDue) && !readingProcesses {
            readingProcesses = true
            let gpu = snapshot.gpu.deviceUtilization
            let detailed = uiVisible
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let (apps, aiProcs) = Self.readProcessesAndAI(detailed: detailed)
                let ollamaRunning = aiProcs.contains { $0.name.lowercased().contains("ollama") }
                let models = ollamaRunning ? Self.queryOllamaLoadedModels() : []
                let aiCPU = aiProcs.reduce(0) { $0 + $1.cpuPercent }
                let aiRAM = aiProcs.reduce(0) { $0 + $1.memoryMB } / 1024.0
                let modelInMemory = !models.isEmpty || aiRAM > 1
                let ai = AIModelStatus(
                    activeProcesses: aiProcs,
                    loadedOllamaModels: models,
                    totalCPU: aiCPU,
                    totalRAMGB: aiRAM,
                    isGenerating: modelInMemory && (aiCPU > 25 || gpu > 25)
                )
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.readingProcesses = false
                    self.mutate {
                        $0.apps = apps
                        $0.aiStatus = ai
                    }
                }
            }
        }

        if uiVisible && (force || tickCount % 5 == 0) && !readingPing {
            readingPing = true
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let ping = Self.measurePingMs()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.readingPing = false
                    self.mutate { $0.pingMs = ping }
                }
            }
        }
    }

    func runQuickSpeedTest() {
        guard !snapshot.isRunningSpeedTest else { return }
        mutate { $0.isRunningSpeedTest = true }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // Download 10MB test payload from Cloudflare speed endpoint
            guard let url = URL(string: "https://speed.cloudflare.com/__down?bytes=10000000") else { return }
            let start = Date()
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 10
            let session = URLSession(configuration: config)
            let sem = DispatchSemaphore(value: 0)
            var mbps: Double? = nil

            let task = session.dataTask(with: url) { data, _, _ in
                let elapsed = Date().timeIntervalSince(start)
                if let bytes = data?.count, bytes > 0, elapsed > 0 {
                    mbps = (Double(bytes) * 8.0) / (elapsed * 1_000_000.0)
                }
                sem.signal()
            }
            task.resume()
            _ = sem.wait(timeout: .now() + 12)

            DispatchQueue.main.async {
                self?.mutate {
                    $0.lastSpeedTestMbps = mbps
                    $0.isRunningSpeedTest = false
                }
            }
        }
    }

    private func readCPU() -> (total: Double, user: Double, system: Double, idle: Double)? {
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        var info = host_cpu_load_info()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &size)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        defer { prevCPUInfo = info }
        guard let prev = prevCPUInfo else { return nil }

        let userDiff = Double(info.cpu_ticks.0 - prev.cpu_ticks.0)
        let sysDiff = Double(info.cpu_ticks.1 - prev.cpu_ticks.1)
        let idleDiff = Double(info.cpu_ticks.2 - prev.cpu_ticks.2)
        let niceDiff = Double(info.cpu_ticks.3 - prev.cpu_ticks.3)
        let totalTicks = userDiff + sysDiff + idleDiff + niceDiff
        guard totalTicks > 0 else { return nil }

        let userPct = ((userDiff + niceDiff) / totalTicks) * 100.0
        let sysPct = (sysDiff / totalTicks) * 100.0
        let idlePct = (idleDiff / totalTicks) * 100.0
        return (min(100, userPct + sysPct), userPct, sysPct, idlePct)
    }

    private func readRAM(into s: inout SystemSnapshot) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let res = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard res == KERN_SUCCESS else { return }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let ps = Double(pageSize)
        let gb = 1_073_741_824.0

        // Same split as Activity Monitor: file cache is not counted as used.
        let internalPages = Double(stats.internal_page_count)
        let purgeable = Double(stats.purgeable_count)
        s.ramAppGB = max(0, internalPages - purgeable) * ps / gb
        s.ramWiredGB = Double(stats.wire_count) * ps / gb
        s.ramCompressedGB = Double(stats.compressor_page_count) * ps / gb
        s.ramCachedGB = (Double(stats.external_page_count) + purgeable) * ps / gb
        let used = s.ramAppGB + s.ramWiredGB + s.ramCompressedGB
        s.ramUsedGB = used

        var level: Int32 = 1
        var levelSize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &levelSize, nil, 0) == 0 {
            s.memoryPressure = level
        }
        s.ramPercent = min(100, (used / s.ramTotalGB) * 100.0)
    }

    private func readBattery(into s: inout SystemSnapshot) {
        guard let snap = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snap)?.takeRetainedValue() as? [CFTypeRef],
              let first = sources.first,
              let desc = IOPSGetPowerSourceDescription(snap, first)?.takeUnretainedValue() as? [String: Any] else {
            return
        }
        if let cap = desc[kIOPSCurrentCapacityKey] as? Int {
            s.batteryPercent = cap
        }
        s.isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
        let state = desc[kIOPSPowerSourceStateKey] as? String
        s.isPluggedIn = (state == kIOPSACPowerValue)
    }

    private func readDisk(into s: inout SystemSnapshot) {
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: "/"),
           let total = attrs[.systemSize] as? NSNumber,
           let free = attrs[.systemFreeSize] as? NSNumber {
            let gb = 1_000_000_000.0
            s.diskTotalGB = total.doubleValue / gb
            s.diskFreeGB = free.doubleValue / gb
            s.diskUsedGB = max(0, s.diskTotalGB - s.diskFreeGB)
        }
    }

    private func readNetwork(into s: inout SystemSnapshot) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return }
        defer { freeifaddrs(ifaddr) }

        // The kernel counters are 32 bit and wrap, so sum and subtract modulo 2^32.
        var rxBytes: UInt32 = 0
        var txBytes: UInt32 = 0

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            // Physical interfaces only: VPN tunnels (utun) would count the same traffic twice.
            let isPhysical = String(cString: current.pointee.ifa_name).hasPrefix("en")
            if isUp && isPhysical, current.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
               let data = current.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                rxBytes &+= data.pointee.ifi_ibytes
                txBytes &+= data.pointee.ifi_obytes
            }
            ptr = current.pointee.ifa_next
        }

        let now = Date()
        if let prev = prevNetBytes {
            let dt = now.timeIntervalSince(prev.time)
            if dt > 0 {
                let rxDiff = rxBytes &- prev.rx
                let txDiff = txBytes &- prev.tx
                // A huge difference means an interface went away, not real traffic.
                let dRx = rxDiff < UInt32.max / 2 ? Double(rxDiff) : 0
                let dTx = txDiff < UInt32.max / 2 ? Double(txDiff) : 0
                s.netDownKBps = (dRx / 1024.0) / dt
                s.netUpKBps = (dTx / 1024.0) / dt
            }
        }
        prevNetBytes = (rxBytes, txBytes, now)
    }

    private func readBootTime() -> Date {
        var tv = timeval()
        var size = MemoryLayout<timeval>.stride
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        if sysctl(&mib, 2, &tv, &size, nil, 0) == 0 {
            return Date(timeIntervalSince1970: Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000.0)
        }
        return Date()
    }

    private func formatUptime(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let mins = (total % 3600) / 60
        if days > 0 { return "\(days)g \(hours)h \(mins)m" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }

    private static func readProcessesAndAI(detailed: Bool) -> (apps: [AppUsage], aiProcs: [ProcessUsage]) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-Axo", "pid,%cpu,rss,comm"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard let output = String(data: data, encoding: .utf8) else { return ([], []) }

            let aiKeywords = ["ollama", "llama", "comfy", "lmstudio", "lm studio", "mlx", "vllm", "whisper", "diffusion", "kobold"]
            let protected = detailed ? AppGrouping.protectedFootprints() : [:]
            var all: [ProcessUsage] = []
            var ai: [ProcessUsage] = []

            for line in output.split(separator: "\n").dropFirst() {
                let parts = line.trimmingCharacters(in: .whitespaces).split(maxSplits: 3, whereSeparator: { $0.isWhitespace })
                if parts.count == 4,
                   let pid = Int32(parts[0]),
                   let cpu = Double(parts[1].replacingOccurrences(of: ",", with: ".")),
                   let rssKB = Double(parts[2]) {
                    var rawCmd = String(parts[3])
                    let name = URL(fileURLWithPath: rawCmd).lastPathComponent
                    // Some programs rename themselves: keep that name, but find where they really live.
                    if !rawCmd.hasPrefix("/") { rawCmd = AppGrouping.executablePath(pid: pid) ?? rawCmd }
                    let item = ProcessUsage(
                        id: pid, name: name, path: rawCmd, cpuPercent: cpu,
                        memoryMB: AppGrouping.footprintMB(pid: pid) ?? protected[pid] ?? rssKB / 1024.0)
                    all.append(item)

                    let lower = rawCmd.lowercased()
                    if aiKeywords.contains(where: { lower.contains($0) }) {
                        ai.append(item)
                    }
                }
            }

            return (AppGrouping.group(all), ai.sorted { $0.memoryMB > $1.memoryMB })
        } catch {
            return ([], [])
        }
    }

    private static func queryOllamaLoadedModels() -> [String] {
        guard let url = URL(string: "http://127.0.0.1:11434/api/ps") else { return [] }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 0.35
        let session = URLSession(configuration: config)
        let sem = DispatchSemaphore(value: 0)
        var models: [String] = []

        let task = session.dataTask(with: url) { data, _, _ in
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let list = json["models"] as? [[String: Any]] {
                for m in list {
                    if let name = m["name"] as? String {
                        let vramBytes = (m["size_vram"] as? NSNumber)?.doubleValue ?? 0
                        let sizeGB = vramBytes / 1_073_741_824.0
                        if sizeGB > 0.1 {
                            models.append(String(format: "%@ (%.1f GB VRAM)", name, sizeGB))
                        } else {
                            models.append(name)
                        }
                    }
                }
            }
            sem.signal()
        }
        task.resume()
        _ = sem.wait(timeout: .now() + 0.45)
        return models
    }

    private static func measurePingMs() -> Double? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/sbin/ping")
        proc.arguments = ["-c", "1", "-W", "1000", "1.1.1.1"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0,
                  let out = String(data: data, encoding: .utf8),
                  let range = out.range(of: "time=") else { return nil }
            let after = out[range.upperBound...]
            let numStr = after.prefix { $0.isNumber || $0 == "." }
            return Double(numStr)
        } catch {
            return nil
        }
    }
}
