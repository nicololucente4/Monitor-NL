import SwiftUI
import AppKit

@main
enum MonitorNLMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    private let monitor = SystemMonitor()
    private let debugger = CrashDebugger()
    private var statusItem: NSStatusItem!
    private var popover: NSPopover?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            "bar_cpu": true, "bar_gpu": true, "bar_ram": true, "bar_net": true,
            "bar_ai": true, "bar_fans": false, "bar_topapp": false, "bar_graphs": true
        ])

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "MacPulseStatus"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.imagePosition = .imageOnly

        monitor.onUpdate = { [weak self] in self?.redrawStatusItem() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(redrawStatusItem),
            name: UserDefaults.didChangeNotification, object: nil)

        monitor.start()
        openDashboard()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openDashboard()
        return false
    }

    @objc private func redrawStatusItem() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.redrawStatusItem() }
            return
        }
        statusItem.button?.image = StatusBarRenderer.image(monitor: monitor, crashed: debugger.lastBootWasCrash)
    }

    @objc private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = statusItem.button else { return }
        let p = NSPopover()
        p.behavior = .transient
        p.appearance = NSAppearance(named: .darkAqua)
        p.delegate = self
        p.contentViewController = NSHostingController(
            rootView: MenuBarView(monitor: monitor, debugger: debugger) { [weak self] in
                self?.popover?.performClose(nil)
                self?.openDashboard()
                NSApp.activate(ignoringOtherApps: true)
            })
        popover = p
        p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        p.contentViewController?.view.window?.makeKey()
        refreshVisibility()
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
        refreshVisibility()
    }

    private func openDashboard() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            w.title = "Monitor NL"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 920, height: 620)
            w.contentViewController = NSHostingController(
                rootView: ContentView(monitor: monitor, debugger: debugger)
                    .frame(minWidth: 920, minHeight: 620))
            w.setContentSize(NSSize(width: 1000, height: 700))
            w.center()
            w.setFrameAutosaveName("MacPulseDashboard")
            w.delegate = self
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        refreshVisibility()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        refreshVisibility()
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { refreshVisibility() }

    private func refreshVisibility() {
        let dashboardVisible = window?.occlusionState.contains(.visible) ?? false
        monitor.uiVisible = dashboardVisible || (popover?.isShown ?? false)
    }
}

/// Draws the whole menu bar item as one small image: caption over value, mini graph beside it.
enum StatusBarRenderer {
    private static let height: CGFloat = 22
    private static let gap: CGFloat = 7

    /// macOS hides items that do not fit beside the notch, so the item shrinks to stay under this.
    private static var widthBudget: CGFloat {
        NSScreen.screens.contains { $0.safeAreaInsets.top > 0 } ? 166 : 320
    }

