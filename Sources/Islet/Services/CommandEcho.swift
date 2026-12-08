import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Gives everyday shortcuts a quiet answer in the notch: copy, cut, paste, undo, redo, save and
/// screenshots light the island for a moment so you know they worked.
///
/// Key presses are only seen with Accessibility access (the same permission media keys use).
/// Without it, copies are still noticed through the pasteboard. Only the shortcut itself is
/// looked at — nothing typed is read or stored — and items marked concealed by password
/// managers are never previewed.
@MainActor
final class CommandEcho {
    private let settings: AppSettings
    private weak var vm: NotchViewModel?
    private var monitor: Any?
    private var pasteboardTimer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount
    private var cutAt: TimeInterval = 0

    init(settings: AppSettings, vm: NotchViewModel) {
        self.settings = settings
        self.vm = vm
    }

    func apply() {
        stop()
        guard settings.echoEnabled else { return }
        if AXIsProcessTrusted() {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
            }
        }
        lastChangeCount = NSPasteboard.general.changeCount
        let timer = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPasteboard() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pasteboardTimer = timer
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pasteboardTimer?.invalidate()
        pasteboardTimer = nil
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command), !flags.contains(.control), !event.isARepeat else { return }
        let shift = flags.contains(.shift)
        let option = flags.contains(.option)
        let key = Int(event.keyCode)

        if shift, !option {
            switch key {
            case kVK_ANSI_3: echo("camera.viewfinder", "Ekran görüntüsü"); return
            case kVK_ANSI_4: echo("rectangle.dashed", "Alanı seç"); return
            case kVK_ANSI_5: echo("record.circle", "Ekran kaydı"); return
            default: break
            }
        }
        guard !option, let char = event.charactersIgnoringModifiers?.lowercased() else { return }
        switch char {
        case "x" where !shift:
            cutAt = CACurrentMediaTime()          // the pasteboard change shows the preview
        case "v" where !shift:
            let preview = Self.preview()
            echo("doc.on.clipboard.fill", "Yapıştırıldı", detail: preview.text, image: preview.image)
        case "z":
            shift ? echo("arrow.uturn.forward", "Yinelendi") : echo("arrow.uturn.backward", "Geri alındı")
        case "s" where !shift:
            echo("square.and.arrow.down.fill", "Kaydedildi")
        default:
            break
        }
    }

    private func checkPasteboard() {
        let count = NSPasteboard.general.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        let types = NSPasteboard.general.types ?? []
        // Transient data (e.g. auto-generated) isn't something the user copied.
        guard !types.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) else { return }
        let cut = CACurrentMediaTime() - cutAt < 0.8
        let preview = Self.preview()
        echo(cut ? "scissors" : "doc.on.doc.fill", cut ? "Kesildi" : "Kopyalandı", detail: preview.text, image: preview.image)
    }

    private func echo(_ symbol: String, _ title: String, detail: String? = nil, image: NSImage? = nil) {
        guard settings.echoEnabled else { return }
        vm?.showEcho(CommandEchoItem(symbol: symbol, title: title, detail: detail, image: image))
    }

    private static func preview() -> (text: String?, image: NSImage?) {
        let pasteboard = NSPasteboard.general
        let types = pasteboard.types ?? []
        if types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) { return ("••••••", nil) }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], let first = urls.first {
            return (urls.count > 1 ? "\(urls.count) öğe" : first.lastPathComponent, nil)
        }
        if types.contains(.png) || types.contains(.tiff), let image = NSImage(pasteboard: pasteboard) {
            return (nil, image)
        }
        if let text = pasteboard.string(forType: .string) {
            let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            return (line.isEmpty ? nil : String(line.prefix(40)), nil)
        }
        return (nil, nil)
    }
}
