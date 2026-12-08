import AppKit
import ApplicationServices
import Carbon.HIToolbox
import IOKit
import IOKit.pwr_mgt
import Observation
import OpenDirectory
import OSLog
import Vision

/// Opens the lock screen with the owner's face. While the Mac is locked the screen stays lit and the camera
/// watches; when it sees the owner blink, Islet types the login password, kept in the keychain, into the
/// lock screen and presses Return — no key needed. If the screen went dark anyway, the camera keeps
/// looking now and then, and lights it up again when someone sits down. Waking the Mac (lid, key,
/// trackpad), touching it or pointing at the notch says "let me in" outright: then the face alone is
/// enough for a few seconds (unless a blink is always asked for). Each unlock that goes through teaches it
/// the look it just saw.
///
/// For the first few seconds after locking it doesn't watch on its own: whoever just locked the Mac is
/// usually still in front of it, on their way out.
@MainActor
@Observable
final class FaceUnlock {
    enum Status: Equatable {
        case idle
        /// The camera watches the lit lock screen but sees nobody (the notch stays closed).
        case watching
        /// Asked to look: the notch opens while it looks.
        case scanning
        /// Sees a face and waits for a blink to open.
        case waitingBlink
        case recognised
        case notRecognised
    }

    private(set) var status: Status = .idle
    private(set) var hasTemplate = FaceVault.hasTemplate
    private(set) var hasPassword = FaceVault.hasPassword
    private(set) var sampleCount = FaceVault.template()?.sampleCount ?? 0
    /// A face record from before identity prints: it no longer opens anything and needs enrolling again.
    private(set) var hasOldTemplate = FaceVault.hasOldTemplate
    /// Something the owner should know after unlocking (e.g. the saved password didn't work).
    private(set) var notice: String?

