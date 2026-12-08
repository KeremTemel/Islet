import CoreAudio
import Foundation
import Observation
import SwiftUI

/// Time-synced lyrics from LRCLIB (free, open). Fetched only when you open the lyrics view,
/// and only the song's title, artist, album and length are sent.
@MainActor @Observable
final class LyricsService {
    struct Line: Equatable {
        var time: Double
        var text: String
    }

    enum State: Equatable {
        case idle, loading, synced([Line]), plain(String), notFound
    }

    private(set) var state: State = .idle
    var isShown = false
    @ObservationIgnored private var key = ""
    @ObservationIgnored private var task: Task<Void, Never>?

    func load(for np: NowPlaying) {
        let (artist, title) = Self.clean(artist: np.artist, title: np.title)
        let newKey = "\(artist)|\(title)"
        guard newKey != key else { return }
        key = newKey
        task?.cancel()
        guard !title.isEmpty else { state = .notFound; return }
        state = .loading
        let album = np.album, duration = np.duration
        task = Task { [weak self] in
            let result = await Self.fetch(artist: artist, title: title, album: album, duration: duration)
            guard !Task.isCancelled, let self, self.key == newKey else { return }
            self.state = result
        }
    }

    /// The index of the line being sung at `time`.
    static func index(in lines: [Line], at time: Double) -> Int? {
        var result: Int?
        for (i, line) in lines.enumerated() where line.time <= time + 0.25 { result = i }
        return result
    }

    // MARK: Fetching

