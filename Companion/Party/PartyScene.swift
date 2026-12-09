import SwiftUI

/// The field the Dog Party happens in: sky, sun, drifting clouds, two rows of
/// hills, grass that sways and a few butterflies. Drawn into a fixed 960×540
/// scene; the view scales it to fit the window.
///
/// Blocky on purpose — rectangles and stepped edges — so it sits with the
/// dogs' pixel art instead of looking like a photo behind them.
enum PartyScene {
    static let size = CGSize(width: 960, height: 540)
    /// Where the dogs' feet are.
    static let ground: CGFloat = 452

    private enum Palette {
        static let skyTop = Color(red: 0.49, green: 0.78, blue: 0.96)
        static let skyBottom = Color(red: 0.85, green: 0.95, blue: 1.0)
        static let sun = Color(red: 1.0, green: 0.82, blue: 0.25)
        static let sunRay = Color(red: 1.0, green: 0.89, blue: 0.54)
        static let cloud = Color.white
        static let cloudShade = Color(red: 0.89, green: 0.95, blue: 0.98)
        static let farHill = Color(red: 0.65, green: 0.86, blue: 0.55)
        static let nearHill = Color(red: 0.50, green: 0.77, blue: 0.42)
        static let field = Color(red: 0.37, green: 0.68, blue: 0.29)
        static let stripe = Color(red: 0.40, green: 0.71, blue: 0.32)
        static let blade = Color(red: 0.29, green: 0.60, blue: 0.23)
        static let stem = Color(red: 0.25, green: 0.54, blue: 0.19)
        static let flowers = [
            Color.white,
            Color(red: 1.0, green: 0.82, blue: 0.25),
            Color(red: 1.0, green: 0.48, blue: 0.66),
            Color(red: 0.72, green: 0.55, blue: 1.0),
        ]
        static let flowerHeart = Color(red: 1.0, green: 0.81, blue: 0.23)
        static let butterflies = [
            Color(red: 1.0, green: 0.60, blue: 0.24),
            Color(red: 0.50, green: 0.83, blue: 1.0),
            Color(red: 1.0, green: 0.82, blue: 0.25),
        ]
        static let body = Color(red: 0.17, green: 0.17, blue: 0.17)
    }