    /// Lets the Face ID badge on the lock screen follow along.
    @ObservationIgnored var onStatus: ((Status) -> Void)?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let camera = FaceCamera()
    @ObservationIgnored private var matcher: FaceMatcher?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var watch: Timer?
    /// The camera is on.
    @ObservationIgnored private var scanning = false
    @ObservationIgnored private var scanBox = ScanBox()
    /// Until then it was asked to look (a key, the lid, the notch): the notch stays open, and a face alone opens it.
    @ObservationIgnored private var lookUntil = Date.distantPast
    /// It watches on its own (for a blink) between these two times.
    @ObservationIgnored private var watchFrom = Date.distantFuture
    @ObservationIgnored private var watchUntil = Date.distantPast
    /// The "not recognised" shake stays up until then.
    @ObservationIgnored private var holdUntil = Date.distantPast
    @ObservationIgnored private var lookStarted = Date.distantPast
    @ObservationIgnored private var lockedAt = Date.distantPast
    @ObservationIgnored private var lastScanEnded = Date.distantPast
    @ObservationIgnored private var typedAttempts = 0
    @ObservationIgnored private var scansThisLock = 0
    @ObservationIgnored private var busy = false
    /// Keyboard/trackpad idle time at the last look, to tell a fresh touch from the same one.
    @ObservationIgnored private var lastIdle: Double = .infinity
    /// Keeps the lock screen lit while face unlock watches it.
    @ObservationIgnored private var displayHold: IOPMAssertionID = 0
    /// When Islet itself lit the screen (a face showed up while it was dark): not a "let me in".
    @ObservationIgnored private var selfWakeAt = Date.distantPast
    @ObservationIgnored private var displayWasOn = true
    @ObservationIgnored private let pace = ScanPace()
    @ObservationIgnored private var lastReport = Date.distantPast
    @ObservationIgnored private var reportedThisScan = false
    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "face")

    /// Touches in the first moment after locking are the ones that locked it (⌃⌘Q, the lock key).
    static let inputGrace: TimeInterval = 1.2
    /// After locking, it waits this long before watching on its own (time to walk away).
    static let watchGrace: TimeInterval = 3
    /// How long a key, the lid or the notch keeps it looking with the notch open.
    static let lookLength: TimeInterval = 6

    init(settings: AppSettings) {
        self.settings = settings
    }

    /// Without Apple's face-identity print there's no telling people apart: face unlock stays off then.
    var identityAvailable: Bool { FaceIdentity.available }

    var ready: Bool { hasTemplate && hasPassword && FaceCamera.authorized && FaceIdentity.available }

    func refresh() {
        hasTemplate = FaceVault.hasTemplate
        hasPassword = FaceVault.hasPassword
        sampleCount = FaceVault.template()?.sampleCount ?? 0
        hasOldTemplate = FaceVault.hasOldTemplate
    }

    // MARK: Lock and wake

    func start() {
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.locked() }
        })
        observers.append(center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.unlocked() }
        })
        // Lid opened, a key or the trackpad after display sleep, or the screen saver going away: "let me in".
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.woke() }
            })
        }
        observers.append(center.addObserver(forName: .init("com.apple.screensaver.didstop"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.woke() }
        })
        if SessionState.isScreenLocked { locked() }
    }

    private func locked() {
        lockedAt = Date()
        typedAttempts = 0
        scansThisLock = 0
        lastIdle = Self.idleSeconds()
        lookUntil = .distantPast
        holdUntil = .distantPast
        watchFrom = lockedAt.addingTimeInterval(Self.watchGrace)
        // Watches for as long as the Mac stays locked.
        watchUntil = .distantFuture
        displayWasOn = Self.displayOn
        guard settings.faceUnlockEnabled else { return }
        FaceLog.write("locked: ready=\(ready) identity=\(FaceIdentity.available) template=\(hasTemplate) old=\(hasOldTemplate) password=\(hasPassword) camera=\(FaceCamera.authorized) display=\(displayWasOn ? "on" : "off")")
        if ready {
            // Set the camera up now, so it only has to switch on, and keep the screen lit meanwhile.
            camera.prepare()
            holdDisplay()
        }
        // While locked, watch the keyboard/trackpad idle time: a fresh touch means someone's back.
        watch?.invalidate()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    private func unlocked() {
        if watch != nil { FaceLog.write("unlocked\(typedAttempts > 0 ? " (by face)" : "")") }
        watch?.invalidate()
        watch = nil
        releaseDisplay()
        lookUntil = .distantPast
        watchFrom = .distantFuture
        watchUntil = .distantPast
        stopScan()
        // Nothing is learned from an unlock: only the enrolment says what the owner looks like.
        if typedAttempts > 0 { Self.log.notice("unlocked after face recognition") }
        typedAttempts = 0
    }

    private func tick() {
        guard SessionState.isScreenLocked else { unlocked(); return }
        guard settings.faceUnlockEnabled else {
            // Switched off: camera off, the screen may go dark again, and stop watching until it's back on.
            FaceLog.write("switched off")
            stopScan()
            releaseDisplay()
            watch?.invalidate()
            watch = nil
            return
        }
        let now = Date()
        // A key, a click or the pointer moving since the last tick (idle time went back down).
        let idle = Self.idleSeconds()
        // (Lighting the screen itself can count as activity: that's not someone touching the Mac.)
        let touched = idle < 0.5 && idle < lastIdle && now.timeIntervalSince(selfWakeAt) > 2
        lastIdle = idle
        if touched, now.timeIntervalSince(lockedAt) > Self.inputGrace { ask(.input) }

        let displayOn = Self.displayOn
        if displayOn != displayWasOn {
            displayWasOn = displayOn
            FaceLog.write("display \(displayOn ? "on" : "off")")
        }
        // Dark screen, nobody around: look less often.
        pace.dark = !displayOn
        let console = SessionState.isOnConsole
        let watching = now >= watchFrom && now < watchUntil
        let looking = now < lookUntil
        if scanning {
            guard console, looking || watching, !busy else { stopScan(); return }
            if !displayOn { lightUpIfSomeoneIsThere(now: now) }
            updateStatus(now: now)
            reportProgress(now: now)
        } else if console, looking || watching, canScan, now.timeIntervalSince(lastScanEnded) > 0.6 {
            startScan()
        }
    }

    private static var displayOn: Bool { CGDisplayIsAsleep(CGMainDisplayID()) == 0 }

    /// Keeps the screen from going dark on its own while locked (the owner asked for it to stay lit).
    private func holdDisplay() {
        guard displayHold == 0 else { return }
        var id: IOPMAssertionID = 0
        let made = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                               IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                               "Islet yüzle kilit açma: kilit ekranı açık kalsın" as CFString, &id)
        if made == kIOReturnSuccess { displayHold = id } else { FaceLog.write("couldn't keep the screen lit (\(made))") }
    }

    private func releaseDisplay() {
        guard displayHold != 0 else { return }
        IOPMAssertionRelease(displayHold)
        displayHold = 0
    }

    /// The screen went dark anyway and the camera sees a face: light it up, so the owner can blink it open.
    private func lightUpIfSomeoneIsThere(now: Date) {
        guard let faceAt = scanBox.snapshot().faceAt, now.timeIntervalSince(faceAt) < 0.6,
              now.timeIntervalSince(selfWakeAt) > 5 else { return }
        selfWakeAt = now
        var id: IOPMAssertionID = 0
        if IOPMAssertionDeclareUserActivity("Islet yüzle kilit açma: biri geldi" as CFString, kIOPMUserActiveLocal, &id) == kIOReturnSuccess {
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { IOPMAssertionRelease(id) }
        }
        FaceLog.write("a face with the screen dark: lighting it")
    }

    /// Every few seconds while the camera is on, a line in the local log: what it saw (numbers only).
    private func reportProgress(now: Date) {
        guard now.timeIntervalSince(lastReport) >= 3 else { return }
        lastReport = now
        let seen = scanBox.takeTally()
        // A quiet room needs a line only now and then.
        guard seen.faces > 0 || now.timeIntervalSince(seen.since) >= 30 || !reportedThisScan else {
            scanBox.keepTally(seen)
            return
        }
        reportedThisScan = true
        FaceLog.write(String(format: "camera: %d frames, %d with a face, best %@, nearest %@ of %.3f, matched %d, blink %@, lids %.2f–%.2f, dark %.2f–%.2f, %@%@",
                             seen.frames, seen.faces, seen.bestScore.isFinite ? String(format: "%.2f", seen.bestScore) : "-",
                             seen.bestDistance.isFinite ? String(format: "%.3f", seen.bestDistance) : "-", seen.limit,
                             seen.matched, seen.blinked ? "yes" : "no", seen.eyesLow, seen.eyesHigh, seen.darkLow, seen.darkHigh,
                             now < lookUntil ? "asked" : "watching", displayWasOn ? "" : ", screen dark"))
    }

    private func woke() {
        guard SessionState.isScreenLocked else { return }
        // Islet lit the screen itself because it saw a face: that's no "let me in" (a photo could do it).
        guard Date().timeIntervalSince(selfWakeAt) > 3 else { return }
        // The session's lock state can lag a wake by a moment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, Date().timeIntervalSince(self.selfWakeAt) > 3 else { return }
                self.ask(.wake)
            }
        }
    }

    enum Reason: String { case input, wake, notch }

    /// The pointer went to the notch on the lock screen, or it was tapped: look again now.
    func lookNow() {
        ask(.notch)
    }

    /// Someone asked to be let in: look now with the notch open (a face alone is enough for a moment),
    /// and keep watching for a blink after that.
    private func ask(_ reason: Reason) {
        guard settings.faceUnlockEnabled, SessionState.isScreenLocked, !busy else { return }
        let now = Date()
        guard reason == .wake || now.timeIntervalSince(lockedAt) > Self.inputGrace else { return }
        let fresh = now >= lookUntil
        lookUntil = now.addingTimeInterval(Self.lookLength)
        watchFrom = min(watchFrom, now)
        watchUntil = .distantFuture
        if fresh {
            lookStarted = now
            scanBox.reset()
            Self.log.notice("asked to look (\(reason.rawValue, privacy: .public))")
            FaceLog.write("asked to look (\(reason.rawValue))")
        }
        if !settings.faceUnlockBlink { matcher?.blinkFreeUntil = lookUntil }
        if scanning {
            updateStatus(now: now)
        } else if canScan, now.timeIntervalSince(lastScanEnded) > 0.6 || reason != .input {
            startScan()
        }
    }

    private var canScan: Bool {
        settings.faceUnlockEnabled && ready && SessionState.isScreenLocked && SessionState.isOnConsole && !busy
            && typedAttempts < 2 && scansThisLock < 200
    }

    // MARK: Scanning

    private func startScan() {
        guard let template = FaceVault.template()?.loaded() else { return }
        let matcher = FaceMatcher(template: template, leniency: settings.faceUnlockLeniency, needsBlink: true)
        if !settings.faceUnlockBlink { matcher.blinkFreeUntil = lookUntil }
        self.matcher = matcher
        scanning = true
        scansThisLock += 1
        let box = scanBox
        let pace = self.pace
        Self.log.notice("camera watching for the owner's face")
        FaceLog.write("camera on")
        lastReport = Date()
        reportedThisScan = false
        updateStatus(now: Date())
        camera.start { [weak self] pixels in
            // Every frame once a face is there (a blink is short); fewer while nobody is.
            guard pace.take(faceRecently: box.faceWithin(3)) else { return }
            let sample = FaceAnalyzer.analyze(pixels, withPrint: matcher.wantsPrint)
            let update = matcher.feed(sample)
            box.saw(update)
            guard update.done else { return }
            let how = (update.blinked ? "blinked: " + update.blinkNote : "asked, no blink needed")
                + String(format: "; nearest %.3f of %.3f, %d frames matched", update.bestDistance, update.limit, update.matchedFrames)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.recognised(how: how) }
            }
        }
    }

    /// What the notch shows while the camera is on.
    private func updateStatus(now: Date) {
        guard scanning, now >= holdUntil else { return }
        guard displayWasOn else { report(.watching); return }
        let seen = scanBox.snapshot()
        let faceVisible = seen.faceAt.map { now.timeIntervalSince($0) < 0.8 } ?? false
        if now < lookUntil {
            report(faceVisible && settings.faceUnlockBlink ? .waitingBlink : .scanning)
        } else if lookStarted > .distantPast, now.timeIntervalSince(lookUntil) < 0.3,
                  let faceAt = seen.faceAt, faceAt > lookStarted, (seen.matchAt ?? .distantPast) < lookStarted {
            // Asked to look, saw a face, and it never matched: say so, then keep watching quietly.
            lookStarted = .distantPast
            holdUntil = now.addingTimeInterval(1.6)
            report(.notRecognised)
        } else {
            report(faceVisible ? .waitingBlink : .watching)
        }
    }

    private func stopScan(result: Status? = nil) {
        if scanning { FaceLog.write("camera off") }
        camera.stop()
        matcher = nil
        if scanning { lastScanEnded = Date() }
        scanning = false
        holdUntil = .distantPast
        report(result ?? .idle)
    }

    private func recognised(how: String) {
        guard scanning, SessionState.isScreenLocked, SessionState.isOnConsole else { return }
        FaceLog.write("recognised (\(how)); typing the password")
        stopScan(result: .recognised)
        guard let password = FaceVault.password(), !password.isEmpty else { FaceLog.write("no saved password"); return }
        typedAttempts += 1
        busy = true
        Self.log.notice("face recognised; opening the lock screen")
        // Straight away: the check mark plays while macOS opens.
        PasswordTyper.type(password)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            MainActor.assumeIsolated { self?.checkOpened() }
        }
    }

    private func checkOpened() {
        busy = false
        guard SessionState.isScreenLocked else { notice = nil; return }
        Self.log.error("still locked after typing the saved password")
        FaceLog.write("still locked after typing the saved password")
        holdUntil = Date().addingTimeInterval(1.6)
        report(.notRecognised)
        if typedAttempts >= 2 {
            notice = "Kayıtlı parola kilidi açmadı. Parolanı değiştirdiysen Islet'e yeni parolayı kaydet."
        }
    }

    private func report(_ new: Status) {
        guard new != status else { return }
        status = new
        onStatus?(new)
    }

    // MARK: Helpers

    /// Seconds since the keyboard, trackpad or mouse was last touched.
    static func idleSeconds() -> Double {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return .infinity }
        defer { IOObjectRelease(service) }
        guard let value = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber else { return .infinity }
        return value.doubleValue / 1_000_000_000
    }

    /// Checks the password against this Mac's account before keeping it.
    nonisolated static func verify(_ password: String) -> Bool {
        guard let node = try? ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeLocalNodes)),
              let record = try? node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil) else { return false }
        return (try? record.verifyPassword(password)) != nil
    }

    func savePassword(_ password: String) -> Bool {
        guard FaceVault.savePassword(password) else { return false }
        notice = nil
        refresh()
        return true
    }

    func deletePassword() {
        FaceVault.deletePassword()
        refresh()
    }

    func saveTemplate(_ template: FaceTemplate) -> Bool {
        let ok = FaceVault.saveTemplate(template)
        FaceLog.write("enrolled (\(ok ? "saved" : "NOT saved")): " + template.debugReport())
        refresh()
        return ok
    }

    func deleteTemplate() {
        FaceVault.deleteTemplate()
        refresh()
    }

    var debugState: String {
        "enabled=\(settings.faceUnlockEnabled) identity=\(FaceIdentity.available) template=\(hasTemplate) old=\(hasOldTemplate) samples=\(sampleCount) password=\(hasPassword) camera=\(FaceCamera.authorized) ax=\(AXIsProcessTrusted()) status=\(status) locked=\(SessionState.isScreenLocked) idle=\(Int(Self.idleSeconds()))"
    }
}

