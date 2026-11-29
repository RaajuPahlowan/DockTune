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
    @Published var expanded = false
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
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
    }
    func refresh() {
        guard !busy else { return }; busy = true
        provider.poll(preferred: track.source) { [weak self] result in
            guard let self else { return }; self.busy = false
            self.track = result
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
    func command(_ command: String) { provider.command(source: track.source, command: command) { [weak self] in self?.refresh() } }
    func seek(_ seconds: Double) {
        guard seconds.isFinite, track.duration > 0 else { return }
        command("set player position to \(Int(max(0, min(seconds, track.duration))))")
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
                Button { model.command("playpause") } label: { Image(systemName: model.track.playing ? "pause.fill" : "play.fill").font(.title3) }.disabled(model.track.source.isEmpty).accessibilityLabel(model.track.playing ? "Pause" : "Play")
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
            }
        }.padding(14).buttonStyle(.plain).frame(width: 320)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.10)))
            .onChange(of: model.track) { track in if !dragging { seekPosition = min(max(0, track.position), max(1, track.duration)) } }
            .onAppear { seekPosition = model.track.position }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = PlayerModel()
    private var panel: NSPanel!
    private var status: NSStatusItem!
    private var observations = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 82), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
        position(); panel.orderFrontRegardless(); model.start()
    }
    private func position() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let f = screen.visibleFrame
        let height: CGFloat = model.expanded ? 174 : 82
        let x = model.side == "right" ? f.maxX - 332 : f.minX + 12
        panel.setFrame(NSRect(x: x, y: f.minY + 12, width: 320, height: height), display: true, animate: false)
    }
    @objc private func toggle() { if panel.isVisible { panel.orderOut(nil) } else { position(); panel.orderFrontRegardless() } }
    @objc private func left() { model.side = "left" }
    @objc private func right() { model.side = "right" }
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
