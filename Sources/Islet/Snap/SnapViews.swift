import AppKit
import SwiftUI

struct SnapOverlayView: View {
    var state: SnapOverlayState

    var body: some View {
        ZStack(alignment: .topLeading) {
            if state.visible, state.showPreview, let frame = state.previewFrame {
                SnapPreview(corner: state.corner, border: state.border, accent: state.accent)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    .animation(.spring(response: 0.28, dampingFraction: 0.84), value: frame)
                    .transition(.opacity)
            }
            if state.visible, state.showRadial {
                SnapRadialMenu(action: state.action, accent: state.accent)
                    .frame(width: SnapController.radialSize, height: SnapController.radialSize)
                    .offset(x: state.origin.x - SnapController.radialSize / 2, y: state.origin.y - SnapController.radialSize / 2)
                    .transition(.scale(scale: 0.55).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: state.visible)
    }
}

/// Where the window will land: an accent-tinted, accent-edged rounded rectangle with a soft glow.
///
/// Drawn with plain colors on purpose: the overlay panel never becomes the key window, and SwiftUI's
/// materials fall back to their flat, gray "inactive window" look there, so the indicator lost its
/// blue whenever Islet wasn't the frontmost app.
struct SnapPreview: View {
    let corner: CGFloat
    let border: CGFloat
    let accent: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        let edge = max(1, border)
        shape
            .fill(LinearGradient(colors: [accent.opacity(0.30), accent.opacity(0.17)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [accent.mix(with: .white, by: 0.35), accent], startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: edge))
            .overlay(shape.inset(by: edge).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7))
            .compositingGroup()
            .shadow(color: accent.opacity(0.45), radius: 12)
            .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
    }
}

/// The ring around the cursor; the slice facing the pointer lights up, the whole ring (and the center
/// dot) for "fill the screen".
struct SnapRadialMenu: View {
    let action: SnapAction?
    let accent: Color
    var size: CGFloat = SnapController.radialSize
    var thickness: CGFloat = SnapController.radialThickness

    var body: some View {
        let gradient = LinearGradient(colors: [accent.mix(with: .white, by: 0.25), accent], startPoint: .top, endPoint: .bottom)
        let maximize = action == .maximize
        ZStack {
            Donut(thickness: thickness)
                .fill(Color(white: 0.08).opacity(0.62), style: FillStyle(eoFill: true))
            Donut(thickness: thickness)
                .fill(LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.03)], startPoint: .top, endPoint: .bottom),
                      style: FillStyle(eoFill: true))
            if maximize {
                Donut(thickness: thickness)
                    .fill(gradient, style: FillStyle(eoFill: true))
                    .transition(.opacity)
            } else if let index = action?.radialIndex {
                RingSlice(thickness: thickness, center: Angle.degrees(-90 + Double(index) * 45), width: .degrees(45))
                    .fill(gradient)
                    .shadow(color: accent.opacity(0.7), radius: 5)
                    .animation(.spring(response: 0.2, dampingFraction: 0.8), value: index)
            }
            Donut(thickness: thickness)
                .stroke(Color.white.opacity(0.28), lineWidth: 0.7)
            Circle()
                .fill(maximize ? AnyShapeStyle(gradient) : AnyShapeStyle(Color.white.opacity(0.55)))
                .frame(width: maximize ? 12 : 6, height: maximize ? 12 : 6)
                .shadow(color: .black.opacity(0.35), radius: 2)
        }
        .frame(width: size, height: size)
        .compositingGroup()
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        .animation(.easeOut(duration: 0.12), value: action)
    }
}

private struct Donut: Shape {
    let thickness: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addEllipse(in: rect)
        path.addEllipse(in: rect.insetBy(dx: thickness, dy: thickness))
        return path
    }
}

private struct RingSlice: Shape {
    let thickness: CGFloat
    var center: Angle
    let width: Angle

