import AppKit
import AVFoundation
import UniformTypeIdentifiers

/// Écrit et lit les durées : « 3 » vaut trois minutes, « 3:20 », « 90s », « 2m30 », « 1h15 ».
enum Clock {
    static func text(_ s: Double) -> String {
        let n = Int(abs(s).rounded()), sign = s <= -0.5 ? "−" : ""
        return sign + (n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60))
    }

    static func parse(_ raw: String) -> Double? {
        let s = raw.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
        func ok(_ v: Double) -> Double? { v > 0 && v <= 86400 ? v.rounded() : nil }
        if s.contains(":") {
            let p = s.components(separatedBy: ":").map { $0.allSatisfy(\.isNumber) ? Int($0) : nil }
            guard (2...3).contains(p.count), !p.contains(nil), p.dropFirst().allSatisfy({ $0! < 60 }), p[0]! < 10000 else { return nil }
            return ok(Double(p.reduce(0) { $0 * 60 + $1! }))
        }
        if let m = Double(s), m.isFinite { return ok(m * 60) }
        var left = s[...], total = 0.0, unit = 4
        while !left.isEmpty {
            let d = left.prefix { $0.isNumber }
            guard !d.isEmpty, d.count < 6, let v = Double(d) else { return nil }
            left = left.dropFirst(d.count)
            let u = left.prefix { !$0.isNumber }
            left = left.dropFirst(u.count)
            // Sans unité à la fin, c'est l'unité juste en dessous : 1h15, 2m30.
            let k: Int
            switch u { case "h": k = 3; case "m", "min", "mn", "'": k = 2; case "s", "sec", "\"": k = 1; case "": k = unit - 1; default: return nil }
            guard k < unit, k > 0 else { return nil }
            unit = k
            total += v * [0, 1, 60, 3600][k]
        }
        return ok(total)
    }
}

/// Les sons restent où ils sont sur le disque : la carte retient le chemin, la durée et le dessin de l'onde.
enum Sounds {
    static func isAudio(_ u: URL) -> Bool { UTType(filenameExtension: u.pathExtension)?.conforms(to: .audio) == true }

    static func load(_ url: URL) -> Sound? {
        guard url.isFileURL, isAudio(url), FileManager.default.fileExists(atPath: url.path) else { return nil }
        let a = AVURLAsset(url: url), s = a.duration.seconds
        guard s.isFinite, s > 0, !a.tracks(withMediaType: .audio).isEmpty else { return nil }
        return Sound(path: url.path, name: url.lastPathComponent, seconds: (s * 10).rounded() / 10, mark: try? url.bookmarkData())
    }

    /// Le chemin noté, sinon là où le fichier a été déplacé, sinon à côté de la carte.
    static func find(_ s: Sound, home: URL?) -> URL? {
        let fm = FileManager.default
        if fm.fileExists(atPath: s.path) { return URL(fileURLWithPath: s.path) }
        var stale = false
        if let m = s.mark, let u = try? URL(resolvingBookmarkData: m, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale), fm.fileExists(atPath: u.path) { return u }
        if let u = home?.appendingPathComponent(s.name), fm.fileExists(atPath: u.path) { return u }
        return nil
    }
}

/// Le dessin des ondes, calculé une fois en arrière-plan puis rangé dans la carte à l'enregistrement.
enum Waves {
    static let count = 160
    static let ready = Notification.Name("ramure.onde")
    private static var cache: [String: Data] = [:], asked = Set<String>()
    private static let queue = DispatchQueue(label: "ramure.ondes", qos: .utility)

    static func get(_ s: Sound, home: URL?) -> Data? {
        if let w = s.wave ?? cache[s.path] { return w }
        guard asked.insert(s.path).inserted, let u = Sounds.find(s, home: home) else { return nil }
        queue.async {
            guard let w = measure(u) else { return }
            DispatchQueue.main.async { cache[s.path] = w; NotificationCenter.default.post(name: ready, object: nil) }
        }
        return nil
    }

    /// La même carte, ondes comprises, pour l'enregistrer.
    static func filled(_ m: MindMap) -> MindMap {
        var m = m
        m.root.mutateAll { i, _ in if let s = i.sound, s.wave == nil { i.sound?.wave = cache[s.path] } }
        return m
    }

