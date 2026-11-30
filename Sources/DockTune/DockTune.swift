import AppKit
import SwiftUI
import Combine

struct Track: Equatable {
    var source = ""
    var title = "Nothing playing"
    var artist = "Open Music or Spotify"
    var duration = 0.0
    var position = 0.0
    var playing = false
    var artworkURL = ""
    var artworkData: Data? = nil
}

// All Apple Events run off the UI thread, serially.
final class MediaProvider {
    private let queue = DispatchQueue(label: "DockTune.media")
    private func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { NSLog("DockTune automation: %@", error) }
        return result
    }
    func poll(preferred: String, completion: @escaping (Track) -> Void) {
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        queue.async {
            var tracks: [Track] = []
            for (app, bundle, durationFactor) in [("Music", "com.apple.Music", 1.0), ("Spotify", "com.spotify.client", 1000.0)] where running.contains(bundle) {
                let artwork = app == "Spotify" ? "set art to artwork url of current track" : "set art to \"\""
                let script = """
                tell application id "\(bundle)"
                    if player state is stopped then return {}
                    set t to name of current track
                    set a to artist of current track
                    set d to duration of current track
                    set p to player position
                    set playingNow to (player state is playing)
                    \(artwork)
                    return {t, a, d, p, playingNow, art}
                end tell
                """
                guard let r = self.run(script), r.numberOfItems == 6 else { continue }
                var track = Track(source: app, title: r.atIndex(1)?.stringValue ?? "Unknown", artist: r.atIndex(2)?.stringValue ?? "", duration: (Double(r.atIndex(3)?.stringValue ?? "") ?? 0) / durationFactor, position: Double(r.atIndex(4)?.stringValue ?? "") ?? 0, playing: r.atIndex(5)?.booleanValue ?? false, artworkURL: r.atIndex(6)?.stringValue ?? "")
                if app == "Music" {
                    track.artworkData = self.run("tell application id \"com.apple.Music\" to get raw data of artwork 1 of current track")?.data
                }
                tracks.append(track)
            }
            let result = tracks.first(where: { $0.playing && $0.source == preferred }) ?? tracks.first(where: { $0.playing }) ?? tracks.first(where: { $0.source == preferred }) ?? tracks.first ?? Track()
            DispatchQueue.main.async { completion(result) }
        }
    }
    func command(source: String, command: String, completion: @escaping () -> Void) {
        guard let bundle = ["Music": "com.apple.Music", "Spotify": "com.spotify.client"][source] else { return }
        queue.async {
            _ = self.run("tell application id \"\(bundle)\" to \(command)")
            DispatchQueue.main.async { completion() }
        }
    }
}

