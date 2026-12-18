import AppKit
import SwiftUI

/// Reading the colors of a drawn picture, in sRGB. Shared by the render
/// tests that count how much of a picture is one color.
enum RenderedPixels {
    /// One pixel's channels, 0 to 255.
    struct Pixel {
        let red: Int
        let green: Int
        let blue: Int
    }

    /// How many pixels of a picture pass a test.
    static func count(in image: CGImage, where passes: (Pixel) -> Bool) -> Int {
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drew = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                      bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return 0 }
        var found = 0
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let pixel = Pixel(red: Int(bytes[index]), green: Int(bytes[index + 1]), blue: Int(bytes[index + 2]))
            if passes(pixel) { found += 1 }
        }
        return found
    }

    /// How many pixels of a picture are within a few steps of a color on
    /// every channel.
    static func count(in image: CGImage, near color: Color, tolerance: Int = 8) -> Int {
        guard let wanted = NSColor(color).usingColorSpace(.sRGB) else { return 0 }
        let red = Int((wanted.redComponent * 255).rounded())
        let green = Int((wanted.greenComponent * 255).rounded())
        let blue = Int((wanted.blueComponent * 255).rounded())
        return count(in: image) { pixel in
            abs(pixel.red - red) <= tolerance
                && abs(pixel.green - green) <= tolerance
                && abs(pixel.blue - blue) <= tolerance
        }
    }
}