/// Types a password into whatever has the keyboard (here: the lock screen's password field).
@MainActor
enum PasswordTyper {
    private struct Stroke { let code: CGKeyCode; let flags: CGEventFlags }

    static func type(_ password: String) {
        let map = strokes()
        let source = CGEventSource(stateID: .hidSystemState)
        var events: [CGEvent] = []
        func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
                e.flags = flags
                events.append(e)
            }
        }
        // Clear anything already typed, then the password, then Return.
        key(CGKeyCode(kVK_ANSI_A), .maskCommand)
        key(CGKeyCode(kVK_Delete))
        for character in password {
            if let stroke = map[String(character)] {
                key(stroke.code, stroke.flags)
            } else {
                let units = Array(String(character).utf16)
                for down in [true, false] {
                    guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                    units.withUnsafeBufferPointer { e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: $0.baseAddress) }
                    events.append(e)
                }
            }
        }
        key(CGKeyCode(kVK_Return))
        let sendable = SendableEvents(events)
        DispatchQueue.global(qos: .userInteractive).async {
            for event in sendable.events {
                event.post(tap: .cghidEventTap)
                usleep(4_000)
            }
        }
    }

    /// Every character the current layout can type, with the key and modifiers that type it.
    private static func strokes() -> [String: Stroke] {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var map: [String: Stroke] = [:]
        let layers: [(UInt32, CGEventFlags)] = [(0, []), (UInt32(shiftKey >> 8) & 0xFF, .maskShift),
                                               (UInt32(optionKey >> 8) & 0xFF, .maskAlternate),
                                               (UInt32((shiftKey | optionKey) >> 8) & 0xFF, [.maskShift, .maskAlternate])]
        data.withUnsafeBytes { buffer in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return }
            for (state, flags) in layers {
                for code in 0..<128 {
                    var dead: UInt32 = 0
                    var length = 0
                    var chars = [UniChar](repeating: 0, count: 4)
                    let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDown), state, UInt32(LMGetKbdType()),
                                                OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
                    guard status == noErr, length == 1 else { continue }
                    let key = String(utf16CodeUnits: chars, count: length)
                    if map[key] == nil { map[key] = Stroke(code: CGKeyCode(code), flags: flags) }
                }
            }
        }
        return map
    }
}

