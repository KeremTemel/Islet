import AppKit
import CoreImage
import ImageIO
import Vision
import ScreenCaptureKit
import SwiftUI

/// Development check of the face pipeline without the camera (islet://debug/face-selftest, IsletDebug
/// only): draws cartoon faces, enrolls one of them from a few head poses and scores the others against it.
/// It shows the pipeline runs end to end; it says nothing about how well real faces are told apart.
@MainActor
enum FaceSelfTest {
    static func run(folder: URL) -> String {
        var lines: [String] = []
        let owner = "🧑🏻", others = ["👩🏽", "🧔🏿", "👴🏼"]
        // Poses: (turn in degrees, shift, scale, tilt)
        let poses: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0, 0, 1, 0), (0, 12, 0.95, 3), (0, -10, 1.05, -4), (0, 6, 1, 2), (18, 0, 1, 0), (-18, 0, 1, 0), (0, 0, 0.9, 6),
        ]
        var samples: [FaceSample] = []
        for (i, pose) in poses.enumerated() {
            let image = frame(owner, turn: pose.0, shift: pose.1, scale: pose.2, tilt: pose.3)
            let sample = FaceAnalyzer.analyze(image, withPrint: true) { crop in
                if i < 3 { save(crop, to: folder.appendingPathComponent("face-crop-\(i).png")) }
            }
            if let sample {
                samples.append(sample)
                lines.append(String(format: "enroll %d: yaw %.2f drop %.2f eyes %.2f width %.2f frontal %@ identity %@",
                                    i, sample.yaw, sample.noseDrop, sample.eyeOpenness, sample.faceWidth,
                                    sample.frontal ? "yes" : "no", sample.identity == nil ? "no" : "yes"))
            } else {
                lines.append("enroll \(i): no face")
            }
        }
        if let first = Optional(frame(owner, turn: 0, shift: 0, scale: 1, tilt: 0)), let cg = CIContext().createCGImage(first, from: first.extent) {
            save(cg, to: folder.appendingPathComponent("face-frame.png"))
        }
        guard let template = FaceTemplate.make(from: samples), let loaded = template.loaded() else {
            lines.append("template: could not be made from \(samples.count) samples (identity prints: \(FaceIdentity.available ? "available" : "MISSING"))")
            return lines.joined(separator: "\n")
        }
        lines.append("template: " + template.debugReport())
        func score(_ face: String, shift: CGFloat, tilt: CGFloat) -> String {
            let matcher = FaceMatcher(template: loaded, leniency: 1, needsBlink: false)
            var last = FaceMatcher.Update()
            for step in 0..<6 {
                let image = frame(face, turn: 0, shift: shift + CGFloat(step), scale: 1.02, tilt: tilt)
                last = matcher.feed(FaceAnalyzer.analyze(image, withPrint: true))
            }
            return String(format: "%@ score %.2f shape %@ matched %d → %@", face, last.score, last.shapeOK ? "ok" : "off",
                          last.matchedFrames, last.done ? "RECOGNISED" : "not recognised")
        }
        // How long one camera frame takes to look at (face, landmarks and identity print).
        let probe = frame(owner, turn: 0, shift: 3, scale: 1, tilt: 1)
        _ = FaceAnalyzer.analyze(probe, withPrint: true)
        let clock = Date()
        for _ in 0..<10 { _ = FaceAnalyzer.analyze(probe, withPrint: true) }
        lines.append(String(format: "one frame: %.0f ms", Date().timeIntervalSince(clock) * 100))
        lines.append("same face, new pose: " + score(owner, shift: -6, tilt: 1.5))
        // Watching on its own: the owner's face opens only once it blinks, even if a frame is missed mid-blink.
        if let base = FaceAnalyzer.analyze(frame(owner, turn: 0, shift: 2, scale: 1, tilt: 0.5), withPrint: true) {
            func eyes(_ k: Double) -> FaceSample {
                FaceSample(identity: base.identity, geometry: base.geometry, yaw: base.yaw, noseDrop: base.noseDrop,
                           eyeOpenness: base.eyeOpenness * k, faceWidth: base.faceWidth)
            }
            let watch = FaceMatcher(template: loaded, leniency: 1, needsBlink: true)
            var before = false
            for _ in 0..<12 where watch.feed(eyes(1)).done { before = true }
            var after = false
            for sample in [eyes(0.4), nil, eyes(0.35), eyes(1), eyes(1)] where !after { after = watch.feed(sample).done }
            lines.append("watching: opens before a blink \(before ? "YES (wrong)" : "no"), after the blink \(after ? "yes" : "NO (wrong)")")
            let asked = FaceMatcher(template: loaded, leniency: 1, needsBlink: true)
            asked.blinkFreeUntil = Date().addingTimeInterval(5)
            var frames = 0
            for i in 1...12 where frames == 0 { if asked.feed(eyes(1)).done { frames = i } }
            lines.append("asked with a key: opens after \(frames) frames without a blink")
            let stranger = FaceMatcher(template: loaded, leniency: 1, needsBlink: true)
            var other: FaceSample?
            if let print = FaceAnalyzer.analyze(frame(others[0], turn: 0, shift: 2, scale: 1, tilt: 0.5), withPrint: true) { other = print }
            var strangerOpened = false
            if let other {
                func otherEyes(_ k: Double) -> FaceSample {
                    FaceSample(identity: other.identity, geometry: other.geometry, yaw: other.yaw, noseDrop: other.noseDrop,
                               eyeOpenness: base.eyeOpenness * k, faceWidth: other.faceWidth)
                }
                for k in [1, 1, 1, 1, 1, 1, 1, 0.4, 0.35, 1, 1, 1] as [Double] where stranger.feed(otherEyes(k)).done { strangerOpened = true }
            }
            lines.append("someone else blinking: \(strangerOpened ? "OPENS (wrong)" : "stays locked")")
            // The landmarks keep drawing open eyes, but the eye patches go dark-less for a moment.
            let pixelBlink = FaceMatcher(template: loaded, leniency: 1, needsBlink: true)
            func lidsStay(_ k: Double) -> FaceSample {
                FaceSample(identity: base.identity, geometry: base.geometry, yaw: base.yaw, noseDrop: base.noseDrop,
                           eyeOpenness: base.eyeOpenness, faceWidth: base.faceWidth, eyeContrast: 0.5 * k)
            }
            var beforePixels = false, afterPixels = false
            for _ in 0..<10 where pixelBlink.feed(lidsStay(1)).done { beforePixels = true }
            for k in [0.3, 0.25, 1, 1] as [Double] where !afterPixels { afterPixels = pixelBlink.feed(lidsStay(k)).done }
            lines.append("blink seen only in the pixels: before \(beforePixels ? "OPENS (wrong)" : "no"), after \(afterPixels ? "opens" : "NO (wrong)")")
            // A held-up photo: steady eyes with one bad frame in either signal must not count as a blink.
            let lidGlitch = FaceMatcher(template: loaded, leniency: 1, needsBlink: true)
            var lidGlitchOpened = false
            for k in [1, 1, 1, 1, 1, 1, 1, 1, 0.3, 1, 1, 1, 1] as [Double] where lidGlitch.feed(eyes(k)).done { lidGlitchOpened = true }
            let pixelGlitch = FaceMatcher(template: loaded, leniency: 1, needsBlink: true)
            var pixelGlitchOpened = false
            for k in [1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1, 1, 1] as [Double] where pixelGlitch.feed(lidsStay(k)).done { pixelGlitchOpened = true }
            let twoGlitches = FaceMatcher(template: loaded, leniency: 1, needsBlink: true)
            var twoGlitchesOpened = false
            for k in [1, 1, 1, 1, 1, 1, 1, 1, 0, 0.7, 0, 1, 1, 1] as [Double] where twoGlitches.feed(lidsStay(k)).done { twoGlitchesOpened = true }
            lines.append("one bad frame: lids \(lidGlitchOpened ? "OPENS (wrong)" : "stays locked"), pixels \(pixelGlitchOpened ? "OPENS (wrong)" : "stays locked"), two apart \(twoGlitchesOpened ? "OPENS (wrong)" : "stays locked")")
            // The pixel signal on a real picture (it has to stand clear of its floor to count at all).
            lines.append(String(format: "eye darkness of %@: %.2f (counts above 0.12)", owner, base.eyeContrast))
        }
        // Cartoons carry no identity, so these only show the pipeline runs; debug/face-bench checks real faces.
        for other in others { lines.append("other cartoon face: " + score(other, shift: 4, tilt: -1)) }
        return lines.joined(separator: "\n")
    }

    /// Real faces through the same pipeline as the camera (islet://debug/face-bench?path=…, IsletDebug only):
    /// every face in the pictures of a folder gets an identity print; then how far apart different people are,
    /// against the limits, and how far one face moves when only its light or sharpness changes.
    static func bench(folder: URL) -> String {
        var files: [URL] = []
        if let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) {
            for case let url as URL in walk where ["jpg", "jpeg", "png", "heic"].contains(url.pathExtension.lowercased()) {
                files.append(url.resolvingSymlinksInPath())
            }
        }
        let context = CIContext()
        var faces: [(identity: [Float], crop: CIImage)] = []
        for url in files {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: 1400, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { continue }
            let image = CIImage(cgImage: picture)
            let finder = VNDetectFaceRectanglesRequest()
            guard (try? VNImageRequestHandler(ciImage: image).perform([finder])) != nil else { continue }
            for found in finder.results ?? [] where found.boundingBox.width * image.extent.width > 70 {
                // Cut a camera-like frame around the face, so it fills it the way it does at the Mac.
                let box = VNImageRectForNormalizedRect(found.boundingBox, Int(image.extent.width), Int(image.extent.height))
                let frame = box.insetBy(dx: -box.width * 0.8, dy: -box.height * 0.6).intersection(image.extent)
                let moved = image.cropped(to: frame).transformed(by: CGAffineTransform(translationX: -frame.minX, y: -frame.minY))
                guard let cut = context.createCGImage(moved, from: CGRect(origin: .zero, size: frame.size)) else { continue }
                let crop = CIImage(cgImage: cut)
                guard let identity = FaceAnalyzer.analyze(crop, withPrint: true)?.identity else { continue }
                // The same stock picture used twice isn't two people.
                if faces.contains(where: { FaceIdentity.distance($0.identity, identity) < 0.02 }) { continue }
                faces.append((identity, crop))
            }
        }
        var others: [Float] = []
        for i in faces.indices { for j in faces.indices where j > i { others.append(FaceIdentity.distance(faces[i].identity, faces[j].identity)) } }
        others.sort()
        var same: [Float] = []
        for face in faces.prefix(40) {
            let changes: [CIImage] = [
                face.crop.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: 0.12]),
                face.crop.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -1.0]),
                face.crop.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 1.5]).cropped(to: face.crop.extent),
                face.crop.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 3800, y: 0)]),
            ]
            for changed in changes {
                guard let cg = context.createCGImage(changed, from: face.crop.extent),
                      let identity = FaceAnalyzer.analyze(CIImage(cgImage: cg), withPrint: true)?.identity else { continue }
                same.append(FaceIdentity.distance(identity, face.identity))
            }
        }
        same.sort()
        func at(_ list: [Float], _ share: Double) -> Float { list.isEmpty ? .nan : list[min(list.count - 1, Int(Double(list.count) * share))] }
        let pairs = Double(max(1, others.count))
        return [
            "pictures \(files.count), different faces \(faces.count), pairs \(others.count)",
            String(format: "different people: min %.3f, 1%% %.3f, 5%% %.3f, median %.3f", at(others, 0), at(others, 0.01), at(others, 0.05), at(others, 0.5)),
            String(format: "same face, other light or blur: median %.3f, 95%% %.3f, max %.3f (n %d)", at(same, 0.5), at(same, 0.95), at(same, 1), same.count),
            String(format: "different people that would pass: %d at %.2f (%.1f%%), %d at %.2f (%.1f%%)",
                   others.filter { $0 <= FaceTemplate.highestLimit }.count, FaceTemplate.highestLimit,
                   Double(others.filter { $0 <= FaceTemplate.highestLimit }.count) * 100 / pairs,
                   others.filter { $0 <= FaceTemplate.ceiling }.count, FaceTemplate.ceiling,
                   Double(others.filter { $0 <= FaceTemplate.ceiling }.count) * 100 / pairs),
        ].joined(separator: "\n")
    }

    /// A 640 × 480 "camera frame" with one cartoon face, a soft background and a little noise.
    private static func frame(_ face: String, turn: CGFloat, shift: CGFloat, scale: CGFloat, tilt: CGFloat) -> CIImage {
        let size = CGSize(width: 640, height: 480)
        let image = NSImage(size: size, flipped: false) { rect in
            NSGradient(starting: NSColor(white: 0.78, alpha: 1), ending: NSColor(white: 0.55, alpha: 1))?.draw(in: rect, angle: 90)
            guard let context = NSGraphicsContext.current?.cgContext else { return true }
            context.translateBy(x: rect.midX + shift + turn * 1.2, y: rect.midY)
            context.rotate(by: tilt * .pi / 180)
            // A turned head, roughly: squeeze it sideways.
            context.scaleBy(x: scale * cos(turn * .pi / 180), y: scale)
            let text = NSAttributedString(string: face, attributes: [.font: NSFont.systemFont(ofSize: 250)])
            let box = text.size()
            text.draw(at: CGPoint(x: -box.width / 2, y: -box.height / 2))
            return true
        }
        var rect = CGRect(origin: .zero, size: size)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return CIImage.empty() }
        return CIImage(cgImage: cg)
    }

    private static func save(_ image: CGImage, to url: URL) {
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// Development pictures of the face unlock settings and the password step (islet://debug/face-ui,
/// IsletDebug only). The views go into a window below the wallpaper and are taken from there, so
/// nothing shows up on the desktop and the camera isn't touched.
@MainActor
enum FaceUIShots {
    static func render(settings: AppSettings, unlock: FaceUnlock, folder: URL) async {
        let step = FaceSessionModel(mode: .enroll, settings: settings, unlock: unlock)
        let views: [(String, AnyView, CGSize)] = [
            ("face-settings", AnyView(Form { FaceUnlockSection(settings: settings, unlock: unlock) }.formStyle(.grouped)),
             CGSize(width: 620, height: 820)),
            ("face-password-step", AnyView(FaceNextStep(model: step).padding(28).frame(width: 420)), CGSize(width: 420, height: 220)),
        ]
        for (name, view, size) in views {
            // On the screen but below the wallpaper, where nobody sees it.
            let origin = NSScreen.main?.frame.origin ?? .zero
            let window = NSWindow(contentRect: CGRect(origin: origin, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 10)
            window.ignoresMouseEvents = true
            window.isReleasedWhenClosed = false
            window.backgroundColor = .windowBackgroundColor
            window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
            window.orderFrontRegardless()
            try? await Task.sleep(for: .milliseconds(700))
            if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false),
               let found = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) {
                let config = SCStreamConfiguration()
                config.width = Int(size.width * 2)
                config.height = Int(size.height * 2)
                config.showsCursor = false
                if let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: found), configuration: config) {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                        .write(to: folder.appendingPathComponent("\(name).png"))
                }
            }
            window.orderOut(nil)
            window.close()
        }
    }
}
