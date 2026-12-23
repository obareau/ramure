import Foundation

/// La carte mise à plat pour l'antenne : l'ordre de passage et l'heure prévue de chaque idée.
struct Rundown {
    struct Step {
        var idea: Idea, depth: Int, path: [String]
        var veiled = false
        /// Fenêtre prévue, en secondes depuis le départ. Début et fin confondus : rien n'est prévu.
        var start = 0.0, end = 0.0
        /// Temps de l'idée et de toute sa branche.
        var budget = 0.0
    }
    private(set) var steps: [Step] = []
    private(set) var total = 0.0

    /// Lit une branche de haut en bas ; au centre, le côté droit d'abord, comme on lit la carte.
    init(_ root: Idea, twoSided: Bool) {
        total = go(root, 0, [], 0, nil, twoSided, false)
    }

    /// Une durée posée sur un parent vaut pour toute sa branche ; ses enfants sans durée se la partagent librement.
    private mutating func go(_ i: Idea, _ depth: Int, _ path: [String], _ start: Double, _ limit: Double?, _ twoSided: Bool, _ veiled: Bool) -> Double {
        let me = steps.count, sound = i.sound?.seconds ?? 0
        steps.append(Step(idea: i, depth: depth, path: path, veiled: veiled, start: start))
        let kids = depth == 0 && twoSided ? i.children.filter { $0.side != -1 } + i.children.filter { $0.side == -1 } : i.children
        let inner = i.seconds.map { start + $0 } ?? limit
        var t = start + sound
        for k in kids { t += go(k, depth + 1, path + [i.text.components(separatedBy: .newlines).joined(separator: " ")], t, inner, twoSided, veiled || k.secret) }
        let budget = max(i.seconds ?? 0, t - start)
        steps[me].budget = budget
        steps[me].end = i.seconds != nil ? start + budget : sound > 0 ? start + sound : max(start, limit ?? start)
        return budget
    }

    /// Retard (positif) ou avance (négatif) quand on en est à `k` après `elapsed` secondes.
    func late(_ k: Int, _ elapsed: Double) -> Double {
        guard total > 0, steps.indices.contains(k) else { return 0 }
        return elapsed > steps[k].end ? elapsed - steps[k].end : min(0, elapsed - steps[k].start)
    }

    /// Ce qui reste à dire, au rythme prévu.
    func left(_ k: Int, _ elapsed: Double) -> Double {
        guard steps.indices.contains(k) else { return 0 }
        return max(0, total - min(steps[k].end, max(steps[k].start, elapsed)))
    }
}

/// Chronomètre qui survit aux pauses.
struct Stopwatch {
    private var kept = 0.0, since: Date?
    var running: Bool { since != nil }
    func read(_ now: Date = Date()) -> Double { kept + (since.map { max(0, now.timeIntervalSince($0)) } ?? 0) }
    mutating func toggle(_ now: Date = Date()) { if running { kept = read(now); since = nil } else { since = now } }
}
