import AppKit

/// One sRGB pixel color used by the character-map sprite palettes.
struct RGBA: Hashable, Sendable {
    let r: UInt8, g: UInt8, b: UInt8, a: UInt8
}

// Declared in an extension so the memberwise initializer survives.
extension RGBA {
    /// 0xRRGGBB, fully opaque.
    init(_ hex: UInt32) {
        self.init(
            r: UInt8((hex >> 16) & 0xFF),
            g: UInt8((hex >> 8) & 0xFF),
            b: UInt8(hex & 0xFF),
            a: 0xFF
        )
    }
}

/// Renders a character pixel map into an `NSImage` using a palette.
/// Characters missing from the palette render transparent.
enum PixelImage {
    static func render(_ map: [String], palette: [Character: RGBA]) -> NSImage {
        let height = map.count
        let width = map.map(\.count).max() ?? 0
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for (y, row) in map.enumerated() {
            for (x, char) in row.enumerated() {
                guard let color = palette[char] else { continue }
                let offset = (y * width + x) * 4
                pixels[offset] = color.r
                pixels[offset + 1] = color.g
                pixels[offset + 2] = color.b
                pixels[offset + 3] = color.a
            }
        }
        let data = Data(pixels)
        guard
            let provider = CGDataProvider(data: data as CFData),
            let cgImage = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        else {
            return NSImage(size: NSSize(width: width, height: height))
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
    }
}
