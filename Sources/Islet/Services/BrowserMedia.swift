import Foundation

/// Reads and controls media playing in browser tabs (YouTube Music, YouTube, Spotify Web,
/// SoundCloud…) through each browser's AppleScript "execute JavaScript" support. The page's own
/// Media Session metadata gives title, artist, album and artwork.
///
/// Browsers only allow this after the user turns on "Allow JavaScript from Apple Events"
/// (Chrome: View › Developer; Safari: Develop menu). Blocked browsers are reported back.
enum BrowserMedia {
    struct Browser: Sendable {
        let bundleID: String
        let name: String
        let isSafari: Bool
    }

    static let supported: [Browser] = [
        Browser(bundleID: "com.google.Chrome", name: "Google Chrome", isSafari: false),
        Browser(bundleID: "com.brave.Browser", name: "Brave", isSafari: false),
        Browser(bundleID: "com.microsoft.edgemac", name: "Microsoft Edge", isSafari: false),
        Browser(bundleID: "company.thebrowser.Browser", name: "Arc", isSafari: false),
        Browser(bundleID: "com.vivaldi.Vivaldi", name: "Vivaldi", isSafari: false),
        Browser(bundleID: "com.apple.Safari", name: "Safari", isSafari: true),
    ]

    static func browser(for bundleID: String) -> Browser? {
        supported.first { $0.bundleID == bundleID }
    }

    /// Only tabs on these sites are inspected, to keep polling cheap.
    private static let mediaHosts = [
        "music.youtube.com", "youtube.com", "youtu.be", "open.spotify.com", "soundcloud.com",
        "deezer.com", "music.apple.com", "tidal.com", "music.amazon", "bandcamp.com", "mixcloud.com",
        "twitch.tv", "fizy.com", "music.yandex", "pandora.com", "netflix.com", "primevideo.com",
        "disneyplus.com", "vimeo.com", "dailymotion.com", "radio",
    ]

    // MARK: Scripts

    /// JavaScript that returns a compact JSON description of the page's media, or "".
    /// Written with single quotes only so it can sit inside an AppleScript string literal.
    private static let probeJS = """
    (function(){try{var ms=navigator.mediaSession;var m=ms&&ms.metadata;\
    var els=Array.prototype.slice.call(document.querySelectorAll('video,audio'));var v=null;\
    for(var i=0;i<els.length;i++){if(!els[i].paused&&!els[i].muted){v=els[i];break;}}\
    if(!v){for(var j=0;j<els.length;j++){if(els[j].currentTime>0){v=els[j];break;}}}\
    if(!m&&!v)return '';if(!m&&v&&v.paused)return '';\
    var art='';if(m&&m.artwork&&m.artwork.length){art=m.artwork[m.artwork.length-1].src;}\
    var playing=v?!v.paused:(ms.playbackState==='playing');\
    return JSON.stringify({t:m?m.title:document.title,a:m?m.artist:'',b:m?m.album:'',art:art,p:playing,\
    d:(v&&isFinite(v.duration))?v.duration:0,e:v?v.currentTime:0,u:location.href});}catch(x){return '';}})()
    """

    private static func clickJS(_ selectors: [String], fallback: String) -> String {
        let list = selectors.map { "'\($0)'" }.joined(separator: ",")
        return """
        (function(){var s=[\(list)];for(var i=0;i<s.length;i++){var b=document.querySelector(s[i]);\
        if(b){b.click();return 'ok';}}\(fallback)return '';})()
        """
    }

    private static let mediaElementJS = """
    var els=document.querySelectorAll('video,audio');var v=null;\
    for(var k=0;k<els.length;k++){if(!els[k].paused){v=els[k];break;}}if(!v&&els.length){v=els[0];}
    """

    static let toggleJS = clickJS(
        ["ytmusic-player-bar #play-pause-button", "[data-testid=control-button-playpause]",
         ".playControl", "[data-testid=play_button_pause],[data-testid=play_button_play]"],
        fallback: "\(mediaElementJS)if(v){if(v.paused){v.play();}else{v.pause();}return 'ok';}")

