import SwiftUI
import UIKit

enum FocusStyle {
    static let metal = adaptive(light: 0x925334, dark: 0xEDAC83,
                                highLight: 0x723A22, highDark: 0xFFCEAD)
    static let supportingText = Color.primary.opacity(0.72)
    static let slate = adaptive(light: 0x526E82, dark: 0x96ACBD)
    static let filledSlate = adaptive(light: 0x526E82, dark: 0x526E82,
                                      highLight: 0x3F586B, highDark: 0x4B6579)
    static let night = Color(red: 0.045, green: 0.095, blue: 0.148)

    private static func adaptive(light: Int, dark: Int, highLight: Int? = nil, highDark: Int? = nil) -> Color {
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
                metadata.fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 2)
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
