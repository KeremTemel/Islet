import AppKit
import SwiftUI

/// `islet://` URL commands — handy for Shortcuts, Raycast, Alfred or a terminal:
///
///     islet://toggle            islet://expand?tab=tray     islet://collapse
///     islet://settings          islet://timer?minutes=25    islet://timer/stop
///     islet://keep-awake        islet://demo?kind=volume|brightness|battery|airpods|event|track|timer
///     islet://effect?kind=snow  islet://effect/stop         islet://wallpaper/toggle
///     islet://lockscreen/preview                            islet://portal  islet://portal/send-clipboard
///     islet://portal/effect  islet://portal/shelf/clear
///     islet://line (show/hide the clothesline)  islet://line/show  islet://line/hide  islet://line/clear  islet://line/delete-all  islet://line/back
///     islet://agents            islet://prompter            islet://weather
///     islet://keep-awake?minutes=60  islet://keep-awake/off   islet://keyboard-lock   islet://standby
///     islet://cleaner (opens the app cleaner)
///     islet://menubar (show/hide the hidden menu bar icons)   islet://faceid/preview
///     islet://rug/toggle  islet://rug/cover  islet://rug/transparent   islet://terminal/apply
///     islet://widgets/add?kind=music&size=wide   islet://phone-display
///
/// `islet://snapshot` writes the island's current image to $TMPDIR/islet-snapshot.png, only when
/// the `IsletDebug` user default is set (used for development screenshots).
@MainActor
struct URLCommandHandler {
    let vm: NotchViewModel
    let openSettings: () -> Void
    let snapshot: (String?) -> Data?
    let openSection: (SettingsSection) -> Void
    var previewLockScreen: (TimeInterval) -> Void = { _ in }

