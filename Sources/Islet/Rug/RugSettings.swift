import SwiftUI

struct RugSettings: View {
    @Bindable var settings: AppSettings
    let rug: DesktopRug
    @State private var previews: [RugPattern: NSImage] = [:]

    var body: some View {
        Form {
            Section {
                Toggle("Masaüstüne halı ser", isOn: $settings.rugEnabled)
                Button("Simgelerin üstüne ört") { rug.coverIcons() }
            } footer: {
                Text("Halı masaüstü simgelerinin hemen üstünde, bütün pencerelerin altında durur; altında kalan simgeler görünmez. Sürükleyerek taşı, tıklayınca silkelenir, sağ tıkla seçenekler açılır. ⌥ tuşunu basılı tutarken halı saydamlaşır ve altındaki simgelere tıklayabilirsin.")
            }

            if settings.rugEnabled {
                Section {
                    Toggle("Şeffaf mod", isOn: $settings.rugTransparent)
                } footer: {
                    Text("Halı orada durmaya ve altındakileri saklamaya devam eder ama yalnızca duvar kâğıdı görünür. Üzerine dokununca halı belirir ve silkelenir; birkaç saniye sonra yeniden kaybolur.")
                }

                Section("Desen") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12)], spacing: 12) {
                        ForEach(RugPattern.allCases) { pattern in
                            Button {
                                settings.rugPattern = pattern
                            } label: {
                                VStack(spacing: 6) {
                                    Group {
                                        if let image = previews[pattern] {
                                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                                        } else {
                                            Color.secondary.opacity(0.1)
                                        }
                                    }
                                    .frame(height: 70)
                                    .padding(4)
                                    .background(RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(settings.rugPattern == pattern ? Color.accentColor : .clear, lineWidth: 2))
                                    Text(pattern.title).font(.caption)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    LabeledContent("Boyut") {
                        HStack {
                            Slider(value: $settings.rugWidth, in: 240...1000, step: 20)
                            Text("\(Int(settings.rugWidth)) pt").monospacedDigit().frame(width: 60)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task {
            for pattern in RugPattern.allCases where previews[pattern] == nil {
                let size = CGSize(width: 140, height: 90)
                if let cg = RugArt.image(pattern, size: size, scale: 2) {
                    previews[pattern] = NSImage(cgImage: cg, size: size)
                }
            }
        }
    }
}
