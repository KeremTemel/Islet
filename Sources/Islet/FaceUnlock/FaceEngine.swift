import AVFoundation
import CoreImage
import Foundation
import OSLog
import Security
import Vision

// Recognising the Mac's owner with the built-in camera. Everything stays on the Mac: Vision finds the
// face and its landmarks, and two things are kept from each look — the face's identity print (see
// `FaceIdentity`) and the shape of the landmarks. Neither is a photo.
//
// This is not Face ID: the camera sees no depth, so an identical twin, or a video of the owner, might pass.
// Asking for a blink stops plain photos.

/// One look at a face.
struct FaceSample: @unchecked Sendable {
    /// Who this face is, as Apple's face-identity print, unit length (nil when it wasn't asked for or
    /// couldn't be made).
    let identity: [Float]?
    /// Landmark positions in the straightened face, 0…1; only for faces looking at the camera.
    let geometry: [Float]
    /// Head turn: nose sideways from between the eyes, in eye distances (raw camera image, not mirrored).
    let yaw: Double
    /// Nose below the eyes, in eye distances; grows when looking down.
    let noseDrop: Double
    /// Eye height over width, both eyes averaged; drops when blinking.
    let eyeOpenness: Double
    /// The face's width as a share of the frame's.
    let faceWidth: Double
    /// How much dark (iris, pupil, lashes) the two eye patches of the straightened face hold; drops when
    /// the eyes close. A second blink signal next to `eyeOpenness`, from the pixels rather than the landmarks.
    var eyeContrast: Double = 0

    var frontal: Bool { abs(yaw) < 0.12 }
}