    func handle(_ url: URL) {
        guard url.scheme?.lowercased() == "islet" else { return }
        let command = ([url.host ?? ""] + url.pathComponents.filter { $0 != "/" }).joined(separator: "/").lowercased()
        let query = Dictionary(
            (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { _, last in last })
        let app = vm.app

        switch command {
        case "toggle":
            vm.toggle()
        case "expand", "open":
            vm.expand(tab: query["tab"].flatMap(NotchTab.init(rawValue:)))
        case "collapse", "close":
            vm.collapse()
        case "settings":
            if let section = query["section"].flatMap(SettingsSection.init(rawValue:)) {
                openSection(section)
            } else {
                openSettings()
            }
        case "timer":
            app.timer.start(minutes: max(1, Int(query["minutes"] ?? "") ?? app.settings.lastTimerMinutes))
        case "timer/stop":
            app.timer.stop()
        case "keep-awake":
            if let minutes = query["minutes"].flatMap(Int.init) { app.keepAwake.enable(minutes: minutes) } else { app.keepAwake.toggle() }
        case "keep-awake/off":
            app.keepAwake.disable()
        case "keyboard-lock":
            app.keyLock.toggle()
        case "standby":
            app.standby.toggle()
        case "cleaner":
            openSection(.cleaner)
        case "play-pause":
            app.media.togglePlayPause()
        case "next":
            app.media.next()
        case "previous":
            app.media.previous()
        case "demo":
            demo(query["kind"] ?? "volume")
        case "effect":
            app.effects.toggle(query["kind"].flatMap(ScreenEffectKind.init(rawValue:)))
        case "effect/stop":
            app.settings.effectActive = false
        case "wallpaper/toggle":
            app.settings.wallpaperEnabled.toggle()
        case "lockscreen/preview":
            previewLockScreen(min(30, max(2, Double(query["seconds"] ?? "") ?? 8)))
        case "portal":
            vm.expand(tab: .portal)
        case "agents":
            vm.expand(tab: .agents)
        case "prompter":
            vm.expand(tab: .prompter)
        case "weather":
            vm.expand(tab: .home)
            vm.showWeather = true
        case "portal/send-clipboard":
            app.portal.airDropClipboard()
        case "portal/effect":
            app.portal.previewEffect(query["style"].flatMap(PortalEffect.init(rawValue:)))
        case "portal/shelf/clear":
            app.portal.shelf.clear()
        case "line", "line/toggle":
            app.line.toggle()
        case "line/show":
            app.line.show(held: true)
        case "line/hide":
            app.line.hide()
        case "line/clear":
            app.line.takeDownAll()
        case "line/back":
            app.line.hangBack()
        case "line/delete-all":
            app.line.deleteAll()
        case "debug/line-add":
            // Hangs a file as if it were a fresh screenshot; x/y/w/h (top-left) make it fly in.
            guard UserDefaults.standard.bool(forKey: "IsletDebug"), let path = query["path"] else { return }
            let kind = query["kind"].flatMap(LineItem.Kind.init(rawValue:)) ?? .screenshot
            var rect: CGRect?
            if let x = Double(query["x"] ?? ""), let y = Double(query["y"] ?? ""),
               let w = Double(query["w"] ?? ""), let h = Double(query["h"] ?? "") {
                rect = CGRect(x: x, y: y, width: w, height: h)
            }
            app.line.hang(file: URL(fileURLWithPath: path), kind: kind, owned: query["owned"] == "1", captureRect: rect)
        case "debug/line-text":
            guard UserDefaults.standard.bool(forKey: "IsletDebug"), let text = query["text"] else { return }
            let item = LineClipboardWatcher.link(in: text).map { LineItem(kind: .link, text: $0.absoluteString) }
                ?? LineItem(kind: .text, text: text)
            app.line.debugInsert(item)
        case "debug/snap-begin":
            // Starts a placement gesture with its center at x/y (Cocoa, bottom-left) instead of the cursor.
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            let point = NSPoint(x: Double(query["x"] ?? "") ?? NSEvent.mouseLocation.x, y: Double(query["y"] ?? "") ?? NSEvent.mouseLocation.y)
            app.snap.begin(at: point)
        case "debug/line-dismiss-last":
            guard UserDefaults.standard.bool(forKey: "IsletDebug"), let item = app.line.store.items.last else { return }
            app.line.dismiss(item)
        case "debug/render-tools":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            ToolsDebugRender.write(model: app)
        case "debug/render-notch":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            NotchDebugRender.write(vm: vm)
        case "debug/snap-apply":
            guard UserDefaults.standard.bool(forKey: "IsletDebug"), let id = query["app"],
                  let action = query["action"].flatMap(SnapAction.init(rawValue:)) else { return }
            app.snap.debugApply(bundleID: id, action: action)
        case "debug/snap-release":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            app.snap.release()
        case "debug/snap-state":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            try? app.snap.debugState.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("islet-snap.txt"),
                                           atomically: true, encoding: .utf8)
        case "debug/line-state":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            try? app.line.debugState.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("islet-line.txt"),
                                                 atomically: true, encoding: .utf8)
        case "debug/portal-arrive":
            // Plays an AirDrop arrival for a file, as if it had just come in.
            guard UserDefaults.standard.bool(forKey: "IsletDebug"), let path = query["path"] else { return }
            app.portal.receivedAirDrop(path.split(separator: ",").map { URL(fileURLWithPath: String($0)) })
        case "debug/portal-state":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            let text = "shelf: \(app.portal.shelf.debugDescription)\nrecent: \(app.portal.recent.map(\.name))\nwatching: \(app.portal.watchingAirDrop)\n"
            try? text.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("islet-portal.txt"), atomically: true, encoding: .utf8)
        case "debug/portal-drop":
            // Plays the send animation from a point without opening the AirDrop window.
            guard UserDefaults.standard.bool(forKey: "IsletDebug"), let path = query["path"] else { return }
            let point = NSPoint(x: Double(query["x"] ?? "") ?? 600, y: Double(query["y"] ?? "") ?? 400)
            Task { @MainActor in
                let image = await PortalService.thumbnail(for: URL(fileURLWithPath: path), size: 240)
                app.portal.edge.send(image: image, from: point) {}
            }
        case "menubar", "menubar/toggle":
            app.menuBar.toggle()
        case "faceid/preview":
            app.faceID.playUnlock()
        case "rug/cover":
            app.rug.coverIcons()
        case "rug/toggle":
            app.settings.rugEnabled.toggle()
        case "rug/transparent":
            app.settings.rugTransparent.toggle()
        case "terminal/apply":
            app.terminal.apply()
        case "phone-display":
            openSection(.phoneDisplay)
        case "widgets/add":
            guard let kind = query["kind"].flatMap(WidgetKind.init(rawValue:)) else { return }
            app.widgets.add(kind, to: .desktop, size: query["size"].flatMap(WidgetSize.init(rawValue:)))
        case "debug/widgets-remove":
            // Removes widgets a test added (by id), leaving the user's own.
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            for id in (query["ids"] ?? "").split(separator: ",").compactMap({ UUID(uuidString: String($0)) }) { app.widgets.remove(id) }
        case "debug/widgets-snapshot":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("islet-render", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, image) in app.desktopWidgets.snapshots() {
                guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
                try? png.write(to: folder.appendingPathComponent("desktop-\(name).png"))
            }
        case "debug/rug-compare":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("islet-render", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Task { await app.rug.debugCompare(folder: folder) }
        case "debug/rug-schedule":
            // When the rug expects the dynamic wallpaper to change today (to set against WallpaperDynamicExtension's log).
            guard UserDefaults.standard.bool(forKey: "IsletDebug"), let screen = NSScreen.main,
                  let url = NSWorkspace.shared.desktopImageURL(for: screen),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return }
            let rule = WallpaperSnapshot.rule(source)
            let format = DateFormatter()
            format.dateFormat = "yyyy-MM-dd HH:mm"
            var lines: [String] = []
            var last = -1
            var time = Calendar.current.startOfDay(for: Date())
            for _ in 0..<1440 {
                let index = WallpaperSnapshot.index(rule, latitude: app.settings.weatherLatitude, longitude: app.settings.weatherLongitude, date: time)
                if index != last { lines.append("\(format.string(from: time)) → \(index)") }
                last = index
                time.addTimeInterval(60)
            }
            try? lines.joined(separator: "\n").write(to: FileManager.default.temporaryDirectory.appendingPathComponent("islet-rug-schedule.txt"), atomically: true, encoding: .utf8)
        case "debug/faceid-shots", "debug/faceid-film":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("islet-render", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if command == "debug/faceid-shots" {
                app.faceID.debugShots(folder: folder)
            } else {
                Task { await FaceIDController.debugFilm(settings: app.settings, folder: folder) }
            }
        case "debug/face-ui":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("islet-render", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Task { await FaceUIShots.render(settings: app.settings, unlock: app.faceUnlock, folder: folder) }
        case "debug/face-selftest":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("islet-render", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let report = FaceSelfTest.run(folder: folder)
            try? report.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("islet-face-selftest.txt"), atomically: true, encoding: .utf8)
        case "debug/wallpaper-previews":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            WallpaperGallerySheet.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("islet-render", isDirectory: true))
        case "debug/face-bench":
            guard UserDefaults.standard.bool(forKey: "IsletDebug"), let path = query["path"] else { return }
            let report = FaceSelfTest.bench(folder: URL(fileURLWithPath: path))
            try? report.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("islet-face-bench.txt"), atomically: true, encoding: .utf8)
        case "debug/face-template":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            let text = FaceVault.template()?.debugReport() ?? "no template"
            try? text.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("islet-face-template.txt"), atomically: true, encoding: .utf8)
        case "debug/menubar-state", "debug/rug-state", "debug/terminal-state", "debug/phone-state", "debug/widgets-state", "debug/face-state":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            let text = switch command {
            case "debug/menubar-state": app.menuBar.debugState
            case "debug/rug-state": app.rug.debugState
            case "debug/phone-state": app.phoneDisplay.debugState
            case "debug/face-state": app.faceUnlock.debugState
            case "debug/widgets-state":
                app.desktopWidgets.debugState + "\n" + app.widgets.items.map { "\($0.id.uuidString) \($0.kind.rawValue) \($0.place.rawValue) \($0.size.rawValue)" }.joined(separator: "\n")
            default: app.terminal.debugState
            }
            let name = command.replacingOccurrences(of: "debug/", with: "islet-").replacingOccurrences(of: "-state", with: "") + ".txt"
            try? text.write(to: FileManager.default.temporaryDirectory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        case "debug/terminal-profile":
            // Writes the profile Islet would import, without touching Terminal.
            guard UserDefaults.standard.bool(forKey: "IsletDebug"),
                  let data = try? PropertyListSerialization.data(fromPropertyList: app.terminal.profile(imagePath: nil), format: .xml, options: 0) else { return }
            try? data.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("islet-terminal-profile.terminal"))
        case "debug/terminal-preview":
            // Renders the readable backdrop for the current settings to $TMPDIR/islet-terminal.png.
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            app.terminal.refreshPreview()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                MainActor.assumeIsolated {
                    guard let image = app.terminal.preview, let tiff = image.tiffRepresentation,
                          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
                    try? png.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("islet-terminal.png"))
                }
            }
        case "snapshot":
            guard UserDefaults.standard.bool(forKey: "IsletDebug"), let data = snapshot(query["target"]) else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("islet-snapshot.png")
            try? data.write(to: url)
        case "debug/portal-send":
            guard UserDefaults.standard.bool(forKey: "IsletDebug"), let path = query["path"] else { return }
            app.portal.send(files: [URL(fileURLWithPath: path)])
        case "debug/media":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            app.media.diagnose { report in
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("islet-media.txt")
                try? report.write(to: url, atomically: true, encoding: .utf8)
            }
        default:
            break
        }
    }

    private func demo(_ kind: String) {
        switch kind {
        case "volume":
            vm.showHUD(.volume(level: 0.62, muted: false))
        case "brightness":
            vm.showHUD(.brightness(level: 0.8))
        case "battery":
            vm.enqueuePeek(NotchPeek(symbol: "bolt.fill", tint: .isletGreen, title: "Şarj oluyor",
                                     trailing: .battery(level: 76, charging: true)))
        case "airpods":
            vm.enqueuePeek(NotchPeek(symbol: "airpodspro", title: "AirPods Pro", subtitle: "Bağlandı",
                                     trailing: .battery(level: 88, charging: false)))
        case "event":
            vm.enqueuePeek(NotchPeek(symbol: "calendar", tint: .isletRed, title: "Haftalık toplantı",
                                     subtitle: "5 dk içinde başlıyor",
                                     trailing: .join(URL(string: "https://meet.google.com")!), duration: 6))
        case "track":
            vm.enqueuePeek(NotchPeek(symbol: "music.note", tint: .pink, title: "Şarkı adı", subtitle: "Sanatçı"))
        case "timer":
            vm.app.timer.start(minutes: 25, label: "Pomodoro")
        case "echo":
            vm.showEcho(CommandEchoItem(symbol: "doc.on.doc.fill", title: "Kopyalandı", detail: "npx create-next-app"))
        case "lyrics":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            vm.app.lyrics.isShown = true
            if let np = vm.app.media.nowPlaying { vm.app.lyrics.load(for: np) }
            vm.expand(tab: .home)
        case "portal":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            vm.app.portal.received(text: "https://www.apple.com/tr/")
        case "nowplaying":
            guard UserDefaults.standard.bool(forKey: "IsletDebug") else { return }
            vm.app.media.injectDemo(artwork: NSApp.applicationIconImage)
        default:
            break
        }
    }
}