/// When the camera last saw a face, and the owner's face, shared between the camera queue and the main
/// thread — and a running tally of what it saw, for the local log.
private final class ScanBox: @unchecked Sendable {
    struct Tally {
        var since = Date()
        var frames = 0
        var faces = 0
        var bestScore: Float = .infinity
        var bestDistance: Float = .infinity
        var limit: Float = 0
        var matched = 0
        var blinked = false
        var eyesLow = Double.infinity, eyesHigh = 0.0
        var darkLow = Double.infinity, darkHigh = 0.0
    }

    private let lock = NSLock()
    private var faceAt: Date?
    private var matchAt: Date?
    private var tally = Tally()

    func saw(_ update: FaceMatcher.Update) {
        let now = Date()
        lock.withLock {
            tally.frames += 1
            guard update.face else { return }
            faceAt = now
            if update.score <= 1 && update.shapeOK { matchAt = now }
            tally.faces += 1
            tally.bestScore = min(tally.bestScore, update.score)
            tally.bestDistance = min(tally.bestDistance, update.bestDistance)
            tally.limit = update.limit
            tally.matched = max(tally.matched, update.matchedFrames)
            tally.blinked = tally.blinked || update.blinked
            tally.eyesLow = min(tally.eyesLow, update.eyes)
            tally.eyesHigh = max(tally.eyesHigh, update.eyes)
            tally.darkLow = min(tally.darkLow, update.contrast)
            tally.darkHigh = max(tally.darkHigh, update.contrast)
        }
    }

