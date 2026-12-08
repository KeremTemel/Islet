import SwiftUI

/// Extra lines some faces show (the dashboard face lays them out itself).
struct StandbyInfo {
    var weather: String?
    var weatherSymbol: String?
    var battery: String?
    var charging = false
}

/// One clock face at one moment. `unit` is the screen's size divided into a 16×9 grid.
struct StandbyFaceView: View {
    let face: StandbyFace
    let date: Date
    let style: StandbyStyle
    let unit: CGFloat
    var info = StandbyInfo()

    private var parts: (hour: String, minute: String, second: String) { StandbyClock.parts(date, use24h: style.use24h) }

    var body: some View {
        switch face {
        case .bold: digital(size: 4.3, weight: .heavy, design: .rounded, tracking: -0.04)
        case .thin: digital(size: 4.6, weight: .ultraLight, design: .default, tracking: 0.02)
        case .serif: serif
        case .stacked: stacked
        case .flip: flip
        case .segment: segment
        case .matrix: matrix
        case .analog: AnalogClock(date: date, ink: style.ink, accent: style.accent, minimal: false, seconds: style.seconds)
            .frame(width: unit * 6.6, height: unit * 6.6)
        case .dots: AnalogClock(date: date, ink: style.ink, accent: style.accent, minimal: true, seconds: style.seconds)
            .frame(width: unit * 6.6, height: unit * 6.6)
        case .rings: rings
        case .words: words
        case .dashboard: dashboard
        }
    }

    // MARK: Digital

    private func digital(size: CGFloat, weight: Font.Weight, design: Font.Design, tracking: CGFloat) -> some View {
        let p = parts
        let font = Font.system(size: unit * size, weight: style.weight.resolve(weight), design: design)
        return HStack(alignment: .firstTextBaseline, spacing: unit * 0.1) {
            Text("\(p.hour):\(p.minute)")
                .font(font)
                .tracking(unit * size * tracking)
                .monospacedDigit()
                .contentTransition(.numericText())
            if style.seconds {
                Text(p.second)
                    .font(.system(size: unit * size * 0.32, weight: style.weight.resolve(weight), design: design))
                    .monospacedDigit()
                    .opacity(0.6)
            }
        }
        .foregroundStyle(style.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.3)
    }

    private var serif: some View {
        let p = parts
        return VStack(spacing: -unit * 0.4) {
            HStack(alignment: .firstTextBaseline, spacing: unit * 0.15) {
                Text(p.hour)
                    .font(.system(size: unit * 4.4, weight: style.weight.resolve(.regular), design: .serif))
                Text(p.minute)
                    .font(.system(size: unit * 4.4, weight: style.weight.resolve(.regular), design: .serif).italic())
                    .opacity(0.85)
            }
            .monospacedDigit()
            Text(StandbyClock.weekday(date).uppercased())
                .font(.system(size: unit * 0.38, weight: .medium, design: .serif))
                .tracking(unit * 0.25)
                .opacity(0.7)
                .padding(.top, unit * 0.5)
        }
        .foregroundStyle(style.ink)
    }

    private var stacked: some View {
        let p = parts
        return VStack(spacing: -unit * 1.1) {
            Text(p.hour)
            Text(p.minute).opacity(0.62)
        }
        .font(.system(size: unit * 3.9, weight: style.weight.resolve(.bold), design: .rounded))
        .monospacedDigit()
        .foregroundStyle(style.ink)
    }

    // MARK: Flip

    private var flip: some View {
        let p = parts
        let previous = StandbyClock.parts(date.addingTimeInterval(-60), use24h: style.use24h)
        let second = Calendar.current.component(.second, from: date)
        let fraction = date.timeIntervalSince1970 - floor(date.timeIntervalSince1970)
        // Each card turns over during the first 0.6 s after its value changes.
        let minuteProgress = second == 0 ? min(1, fraction / 0.6) : 1
        let prevSecond = StandbyClock.parts(date.addingTimeInterval(-1), use24h: style.use24h).second
        let cardSize = CGSize(width: unit * 3.1, height: unit * 3.7)
        return HStack(spacing: unit * 0.35) {
            FlipCard(current: p.hour, previous: previous.hour, progress: p.hour == previous.hour ? 1 : minuteProgress,
                     size: cardSize, ink: style.ink, weight: style.weight.resolve(.bold))
            FlipCard(current: p.minute, previous: previous.minute, progress: minuteProgress,
                     size: cardSize, ink: style.ink, weight: style.weight.resolve(.bold))
            if style.seconds {
                FlipCard(current: p.second, previous: prevSecond, progress: min(1, fraction / 0.45),
                         size: CGSize(width: cardSize.width * 0.55, height: cardSize.height * 0.55), ink: style.ink,
                         weight: style.weight.resolve(.bold))
                    .frame(height: cardSize.height, alignment: .bottom)
            }
        }
    }

