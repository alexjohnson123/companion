import AppKit
import Observation
import SwiftUI

/// A heart floating off a Pet, placed in art pixels on the Pet's own grid.
/// It may leave the grid: hearts rise above the Pet's head.
struct Heart: Equatable, Identifiable, Sendable {
    let id: Int
    /// Its centre column and its bottom row.
    var x: CGFloat
    var y: CGFloat
    private(set) var age = 0

    /// Ticks a heart lasts.
    static let lifetime = 10

    /// One tick's rise: a pixel or two up, swaying a pixel side to side.
    mutating func rise() {
        age += 1
        y -= age.isMultiple(of: 2) ? 2 : 1
        x += [0, 1, 0, -1][age % 4]
    }

    var isSpent: Bool { age >= Self.lifetime }

    /// Solid, then gone over its last few ticks.
    var opacity: Double {
        age <= Self.lifetime - 4 ? 1 : Double(Self.lifetime - age) / 4
    }
}

/// A thought bubble, and the column and row of its top-left corner on the
/// Pet's grid.
struct PlacedDream: Equatable {
    let image: NSImage
    let column: Int
    let row: Int

    /// Sprites are cached, so the same picture is the same instance.
    static func == (a: PlacedDream, b: PlacedDream) -> Bool {
        a.image === b.image && a.column == b.column && a.row == b.row
    }
}

/// What is drawn around one roaming Pet, outside its own frame.
@MainActor
@Observable
final class PetEffectsModel {
    var hearts: [Heart] = []
    var dream: PlacedDream?
    var side: CGFloat = RoamingController.basePetSize

    var isEmpty: Bool { hearts.isEmpty && dream == nil }
}

/// Hearts and dreams ride above a roaming Pet in a window of their own.
///
/// The Pet's panel is exactly the Pet's size, so anything that rises above
/// its head would be cut off there. This one is attached to it as a child
/// window, like the Bubble, so it follows the Pet for free. It lets clicks
/// through, and is only on screen while there is something to show.
@MainActor
final class PetEffects {
    let model = PetEffectsModel()
    private var panel: NSPanel?
    private var shownSide: CGFloat = 0
    private var nextID = 0

    /// How far the window reaches past the Pet, in Pet sides: to each side,
    /// and above.
    nonisolated static let overhang: CGFloat = 0.75
    nonisolated static let headroom: CGFloat = 1

    /// Starts a heart rising from the top of the Pet's head: a column and row
    /// on its grid as it is drawn now, already mirrored for a Pet facing left.
    func addHeart(atColumn column: CGFloat, row: CGFloat) {
        nextID += 1
        model.hearts.append(Heart(id: nextID, x: column + CGFloat.random(in: -4...4), y: row - 1))
    }

    /// Shows `dream`, or takes the bubble away. Unchanged, it costs nothing:
    /// this is called on every tick.
    func setDream(_ dream: PlacedDream?) {
        if model.dream != dream { model.dream = dream }
    }

    /// One engine tick: hearts rise and fade out.
    func tick() {
        guard !model.hearts.isEmpty else { return }
        for index in model.hearts.indices { model.hearts[index].rise() }
        model.hearts.removeAll(where: \.isSpent)
    }

    /// Puts the window up over `pet` if there is something to show, and takes
    /// it down again when there isn't.
    func sync(with pet: NSWindow, side: CGFloat) {
        guard !model.isEmpty else {
            hide()
            return
        }
        model.side = side
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if panel.parent !== pet || shownSide != side {
            let frame = NSRect(
                x: pet.frame.minX - side * Self.overhang,
                y: pet.frame.minY,
                width: side * (1 + 2 * Self.overhang),
                height: side * (1 + Self.headroom)
            )
            panel.parent?.removeChildWindow(panel)
            panel.setFrame(frame, display: true)
            pet.addChildWindow(panel, ordered: .above)
            // As faint as the Pet it belongs to, if the Pet has been Nudged.
            panel.alphaValue = pet.alphaValue
            panel.orderFrontRegardless()
            shownSide = side
        }
    }

    func hide() {
        guard let panel, panel.parent != nil || panel.isVisible else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        shownSide = 0
    }

    /// Drops everything, for a Pet that is leaving the screen.
    func close() {
        model.hearts = []
        model.dream = nil
        hide()
        panel = nil
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel.overlay(size: NSSize(width: 10, height: 10))
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: PetEffectsView(model: model))
        return panel
    }
}

/// Draws the effects on the Pet's grid, extended past its edges.
private struct PetEffectsView: View {
    let model: PetEffectsModel

    var body: some View {
        let unit = model.side / CGFloat(SpriteManifest.bundled.grid)
        ZStack(alignment: .topLeading) {
            Color.clear
            if let dream = model.dream {
                sprite(dream.image, columns: DreamSprite.columns, rows: DreamSprite.rows, column: CGFloat(dream.column), row: CGFloat(dream.row), unit: unit)
            }
            ForEach(model.hearts) { heart in
                sprite(
                    PropSprite.heart.image,
                    columns: PropSprite.heart.columns,
                    rows: PropSprite.heart.rows,
                    column: (heart.x - CGFloat(PropSprite.heart.columns) / 2).rounded(),
                    row: heart.y - CGFloat(PropSprite.heart.rows),
                    unit: unit
                )
                .opacity(heart.opacity)
            }
        }
        .frame(
            width: model.side * (1 + 2 * PetEffects.overhang),
            height: model.side * (1 + PetEffects.headroom),
            alignment: .topLeading
        )
    }

    /// One sprite with its top-left corner at `column`, `row` of the Pet's
    /// grid, which starts `overhang` in and `headroom` down.
    private func sprite(_ image: NSImage, columns: Int, rows: Int, column: CGFloat, row: CGFloat, unit: CGFloat) -> some View {
        Image(nsImage: image)
            .interpolation(.none)
            .resizable()
            .frame(width: CGFloat(columns) * unit, height: CGFloat(rows) * unit)
            .offset(
                x: model.side * PetEffects.overhang + column * unit,
                y: model.side * PetEffects.headroom + row * unit
            )
    }
}
