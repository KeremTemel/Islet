import Darwin
import Foundation

/// Notices files that land in ~/Downloads over AirDrop.
///
/// AirDrop (the `sharingd` process) tags everything it saves with a quarantine record whose
/// agent field is "sharingd"; browser downloads carry the browser's name instead. Only the folder
/// listing and that one attribute are read — file contents are never opened here.
///
/// All file-system work happens on a private queue: the first look at Downloads can wait on the
/// macOS privacy prompt, and that must never freeze the notch.
final class AirDropWatcher: @unchecked Sendable {
    enum Status: Equatable { case off, starting, watching, denied }

    /// Called on the main queue with every batch of new AirDrop files.
    var onArrive: (@MainActor ([URL]) -> Void)?
    /// Called on the main queue whenever the status changes.
    var onStatus: (@MainActor (Status) -> Void)?

    let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]

    private let queue = DispatchQueue(label: "app.islet.airdrop-watcher", qos: .utility)
    // Everything below is touched only on `queue`.
    private var generation = 0
    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []
    private struct Pending {
        var size: Int64 = -1
        var stable = 0
        let firstSeen = Date()
    }
    private var pending: [String: Pending] = [:]
    private var pollTimer: DispatchSourceTimer?
    private var scanWork: DispatchWorkItem?
    private var batch: [URL] = []
    private var batchWork: DispatchWorkItem?

    func start() {
        queue.async { [self] in
            guard source == nil else { return }
            generation += 1
            let current = generation
            report(.starting)
            // May block until the user answers the Downloads privacy prompt.
            guard let listing = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else {
                report(.denied)
                return
            }
            guard current == generation else { return }     // stopped meanwhile
            let fd = open(folder.path, O_EVTONLY)
            guard fd >= 0 else {
                report(.denied)
                return
            }
            known = Set(listing)
            let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .link], queue: queue)
            src.setEventHandler { [weak self] in self?.scheduleScan() }
            src.setCancelHandler { close(fd) }
            src.resume()
            source = src
            report(.watching)
        }
    }

    func stop() {
        queue.async { [self] in
            generation += 1
            source?.cancel()
            source = nil
            pollTimer?.cancel()
            pollTimer = nil
            scanWork?.cancel()
            batchWork?.cancel()
            pending.removeAll()
            batch.removeAll()
            report(.off)
        }
    }

    private func report(_ status: Status) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onStatus?(status) }
        }
    }

    // MARK: Scanning (on `queue`)

    private func scheduleScan() {
        scanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        scanWork = work
        queue.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func scan() {
        guard source != nil, let listing = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        let current = Set(listing)
        for name in current.subtracting(known) where Self.isCandidate(name) {
            pending[name] = Pending()
        }
        known = current
        pending = pending.filter { current.contains($0.key) }
        if !pending.isEmpty, pollTimer == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 0.4, repeating: 0.4)
            timer.setEventHandler { [weak self] in self?.poll() }
            timer.resume()
            pollTimer = timer
        }
    }

    /// Waits until a new file stops growing, then checks where it came from.
    private func poll() {
        let now = Date()
        for (name, var state) in pending {
            let url = folder.appendingPathComponent(name)
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
                pending[name] = nil
                continue
            }
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            if size == state.size { state.stable += 1 } else { state.size = size; state.stable = 0 }
            let age = now.timeIntervalSince(state.firstSeen)
            if state.stable >= 1, Self.isFromAirDrop(url) {
                pending[name] = nil
                collect(url)
            } else if (state.stable >= 1 && age > 10) || age > 900 {
                // Finished without an AirDrop tag (a browser download, a copy…): not ours.
                pending[name] = nil
            } else {
                pending[name] = state
            }
        }
        if pending.isEmpty {
            pollTimer?.cancel()
            pollTimer = nil
        }
    }

    private func collect(_ url: URL) {
        batch.append(url)
        batchWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.batch.isEmpty else { return }
            let urls = self.batch
            self.batch.removeAll()
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.onArrive?(urls) }
            }
        }
        batchWork = work
        queue.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    // MARK: Helpers

    private static let partialExtensions: Set<String> = ["download", "crdownload", "part", "partial", "isletpart", "tmp"]

    private static func isCandidate(_ name: String) -> Bool {
        guard !name.hasPrefix("."), name != "Islet Portal" else { return false }
        return !partialExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// True when the file's quarantine record names AirDrop's process as the one that saved it.
    static func isFromAirDrop(_ url: URL) -> Bool {
        let attribute = "com.apple.quarantine"
        let length = getxattr(url.path, attribute, nil, 0, 0, 0)
        guard length > 0, length < 4096 else { return false }
        var buffer = [UInt8](repeating: 0, count: length)
        guard getxattr(url.path, attribute, &buffer, length, 0, 0) == length else { return false }
        let fields = String(decoding: buffer, as: UTF8.self).split(separator: ";", omittingEmptySubsequences: false)
        guard fields.count >= 3 else { return false }
        let agent = fields[2].lowercased()
        return agent == "sharingd" || agent.contains("airdrop")
    }
}
