#if os(iOS)
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// The few colours a cover is made of, for backgrounds and the accent.
struct CoverPalette: Equatable {
    var colors: [UIColor]
    /// A colour from the cover that stays readable on the palette background (4.5:1).
    var accent: UIColor

    static let fallback = CoverPalette(
        colors: [UIColor(white: 0.18, alpha: 1), UIColor(white: 0.12, alpha: 1), UIColor(white: 0.08, alpha: 1)],
        accent: .tintColor
    )

    /// CIContext is thread-safe; it's created once because it is expensive.
    private static let context = CIContext(options: [.workingColorSpace: NSNull()])

    /// Uses Core Image's k-means to find three dominant colours. Runs off the main thread.
    static func extract(from image: UIImage) async -> CoverPalette {
        guard let cgImage = image.cgImage else { return .fallback }
        return await Task.detached(priority: .utility) {
            let input = CIImage(cgImage: cgImage)
            let filter = CIFilter.kMeans()
            filter.inputImage = input.transformed(by: CGAffineTransform(scaleX: 0.15, y: 0.15))
            filter.extent = filter.inputImage?.extent ?? .zero
            filter.count = 3
            filter.passes = 5
            filter.perceptual = true
            guard let output = filter.outputImage?.settingAlphaOne(in: CGRect(x: 0, y: 0, width: 3, height: 1)) else {
                return CoverPalette.fallback
            }

            var pixels = [UInt8](repeating: 0, count: 3 * 4)
            context.render(
                output,
                toBitmap: &pixels,
                rowBytes: 3 * 4,
                bounds: CGRect(x: 0, y: 0, width: 3, height: 1),
                format: .RGBA8,
                colorSpace: CGColorSpaceCreateDeviceRGB()
            )
            let channels = pixels.map { CGFloat($0) / 255 }
            let colors: [UIColor] = (0 ..< 3).map { index -> UIColor in
                let offset = index * 4
                return UIColor(red: channels[offset], green: channels[offset + 1], blue: channels[offset + 2], alpha: 1)
            }
            return CoverPalette.make(from: colors)
        }.value
    }

    /// Background colours are darkened for legibility; the accent is the most saturated
    /// colour, lightened until it reads at 4.5:1 against the darkest background colour.
    static func make(from raw: [UIColor]) -> CoverPalette {
        let backgrounds = raw.map { $0.adjusted(brightnessCap: 0.42, saturationScale: 1.1) }
        let base = backgrounds.min { $0.luminance < $1.luminance } ?? .black
        var accent = raw.max { $0.saturation < $1.saturation } ?? .white
        var attempts = 0
        while accent.contrastRatio(with: base) < 4.5, attempts < 12 {
            accent = accent.lightened(by: 0.08)
            attempts += 1
        }
        if accent.contrastRatio(with: base) < 4.5 {
            accent = .white
        }
        return CoverPalette(colors: backgrounds, accent: accent)
    }
}

extension UIColor {
    struct HSB {
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
    }

    var hsba: HSB {
        var hsb = HSB()
        var alpha: CGFloat = 0
        getHue(&hsb.hue, saturation: &hsb.saturation, brightness: &hsb.brightness, alpha: &alpha)
        return hsb
    }

    var saturation: CGFloat {
        hsba.saturation
    }

    func adjusted(brightnessCap: CGFloat, saturationScale: CGFloat) -> UIColor {
        let c = hsba
        return UIColor(
            hue: c.hue,
            saturation: min(1, c.saturation * saturationScale),
            brightness: min(c.brightness, brightnessCap),
            alpha: 1
        )
    }

    func clampedBrightness(min lower: CGFloat, max upper: CGFloat) -> UIColor {
        let c = hsba
        return UIColor(hue: c.hue, saturation: c.saturation, brightness: Swift.min(Swift.max(c.brightness, lower), upper), alpha: 1)
    }

    func lightened(by amount: CGFloat) -> UIColor {
        let c = hsba
        return UIColor(hue: c.hue, saturation: max(0, c.saturation - amount / 2), brightness: min(1, c.brightness + amount), alpha: 1)
    }

    /// WCAG relative luminance.
    var luminance: CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func channel(_ value: CGFloat) -> CGFloat {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    func contrastRatio(with other: UIColor) -> CGFloat {
        let (lighter, darker) = luminance > other.luminance ? (luminance, other.luminance) : (other.luminance, luminance)
        return (lighter + 0.05) / (darker + 0.05)
    }
}
#endif