enum FaceAnalyzer {
    static let side: CGFloat = 160
    private static let context = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: false])

    /// Finds the biggest face in a camera frame and describes it. Nil if there's no usable face.
    static func analyze(_ pixels: CVPixelBuffer, withPrint: Bool) -> FaceSample? {
        analyze(CIImage(cvPixelBuffer: pixels), withPrint: withPrint)
    }

    static func analyze(_ image: CIImage, withPrint: Bool, crop: ((CGImage) -> Void)? = nil) -> FaceSample? {
        let size = image.extent.size
        // The newest face finder first (it finds faces the landmark request's own finder misses), then
        // the landmarks of the faces it found.
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        let finder = VNDetectFaceRectanglesRequest()
        guard (try? handler.perform([finder])) != nil, let found = finder.results, !found.isEmpty else { return nil }
        let request = VNDetectFaceLandmarksRequest()
        request.inputFaceObservations = found
        guard (try? handler.perform([request])) != nil,
              let face = request.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }),
              face.boundingBox.width >= 0.12,
              let landmarks = face.landmarks,
              let leftEye = landmarks.leftEye?.pointsInImage(imageSize: size), leftEye.count >= 4,
              let rightEye = landmarks.rightEye?.pointsInImage(imageSize: size), rightEye.count >= 4,
              let nose = landmarks.nose?.pointsInImage(imageSize: size), !nose.isEmpty,
              let all = landmarks.allPoints?.pointsInImage(imageSize: size), all.count >= 20 else { return nil }

        var a = centroid(leftEye), b = centroid(rightEye)
        if a.x > b.x { swap(&a, &b) }
        let eyeDistance = hypot(b.x - a.x, b.y - a.y)
        guard eyeDistance > 8 else { return nil }
        let angle = atan2(b.y - a.y, b.x - a.x)
        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)

        // Eyes level, a fixed distance apart, at the same spot of a 160 × 160 square.
        let scale = side * 0.35 / eyeDistance
        let align = CGAffineTransform(translationX: -mid.x, y: -mid.y)
            .concatenating(CGAffineTransform(rotationAngle: -angle))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: side / 2, y: side * 0.62))

        func aligned(_ points: [CGPoint]) -> [CGPoint] { points.map { $0.applying(align) } }
        let eyesA = aligned(leftEye), eyesB = aligned(rightEye)
        let openness = (openness(eyesA) + openness(eyesB)) / 2
        let noseCenter = centroid(aligned(nose))
        let yaw = Double((noseCenter.x - side / 2) / (side * 0.35))
        let noseDrop = Double((side * 0.62 - noseCenter.y) / (side * 0.35))

        var geometry: [Float] = []
        if abs(yaw) < 0.12 {
            for p in aligned(all) {
                geometry.append(Float(p.x / side))
                geometry.append(Float(p.y / side))
            }
        }

        var identity: [Float]?
        var contrast = 0.0
        if withPrint {
            if let cut = cutOut(image, align: align) {
                crop?(cut)
                contrast = eyeContrast(cut)
            }
            identity = FaceIdentity.make(for: face, with: handler)
        }
        return FaceSample(identity: identity, geometry: geometry, yaw: yaw, noseDrop: noseDrop, eyeOpenness: Double(openness),
                          faceWidth: Double(face.boundingBox.width), eyeContrast: contrast)
    }

    /// How dark the darkest bit of each eye patch is against the rest of it (the straightened face puts the
    /// eyes at the same spot every time). Open eyes show iris and pupil; closed ones mostly lid.
    static func eyeContrast(_ cut: CGImage) -> Double {
        let n = Int(side)
        var grey = [UInt8](repeating: 0, count: n * n)
        let drew = grey.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(cut, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drew else { return 0 }
        // Rows run top-down in memory; the eyes sit 0.62 of the way up, 0.35 of the width apart.
        let row = n - 1 - Int(side * 0.62)
        let halfWidth = Int(side * 0.11), halfHeight = Int(side * 0.05)
        var total = 0.0
        for column in [Int(side * 0.325), Int(side * 0.675)] {
            var values: [Int] = []
            for y in max(0, row - halfHeight)...min(n - 1, row + halfHeight) {
                for x in max(0, column - halfWidth)...min(n - 1, column + halfWidth) { values.append(Int(grey[y * n + x])) }
            }
            guard !values.isEmpty else { return 0 }
            values.sort()
            let median = Double(values[values.count / 2])
            let darkest = max(1, values.count / 8)
            let dark = Double(values[0..<darkest].reduce(0, +)) / Double(darkest)
            total += (median - dark) / max(24, median)
        }
        return total / 2
    }

    /// The straightened face in grey, the background faded to an even grey so it doesn't count.
    private static func cutOut(_ image: CIImage, align: CGAffineTransform) -> CGImage? {
        let square = CGRect(x: 0, y: 0, width: side, height: side)
        let face = image.transformed(by: align)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.08])
            .cropped(to: square)
        let grey = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: square)
        let mask = CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(x: side / 2, y: side * 0.5),
            "inputRadius0": side * 0.36, "inputRadius1": side * 0.47,
            "inputColor0": CIColor.white, "inputColor1": CIColor.black,
        ])?.outputImage?
            .transformed(by: CGAffineTransform(translationX: -side / 2, y: -side * 0.5)
                .concatenating(CGAffineTransform(scaleX: 0.86, y: 1.08))
                .concatenating(CGAffineTransform(translationX: side / 2, y: side * 0.5)))
            .cropped(to: square)
        guard let mask else { return nil }
        let blended = face.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: grey, kCIInputMaskImageKey: mask])
        return context.createCGImage(blended, from: square)
    }

    private static func centroid(_ points: [CGPoint]) -> CGPoint {
        let n = CGFloat(max(1, points.count))
        return CGPoint(x: points.reduce(0) { $0 + $1.x } / n, y: points.reduce(0) { $0 + $1.y } / n)
    }

    private static func openness(_ eye: [CGPoint]) -> CGFloat {
        let xs = eye.map(\.x), ys = eye.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max(), maxX - minX > 0.5 else { return 0 }
        return (maxY - minY) / (maxX - minX)
    }
}

// MARK: - Who the face is