    func faceWithin(_ seconds: TimeInterval) -> Bool {
        lock.withLock { faceAt.map { Date().timeIntervalSince($0) < seconds } ?? false }
    }

    func takeTally() -> Tally {
        lock.withLock {
            let taken = tally
            tally = Tally()
            return taken
        }
    }

    /// Puts a tally back (nothing worth a line yet), adding what came in meanwhile.
    func keepTally(_ old: Tally) {
        lock.withLock {
            var merged = old
            merged.frames += tally.frames
            merged.faces += tally.faces
            merged.bestScore = min(merged.bestScore, tally.bestScore)
            merged.matched = max(merged.matched, tally.matched)
            merged.blinked = merged.blinked || tally.blinked
            merged.eyesLow = min(merged.eyesLow, tally.eyesLow)
            merged.eyesHigh = max(merged.eyesHigh, tally.eyesHigh)
            merged.darkLow = min(merged.darkLow, tally.darkLow)
            merged.darkHigh = max(merged.darkHigh, tally.darkHigh)
            tally = merged
        }
    }

    func snapshot() -> (faceAt: Date?, matchAt: Date?) {
        lock.withLock { (faceAt, matchAt) }
    }

    func reset() {
        lock.withLock {
            faceAt = nil
            matchAt = nil
        }
    }
}

