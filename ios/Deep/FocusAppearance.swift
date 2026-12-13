import SwiftUI
import UIKit

enum FocusStyle {
    static let metal = adaptive(light: 0x925334, dark: 0xEDAC83,
                                highLight: 0x723A22, highDark: 0xFFCEAD)
    static let supportingText = Color.primary.opacity(0.72)
    static let slate = adaptive(light: 0x42483F, dark: 0xD4D3C9,
                                highLight: 0x23261F, highDark: 0xF7F6ED)
    static let filledSlate = adaptive(light: 0x343531, dark: 0x494A45,
                                      highLight: 0x20211E, highDark: 0x343530)
    static let sage = adaptive(light: 0x496353, dark: 0xACCAAF,
                               highLight: 0x324736, highDark: 0xD4EAD3)
    static let mist = Color(red: 0.95, green: 0.93, blue: 0.88)
    static let sunlight = Color(red: 0.98, green: 0.77, blue: 0.5)
    static let night = Color(red: 0.105, green: 0.108, blue: 0.10)

    static func adaptive(light: Int, dark: Int, highLight: Int? = nil, highDark: Int? = nil) -> Color {
        Color(uiColor: UIColor { traits in
            let high = traits.accessibilityContrast == .high
            let rgb: Int
            if traits.userInterfaceStyle == .dark {
                rgb = high ? highDark ?? dark : dark
            } else {
                rgb = high ? highLight ?? light : light
            }
            return UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

struct InsightActionLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 23

    init(_ title: LocalizedStringKey, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: iconWidth)
                .accessibilityHidden(true)
            Text(title)
                .multilineTextAlignment(.leading)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension View {
    // Retain system press, contrast and transparency behavior on each OS.
    @ViewBuilder
    func nativeActionStyle(prominent: Bool = false) -> some View {
        let bordered = Group {
            if prominent {
                self.buttonStyle(.borderedProminent).tint(FocusStyle.filledSlate)
            } else {
                self.buttonStyle(.bordered)
            }
        }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if prominent { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else {
            bordered
        }
        #else
        bordered
        #endif
    }
}

struct MetadataRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let value: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        let metadata = Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                content()
                metadata
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            LabeledContent {
                metadata.layoutPriority(1)
            } label: {
                content().fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The selected landscape carries through the day. A single wash of light
/// follows the local clock, independent of the user's appearance setting.
struct RidgeLight: View {
    @Environment(\.deepTheme) private var theme
    let part: DayPart
    var paused = false
    var panorama = false

    private var sky: Color {
        switch part {
        case .morning: return Color(red: 1, green: 0.72, blue: 0.44)
        case .afternoon: return FocusStyle.mist
        case .evening: return Color(red: 1, green: 0.48, blue: 0.36)
        case .night: return Color(white: 0.56)
        }
    }

    var body: some View {
        GeometryReader { box in
            // Keep the ridgeline visible in the shallower Today and review crops.
            let excess = max(0, box.size.width / theme.aspect - box.size.height)
            let crop = !panorama && theme.scene == .ridge ? CGFloat.zero : theme.scene.crop
            theme.backdrop.resizable().scaledToFill()
                .scaleEffect(theme.scene.work != nil ? 1.05 : 1)
                .offset(y: -excess * crop)
                .frame(width: box.size.width, height: box.size.height, alignment: .top)
                .clipped()
                .overlay(FocusStyle.night.opacity(part == .night ? (theme.scene == .ridge ? 0.54 : 0.32) : 0))
                .overlay {
                    RadialGradient(colors: [sky.opacity(0.32), sky.opacity(0.11), .clear],
                                   center: UnitPoint(x: part == .morning ? 0.22 : 0.83, y: 0.12),
                                   startRadius: 0, endRadius: box.size.width * 0.72)
                }
                .saturation(paused ? 0.08 : (theme.scene == .ridge ? 0.56 : 0.93))
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

/// Keep type on an opaque base even as a note wraps to multiple lines.
struct RidgeBackdrop: View {
    @Environment(\.deepTheme) private var theme
    let date: Date
    let sky: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    var body: some View {
        let part = DayPart(hour: Calendar.current.component(.hour, from: date))
        FocusStyle.night.overlay(alignment: .top) {
            RidgeLight(part: part, panorama: true)
                .frame(height: sky + 70)
                .overlay(alignment: .top) {
                    if sky >= 50 && theme.scene == .ridge { dayLight(part) }
                }
                .scaleEffect(settled || reduceMotion ? 1 : 1.05, anchor: .topTrailing)
                .overlay {
                    LinearGradient(stops: [
                        .init(color: .clear, location: sky * 0.36 / (sky + 70)),
                        .init(color: FocusStyle.night.opacity(contrast == .increased ? 0.96 : 0.86),
                              location: sky / (sky + 70)),
                        .init(color: FocusStyle.night, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
                .clipped()
        }
        .onAppear {
            guard !settled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 1.8)) { settled = true }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    // A decorative source of light moves with the existing minute timeline.
    // No location, weather service or continuous animation is needed.
    private func dayLight(_ part: DayPart) -> some View {
        let clock = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hour = CGFloat(clock.hour ?? 0) + CGFloat(clock.minute ?? 0) / 60
        let night = part == .night
        let x: CGFloat = night ? 0.78 : 0.14 + (hour - 5) * 0.72 / 17
        let light = night ? Color.white : theme.highlight
        return GeometryReader { box in
            ZStack {
                Circle().fill(RadialGradient(colors: [light.opacity(0.74), light.opacity(0.24), .clear],
                                             center: .center, startRadius: 4, endRadius: 45))
                    .frame(width: 90, height: 90)
                Circle().fill(Color.white.opacity(0.94)).frame(width: 13, height: 13)
            }
            .position(x: box.size.width * x, y: sky * 0.29)
        }
    }
}