final class PlayerModel: ObservableObject {
    @Published var track = Track()
    @Published var expanded = false { didSet { if expanded { loadLyrics() } } }
    @Published var lyrics: [LyricLine] = []
    @Published var plainLyrics = ""
    @Published var lyricsStatus = ""
    @Published var playbackPosition = 0.0
    private var lyricsKey = ""
    private var lyricsTask: URLSessionDataTask?
    private var lyricsCache: [String: LyricsRecord] = [:]
    private var clock: Timer?
    private var sampledAt = ProcessInfo.processInfo.systemUptime
    private var sampledPosition = 0.0
    private var currentKey: String { "\(track.title)|\(track.artist)|\(Int(track.duration.rounded()))" }
    @Published var artwork: NSImage?
    @Published var side: String = UserDefaults.standard.string(forKey: "side") ?? "left" {
        didSet { UserDefaults.standard.set(side, forKey: "side") }
    }
    private let provider = MediaProvider()
    private var timer: Timer?
    private var busy = false
    private var artKey = ""
    private var artTask: URLSessionDataTask?
    func start() {
        refresh()
        clock = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self else { return }
            let elapsed = self.track.playing ? ProcessInfo.processInfo.systemUptime - self.sampledAt : 0
            self.playbackPosition = max(0, min(self.track.duration, self.sampledPosition + elapsed))
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
    }
    func refresh() {
        guard !busy else { return }; busy = true
        provider.poll(preferred: track.source) { [weak self] result in
            guard let self else { return }; self.busy = false
            let oldKey = self.currentKey
            self.track = result
            self.sampledAt = ProcessInfo.processInfo.systemUptime
            self.sampledPosition = result.position
            self.playbackPosition = result.position
            if oldKey != self.currentKey || result.source.isEmpty {
                self.lyricsTask?.cancel(); self.lyricsKey = ""; self.lyrics = []; self.plainLyrics = ""; self.lyricsStatus = ""
            }
            if self.expanded { self.loadLyrics() }
            let key = result.source + "|" + result.title + "|" + result.artist + "|" + result.artworkURL
            guard key != self.artKey else { return }
            self.artKey = key; self.artTask?.cancel(); self.artwork = nil
            if let data = result.artworkData, let image = NSImage(data: data) { self.artwork = image; return }
            guard let url = URL(string: result.artworkURL), url.scheme == "https" else { return }
            self.artTask = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                DispatchQueue.main.async {
                    guard let self, self.artKey == key, let data else { return }
                    self.artwork = NSImage(data: data)
                }
            }; self.artTask?.resume()
        }
    }
    func loadLyrics(force: Bool = false) {
        guard !track.source.isEmpty else { lyricsStatus = "Play a song to see lyrics"; return }
        let key = currentKey
        guard force || key != lyricsKey else { return }
        lyricsKey = key; lyricsTask?.cancel(); lyrics = []; plainLyrics = ""
        if !force, let cached = lyricsCache[key] { applyLyrics(cached); return }
        lyricsStatus = "Finding lyrics..."
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [URLQueryItem(name: "track_name", value: track.title), URLQueryItem(name: "artist_name", value: track.artist)]
        if track.duration >= 1 && track.duration <= 3600 { components.queryItems?.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))) }
        guard let url = components.url else { return }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("DockTune/0.2 (personal macOS player)", forHTTPHeaderField: "User-Agent")
        lyricsTask = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self, self.currentKey == key, self.lyricsKey == key else { return }
                if (error as? URLError)?.code == .cancelled { return }
                if (response as? HTTPURLResponse)?.statusCode == 404 { self.lyricsStatus = "Lyrics not found"; return }
                guard error == nil, (response as? HTTPURLResponse)?.statusCode == 200, let data, let record = try? JSONDecoder().decode(LyricsRecord.self, from: data) else { self.lyricsStatus = "Unable to load lyrics"; return }
                if self.lyricsCache.count >= 100 { self.lyricsCache.removeAll() }
                self.lyricsCache[key] = record; self.applyLyrics(record)
            }
        }
        lyricsTask?.resume()
    }
    private func applyLyrics(_ record: LyricsRecord) {
        lyrics = parseLRC(record.syncedLyrics ?? "")
        plainLyrics = record.plainLyrics ?? ""
        lyricsStatus = record.instrumental == true ? "Instrumental track" : "Lyrics unavailable"
    }
    func command(_ command: String) { provider.command(source: track.source, command: command) { [weak self] in self?.refresh() } }
    func seek(_ seconds: Double) {
        guard seconds.isFinite, track.duration > 0 else { return }
        command("set player position to \(Int(max(0, min(seconds, track.duration))))")
    }
}

struct WindowDragHandle: NSViewRepresentable {
    final class Handle: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ nsView: Handle, context: Context) {}
}

struct LyricsView: View {
    @ObservedObject var model: PlayerModel
    private var activeID: Int? { model.lyrics.last(where: { $0.time <= model.playbackPosition })?.id }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("LYRICS").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button { model.loadLyrics(force: true) } label: { Image(systemName: "arrow.clockwise") }.help("Reload lyrics")
            }
            if !model.lyrics.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(model.lyrics) { line in
                                Text(line.text.isEmpty ? "♪" : line.text)
                                    .font(.system(size: 16, weight: line.id == activeID ? .bold : .regular))
                                    .foregroundStyle(line.id == activeID ? Color.primary : Color.secondary)
                                    .opacity(line.id == activeID ? 1 : 0.65)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(line.id)
                            }
                        }.padding(.vertical, 80)
                    }
                    .onChange(of: activeID) { id in withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(id ?? 0, anchor: .center) } }
                    .onAppear { proxy.scrollTo(activeID ?? 0, anchor: .center) }
                }
            } else if !model.plainLyrics.isEmpty {
                Text("Unsynchronized lyrics").font(.caption2).foregroundStyle(.secondary)
                ScrollView { Text(model.plainLyrics).frame(maxWidth: .infinity, alignment: .leading) }
            } else {
                Spacer(); Text(model.lyricsStatus).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity); Spacer()
            }
        }.frame(height: 220)
    }
}

