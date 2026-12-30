import AppKit
import SwiftUI

struct Track {
    var title = "", artist = "", album = "", bundle = ""
    var duration = 0.0, elapsed = 0.0, rate = 0.0
    var stamp = Date()
    var art: NSImage?
    var tint = Color.white
    var playing: Bool { rate > 0 }

    func position(at date: Date) -> Double {
        let live = playing ? elapsed + date.timeIntervalSince(stamp) * rate : elapsed
        return max(0, duration > 0 ? min(live, duration) : live)
    }
}

/// Runs the helper in Bridge/nowplaying.m and publishes what it reports.
final class NowPlaying: ObservableObject {
    @Published var track: Track?
    /// True while playing, and for 30 s after a pause.
    @Published var recent = false

    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var pauseTimer: Timer?
    private var wanted = false

    func start() {
        guard !wanted else { return }
        wanted = true
        launch()
    }

    func stop() {
        wanted = false
        process?.terminate()
        process = nil
        track = nil
        recent = false
    }

    func toggle() { send("cmd 2") }
    func next() { send("cmd 4") }
    func previous() { send("cmd 5") }
    func seek(to seconds: Double) {
        track?.elapsed = seconds
        track?.stamp = Date()
        send("seek \(seconds)")
    }

    private func send(_ line: String) {
        try? input?.write(contentsOf: Data((line + "\n").utf8))
    }

    private func launch() {
        guard let lib = Bundle.main.path(forResource: "nowplaying", ofType: "dylib") else {
            Log.write("now playing: helper missing from the app"); return
        }
        let p = Process(), out = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = ["-e", """
            require DynaLoader; my $l = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
            my $s = DynaLoader::dl_find_symbol($l, "bridge_main") or die "no symbol";
            DynaLoader::dl_install_xsub("main::go", $s); main::go();
            """, lib]
        p.standardOutput = out
        p.standardInput = inp
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.receive(data) }
        }
        p.terminationHandler = { [weak self] proc in
            Log.write("now playing: helper ended with status \(proc.terminationStatus)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                guard let self, self.wanted, self.process === proc else { return }
                self.launch()
            }
        }
        buffer = Data()
        do { try p.run() } catch { Log.write("now playing: \(error.localizedDescription)"); return }
        process = p
        input = inp.fileHandleForWriting
        Log.write("now playing: helper started")
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<nl])
            buffer = Data(buffer[buffer.index(after: nl)...])
            if let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] { apply(d) }
        }
    }

    private func apply(_ d: [String: Any]) {
        guard wanted else { return }
        guard let title = d["title"] as? String else { track = nil; setRecent(false, playing: false); return }
        func num(_ k: String) -> Double { (d[k] as? NSNumber)?.doubleValue ?? 0 }
        var t = Track(title: title, artist: d["artist"] as? String ?? "", album: d["album"] as? String ?? "",
                      bundle: d["bundle"] as? String ?? "",
                      duration: num("duration"), elapsed: num("elapsed"), rate: num("rate"))
        t.stamp = num("stamp") > 0 ? Date(timeIntervalSince1970: num("stamp")) : Date()
        if let art = d["art"] as? String {
            t.art = Data(base64Encoded: art).flatMap { NSImage(data: $0) }
            t.tint = t.art.map(Self.tint) ?? .white
        } else {
            t.art = track?.art
            t.tint = track?.tint ?? .white
        }
        track = t
        setRecent(true, playing: t.playing)
    }

    private func setRecent(_ value: Bool, playing: Bool) {
        if !value || playing {
            pauseTimer?.invalidate(); pauseTimer = nil
            if recent != value { recent = value }
        } else if recent, pauseTimer == nil {
            pauseTimer = .scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
                self?.recent = false; self?.pauseTimer = nil
            }
        }
    }

    /// Average artwork colour, lifted so it stays readable on black.
    private static func tint(_ image: NSImage) -> Color {
        var px = [UInt8](repeating: 0, count: 4)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .white }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let c = NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        return Color(hue: c.hueComponent, saturation: min(c.saturationComponent * 1.3, 0.75),
                     brightness: max(c.brightnessComponent, 0.85))
    }
}
