import SwiftUI

enum Monera {
    // Palette adattata all'icona neon Monitor NL
    static let bg = Color(red: 0.024, green: 0.035, blue: 0.075)           // #060913
    static let sidebar = Color(red: 0.016, green: 0.027, blue: 0.059)      // #04070F
    static let card = Color(red: 0.047, green: 0.071, blue: 0.133)         // #0C1222
    static let cardElevated = Color(red: 0.075, green: 0.106, blue: 0.188) // #131B30
    static let border = Color(red: 0.25, green: 0.75, blue: 1.00).opacity(0.14)
    static let textPrimary = Color.white.opacity(0.95)
    static let textSecondary = Color(red: 0.49, green: 0.55, blue: 0.66)   // #7E8DA8

    // Accenti Neon (ciano, viola-magenta, verde, rosso)
    static let lime = Color(red: 0.10, green: 0.78, blue: 1.00)            // #19C8FF (ciano neon)
    static let purple = Color(red: 0.72, green: 0.30, blue: 1.00)          // #B84DFF (viola neon)
    static let purpleDeep = Color(red: 0.36, green: 0.14, blue: 0.62)
    static let emerald = Color(red: 0.11, green: 0.90, blue: 0.46)         // #1CE576 (verde neon)
    static let crimson = Color(red: 1.00, green: 0.30, blue: 0.43)         // #FF4D6D
}

struct MoneraCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .background(Monera.card)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Monera.border, lineWidth: 1)
            )
    }
}

struct MoneraPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}

/// Load history on a fixed 0-100% scale, as a trend line or slim square bars.
struct MoneraLoadChart: View {
    let values: [Double]
    let accent: Color
    let bars: Bool
    private let capacity = 60

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .trailing) {
                Text("100%")
                Spacer()
                Text("50%")
                Spacer()
                Text("0%")
            }
            .font(.system(size: 9, design: .monospaced))
            .foregroundColor(Monera.textSecondary)
            .frame(width: 30, alignment: .trailing)

            Canvas { ctx, size in
                let top: CGFloat = 6
                let plotH = size.height - top * 2
                func y(_ v: Double) -> CGFloat { top + plotH * (1 - CGFloat(min(max(v, 0), 100) / 100)) }

                for level in [0.0, 25, 50, 75, 100] {
                    var grid = Path()
                    grid.move(to: CGPoint(x: 0, y: y(level)))
                    grid.addLine(to: CGPoint(x: size.width, y: y(level)))
                    ctx.stroke(grid, with: .color(.white.opacity(0.07)), lineWidth: 1)
                }

                let samples = Array(values.suffix(capacity))
                guard samples.count > 1 else { return }

                if bars {
                    let slot = size.width / CGFloat(capacity)
                    let start = size.width - slot * CGFloat(samples.count)
                    for (i, v) in samples.enumerated() {
                        let h = max(1, y(0) - y(v))
                        let rect = CGRect(x: start + slot * CGFloat(i), y: y(0) - h, width: max(2, slot - 2), height: h)
                        ctx.fill(Path(rect), with: .color(accent.opacity(i == samples.count - 1 ? 1 : 0.6)))
                    }
                } else {
                    let step = size.width / CGFloat(capacity - 1)
                    let start = size.width - step * CGFloat(samples.count - 1)
                    var line = Path()
                    for (i, v) in samples.enumerated() {
                        let point = CGPoint(x: start + step * CGFloat(i), y: y(v))
                        if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
                    }
                    var area = line
                    area.addLine(to: CGPoint(x: size.width, y: y(0)))
                    area.addLine(to: CGPoint(x: start, y: y(0)))
                    area.closeSubpath()
                    ctx.fill(area, with: .linearGradient(
                        Gradient(colors: [accent.opacity(0.30), accent.opacity(0.02)]),
                        startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: y(0))))
                    ctx.stroke(line, with: .color(accent), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                }
            }
        }
    }
}

/// Memory split as a ring; the empty part of the track is free memory.
struct MoneraMemoryDonut: View {
    let appGB: Double
    let wiredGB: Double
    let compressedGB: Double
    let cachedGB: Double
    let totalGB: Double

    private func slice(from start: Double, _ gb: Double, _ color: Color) -> some View {
        Circle()
            .trim(from: min(start / totalGB, 1), to: min((start + gb) / totalGB, 1))
            .stroke(color, style: StrokeStyle(lineWidth: 16, lineCap: .butt))
            .rotationEffect(.degrees(-90))
    }

    var body: some View {
        let used = appGB + wiredGB + compressedGB
        ZStack {
            Circle().stroke(Color.white.opacity(0.05), lineWidth: 16)
            slice(from: 0, appGB, Monera.lime)
            slice(from: appGB, wiredGB, Monera.purple)
            slice(from: appGB + wiredGB, compressedGB, .white.opacity(0.45))
            slice(from: used, cachedGB, .white.opacity(0.18))
            VStack(spacing: 2) {
                Text(String(format: "%.0f%%", used / totalGB * 100))
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundColor(Monera.textPrimary)
                    .monospacedDigit()
                Text("in uso")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(Monera.textSecondary)
            }
        }
    }
}