/// Who a face belongs to, as 128 numbers: Apple's own face-identity print, the one Photos uses to group
/// people. Unlike a general description of a picture it hardly moves when the light, the crop or the sharpness
/// changes, and moves a lot when the person does (in a test on stock photos: the same face in other light
/// 0.08 or less apart, different people 0.31 or more). It isn't public API, so it's reached by name and every
/// step is checked; on a macOS without it there's no identity, and face unlock stays off rather than fall
/// back to something weaker.
enum FaceIdentity {
    private static let requestType: VNImageBasedRequest.Type? =
        NSClassFromString("VNCreateFaceprintRequest") as? VNImageBasedRequest.Type

    static var available: Bool { requestType != nil }

    /// The identity of a face Vision found in the image the handler holds.
    static func make(for face: VNFaceObservation, with handler: VNImageRequestHandler) -> [Float]? {
        guard let requestType else { return nil }
        let request = requestType.init()
        guard let accepting = request as? VNFaceObservationAccepting else { return nil }
        accepting.inputFaceObservations = [face]
        guard (try? handler.perform([request])) != nil,
              let result = request.results?.first as? NSObject,
              result.responds(to: NSSelectorFromString("faceprint")),
              let print = result.value(forKey: "faceprint") as? NSObject,
              ["descriptorData", "elementType", "elementCount"].allSatisfy({ print.responds(to: NSSelectorFromString($0)) }),
              let data = print.value(forKey: "descriptorData") as? Data,
              let type = (print.value(forKey: "elementType") as? NSNumber)?.intValue,
              let count = (print.value(forKey: "elementCount") as? NSNumber)?.intValue, count >= 64 else { return nil }
        var values: [Float]
        switch type {
        case 1 where data.count >= count * 4:
            values = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self).prefix(count)) }
        case 2 where data.count >= count * 8:
            values = data.withUnsafeBytes { $0.bindMemory(to: Double.self).prefix(count).map { Float($0) } }
        default:
            return nil
        }
        let length = values.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard length > 0, length.isFinite else { return nil }
        for i in values.indices { values[i] /= length }
        return values
    }

    /// 0 for the same print, about 0.3–0.6 for two different people.
    static func distance(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return .infinity }
        var dot: Float = 0
        for i in a.indices { dot += a[i] * b[i] }
        return 1 - dot
    }
}

// MARK: - The saved face

/// What's kept of the owner's face: identity prints of the face looking straight at the camera, the landmark
/// shapes, and how far a new look may be from them. Only the enrolment writes it — unlocking never adds to
/// it, so a face that once got in can't make itself more welcome.
struct FaceTemplate: Codable {
    var identities: [[Float]]
    var geometries: [[Float]]
    /// The owner's own distances × a margin, kept between `lowestLimit` and `highestLimit`.
    var limit: Float
    /// The widest distance between two of the owner's own enrolment looks (for the log).
    var spread: Float
    var geometryLimit: Float
    var created = Date()

    static let lowestLimit: Float = 0.13
    static let highestLimit: Float = 0.18
    /// Never more, whatever "Tanıma" says: well short of where other people start.
    static let ceiling: Float = 0.21

    var sampleCount: Int { identities.count }

    func loaded() -> LoadedFaceTemplate? {
        guard !identities.isEmpty else { return nil }
        return LoadedFaceTemplate(identities: identities, geometries: geometries, limit: limit, geometryLimit: geometryLimit)
    }