    /// From richest to most compact.
    private struct Layout {
        var graphWidth: CGFloat
        var networkGraph: Bool
        static let all = [
            Layout(graphWidth: 20, networkGraph: true),
            Layout(graphWidth: 16, networkGraph: true),
            Layout(graphWidth: 16, networkGraph: false),
            Layout(graphWidth: 12, networkGraph: false),
            Layout(graphWidth: 0, networkGraph: false)
        ]
    }
    private static let captionFont = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
    private static let netFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)

    private enum Graph {
        case none
        case line([Double], max: Double, width: CGFloat)
        case level(Double)
    }

    private struct Slot {
        var top: String
        var bottom: String
        var textWidth: CGFloat
        var accent: Accent
        var graph: Graph = .none
        var isNetwork = false
        var alert = false

        var graphSpace: CGFloat {
            switch graph {
            case .none: return 0
            case .line(_, _, let width): return width + 2
            case .level: return 6
            }
        }
        var width: CGFloat { textWidth + graphSpace }
    }

    private enum Accent {
        case purple, lime, blue, emerald

        // Darker variants keep the lines readable on a light menu bar.
        func color(dark: Bool) -> NSColor {
            switch self {
            case .purple: return dark ? NSColor(srgbRed: 0.72, green: 0.30, blue: 1.00, alpha: 1) : NSColor(srgbRed: 0.48, green: 0.14, blue: 0.75, alpha: 1)
            case .lime: return dark ? NSColor(srgbRed: 0.10, green: 0.78, blue: 1.00, alpha: 1) : NSColor(srgbRed: 0.00, green: 0.46, blue: 0.72, alpha: 1)
            case .blue: return dark ? NSColor(srgbRed: 0.25, green: 0.65, blue: 1.00, alpha: 1) : NSColor(srgbRed: 0.08, green: 0.36, blue: 0.80, alpha: 1)
            case .emerald: return dark ? NSColor(srgbRed: 0.11, green: 0.90, blue: 0.46, alpha: 1) : NSColor(srgbRed: 0.04, green: 0.50, blue: 0.24, alpha: 1)
            }
        }
    }

    static func image(monitor: SystemMonitor, crashed: Bool) -> NSImage {
        let dotSpace: CGFloat = crashed ? 8 : 0
        let graphs = UserDefaults.standard.bool(forKey: "bar_graphs")
        let budget = widthBudget - dotSpace
        var slots: [Slot] = []
        var content: CGFloat = 0
        for layout in graphs ? Layout.all : Array(Layout.all.suffix(1)) {
            slots = makeSlots(monitor, layout)
            content = slots.reduce(0) { $0 + $1.width } + gap * CGFloat(max(slots.count - 1, 0))
            if content <= budget { break }
        }
        let width = slots.isEmpty ? 18 + dotSpace : content + dotSpace

        let image = NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { _ in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            var x: CGFloat = 0
            if slots.isEmpty {
                drawLine([20, 35, 25, 80, 40, 55], max: 100, in: NSRect(x: 0, y: 5, width: 18, height: 12), color: .labelColor)
                x = 18
            }
            for (i, slot) in slots.enumerated() {
                draw(slot, at: x, dark: dark)
                x += slot.width + (i < slots.count - 1 ? gap : 0)
            }
            if crashed {
                NSColor.systemOrange.setFill()
                NSBezierPath(ovalIn: NSRect(x: x + 4, y: 14, width: 4, height: 4)).fill()
            }
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = slots.isEmpty
            ? "Monitor NL" : slots.map { "\($0.top) \($0.bottom)" }.joined(separator: ", ")
        return image
    }

    private static func makeSlots(_ m: SystemMonitor, _ layout: Layout) -> [Slot] {
        let d = UserDefaults.standard
        let s = m.snapshot
        let graphs = layout.graphWidth > 0
        var slots: [Slot] = []

        func percent(_ name: String, _ value: Double, _ accent: Accent, _ graph: Graph) {
            slots.append(Slot(top: name, bottom: "\(Int(value.rounded()))%", textWidth: value >= 99.5 ? 30 : 24,
                              accent: accent, graph: graphs ? graph : .none, alert: value >= 90))
        }
        if d.bool(forKey: "bar_cpu") {
            percent("CPU", s.cpuTotal, .purple, .line(Array(m.cpuHistory.suffix(20)), max: 100, width: layout.graphWidth))
        }
        if d.bool(forKey: "bar_gpu") {
            percent("GPU", s.gpu.deviceUtilization, .lime, .line(Array(m.gpuHistory.suffix(20)), max: 100, width: layout.graphWidth))
        }
        if d.bool(forKey: "bar_ram") {
            percent("RAM", s.ramPercent, .blue, .level(s.ramPercent))
        }
        if d.bool(forKey: "bar_net") {
            let recent = Array(m.netHistory.suffix(20))
            slots.append(Slot(top: "↓" + formatCompactSpeed(s.netDownKBps), bottom: "↑" + formatCompactSpeed(s.netUpKBps),
                              textWidth: 28, accent: .emerald,
                              graph: layout.networkGraph ? .line(recent, max: max(recent.max() ?? 0, 100), width: layout.graphWidth) : .none, isNetwork: true))
        }
        if d.bool(forKey: "bar_fans"), let rpm = s.fans.map(\.currentRPM).max() {
            slots.append(Slot(top: "FAN", bottom: "\(rpm)", textWidth: 28, accent: .blue))
        }
        // An idle Ollama server is not worth menu bar space: show AI only with something loaded.
        let ai = s.aiStatus
        if d.bool(forKey: "bar_ai"), ai.isGenerating || !ai.loadedOllamaModels.isEmpty || ai.totalRAMGB > 1 {
            slots.append(Slot(top: ai.isGenerating ? "AI ●" : "AI", bottom: String(format: "%.0fG", ai.totalRAMGB),
                              textWidth: 24, accent: .lime))
        }
        if d.bool(forKey: "bar_topapp"), let top = s.apps.max(by: { $0.cpuPercent < $1.cpuPercent }) {
            slots.append(Slot(top: String(top.name.prefix(9)), bottom: "\(Int(top.cpuPercent.rounded()))%",
                              textWidth: 42, accent: .purple))
        }
        return slots
    }

    private static func draw(_ slot: Slot, at x: CGFloat, dark: Bool) {
        let accent = slot.accent.color(dark: dark)
        if slot.isNetwork {
            text(slot.top, netFont, .labelColor, x: x, y: 11)
            text(slot.bottom, netFont, .secondaryLabelColor, x: x, y: 1)
        } else {
            text(slot.top, captionFont, .secondaryLabelColor, x: x, y: 12)
            text(slot.bottom, valueFont, slot.alert ? .systemRed : .labelColor, x: x, y: 0.5)
        }

        let gx = x + slot.textWidth + 2
        switch slot.graph {
        case .none:
            break
        case .line(let values, let maximum, let graphWidth):
            drawLine(values, max: maximum, in: NSRect(x: gx, y: 4, width: graphWidth, height: 14), color: accent)
        case .level(let value):
            let track = NSRect(x: gx, y: 4, width: 4, height: 14)
            accent.withAlphaComponent(0.25).setFill()
            track.fill()
            accent.setFill()
            NSRect(x: gx, y: 4, width: 4, height: 14 * CGFloat(min(max(value, 0), 100) / 100)).fill()
        }
    }

    private static func text(_ string: String, _ font: NSFont, _ color: NSColor, x: CGFloat, y: CGFloat) {
        (string as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color])
    }

    private static func drawLine(_ values: [Double], max maximum: Double, in rect: NSRect, color: NSColor) {
        color.withAlphaComponent(0.3).setFill()
        NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 0.5).fill()
        guard values.count > 1 else { return }

        // Newest sample sits on the right edge; the line grows leftwards until the window is full.
        let step = rect.width / 19
        let startX = rect.maxX - step * CGFloat(values.count - 1)
        let line = NSBezierPath()
        for (i, v) in values.enumerated() {
            let ratio = CGFloat(min(max(v / maximum, 0), 1))
            let point = NSPoint(x: startX + step * CGFloat(i), y: rect.minY + 0.5 + (rect.height - 1) * ratio)
            if i == 0 { line.move(to: point) } else { line.line(to: point) }
        }
        let fill = line.copy() as! NSBezierPath
        fill.line(to: NSPoint(x: rect.maxX, y: rect.minY))
        fill.line(to: NSPoint(x: startX, y: rect.minY))
        fill.close()
        color.withAlphaComponent(0.22).setFill()
        fill.fill()
        color.setStroke()
        line.lineWidth = 1
        line.lineJoinStyle = .round
        line.stroke()
    }
}