    var animatableData: Double {
        get { center.degrees }
        set { center = .degrees(newValue) }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer - thickness
        let start = center - width / 2
        let end = center + width / 2
        var path = Path()
        path.addArc(center: c, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: c, radius: inner, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

// MARK: - Settings

struct SnapSettings: View {
    @Bindable var settings: AppSettings
    let snap: SnapController
    @State private var demo = 0

    var body: some View {
        Form {
            Section {
                Toggle("Pencere yerleştirme", isOn: $settings.snapEnabled)
                if settings.snapEnabled, snap.overlay.permissionMissing {
                    HStack {
                        Label("Erişilebilirlik izni gerekli", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Spacer()
                        Button("İzin ver") {
                            MediaKeyTap.requestPermission()
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
                if settings.snapEnabled, snap.overlay.otherSnapperRunning {
                    Label("Loop da açık: ikisi aynı anda pencereyi taşır. Birini kapat.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("\(settings.snapTrigger == .function ? "fn" : settings.snapTrigger.title) tuşunu basılı tut, imleci bir yöne götür ve bırak: kenarlar yarım, köşeler çeyrek ekran. Hiç oynatmadan bırakırsan pencere ekranı kaplar.")
            }

            if settings.snapEnabled {
                Section {
                    HStack(spacing: 24) {
                        SnapRadialMenu(action: SnapAction.radial[demo % 8], accent: Color(nsColor: .controlAccentColor), size: 76, thickness: 17)
                            .onReceive(Timer.publish(every: 0.8, on: .main, in: .common).autoconnect()) { _ in demo += 1 }
                        VStack(alignment: .leading, spacing: 4) {
                            shortcut("← → ↑ ↓", "Yarım ekran, ikisi birlikte çeyrek")
                            shortcut("Boşluk", "Ekranı kapla")
                            shortcut("Return", "Ortala")
                            shortcut("Z", "İlk boyutuna döndür")
                            shortcut("Esc", "Vazgeç")
                        }
                        .font(.callout)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Tuş basılıyken")
                }

                Section("Tetikleyici") {
                    Picker("Tetikleyici tuş", selection: $settings.snapTrigger) {
                        ForEach(SnapTrigger.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledContent("Tetikleme gecikmesi") {
                        HStack {
                            Slider(value: $settings.snapTriggerDelay, in: 0...1, step: 0.05)
                            Text(String(format: "%.2f sn", settings.snapTriggerDelay)).monospacedDigit().frame(width: 60)
                        }
                    }
                }

                Section("Görünüm") {
                    Toggle("Radyal menü", isOn: $settings.snapRadialMenu)
                    Toggle("Önizleme", isOn: $settings.snapPreview)
                    if settings.snapPreview {
                        slider("Boşluk", $settings.snapPreviewPadding, 0...20)
                        slider("Köşe yarıçapı", $settings.snapPreviewCornerRadius, 0...20)
                        slider("Kenar kalınlığı", $settings.snapPreviewBorder, 0...10)
                    }
                }

                Section("Davranış") {
                    Picker("Pencere animasyonu", selection: $settings.snapAnimation) {
                        ForEach(SnapAnimation.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Dokunsal geri bildirim", isOn: $settings.snapHaptics)
                    Toggle("İmlecin altındaki pencereyi taşı", isOn: $settings.snapWindowUnderCursor)
                    Toggle("İmleci pencereyle birlikte taşı", isOn: $settings.snapMoveCursor)
                    Toggle("Tam ekran pencereleri yok say", isOn: $settings.snapIgnoreFullscreen)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func shortcut(_ keys: String, _ meaning: String) -> some View {
        HStack(spacing: 8) {
            Text(keys)
                .font(.system(.callout, design: .rounded).weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
            Text(meaning).foregroundStyle(.secondary)
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range)
                Text(String(format: "%.1f", value.wrappedValue)).monospacedDigit().frame(width: 40)
            }
        }
    }
}
