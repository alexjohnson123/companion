import AppKit

/// The small pixel things that turn up around a Pet: a heart, a ball, a bone,
/// and what it dreams about. Drawn on the dogs' own grid and outline colour, as
/// character maps like the speech bubble, so one art pixel of a prop is the
/// size of one art pixel of the dog beside it.
enum PropSprite: String, CaseIterable, Sendable {
    /// Floats off a Pet that is being petted.
    case heart
    /// What a game of fetch is played with.
    case ball
    /// A treat, and something to dream about.
    case bone
    case stick
    case sausage
    case mail
    case sheep
    /// Your pointer: every dog dreams of it.
    case pointer

    var map: [String] {
        switch self {
        case .heart: [
            ".DD.DD.",
            "DRRDRRD",
            "DRPRRRD",
            ".DRRRD.",
            "..DRD..",
            "...D...",
        ]
        case .ball: [
            "..DDD..",
            ".DLYYD.",
            "DYLYYYD",
            "DYLYYYD",
            "DYYLYyD",
            ".DyyLD.",
            "..DDD..",
        ]
        case .bone: [
            ".DD.....DD.",
            "DWWD...DWWD",
            "DWWWDDDWWWD",
            ".DWWWWWWWD.",
            "DWWWDDDWWWD",
            "DWwD...DWwD",
            ".DD.....DD.",
        ]
        case .stick: [
            ".......DD.",
            "..D...DBD.",
            ".DBD.DBD..",
            "..DBDBD...",
            "..DBBD....",
            ".DBBD.....",
            "DBbD......",
            "DbD.......",
            ".D........",
        ]
        case .sausage: [
            "..DDDDDDDDD..",
            ".DSHHSSSSSSD.",
            "DDSSsSSsSSsDD",
            ".DSsSSsSSsSD.",
            "..DDDDDDDDD..",
        ]
        case .mail: [
            "DDDDDDDDDDD",
            "DEDEEEEEDED",
            "DEEDEEEDEED",
            "DEEEDEDEEED",
            "DEEEEDEEEED",
            "DEEEEEEEEED",
            "DeeeeeeeeeD",
            "DDDDDDDDDDD",
        ]
        case .sheep: [
            "..DDDDDD...",
            ".DFFFFFFDD.",
            "DFwwwwwDKKD",
            "DwwwwwwDKKD",
            "DwwwwwwwDD.",
            ".DffffffD..",
            "..DKDDKD...",
            "..DKD.DKD..",
            "...D...D...",
        ]
        case .pointer: [
            "D.......",
            "DD......",
            "DCD.....",
            "DCCD....",
            "DCCCD...",
            "DCCCCD..",
            "DCCCCCD.",
            "DCCDDDDD",
            "DCDDCD..",
            "DD.DCCD.",
            "....DD..",
        ]
        }
    }

    /// Width and height in art pixels.
    var columns: Int { map.first?.count ?? 0 }
    var rows: Int { map.count }

    static let palette: [Character: RGBA] = [
        "B": RGBA(0x8A5A2B),
        "C": RGBA(0xFFFFFF),
        "D": RGBA(0x25140D),   // the dogs' outline
        "E": RGBA(0xF4EBD8),
        "F": RGBA(0xF7F7F2),
        "H": RGBA(0xE59377),
        "K": RGBA(0x2B2B30),
        "L": RGBA(0xF6FAD2),
        "O": RGBA(0x7A4A00),   // the Bubble's outline
        "P": RGBA(0xFF9AA2),
        "R": RGBA(0xE5484D),
        "S": RGBA(0xC0563C),
        "W": RGBA(0xFFFFFF),   // white
        "Y": RGBA(0xCFE23A),
        "b": RGBA(0x6B4320),
        "e": RGBA(0xD8C9AC),
        "f": RGBA(0xD9D9D2),
        "s": RGBA(0x96402C),
        "w": RGBA(0xE9E2D6),
        "y": RGBA(0xA4BC24),
    ]

    @MainActor private static var cache: [PropSprite: NSImage] = [:]
    @MainActor private static var bitten: [String: NSImage] = [:]

    /// How many bites a treat takes, and the columns of bone left after each.
    static let boneBites = [8, 4]

    /// What is left of the bone: its `columns` columns furthest from the Pet
    /// eating it, with the bitten end closed off in outline. `fromLeft` says
    /// which end the Pet is at.
    static func boneMap(columns: Int, eatenFromLeft fromLeft: Bool) -> [String] {
        let full = PropSprite.bone.map
        let width = full.first?.count ?? 0
        guard columns < width else { return full }
        return full.map { row in
            var kept = Array(fromLeft ? row.suffix(columns) : row.prefix(columns))
            let cut = fromLeft ? 0 : kept.count - 1
            if kept.indices.contains(cut), kept[cut] != "." { kept[cut] = "D" }
            return String(kept)
        }
    }

    @MainActor static func bone(columns: Int, eatenFromLeft fromLeft: Bool) -> NSImage {
        let key = "\(columns)-\(fromLeft)"
        if let cached = bitten[key] { return cached }
        let image = PixelImage.render(boneMap(columns: columns, eatenFromLeft: fromLeft), palette: palette)
        bitten[key] = image
        return image
    }