    static let nextJS = clickJS(
        ["ytmusic-player-bar .next-button", ".ytp-next-button", "[data-testid=control-button-skip-forward]",
         ".skipControl__next", "[data-testid=next_track_button]"],
        fallback: "")

    static let previousJS = clickJS(
        ["ytmusic-player-bar .previous-button", ".ytp-prev-button", "[data-testid=control-button-skip-back]",
         ".skipControl__previous", "[data-testid=previous_track_button]"],
        fallback: "")

    static func seekJS(_ seconds: Double) -> String {
        "(function(){\(mediaElementJS)if(v){v.currentTime=\(seconds);return 'ok';}return '';})()"
    }

    private static func hostCondition() -> String {
        mediaHosts.map { "u contains \"\($0)\"" }.joined(separator: " or ")
    }

    private static func run(_ js: String, in browser: Browser, tab: String, window: String) -> String {
        browser.isSafari
            ? "do JavaScript \"\(js)\" in \(tab) of \(window)"
            : "execute \(tab) of \(window) javascript \"\(js)\""
    }

    /// AppleScript that probes every media tab and returns one JSON line per tab
    /// (or "ERR:<number>" lines when the browser refuses to run JavaScript).
    static func probeScript(for browser: Browser) -> String {
        """
        tell application id "\(browser.bundleID)"
            set out to ""
            repeat with w in windows
                set urls to URL of every tab of w
                repeat with i from 1 to count of urls
                    set u to item i of urls
                    if u is not missing value and (\(hostCondition())) then
                        try
                            set r to \(run(probeJS, in: browser, tab: "tab i", window: "w"))
                            if r is not missing value and r is not "" then set out to out & r & linefeed
                        on error errMsg number errNum
                            set out to out & "ERR:" & errNum & linefeed
                        end try
                    end if
                end repeat
            end repeat
            return out
        end tell
        """
    }

    /// AppleScript that runs `js` in the tab currently showing `pageURL`.
    static func commandScript(for browser: Browser, pageURL: String, js: String) -> String {
        let escapedURL = pageURL.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return """
        tell application id "\(browser.bundleID)"
            repeat with w in windows
                set urls to URL of every tab of w
                repeat with i from 1 to count of urls
                    if item i of urls is "\(escapedURL)" then
                        return \(run(js, in: browser, tab: "tab i", window: "w"))
                    end if
                end repeat
            end repeat
        end tell
        """
    }

    // MARK: Parsing

    private struct Probe: Decodable {
        let t: String?
        let a: String?
        let b: String?
        let art: String?
        let p: Bool?
        let d: Double?
        let e: Double?
        let u: String?
    }

    /// Parses a probe script result. Returns the media found and whether JavaScript was blocked.
    static func parse(_ output: String, browser: Browser) -> (items: [NowPlaying], blocked: Bool) {
        var items: [NowPlaying] = []
        var blocked = false
        for line in output.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("ERR:") { blocked = true; continue }
            guard let data = line.data(using: .utf8),
                  let probe = try? JSONDecoder().decode(Probe.self, from: data) else { continue }
            let title = (probe.t ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let url = probe.u ?? ""
            var art = probe.art
            if let a = art, !(a.hasPrefix("http") || a.hasPrefix("data:")) { art = nil }
            items.append(NowPlaying(
                title: cleanTitle(title),
                artist: probe.a ?? "",
                album: probe.b ?? "",
                duration: probe.d ?? 0,
                elapsed: probe.e ?? 0,
                elapsedAt: Date(),
                isPlaying: probe.p ?? false,
                source: .browser,
                trackID: "\(url)|\(title)",
                artworkURL: art,
                appBundleID: browser.bundleID,
                pageURL: url))
        }
        return (items, blocked)
    }

    /// "Song - YouTube" → "Song" when the page gives no Media Session title.
    private static func cleanTitle(_ title: String) -> String {
        for suffix in [" - YouTube Music", " - YouTube", " | Spotify", " | SoundCloud"] where title.hasSuffix(suffix) {
            return String(title.dropLast(suffix.count))
        }
        return title
    }
}