    // MARK: LED and dot matrix

    private var segment: some View {
        let p = parts
        let text = "\(p.hour):\(p.minute)" + (style.seconds ? ":\(p.second)" : "")
        let height = unit * (style.seconds ? 2.8 : 3.6)
        let blink = Calendar.current.component(.second, from: date) % 2 == 0
        return HStack(spacing: height * 0.16) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                if ch == ":" {
                    SegmentColon(on: blink || style.seconds, ink: style.ink).frame(width: height * 0.16, height: height)
                } else {
                    SevenSegment(digit: Int(String(ch)) ?? 0, ink: style.ink).frame(width: height * 0.55, height: height)
                }
            }
        }
    }

    private var matrix: some View {
        let p = parts
        let text = "\(p.hour):\(p.minute)" + (style.seconds ? ":\(p.second)" : "")
        let dot = unit * (style.seconds ? 0.27 : 0.36)
        return HStack(spacing: dot * 1.3) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                DotMatrixGlyph(char: ch, dot: dot, ink: style.ink)
            }
        }
    }

    // MARK: Rings

    private var rings: some View {
        let c = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let s = Double(c.second ?? 0) + Double(c.nanosecond ?? 0) / 1e9
        let m = Double(c.minute ?? 0) + s / 60
        let h = Double((c.hour ?? 0) % 12) + m / 60
        let size = unit * 6.4
        let p = parts
        return ZStack {
            ring(fraction: h / 12, diameter: size, width: unit * 0.34, color: style.accent)
            ring(fraction: m / 60, diameter: size - unit * 1.0, width: unit * 0.3, color: style.ink)
            if style.seconds {
                ring(fraction: s / 60, diameter: size - unit * 1.9, width: unit * 0.16, color: style.ink.opacity(0.55))
            }
            VStack(spacing: 0) {
                Text("\(p.hour):\(p.minute)")
                    .font(.system(size: unit * 1.35, weight: style.weight.resolve(.semibold), design: .rounded))
                    .monospacedDigit()
                Text(StandbyClock.weekday(date))
                    .font(.system(size: unit * 0.3, weight: .medium))
                    .opacity(0.65)
            }
            .foregroundStyle(style.ink)
        }
        .frame(width: size, height: size)
    }

    private func ring(fraction: Double, diameter: CGFloat, width: CGFloat, color: Color) -> some View {
        ZStack {
            Circle().stroke(color.opacity(0.14), lineWidth: width)
            Circle()
                .trim(from: 0, to: max(0.001, fraction))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: diameter, height: diameter)
    }

    // MARK: Words

    private var words: some View {
        let lines = StandbyClock.words(date)
        let p = parts
        return VStack(alignment: .leading, spacing: unit * 0.02) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(.system(size: unit * (index == 0 ? 0.75 : 1.55), weight: style.weight.resolve(index == 1 ? .heavy : .light),
                                  design: .rounded))
                    .opacity(index == 0 ? 0.6 : 1)
            }
            Text("\(p.hour):\(p.minute)")
                .font(.system(size: unit * 0.4, weight: .medium, design: .rounded))
                .monospacedDigit()
                .opacity(0.5)
                .padding(.top, unit * 0.3)
        }
        .foregroundStyle(style.ink)
        .frame(maxWidth: unit * 12, alignment: .leading)
    }

    // MARK: Dashboard

    private var dashboard: some View {
        let p = parts
        let day = Calendar.current.component(.day, from: date)
        return HStack(alignment: .center, spacing: unit * 0.9) {
            VStack(alignment: .leading, spacing: -unit * 0.7) {
                Text(p.hour)
                Text(p.minute).opacity(0.7)
            }
            .font(.system(size: unit * 3.4, weight: style.weight.resolve(.heavy), design: .rounded))
            .monospacedDigit()
            Rectangle().fill(style.ink.opacity(0.25)).frame(width: max(1, unit * 0.03), height: unit * 4.4)
            VStack(alignment: .leading, spacing: unit * 0.18) {
                Text(StandbyClock.weekday(date).uppercased())
                    .font(.system(size: unit * 0.36, weight: .bold))
                    .tracking(unit * 0.08)
                    .foregroundStyle(style.accent)
                Text("\(day)")
                    .font(.system(size: unit * 2.1, weight: .bold, design: .rounded))
                Text(StandbyClock.month(date))
                    .font(.system(size: unit * 0.42, weight: .medium))
                    .opacity(0.7)
                if let weather = info.weather {
                    Label(weather, systemImage: info.weatherSymbol ?? "cloud")
                        .font(.system(size: unit * 0.42, weight: .semibold))
                        .padding(.top, unit * 0.2)
                }
                if let battery = info.battery {
                    Label(battery, systemImage: info.charging ? "bolt.fill" : "battery.75percent")
                        .font(.system(size: unit * 0.34, weight: .medium))
                        .opacity(0.7)
                }
            }
        }
        .foregroundStyle(style.ink)
    }
}