struct PlayerView: View {
    @ObservedObject var model: PlayerModel
    @State private var seekPosition = 0.0
    @State private var dragging = false
    private func time(_ n: Double) -> String {
        guard n.isFinite, n >= 0, n < Double(Int32.max) else { return "--:--" }
        return String(format: "%d:%02d", Int(n)/60, Int(n)%60)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Group {
                    if let art = model.artwork { Image(nsImage: art).resizable().scaledToFill() }
                    else { ZStack { RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.25)); Image(systemName: "music.note").font(.title2) } }
                }.frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.track.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(model.track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(model.track.source.isEmpty ? "DOCKTUNE" : model.track.source.uppercased()).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(WindowDragHandle().help("Drag to move player"))
                Button { model.command("previous track") } label: { Image(systemName: "backward.fill") }.disabled(model.track.source.isEmpty).accessibilityLabel("Previous track")
                Button { model.command("playpause") } label: { Image(systemName: model.track.playing ? "pause.fill" : "play.fill").font(.title3) }.disabled(model.track.source.isEmpty).accessibilityLabel(model.track.playing ? "Pause" : "Play")
                Button { model.command("next track") } label: { Image(systemName: "forward.fill") }.disabled(model.track.source.isEmpty).accessibilityLabel("Next track")
                Button { withAnimation(.easeInOut(duration: 0.2)) { model.expanded.toggle() } } label: { Image(systemName: model.expanded ? "chevron.down" : "chevron.up") }.accessibilityLabel("Toggle expanded player")
            }
            if model.expanded {
                Slider(value: $seekPosition, in: 0...max(1, model.track.duration), onEditingChanged: { editing in dragging = editing; if !editing { model.seek(seekPosition) } }).disabled(model.track.duration <= 0)
                HStack { Text(time(seekPosition)); Spacer(); Text(time(model.track.duration)) }.font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                HStack(spacing: 24) {
                    Spacer()
                    Button { model.command("previous track") } label: { Image(systemName: "backward.fill") }.accessibilityLabel("Previous track")
                    Button { model.command("playpause") } label: { Image(systemName: model.track.playing ? "pause.fill" : "play.fill") }.accessibilityLabel("Play or pause")
                    Button { model.command("next track") } label: { Image(systemName: "forward.fill") }.accessibilityLabel("Next track")
                    Spacer()
                }.font(.title2).disabled(model.track.source.isEmpty)
                Divider()
                LyricsView(model: model)
            }
        }.padding(14).buttonStyle(.plain).frame(width: 360)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.10)))
            .onChange(of: model.playbackPosition) { position in if !dragging { seekPosition = min(max(0, position), max(1, model.track.duration)) } }
            .onAppear { seekPosition = model.track.position }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = PlayerModel()
    private var panel: NSPanel!
    private var status: NSStatusItem!
    private var observations = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?
    private var moveObserver: NSObjectProtocol?
    private var savedOrigin: NSPoint?
    private var positioning = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 82), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.level = .floating; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: PlayerView(model: model))
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "DockTune")
        let menu = NSMenu()
        for (title, action) in [("Show / Hide Player", #selector(toggle)), ("Place Left", #selector(left)), ("Place Right", #selector(right)), ("Refresh", #selector(refresh)), ("Quit DockTune", #selector(quit))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item)
        }
        status.menu = menu
        model.$expanded.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.position() } }.store(in: &observations)
        model.$side.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.position() } }.store(in: &observations)
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.position() }
        if let value = UserDefaults.standard.string(forKey: "playerOrigin") { savedOrigin = NSPointFromString(value) }
        position()
        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self, !self.positioning else { return }
            self.savedOrigin = self.panel.frame.origin
            UserDefaults.standard.set(NSStringFromPoint(self.panel.frame.origin), forKey: "playerOrigin")
        }
        panel.orderFrontRegardless(); model.start()
    }
    private func position() {
        let screens = NSScreen.screens
        let screen = savedOrigin.flatMap { point in screens.first { $0.frame.contains(NSPoint(x: point.x + 180, y: point.y + 40)) } } ?? NSScreen.main ?? screens.first
        guard let screen else { return }
        let f = screen.visibleFrame
        let height: CGFloat = model.expanded ? 420 : 82
        let x = savedOrigin?.x ?? (model.side == "right" ? f.maxX - 372 : f.minX + 12)
        let y = savedOrigin?.y ?? (f.minY + 12)
        let origin = NSPoint(x: max(f.minX, min(x, f.maxX - 360)), y: max(f.minY, min(y, f.maxY - height)))
        positioning = true
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: 360, height: height)), display: true, animate: false)
        positioning = false
    }
    @objc private func toggle() { if panel.isVisible { panel.orderOut(nil) } else { position(); panel.orderFrontRegardless() } }
    private func resetPosition(_ side: String) {
        savedOrigin = nil; UserDefaults.standard.removeObject(forKey: "playerOrigin")
        model.side = side; position()
    }
    @objc private func left() { resetPosition("left") }
    @objc private func right() { resetPosition("right") }
    @objc private func refresh() { model.refresh() }
    @objc private func quit() { NSApp.terminate(nil) }
}

@main struct DockTuneMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