    /// AVAssetReader et pas AVAudioFile : les M4A en Opus n'ont que lui.
    static func measure(_ url: URL) -> Data? {
        let a = AVURLAsset(url: url), total = a.duration.seconds
        guard let t = a.tracks(withMediaType: .audio).first, total.isFinite, total > 0 else { return nil }
        let rate = 11025.0
        var level = [Float](repeating: 0, count: count)
        func read(_ range: CMTimeRange?, _ body: (Int, Float) -> Void) {
            guard let r = try? AVAssetReader(asset: a) else { return }
            if let range { r.timeRange = range }
            let o = AVAssetReaderTrackOutput(track: t, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                                                                        AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
            guard r.canAdd(o) else { return }
            r.add(o)
            guard r.startReading() else { return }
            var n = 0
            while let b = o.copyNextSampleBuffer() {
                guard let d = CMSampleBufferGetDataBuffer(b) else { continue }
                var v = [Float](repeating: 0, count: CMBlockBufferGetDataLength(d) / 4)
                let bytes = v.count * 4
                guard bytes > 0, CMBlockBufferCopyDataBytes(d, atOffset: 0, dataLength: bytes, destination: &v) == kCMBlockBufferNoErr else { continue }
                for x in v { body(n, x); n += 1 }
            }
        }
        if total < 900 {
            var sum = [Float](repeating: 0, count: count), many = [Float](repeating: 0, count: count)
            let per = max(1, total * rate / Double(count))
            read(nil) { n, x in let k = min(count - 1, Int(Double(n) / per)); sum[k] += x * x; many[k] += 1 }
            for k in 0..<count where many[k] > 0 { level[k] = (sum[k] / many[k]).squareRoot() }
        } else {
            // Une prise de plusieurs heures : on la goûte à intervalles réguliers.
            for k in 0..<count {
                var sum: Float = 0, many: Float = 0
                read(CMTimeRange(start: CMTime(seconds: total * Double(k) / Double(count), preferredTimescale: 44100), duration: CMTime(seconds: 0.4, preferredTimescale: 44100))) { _, x in sum += x * x; many += 1 }
                if many > 0 { level[k] = (sum / many).squareRoot() }
            }
        }
        let top = level.max() ?? 0
        guard top.isFinite else { return nil }
        return Data(level.map { top < 0.0005 ? 0 : UInt8(min(255, 255 * pow($0 / top, 0.85))) })
    }
}

/// Un seul son à la fois pour toute l'app, attaché à l'idée qui le porte.
final class Player: NSObject {
    static let shared = Player()
    static let changed = Notification.Name("ramure.lecture")
    private(set) var idea: UUID?
    private(set) var name = "", length = 0.0, playing = false
    private var player: AVPlayer?, watch: Any?, ended: NSObjectProtocol?, status: NSKeyValueObservation?

    var position: Double { player.map { $0.currentTime().seconds }.flatMap { $0.isFinite ? $0 : nil } ?? 0 }
    var progress: Double { length > 0 ? min(1, max(0, position / length)) : 0 }

    /// Lance, met en pause ou reprend. Faux si le fichier est introuvable.
    @discardableResult
    func toggle(_ i: Idea, home: URL?, at: Double? = nil) -> Bool {
        guard let s = i.sound else { return true }
        if idea == i.id, let player {
            if let at { seek(at); player.play(); playing = true }
            else if playing { player.pause(); playing = false } else { player.play(); playing = true }
            tell()
            return true
        }
        guard let u = Sounds.find(s, home: home) else { return false }
        stop()
        let item = AVPlayerItem(url: u), p = AVPlayer(playerItem: item)
        p.volume = Float(UserDefaults.standard.object(forKey: "volume") == nil ? 1 : UserDefaults.standard.double(forKey: "volume"))
        player = p; idea = i.id; name = s.name; length = s.seconds
        watch = p.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 12), queue: .main) { [weak self] _ in self?.tell() }
        ended = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in self?.stop() }
        status = item.observe(\.status) { [weak self] item, _ in
            if item.status == .failed { DispatchQueue.main.async { NSSound.beep(); self?.stop() } }
        }
        if let at { seek(at) }
        p.play()
        playing = true
        tell()
        return true
    }

    private func seek(_ f: Double) { player?.seek(to: CMTime(seconds: length * min(0.999, max(0, f)), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }

    func stop() {
        guard player != nil else { return }
        player?.pause()
        if let watch { player?.removeTimeObserver(watch) }
        if let ended { NotificationCenter.default.removeObserver(ended) }
        status?.invalidate()
        player = nil; watch = nil; ended = nil; status = nil; idea = nil; playing = false
        tell()
    }

    private func tell() { NotificationCenter.default.post(name: Self.changed, object: nil) }

    /// Une onde et son bouton, à l'échelle du cadre : la même dans la carte et dans le conducteur.
    static func draw(_ c: CGContext, _ r: CGRect, wave: Data?, on: Bool, progress: CGFloat, ink: NSColor) {
        let b = button(r), band = track(r)
        c.setFillColor(Theme.accent.cgColor); c.fillEllipse(in: b)
        c.setFillColor(NSColor(hex: 0x171512).cgColor)
        if on {
            let w = b.width * 0.13, h = b.height * 0.4
            c.fill([CGRect(x: b.midX - w * 1.6, y: b.midY - h / 2, width: w, height: h), CGRect(x: b.midX + w * 0.6, y: b.midY - h / 2, width: w, height: h)])
        } else {
            let h = b.height * 0.24
            c.addLines(between: [CGPoint(x: b.midX - h * 0.7, y: b.midY - h), CGPoint(x: b.midX + h * 1.1, y: b.midY), CGPoint(x: b.midX - h * 0.7, y: b.midY + h)])
            c.closePath(); c.fillPath()
        }
        let step = max(3, band.height / 9), n = max(1, Int(band.width / step)), w = Array(wave ?? Data())
        for k in 0..<n {
            let f = CGFloat(k) / CGFloat(n)
            var v: CGFloat = 0
            if !w.isEmpty { let a = k * w.count / n, z = max(a + 1, (k + 1) * w.count / n); v = CGFloat(w[a..<min(z, w.count)].max() ?? 0) / 255 }
            let h = max(step * 0.5, band.height * v)
            c.setFillColor((f < progress ? Theme.accent : ink.withAlphaComponent(wave == nil ? 0.25 : 0.55)).cgColor)
            c.fill(CGRect(x: band.minX + CGFloat(k) * step, y: band.midY - h / 2, width: step * 0.62, height: h))
        }
    }
    static func button(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: r.minY, width: r.height, height: r.height).insetBy(dx: r.height * 0.06, dy: r.height * 0.06) }
    static func track(_ r: CGRect) -> CGRect { CGRect(x: r.minX + r.height * 1.25, y: r.minY, width: max(1, r.width - r.height * 1.25), height: r.height) }
}