    /// One image pixel per art pixel; draw it scaled, without interpolation.
    @MainActor var image: NSImage {
        if let cached = Self.cache[self] { return cached }
        let image = PixelImage.render(map, palette: Self.palette)
        Self.cache[self] = image
        return image
    }
}

/// A sleeping Pet's thought bubble: two trailing dots rising from its head to
/// a rounded box with what it is dreaming of inside.
///
/// Composed as one sprite so the Dock tile and the roaming Pet draw the same
/// thing. Its bottom corner nearest the Pet goes at the crown of the head.
enum DreamSprite {
    /// The sprite's size in art pixels.
    static let columns = 23
    static let rows = 25
    /// The box the dream sits in.
    private static let boxColumns = 19
    private static let boxRows = 15

    /// How many steps the bubble takes to appear: a dot, a second dot, then
    /// the box.
    static let stages = 3

    /// The bubble map. `stage` counts up as it appears; `bob` lifts the dream
    /// a pixel, so it drifts while it shows.
    ///
    /// As drawn, the dots start at the bottom left and the box rises to
    /// their right. `flipped` mirrors where everything sits, but not the
    /// dream itself. The bubble trails back over the Pet's body rather than
    /// out past its nose, so a Pet facing right takes the flipped one.
    static func map(dreaming icon: PropSprite, stage: Int = stages - 1, bob: Bool = false, flipped: Bool = false) -> [String] {
        var canvas = Array(repeating: Array(repeating: Character("."), count: columns), count: rows)
        func stamp(_ map: [String], x: Int, y: Int) {
            let width = map.first?.count ?? 0
            let left = flipped ? columns - x - width : x
            for (dy, row) in map.enumerated() {
                for (dx, char) in row.enumerated() where char != "." {
                    let px = left + dx, py = y + dy
                    if px >= 0, px < columns, py >= 0, py < rows { canvas[py][px] = char }
                }
            }
        }
        stamp([".O.", "OWO", ".O."], x: 2, y: rows - 4)
        if stage >= 1 { stamp([".OO.", "OWWO", "OWWO", ".OO."], x: 5, y: rows - 9) }
        if stage >= 2 {
            stamp(box, x: 4, y: 0)
            // The dream is placed in the box as it lands, not mirrored with
            // it, so it sits on the same pixels of the box either way round.
            let boxLeft = flipped ? 0 : 4
            let left = boxLeft + (boxColumns - icon.columns) / 2
            let top = (boxRows - icon.rows) / 2 + (bob ? 0 : 1)
            for (dy, row) in icon.map.enumerated() {
                for (dx, char) in row.enumerated() where char != "." {
                    canvas[top + dy][left + dx] = char
                }
            }
        }
        return canvas.map { String($0) }
    }

    /// A rounded box in the Bubble's colours: white, with its outline.
    private static let box: [String] = {
        func inside(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, y >= 0, x < boxColumns, y < boxRows else { return false }
            return min(x, boxColumns - 1 - x) + min(y, boxRows - 1 - y) >= 2
        }
        return (0..<boxRows).map { y in
            String((0..<boxColumns).map { x -> Character in
                guard inside(x, y) else { return "." }
                return inside(x - 1, y) && inside(x + 1, y) && inside(x, y - 1) && inside(x, y + 1) ? "W" : "O"
            })
        }
    }()

    private struct Key: Hashable {
        let icon: PropSprite
        let stage: Int
        let bob: Bool
        let flipped: Bool
    }

    @MainActor private static var cache: [Key: NSImage] = [:]

    @MainActor static func image(dreaming icon: PropSprite, stage: Int = stages - 1, bob: Bool = false, flipped: Bool = false) -> NSImage {
        let key = Key(icon: icon, stage: min(stage, stages - 1), bob: bob, flipped: flipped)
        if let cached = cache[key] { return cached }
        let image = PixelImage.render(
            map(dreaming: icon, stage: key.stage, bob: bob, flipped: flipped),
            palette: PropSprite.palette
        )
        cache[key] = image
        return image
    }
}

/// One moment of a dream: what the Pet is dreaming of, and how far the bubble
/// has got in appearing.
struct Dream: Equatable, Sendable {
    let icon: PropSprite
    let stage: Int
    let bob: Bool

    /// `age` is the ticks since the dream began: the bubble builds over the
    /// first few, then the dream drifts up and down a pixel while it lasts.
    init(icon: PropSprite, age: Int) {
        self.icon = icon
        stage = min(max(age, 0), DreamSprite.stages - 1)
        bob = (age / 6).isMultiple(of: 2) == false
    }

    @MainActor func image(flipped: Bool) -> NSImage {
        DreamSprite.image(dreaming: icon, stage: stage, bob: bob, flipped: flipped)
    }
}

extension Companion {
    /// The engine counts dreams; this is the one `number` is for this dog.
    func dream(_ number: Int, age: Int) -> Dream {
        let all = dreams
        return Dream(icon: all.isEmpty ? .bone : all[number % all.count], age: age)
    }
}