// MARK: - Pieces

struct AnalogClock: View {
    let date: Date
    let ink: Color
    let accent: Color
    let minimal: Bool
    let seconds: Bool

    var body: some View {
        Canvas { c, size in
            let r = min(size.width, size.height) / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let comps = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
            let s = Double(comps.second ?? 0) + Double(comps.nanosecond ?? 0) / 1e9
            let m = Double(comps.minute ?? 0) + s / 60
            let h = Double((comps.hour ?? 0) % 12) + m / 60

            func point(_ fraction: Double, _ length: CGFloat) -> CGPoint {
                let a = fraction * 2 * .pi - .pi / 2
                return CGPoint(x: center.x + cos(a) * length, y: center.y + sin(a) * length)
            }

            if !minimal {
                c.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                       with: .color(ink.opacity(0.06)))
                c.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                         with: .color(ink.opacity(0.25)), lineWidth: r * 0.012)
                for i in 0..<60 {
                    let major = i % 5 == 0
                    var tick = Path()
                    tick.move(to: point(Double(i) / 60, r * (major ? 0.84 : 0.9)))
                    tick.addLine(to: point(Double(i) / 60, r * 0.95))
                    c.stroke(tick, with: .color(ink.opacity(major ? 0.9 : 0.35)), style: StrokeStyle(lineWidth: r * (major ? 0.024 : 0.009), lineCap: .round))
                }
                for (n, f) in [(12, 0.0), (3, 0.25), (6, 0.5), (9, 0.75)] {
                    let text = Text("\(n)").font(.system(size: r * 0.16, weight: .semibold, design: .rounded)).foregroundColor(ink.opacity(0.85))
                    c.draw(text, at: point(f, r * 0.68))
                }
            } else {
                for i in 0..<12 {
                    let p = point(Double(i) / 12, r * 0.9)
                    let d = r * (i % 3 == 0 ? 0.06 : 0.035)
                    c.fill(Path(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)), with: .color(ink.opacity(0.8)))
                }
            }

            func hand(_ fraction: Double, _ length: CGFloat, _ width: CGFloat, _ color: Color) {
                var path = Path()
                path.move(to: point(fraction + 0.5, length * 0.12))
                path.addLine(to: point(fraction, length))
                c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            hand(h / 12, r * 0.52, r * (minimal ? 0.07 : 0.055), ink)
            hand(m / 60, r * 0.78, r * (minimal ? 0.045 : 0.035), ink)
            if seconds || minimal {
                hand(s / 60, r * 0.86, r * 0.012, accent)
            }
            let dot = r * 0.06
            c.fill(Path(ellipseIn: CGRect(x: center.x - dot / 2, y: center.y - dot / 2, width: dot, height: dot)), with: .color(accent))
        }
    }
}

/// A split-flap card: the top half of the new value, the bottom half of the old one, and a flap turning over.
struct FlipCard: View {
    let current: String
    let previous: String
    /// 0 = just changed, 1 = settled.
    let progress: Double
    let size: CGSize
    let ink: Color
    let weight: Font.Weight

    var body: some View {
        let p = max(0, min(1, progress))
        ZStack {
            half(current, top: true)
            half(p < 1 ? previous : current, top: false)
            if p < 0.5 {
                half(previous, top: true)
                    .rotation3DEffect(.degrees(-180 * p), axis: (1, 0, 0), anchor: .center, perspective: 0.45)
            } else if p < 1 {
                half(current, top: false)
                    .rotation3DEffect(.degrees(180 * (1 - p)), axis: (1, 0, 0), anchor: .center, perspective: 0.45)
            }
            Rectangle().fill(Color.black.opacity(0.55)).frame(height: max(1, size.height * 0.012))
        }
        .frame(width: size.width, height: size.height)
        .shadow(color: .black.opacity(0.35), radius: size.height * 0.04, y: size.height * 0.02)
    }