    /// Builds the template from the enrolment looks straight at the camera.
    static func make(from samples: [FaceSample]) -> FaceTemplate? {
        let frontal = samples.filter { $0.frontal && $0.identity != nil }
        guard frontal.count >= 4 else { return nil }
        let identities = frontal.compactMap(\.identity)
        var pairs: [Float] = []
        for i in identities.indices { for j in identities.indices where j > i { pairs.append(FaceIdentity.distance(identities[i], identities[j])) } }
        let spread = pairs.max() ?? 0
        let limit = min(highestLimit, max(lowestLimit, spread * 2.5))

        let shapes = frontal.map(\.geometry).filter { !$0.isEmpty }
        var shapePairs: [Float] = []
        for i in shapes.indices { for j in shapes.indices where j > i { shapePairs.append(geometryDistance(shapes[i], shapes[j])) } }
        let geometryLimit = (shapePairs.max() ?? 0.02) * 1.4 + 0.008
        return FaceTemplate(identities: identities, geometries: shapes, limit: limit, spread: spread, geometryLimit: geometryLimit)
    }

    /// Numbers only (no pictures), for islet://debug/face-template.
    func debugReport() -> String {
        var pairs: [Float] = []
        for i in identities.indices { for j in identities.indices where j > i { pairs.append(FaceIdentity.distance(identities[i], identities[j])) } }
        pairs.sort()
        return String(format: "looks %d, shapes %d, spread %.3f, limit %.3f, shape limit %.4f, pairs min %.3f median %.3f max %.3f",
                      identities.count, geometries.count, spread, limit, geometryLimit,
                      pairs.first ?? .nan, pairs.isEmpty ? .nan : pairs[pairs.count / 2], pairs.last ?? .nan)
    }
}

struct LoadedFaceTemplate: @unchecked Sendable {
    let identities: [[Float]]
    let geometries: [[Float]]
    let limit: Float
    let geometryLimit: Float
}

/// Root-mean-square distance between two landmark shapes of the same length.
func geometryDistance(_ a: [Float], _ b: [Float]) -> Float {
    guard a.count == b.count, !a.isEmpty else { return .infinity }
    var sum: Float = 0
    for i in a.indices { let d = a[i] - b[i]; sum += d * d }
    return (sum / Float(a.count)).squareRoot()
}

// MARK: - Matching

/// Watches a run of camera frames and decides whether they show the owner, alive.
final class FaceMatcher: @unchecked Sendable {
    struct Update: Sendable {
        var face = false
        var frontal = false
        /// Identity distance over the limit: under 1 passes.
        var score: Float = .infinity
        /// The closest identity distance of this run (for the log).
        var bestDistance: Float = .infinity
        var limit: Float = 0
        var shapeOK = false
        var blinked = false
        var matchedFrames = 0
        var done = false
        /// The two blink signals this frame (for the diagnostics log).
        var eyes = 0.0
        var contrast = 0.0
        /// Which signal caught the blink and how (for the log).
        var blinkNote = ""
    }

    /// Frames that must match, with no clear mismatch in between.
    static let framesNeeded = 4

    private let gate = NSLock()
    private var blinkFree = Date.distantPast
    /// Until then a match alone is enough, without a blink (the owner asked with a key, the lid or the notch).
    var blinkFreeUntil: Date {
        get { gate.withLock { blinkFree } }
        set { gate.withLock { blinkFree = newValue } }
    }

    private let template: LoadedFaceTemplate
    private let limit: Float
    private let needsBlink: Bool
    private var frame = 0
    private var missing = 0
    private var matched = 0
    private var lids = BlinkTrack(dip: 0.66, floor: 0.12)
    private var darkness = BlinkTrack(dip: 0.62, floor: 0.12)
    private var blinked = false
    private var blinkNote = ""
    private var lastScore: Float = .infinity
    private var lastShapeOK = false
    private var bestDistance: Float = .infinity

    init(template: LoadedFaceTemplate, leniency: Double, needsBlink: Bool) {
        self.template = template
        self.limit = min(FaceTemplate.ceiling, template.limit * Float(leniency))
        self.needsBlink = needsBlink
    }

    /// Every frame: an identity print takes a few milliseconds, and each one is a chance to finish sooner.
    var wantsPrint: Bool { true }

