import Foundation

/// One sRGB choice becomes ink on light surfaces and a fill on dark surfaces.
/// Keep hue as close as possible to the original while preserving contrast.
struct FocusPigment: Equatable {
    let rgb: Int

    init(_ rgb: Int) { self.rgb = rgb & 0xffffff }

    var red: Double { Double(rgb >> 16) / 255 }
    var green: Double { Double((rgb >> 8) & 255) / 255 }
    var blue: Double { Double(rgb & 255) / 255 }

    var luminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return linear(red) * 0.2126 + linear(green) * 0.7152 + linear(blue) * 0.0722
    }

    func tone(light: Bool, increased: Bool = false) -> FocusPigment {
        let threshold = light ? (increased ? 0.70 : 0.46) : (increased ? 0.06 : 0.13)
        let end = light ? 1.0 : 0.0
        for index in 0...32 {
            let t = Double(index) / 32
            func mix(_ c: Double) -> Int { Int(((c * (1 - t) + end * t) * 255).rounded()) }
            let sample = FocusPigment((mix(red) << 16) | (mix(green) << 8) | mix(blue))
            if light ? sample.luminance >= threshold : sample.luminance <= threshold { return sample }
        }
        return FocusPigment(light ? 0xffffff : 0)
    }
}