    /// Fixed scatter, so the flowers don't jump about between launches.
    private static let flowers: [(x: CGFloat, y: CGFloat, color: Int, size: CGFloat)] = {
        var seed: UInt64 = 7
        func next() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(seed >> 33) / CGFloat(1 << 31)
        }
        return (0..<46).map { _ in
            (next() * size.width, ground + 8 + next() * (size.height - ground - 14),
             Int(next() * CGFloat(Palette.flowers.count)) % Palette.flowers.count, next() < 0.3 ? 3 : 2)
        }
    }()

    static func draw(in context: inout GraphicsContext, time: TimeInterval) {
        sky(&context, time: time)
        hills(&context)
        field(&context, time: time)
    }

    static func drawButterflies(in context: inout GraphicsContext, time: TimeInterval) {
        let homes: [CGPoint] = [CGPoint(x: 200, y: 260), CGPoint(x: 600, y: 230), CGPoint(x: 760, y: 300)]
        for (index, home) in homes.enumerated() {
            let phase = Double(index) * 2
            let x = home.x + 90 * sin(time * 0.5 + phase)
            let y = home.y + 30 * sin(time * 1.3 + phase * 2)
            let wing = abs(sin(time * 12 + phase)) * 8 + 2
            let color = Palette.butterflies[index]
            context.fill(Path(CGRect(x: x - wing - 2, y: y - 5, width: wing, height: 8)), with: .color(color))
            context.fill(Path(CGRect(x: x + 2, y: y - 5, width: wing, height: 8)), with: .color(color))
            context.fill(Path(CGRect(x: x - 1, y: y - 6, width: 3, height: 12)), with: .color(Palette.body))
        }
    }

    private static func sky(_ context: inout GraphicsContext, time: TimeInterval) {
        context.fill(
            Path(CGRect(x: 0, y: 0, width: size.width, height: ground)),
            with: .linearGradient(
                Gradient(colors: [Palette.skyTop, Palette.skyBottom]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: ground)
            )
        )
        let sun = CGPoint(x: 840, y: 82)
        for ray in 0..<8 {
            let angle = Double(ray) * .pi / 4 + time * 0.15
            context.fill(
                Path(CGRect(x: sun.x + 58 * cos(angle) - 5, y: sun.y + 58 * sin(angle) - 5, width: 10, height: 10)),
                with: .color(Palette.sunRay)
            )
        }
        context.fill(Path(CGRect(x: sun.x - 36, y: sun.y - 28, width: 72, height: 56)), with: .color(Palette.sun))
        context.fill(Path(CGRect(x: sun.x - 28, y: sun.y - 36, width: 56, height: 72)), with: .color(Palette.sun))

        let clouds: [(x: CGFloat, y: CGFloat, scale: CGFloat, speed: CGFloat)] = [
            (120, 70, 1.2, 9), (520, 46, 0.9, 6), (800, 110, 1, 11),
        ]
        for cloud in clouds {
            let travelled = (cloud.x + CGFloat(time) * cloud.speed).truncatingRemainder(dividingBy: size.width + 240)
            let x = travelled - 120, y = cloud.y, s = cloud.scale
            for rect in [
                CGRect(x: x - 50 * s, y: y, width: 100 * s, height: 22 * s),
                CGRect(x: x - 30 * s, y: y - 16 * s, width: 50 * s, height: 20 * s),
                CGRect(x: x + 4 * s, y: y - 26 * s, width: 34 * s, height: 30 * s),
            ] {
                context.fill(Path(rect), with: .color(Palette.cloud))
            }
            context.fill(Path(CGRect(x: x - 50 * s, y: y + 16 * s, width: 100 * s, height: 6 * s)), with: .color(Palette.cloudShade))
        }
    }

    private static func hills(_ context: inout GraphicsContext) {
        for (base, amplitude, frequency, phase, color) in [
            (ground - 70, CGFloat(60), 0.006, 1.2, Palette.farHill),
            (ground - 30, CGFloat(40), 0.011, 3.1, Palette.nearHill),
        ] {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: ground))
            for x in stride(from: CGFloat(0), through: size.width, by: 8) {
                path.addLine(to: CGPoint(x: x, y: base - amplitude * (0.5 + 0.5 * sin(x * frequency + phase))))
            }
            path.addLine(to: CGPoint(x: size.width, y: ground))
            path.closeSubpath()
            context.fill(path, with: .color(color))
        }
    }

    private static func field(_ context: inout GraphicsContext, time: TimeInterval) {
        context.fill(Path(CGRect(x: 0, y: ground - 6, width: size.width, height: size.height - ground + 6)), with: .color(Palette.field))
        for row in stride(from: 1, to: 4, by: 2) {
            context.fill(Path(CGRect(x: 0, y: ground + 6 + CGFloat(row) * 22, width: size.width, height: 11)), with: .color(Palette.stripe))
        }
        for blade in 0..<150 {
            let x = CGFloat(blade) * size.width / 150
            let height = 8 + CGFloat((blade * 37) % 15)
            let sway = 3 * sin(time * 1.6 + Double(blade % 7))
            context.fill(Path(CGRect(x: x + sway, y: ground - 6 - height, width: 3, height: height)), with: .color(Palette.blade))
        }
        for flower in flowers {
            context.fill(Path(CGRect(x: flower.x, y: flower.y, width: 2, height: 5)), with: .color(Palette.stem))
            context.fill(
                Path(CGRect(x: flower.x - flower.size, y: flower.y - flower.size, width: flower.size * 2 + 2, height: flower.size * 2)),
                with: .color(Palette.flowers[flower.color])
            )
            context.fill(Path(CGRect(x: flower.x, y: flower.y - 1, width: 2, height: 2)), with: .color(Palette.flowerHeart))
        }
    }
}