    func feed(_ sample: FaceSample?) -> Update {
        frame += 1
        guard let sample, sample.faceWidth > 0.14 else {
            // The face finder can miss a frame or two mid-blink; only a face gone for a moment counts as lost.
            missing += 1
            if missing > 12 {
                // Lost the face: start over, so the blink and the match belong to the same face.
                matched = 0
                lids.reset()
                darkness.reset()
                blinked = false
                blinkNote = ""
            }
            return Update(limit: limit)
        }
        missing = 0
        // Either signal will do: the landmarks sometimes keep drawing open eyes through a blink.
        let byLids = lids.feed(sample.eyeOpenness, frame: frame)
        let byDarkness = darkness.feed(sample.eyeContrast, frame: frame)
        if !blinked, let seen = byLids ?? byDarkness {
            blinked = true
            let signal = byLids != nil && byDarkness != nil ? "lids+eyes" : byLids != nil ? "lids" : "eyes"
            blinkNote = String(format: "%@, %d frames shut, %.2f of %.2f", signal, seen.closedRun, seen.lowest, seen.open)
        }
        var update = Update(face: true, frontal: sample.frontal, limit: limit, blinked: blinked, eyes: sample.eyeOpenness,
                            contrast: sample.eyeContrast, blinkNote: blinkNote)
        // Shut eyes change the face: those frames neither match nor count against.
        let eyesShut = lids.dipping || darkness.dipping
        if let identity = sample.identity, sample.frontal, !eyesShut {
            let distance = template.identities.map { FaceIdentity.distance(identity, $0) }.min() ?? .infinity
            bestDistance = min(bestDistance, distance)
            lastScore = distance / limit
            let shape = template.geometries.map { geometryDistance($0, sample.geometry) }.min() ?? .infinity
            lastShapeOK = template.geometries.isEmpty || shape <= template.geometryLimit
            if lastScore <= 1, lastShapeOK {
                matched += 1
            } else if lastScore > 1.5 {
                // Clearly someone else: the run starts over.
                matched = 0
            } else {
                matched = max(0, matched - 1)
            }
        }
        update.score = lastScore
        update.bestDistance = bestDistance
        update.shapeOK = lastShapeOK
        update.matchedFrames = matched
        update.done = matched >= Self.framesNeeded && (blinked || !needsBlink || Date() < blinkFreeUntil)
        return update
    }
}

/// One blink as a signal saw it (for the log).
struct BlinkSeen: Sendable {
    /// Closed frames in a row, at most.
    var closedRun = 0
    var lowest = 0.0
    var open = 0.0
}

/// A blink in one signal: it drops well under its usual level for at least two frames in a row, then comes
/// back. One low frame on its own (a camera hiccup, a crop that slipped) doesn't count, or a held-up photo
/// could "blink" by accident; a real blink keeps the eyes shut for three or more frames at 30 a second.
private struct BlinkTrack {
    static let closedNeeded = 2
    let dip: Double
    let floor: Double
    private var levels: [Double] = []
    private var closedSince: Int?
    private var run = 0
    private var longestRun = 0
    private var lowest = Double.infinity

    init(dip: Double, floor: Double) {
        self.dip = dip
        self.floor = floor
    }

    /// In the middle of a dip (eyes going shut or shut).
    var dipping: Bool { closedSince != nil }

    /// The blink, on the frame the eyes open again after a short dip.
    mutating func feed(_ level: Double, frame: Int) -> BlinkSeen? {
        levels.append(level)
        if levels.count > 30 { levels.removeFirst() }
        guard levels.count >= 6 else { return nil }
        let open = levels.sorted()[levels.count * 3 / 4]
        guard open > floor else { return nil }
        if level < open * dip {
            if closedSince == nil {
                closedSince = frame
                run = 0
                longestRun = 0
                lowest = .infinity
            }
            run += 1
            longestRun = max(longestRun, run)
            lowest = min(lowest, level)
        } else if let since = closedSince {
            // Half open breaks the run (closing and opening pass through it); open again ends the dip.
            run = 0
            if level > open * 0.8 {
                closedSince = nil
                guard frame - since <= 16, longestRun >= Self.closedNeeded else { return nil }
                return BlinkSeen(closedRun: longestRun, lowest: lowest, open: open)
            }
        }
        return nil
    }