/// How many camera frames get looked at: all of them once a face is there, fewer while nobody is.
private final class ScanPace: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var isDark = false

    var dark: Bool {
        get { lock.withLock { isDark } }
        set { lock.withLock { isDark = newValue } }
    }

    func take(faceRecently: Bool) -> Bool {
        lock.withLock {
            count += 1
            let every = faceRecently ? 1 : (isDark ? 10 : 3)
            return count % every == 0
        }
    }
}

/// A short local record of what face unlock did while the Mac was locked — events and numbers only, no
/// pictures and nothing secret — in ~/Library/Logs/Islet/face-unlock.log, to see why it didn't open.
enum FaceLog {
    private static let queue = DispatchQueue(label: "app.islet.face.log", qos: .utility)
    nonisolated static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Islet/face-unlock.log")

    nonisolated static func write(_ line: String) {
        let stamp = Date().formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .current))
        let text = "\(stamp) \(line)\n"
        queue.async {
            let manager = FileManager.default
            try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Kept small: past 256 KB only the newer half stays.
            if let size = (try? manager.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 256_000,
               let data = try? Data(contentsOf: url) {
                try? data.suffix(128_000).write(to: url)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(Data(text.utf8))
                try? handle.close()
            } else {
                try? Data(text.utf8).write(to: url)
            }
        }
    }
}

private struct SendableEvents: @unchecked Sendable {
    let events: [CGEvent]
    init(_ events: [CGEvent]) { self.events = events }
}
