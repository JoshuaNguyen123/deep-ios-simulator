import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct ShareablePNG: Transferable {
    let data: Data
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in item.data }
            .suggestedFileName { $0.name }
    }
}

private struct LegacyShareItem: Identifiable {
    let id = UUID()
    let value: Any
}

private struct LegacyShareSheet: UIViewControllerRepresentable {
    let item: LegacyShareItem
    let finished: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [item.value], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in finished() }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct FocusShareView: View {
    let report: FocusShareReport
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var direction
    @State private var artwork: UIImage?
    @State private var file: ShareablePNG?
    @State private var renderFailed = false
    @State private var legacyItem: LegacyShareItem?
    @State private var exportDirectory: URL?
    @State private var shareError: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let artwork {
                        Image(uiImage: artwork).resizable().scaledToFit()
                            .accessibilityLabel(report.summary)
                            .accessibilityIdentifier("insights.card.preview")
                    } else if renderFailed {
                        Text("The focus card couldn’t be drawn. You can still share the text summary.")
                    } else {
                        ProgressView("Preparing focus card")
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Section {
                    if let file, let artwork {
                        Group {
                            if #available(iOS 18, *) {
                                ShareLink(item: file, preview: SharePreview("Deep · \(report.dateRange)", image: Image(uiImage: artwork))) {
                                    InsightActionLabel("Share focus card", symbol: "photo")
                                }
                            } else {
                                Button { shareFile(file) } label: { InsightActionLabel("Share focus card", symbol: "photo") }
                            }
                        }
                        .accessibilityIdentifier("insights.card.share")
                    }
                    Group {
                        if #available(iOS 18, *) {
                            ShareLink(item: report.summary) { InsightActionLabel("Share as text", symbol: "text.alignleft") }
                        } else {
                            Button { legacyItem = LegacyShareItem(value: report.summary) } label: {
                                InsightActionLabel("Share as text", symbol: "text.alignleft")
                            }
                        }
                    }
                    .accessibilityIdentifier("insights.text.share")
                } footer: {
                    Text("Shares dates and focus totals. Your tasks, subjects, notes and mood stay private.")
                        .foregroundStyle(FocusStyle.supportingText)
                }
            }
            .navigationTitle("Share focus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(FocusStyle.slate)
        .sheet(item: $legacyItem, onDismiss: discardExport) { item in
            LegacyShareSheet(item: item) { legacyItem = nil }
        }
        .alert("Couldn’t share the focus card", isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
            Button("OK") { shareError = nil }
        } message: { Text(shareError ?? "") }
        .task(id: scheme) {
            let renderer = ImageRenderer(content: FocusCardArtwork(report: report)
                .environment(\.colorScheme, scheme).environment(\.locale, locale)
                .environment(\.layoutDirection, direction).environment(\.dynamicTypeSize, .medium))
            renderer.scale = 3
            renderer.isOpaque = true
            guard let image = renderer.uiImage, let data = image.pngData() else {
                artwork = nil
                file = nil
                renderFailed = true
                return
            }
            renderFailed = false
            artwork = image
            file = ShareablePNG(data: data, name: report.fileName)
        }
    }
    // iOS 17 shares from this nested preview through the native activity controller.
    private func shareFile(_ file: ShareablePNG) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            exportDirectory = directory
            let url = directory.appendingPathComponent(file.name)
            try file.data.write(to: url, options: .atomic)
            legacyItem = LegacyShareItem(value: url)
        } catch {
            discardExport()
            shareError = error.localizedDescription
        }
    }

    private func discardExport() {
        if let directory = exportDirectory { try? FileManager.default.removeItem(at: directory) }
        exportDirectory = nil
    }

}

private struct FocusCardArtwork: View {
    let report: FocusShareReport
    @Environment(\.colorScheme) private var scheme

