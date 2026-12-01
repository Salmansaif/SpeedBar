import SwiftUI

/// Minimal 270° speedometer with a glowing gradient arc and a log-like scale.
struct GaugeView: View {
    var value: Double              // Mbps
    var scale: GaugeScale
    var unit: SpeedUnit
    var colors: [Color]
    var active: Bool

    private let sweep = 0.75       // 270°
    private let lineWidth: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let radius = size / 2 - lineWidth / 2
            let fraction = Self.fraction(for: value, marks: scale.marks)

            ZStack {
                // Track
                Circle()
                    .inset(by: lineWidth / 2)
                    .trim(from: 0, to: sweep)
                    .stroke(.primary.opacity(0.08), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(135))

                // Fine ticks
                ForEach(0..<41) { i in
                    let t = Double(i) / 40
                    Capsule()
                        .fill(.primary.opacity(t <= fraction && active ? 0.35 : 0.12))
                        .frame(width: 1.5, height: i % 5 == 0 ? 7 : 4)
                        .offset(y: -(radius - lineWidth - 4))
                        .rotationEffect(.degrees(-135 + 270 * t))
                }

                // Glow
                arc(fraction)
                    .blur(radius: 10)
                    .opacity(active ? 0.75 : 0.0)

                // Fill
                arc(fraction)

                // Knob
                Circle()
                    .fill(.white)
                    .frame(width: lineWidth - 4, height: lineWidth - 4)
                    .shadow(color: (colors.last ?? .white).opacity(0.9), radius: 6)
                    .offset(y: -radius)
                    .rotationEffect(.degrees(-135 + 270 * fraction))
                    .opacity(fraction > 0.002 ? 1 : 0)

                // Scale labels
                ForEach(Array(scale.marks.enumerated()), id: \.offset) { idx, mark in
                    let t = Double(idx) / Double(scale.marks.count - 1)
                    let angle = Angle.degrees(-135 + 270 * t - 90)
                    let r = radius - lineWidth - 18
                    Text(Self.label(mark, unit: unit))
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(t <= fraction + 0.0001 && active ? .primary : .tertiary)
                        .position(x: size / 2 + cos(angle.radians) * r,
                                  y: size / 2 + sin(angle.radians) * r)
                }
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.smooth(duration: 0.35), value: fraction)
            .animation(.smooth(duration: 0.5), value: colors)
        }
    }

    private func arc(_ fraction: Double) -> some View {
        Circle()
            .inset(by: lineWidth / 2)
            .trim(from: 0, to: sweep * fraction)
            .stroke(
                AngularGradient(colors: colors, center: .center,
                                startAngle: .degrees(0), endAngle: .degrees(270)),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
            )
            .rotationEffect(.degrees(135))
    }

    /// Maps a value to 0…1 with equal angular spacing between marks.
    static func fraction(for value: Double, marks: [Double]) -> Double {
        guard value > 0, marks.count > 1 else { return 0 }
        if value >= marks.last! { return 1 }
        let step = 1 / Double(marks.count - 1)
        for i in 1..<marks.count where value <= marks[i] {
            let lo = marks[i - 1], hi = marks[i]
            return step * (Double(i - 1) + (value - lo) / (hi - lo))
        }
        return 1
    }

    static func label(_ mbps: Double, unit: SpeedUnit) -> String {
        let v = unit.convert(mbps)
        if v >= 1000 { return v.truncatingRemainder(dividingBy: 1000) == 0 ? "\(Int(v / 1000))k" : String(format: "%.1fk", v / 1000) }
        if v == v.rounded() { return "\(Int(v))" }
        return Self.compact.string(from: NSNumber(value: v)) ?? "\(v)"
    }

    private static let compact: NumberFormatter = {
        let f = NumberFormatter()
        f.usesSignificantDigits = true
        f.maximumSignificantDigits = 2
        return f
    }()
}
