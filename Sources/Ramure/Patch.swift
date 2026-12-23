import AppKit

/// Ce qui passe dans un câble.
enum Signal: String, Codable, CaseIterable {
    case audio, cv, gate, midi
    var label: String { rawValue.uppercased() }
    var css: String { switch self { case .audio: return "#D64533"; case .cv: return "#3B6EA8"; case .gate: return "#E9B93A"; case .midi: return "#5E8C4A" } }

    /// Deviné d'après le nom des prises.
    static func guess(_ names: String?...) -> Signal {
        let w = Set(names.compactMap { $0 }.flatMap { Library.fold($0).split { !$0.isLetter && !$0.isNumber }.map(String.init) })
        if w.contains("midi") { return .midi }
        if !w.isDisjoint(with: ["gate", "trig", "trigger", "clock", "clk", "sync", "reset", "run", "accent"]) { return .gate }
        if !w.isDisjoint(with: ["cv", "oct", "voct", "pitch", "env", "lfo", "mod", "fm", "pwm", "cutoff", "freq", "velocity", "sh"]) { return .cv }
        return .audio
    }
}

struct Jack: Hashable { var name: String; var out: Bool }

/// Les modules et leurs prises : une idée est un module dès qu'elle a un attribut « Entrées » ou « Sorties ».
enum Patch {
    static func side(_ a: Attribute) -> Bool? {
        switch Library.fold(a.name) {
        case "entrees", "in", "ins", "inputs": return false
        case "sorties", "out", "outs", "outputs": return true
        default: return nil
        }
    }

    static func jacks(_ i: Idea) -> [Jack] {
        var out: [Jack] = []
        for a in i.attributes {
            guard let o = side(a) else { continue }
            for n in names(a.value) where !out.contains(Jack(name: n, out: o)) { out.append(Jack(name: n, out: o)) }
        }
        return out
    }
    static func names(_ s: String) -> [String] { s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    /// Remplace les prises d'une idée, sans toucher à ses autres attributs.
    static func set(_ i: inout Idea, ins: String, outs: String) {
        i.attributes.removeAll { side($0) != nil }
        for (n, v) in [("Entrées", ins), ("Sorties", outs)] where !names(v).isEmpty { i.attributes.append(Attribute(name: n, value: names(v).joined(separator: ", "))) }
    }

    static let modules: [(name: String, ins: String, outs: String)] = [
        ("VCO", "1V/OCT, FM, SYNC", "SAW, PULSE, TRI"), ("VCF", "IN, CUTOFF CV", "OUT"), ("VCA", "IN, CV", "OUT"), ("Enveloppe", "GATE", "ENV"),
        ("LFO", "RESET", "LFO SIN, LFO SQR"), ("Bruit", "", "NOISE"), ("Séquenceur", "CLOCK, RESET", "PITCH, GATE"), ("Clavier", "MIDI IN", "MIDI OUT, PITCH, GATE"),
        ("Mélangeur", "1, 2, 3, 4", "MIX"), ("Effet", "IN L, IN R", "OUT L, OUT R"), ("Sortie", "L, R", ""),
    ]

    enum Refusal: Equatable { case bothOut, bothIn, busy(String), same }

    /// Un câble de `a` vers `b`, remis dans le sens sortie → entrée, ou la raison de le refuser.
    static func cable(_ m: MindMap, _ a: UUID, _ ja: Jack?, _ b: UUID, _ jb: Jack?, _ kind: Signal?) -> Result<Arrow, No> {
        var (a, ja, b, jb) = (a, ja, b, jb)
        if ja?.out == false || (ja == nil && jb?.out == true) { swap(&a, &b); swap(&ja, &jb) }
        if ja?.out == false { return .failure(No(why: .bothIn)) }
        if jb?.out == true { return .failure(No(why: .bothOut)) }
        if a == b, ja == nil || jb == nil { return .failure(No(why: .same)) }
        if let jb, m.arrows.contains(where: { $0.kind != nil && $0.to == b && $0.socket == jb.name }) { return .failure(No(why: .busy(jb.name))) }
        let c = Arrow(from: a, to: b, kind: kind ?? Signal.guess(ja?.name, jb?.name), plug: ja?.name, socket: jb?.name)
        if m.arrows.contains(where: { $0.kind != nil && $0.from == a && $0.to == b && $0.plug == c.plug && $0.socket == c.socket }) { return .failure(No(why: .same)) }
        return .success(c)
    }
    struct No: Error {
        var why: Refusal
        var text: String {
            switch why {
            case .bothOut: return "Deux sorties ne se branchent pas ensemble"
            case .bothIn: return "Deux entrées ne se branchent pas ensemble"
            case .busy(let n): return "« \(n) » est déjà branchée"
            case .same: return ""
            }
        }
    }

    /// Feuille de patch : un câble par ligne, rangés par signal.
    static func sheet(_ m: MindMap) -> String {
        func end(_ id: UUID, _ jack: String?) -> String {
            let t = m.root.find(id)?.text.components(separatedBy: .newlines).joined(separator: " ") ?? "?"
            return (t.isEmpty ? "Idée" : t) + (jack.map { " · " + $0 } ?? "")
        }
        return Signal.allCases.compactMap { k in
            let l = m.arrows.filter { $0.kind == k }
            guard !l.isEmpty else { return nil }
            let left = l.map { end($0.from, $0.plug) }, w = left.map(\.count).max() ?? 0
            return ([k.label] + zip(l, left).map { a, s in "  " + s.padding(toLength: w, withPad: " ", startingAt: 0) + "  →  " + end(a.to, a.socket) + (a.label.isEmpty ? "" : "   (\(a.label))") }).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}