    mutating func reset() {
        levels.removeAll()
        closedSince = nil
        run = 0
        longestRun = 0
    }
}

// MARK: - Camera

/// The built-in camera, delivering frames on its own queue.
final class FaceCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "app.islet.face.camera", qos: .userInitiated)
    let session = AVCaptureSession()
    private var configured = false
    private let lock = NSLock()
    private var handler: ((CVPixelBuffer) -> Void)?
    nonisolated static let log = Logger(subsystem: "app.islet.Islet", category: "face")

    static var authorized: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized }

    static func requestAccess(_ done: @escaping @Sendable (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video, completionHandler: done)
    }

    /// The Mac's own camera (not an iPhone's Continuity Camera).
    private static var device: AVCaptureDevice? {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified)
            .devices.first ?? AVCaptureDevice.default(for: .video)
    }

    /// Sets the camera up without switching it on, so a later start is quicker.
    func prepare() {
        queue.async { [self] in
            if !configured { configured = configure() }
        }
    }

    func start(_ onFrame: @escaping (CVPixelBuffer) -> Void) {
        lock.withLock { handler = onFrame }
        queue.async { [self] in
            if !configured { configured = configure() }
            guard configured, !session.isRunning else { return }
            session.startRunning()
        }
    }

    func stop() {
        lock.withLock { handler = nil }
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    private func configure() -> Bool {
        guard let device = Self.device, let input = try? AVCaptureDeviceInput(device: device) else {
            Self.log.error("no camera")
            return false
        }
        session.beginConfiguration()
        session.sessionPreset = session.canSetSessionPreset(.vga640x480) ? .vga640x480 : .medium
        guard session.canAddInput(input) else { session.commitConfiguration(); return false }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { session.commitConfiguration(); return false }
        session.addOutput(output)
        // Always the camera's own (unmirrored) picture, so head turns mean the same in every frame.
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        session.commitConfiguration()
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer), let handler = lock.withLock({ handler }) else { return }
        handler(pixels)
    }
}

// MARK: - Keychain

/// The face template and the login password live in the login keychain, readable only by Islet.
enum FaceVault {
    private static let service = "app.islet.faceunlock"

    static func saveTemplate(_ template: FaceTemplate) -> Bool {
        guard let data = try? JSONEncoder().encode(template) else { return false }
        return save(data, account: "face")
    }

    static func template() -> FaceTemplate? {
        load(account: "face").flatMap { try? JSONDecoder().decode(FaceTemplate.self, from: $0) }
    }

    static func savePassword(_ password: String) -> Bool { save(Data(password.utf8), account: "login:\(NSUserName())") }
    static func password() -> String? { load(account: "login:\(NSUserName())").flatMap { String(data: $0, encoding: .utf8) } }
    static var hasPassword: Bool { exists(account: "login:\(NSUserName())") }
    /// A face record this version can use (an older kind doesn't count: it needs enrolling again).
    static var hasTemplate: Bool { template() != nil }
    /// A face record from before identity prints, which no longer opens anything.
    static var hasOldTemplate: Bool { exists(account: "face") && template() == nil }

    static func deleteTemplate() { delete(account: "face") }
    static func deletePassword() { delete(account: "login:\(NSUserName())") }

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    private static func save(_ data: Data, account: String) -> Bool {
        delete(account: account)
        var item = query(account)
        item[kSecValueData as String] = data
        item[kSecAttrLabel as String] = account == "face" ? "Islet yüz kaydı" : "Islet yüzle kilit açma"
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    private static func load(account: String) -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func exists(account: String) -> Bool {
        var q = query(account)
        q[kSecReturnAttributes as String] = true
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    private static func delete(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