    private func half(_ text: String, top: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size.height * 0.08, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.09)], startPoint: .top, endPoint: .bottom))
            Text(text)
                .font(.system(size: min(size.height * 0.66, size.width * 0.6), weight: weight, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.horizontal, size.width * 0.04)
                .foregroundStyle(ink)
        }
        .frame(width: size.width, height: size.height)
        .mask(
            VStack(spacing: 0) {
                Rectangle().opacity(top ? 1 : 0)
                Rectangle().opacity(top ? 0 : 1)
            })
    }
}

/// A seven-segment digit; unlit segments stay faintly visible.
struct SevenSegment: View {
    let digit: Int
    let ink: Color

    private static let map: [[Bool]] = [
        // a, b, c, d, e, f, g
        [true, true, true, true, true, true, false], [false, true, true, false, false, false, false],
        [true, true, false, true, true, false, true], [true, true, true, true, false, false, true],
        [false, true, true, false, false, true, true], [true, false, true, true, false, true, true],
        [true, false, true, true, true, true, true], [true, true, true, false, false, false, false],
        [true, true, true, true, true, true, true], [true, true, true, true, false, true, true],
    ]

    var body: some View {
        Canvas { c, size in
            let w = size.width, h = size.height, t = w * 0.18, g = t * 0.12
            func horizontal(_ y: CGFloat) -> Path {
                var p = Path()
                p.move(to: CGPoint(x: t / 2 + g, y: y))
                p.addLine(to: CGPoint(x: t + g, y: y - t / 2))
                p.addLine(to: CGPoint(x: w - t - g, y: y - t / 2))
                p.addLine(to: CGPoint(x: w - t / 2 - g, y: y))
                p.addLine(to: CGPoint(x: w - t - g, y: y + t / 2))
                p.addLine(to: CGPoint(x: t + g, y: y + t / 2))
                p.closeSubpath()
                return p
            }
            func vertical(_ x: CGFloat, _ y0: CGFloat, _ y1: CGFloat) -> Path {
                var p = Path()
                p.move(to: CGPoint(x: x, y: y0 + g))
                p.addLine(to: CGPoint(x: x + t / 2, y: y0 + t / 2 + g))
                p.addLine(to: CGPoint(x: x + t / 2, y: y1 - t / 2 - g))
                p.addLine(to: CGPoint(x: x, y: y1 - g))
                p.addLine(to: CGPoint(x: x - t / 2, y: y1 - t / 2 - g))
                p.addLine(to: CGPoint(x: x - t / 2, y: y0 + t / 2 + g))
                p.closeSubpath()
                return p
            }
            let segs = [
                horizontal(t / 2), vertical(w - t / 2, t / 2, h / 2), vertical(w - t / 2, h / 2, h - t / 2),
                horizontal(h - t / 2), vertical(t / 2, h / 2, h - t / 2), vertical(t / 2, t / 2, h / 2), horizontal(h / 2),
            ]
            let on = Self.map[max(0, min(9, digit))]
            for (i, seg) in segs.enumerated() {
                c.fill(seg, with: .color(on[i] ? ink : ink.opacity(0.07)))
            }
        }
        .shadow(color: ink.opacity(0.5), radius: 8)
    }
}

struct SegmentColon: View {
    let on: Bool
    let ink: Color

    var body: some View {
        GeometryReader { geo in
            let d = geo.size.width
            VStack(spacing: geo.size.height * 0.24) {
                Circle().frame(width: d, height: d)
                Circle().frame(width: d, height: d)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(ink.opacity(on ? 1 : 0.12))
        }
    }
}

/// 5×7 dot-matrix glyphs for digits and the colon.
struct DotMatrixGlyph: View {
    let char: Character
    let dot: CGFloat
    let ink: Color

    private static let glyphs: [Character: [String]] = [
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
        "3": ["11111", "00010", "00100", "00010", "00001", "10001", "01110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
        ":": ["0", "0", "1", "0", "1", "0", "0"],
    ]

    var body: some View {
        let rows = Self.glyphs[char] ?? Self.glyphs["0"]!
        VStack(spacing: dot * 0.35) {
            ForEach(0..<rows.count, id: \.self) { r in
                HStack(spacing: dot * 0.35) {
                    ForEach(Array(rows[r].enumerated()), id: \.offset) { _, bit in
                        Circle()
                            .fill(bit == "1" ? ink : ink.opacity(0.08))
                            .frame(width: dot, height: dot)
                    }
                }
            }
        }
    }
}