    private static func fetch(artist: String, title: String, album: String, duration: Double) async -> State {
        var get = URLComponents(string: "https://lrclib.net/api/get")!
        get.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if !album.isEmpty { get.queryItems?.append(URLQueryItem(name: "album_name", value: album)) }
        if duration > 0 { get.queryItems?.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        if let record = await request(get.url), let state = parse(record) { return state }

        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [URLQueryItem(name: "track_name", value: title)]
        if !artist.isEmpty { search.queryItems?.append(URLQueryItem(name: "artist_name", value: artist)) }
        guard let list = await request(search.url) as? [[String: Any]] else { return .notFound }
        let ranked = list.sorted { a, b in
            let da = abs((a["duration"] as? Double ?? 0) - duration), db = abs((b["duration"] as? Double ?? 0) - duration)
            let sa = a["syncedLyrics"] is String, sb = b["syncedLyrics"] is String
            return sa != sb ? sa : da < db
        }
        for record in ranked { if let state = parse(record) { return state } }
        return .notFound
    }

    private static func request(_ url: URL?) async -> Any? {
        guard let url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Islet/1.0 (macOS notch app)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func parse(_ object: Any) -> State? {
        guard let record = object as? [String: Any] else { return nil }
        if let synced = record["syncedLyrics"] as? String {
            let lines = parseLRC(synced)
            if !lines.isEmpty { return .synced(lines) }
        }
        if let plain = record["plainLyrics"] as? String, !plain.isEmpty { return .plain(plain) }
        if record["instrumental"] as? Bool == true { return .plain("♪ Enstrümantal") }
        return nil
    }

    static func parseLRC(_ text: String) -> [Line] {
        guard let regex = try? NSRegularExpression(pattern: #"\[(\d+):(\d+(?:[.:]\d+)?)\]"#) else { return [] }
        var lines: [Line] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let row = String(raw)
            let range = NSRange(row.startIndex..., in: row)
            let matches = regex.matches(in: row, range: range)
            guard let last = matches.last, let end = Range(last.range, in: row) else { continue }
            let words = row[end.upperBound...].trimmingCharacters(in: .whitespaces)
            for match in matches {
                guard let m = Range(match.range(at: 1), in: row), let s = Range(match.range(at: 2), in: row) else { continue }
                let minutes = Double(row[m]) ?? 0
                let seconds = Double(row[s].replacingOccurrences(of: ":", with: ".")) ?? 0
                lines.append(Line(time: minutes * 60 + seconds, text: words))
            }
        }
        return lines.sorted { $0.time < $1.time }
    }

    /// Browser titles look like "Artist - Song (Official Video)"; tidy them up.
    static func clean(artist: String, title: String) -> (String, String) {
        var title = title, artist = artist
        for pattern in [#"\s*[\(\[][^\)\]]*(official|video|audio|lyric|visualizer|resmi|klip|hd|4k|remaster)[^\)\]]*[\)\]]"#, #"\s*\|.*$"#] {
            title = title.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        if artist.isEmpty || artist.lowercased().hasSuffix(" - topic") || artist == "YouTube" {
            let parts = title.components(separatedBy: " - ")
            if parts.count >= 2 {
                artist = parts[0]
                title = parts.dropFirst().joined(separator: " - ")
            }
        }
        artist = artist.replacingOccurrences(of: " - Topic", with: "")
        return (artist.trimmingCharacters(in: .whitespaces), title.trimmingCharacters(in: .whitespaces))
    }
}

/// Lyrics in the player: the current line, with the next one waiting below.
struct LyricsLinesView: View {
    let lyrics: LyricsService
    let np: NowPlaying
    let tint: Color

    var body: some View {
        switch lyrics.state {
        case .idle, .loading:
            message("Sözler aranıyor…")
        case .notFound:
            message("Bu şarkının sözleri bulunamadı")
        case .plain(let text):
            ScrollView(.vertical, showsIndicators: false) {
                Text(text).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .synced(let lines):
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let index = LyricsService.index(in: lines, at: np.currentElapsed(at: context.date))
                VStack(alignment: .leading, spacing: 3) {
                    Text(index.map { lines[$0].text.isEmpty ? "♪" : lines[$0].text } ?? "♪")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .id(index ?? -1)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                    Text(nextLine(lines, after: index))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(tint.opacity(0.75))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: index)
            }
        }
    }

    private func nextLine(_ lines: [LyricsService.Line], after index: Int?) -> String {
        let start = (index ?? -1) + 1
        return lines[min(start, lines.count)...].first { !$0.text.isEmpty }?.text ?? ""
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5)).foregroundStyle(Color.notchSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Audio output

/// Lists the Mac's sound outputs and switches between them.
@MainActor @Observable
final class AudioOutputs {
    struct Device: Identifiable, Hashable {
        let id: AudioDeviceID
        let name: String
        let transport: UInt32

        var symbol: String {
            let lower = name.lowercased()
            if lower.contains("airpods max") { return "airpodsmax" }
            if lower.contains("airpods pro") { return "airpodspro" }
            if lower.contains("airpods") { return "airpods" }
            switch transport {
            case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
            case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
            case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
            default: return "hifispeaker"
            }
        }
    }

    private(set) var devices: [Device] = []
    private(set) var currentID: AudioDeviceID = 0
    @ObservationIgnored private var listening = false

    var current: Device? { devices.first { $0.id == currentID } }

    func start() {
        refresh()
        guard !listening else { return }
        listening = true
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    func refresh() {
        currentID = Self.defaultOutput()
        devices = Self.allDeviceIDs().compactMap { id in
            guard Self.hasOutput(id), let name = Self.name(of: id), !name.hasPrefix("CADefaultDevice") else { return nil }
            return Device(id: id, name: name, transport: Self.transport(of: id))
        }
    }

    func select(_ device: Device) {
        var id = device.id
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, size, &id)
        }
        refresh()
    }

    private static func defaultOutput() -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return id
    }

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func hasOutput(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func name(of id: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name) == noErr, let value = name?.takeRetainedValue() else { return nil }
        return value as String
    }

    private static func transport(of id: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value)
        return value
    }
}

/// Speaker button in the player that switches the sound output.
struct OutputPickerButton: View {
    let outputs: AudioOutputs

    var body: some View {
        Menu {
            ForEach(outputs.devices) { device in
                Button {
                    outputs.select(device)
                } label: {
                    Label(device.name, systemImage: device.id == outputs.currentID ? "checkmark" : device.symbol)
                }
            }
        } label: {
            Image(systemName: outputs.current?.symbol ?? "hifispeaker")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Ses çıkışı: \(outputs.current?.name ?? "—")")
        .onAppear { outputs.refresh() }
    }
}