    private var ink: Color { scheme == .dark ? Color(white: 0.95) : Color(white: 0.11) }
    private var paper: Color { scheme == .dark ? Color(red: 0.055, green: 0.065, blue: 0.073) : Color(red: 0.972, green: 0.968, blue: 0.95) }
    private var accent: Color { scheme == .dark ? Color(red: 0.59, green: 0.74, blue: 0.78) : Color(red: 0.25, green: 0.4, blue: 0.45) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(report.dateRange).font(.system(size: 14, weight: .medium, design: .monospaced))
            Text(durationLabel(report.seconds))
                .font(.system(size: 64, weight: .regular, design: .serif))
                .lineLimit(1).minimumScaleFactor(0.5).padding(.top, 18)
            Text("Focused time").font(.system(size: 16)).foregroundStyle(ink.opacity(0.76))

            VStack(alignment: .leading, spacing: 9) {
                if let year = report.yearCalendar {
                    Text("Focus by day").font(.system(size: 15, weight: .medium))
                    yearCalendar(year)
                    HStack(spacing: 4) {
                        Text("Most in a day · \(durationLabel(year.secondsByDay.max() ?? 0))")
                        Spacer()
                        Text("0")
                        ForEach([0, 1, 1800, 3600, 7200], id: \.self) { seconds in
                            RoundedRectangle(cornerRadius: 1).fill(dayInk(seconds)).frame(width: 7, height: 7)
                        }
                        Text("\(durationLabel(7200))+")
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(ink.opacity(0.76))
                } else {
                    Text(report.chartTitle).font(.system(size: 15, weight: .medium))
                    chart
                    HStack {
                        Text(report.firstLabel)
                        Spacer()
                        if report.firstLabel != report.lastLabel { Text(report.lastLabel) }
                    }
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(ink.opacity(0.72))
                }
            }
            .padding(.vertical, 28)

            Rectangle().fill(ink.opacity(0.20)).frame(height: 1)
            HStack(alignment: .top, spacing: 12) {
                fact("Sessions", value: report.sessions.formatted())
                fact("Active days", value: "\(report.activeDays.formatted()) of \(report.dayCount.formatted())")
                fact("Longest session", value: durationLabel(report.longest))
            }
            .padding(.top, 16)

            Text("Made with Deep").font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(ink.opacity(0.72)).padding(.top, 27)
        }
        .padding(26)
        .frame(width: 400, alignment: .leading)
        .foregroundStyle(ink)
        .background(paper)
    }

    private func yearCalendar(_ year: FocusInsights.YearCalendar) -> some View {
        Canvas { context, size in
            let pitch = size.width / CGFloat(year.columns)
            let side = pitch - 1
            for monthIndex in stride(from: 0, to: year.months.count, by: 3) {
                let month = year.months[monthIndex]
                let caption = Text(report.monthLabels[monthIndex]).font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(ink.opacity(0.8))
                context.draw(caption, at: CGPoint(x: CGFloat(month.column) * pitch, y: 0), anchor: .topLeading)
            }
            for (day, seconds) in year.secondsByDay.enumerated() {
                let slot = year.firstRow + day
                let rect = CGRect(x: CGFloat(slot / 7) * pitch, y: 19 + CGFloat(slot % 7) * pitch,
                                  width: side, height: side)
                context.fill(Path(roundedRect: rect, cornerRadius: 0.8), with: .color(dayInk(seconds)))
            }
        }
        .frame(height: 66)
    }

    private func dayInk(_ seconds: Int) -> Color {
        let sage = scheme == .dark ? Color(red: 0.62, green: 0.74, blue: 0.56) : Color(red: 0.26, green: 0.40, blue: 0.28)
        switch seconds {
        case 0: return ink.opacity(0.13)
        case ..<1800: return sage.opacity(0.43)
        case ..<3600: return sage.opacity(0.62)
        case ..<7200: return sage.opacity(0.82)
        default: return sage
        }
    }

    private var chart: some View {
        let maximum = max(1, report.totals.max() ?? 0)
        return ZStack(alignment: .bottom) {
            Rectangle().fill(ink.opacity(0.20)).frame(height: 1)
            HStack(alignment: .bottom, spacing: report.totals.count > 15 ? 2 : 5) {
                ForEach(Array(report.totals.enumerated()), id: \.offset) { _, value in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(value > 0 ? accent : .clear)
                        .frame(height: value > 0 ? max(1, CGFloat(value) / CGFloat(maximum) * 65) : 1)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(height: 68, alignment: .bottom)
    }

    private func fact(_ name: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 13)).foregroundStyle(ink.opacity(0.76))
            Text(value).font(.system(size: 24, design: .serif)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
