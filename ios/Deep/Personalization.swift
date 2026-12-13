import SwiftUI
import PhotosUI
import ImageIO

enum FocusScene: String, CaseIterable, Codable {
    case ridge = "BlueHour"
    case corcoran = "Corcoran"
    case yosemite = "Yosemite"
    case matterhorn = "Matterhorn"
    case photo = "Photo"

    var title: String {
        switch self {
        case .ridge: return "Blue Hour"
        case .corcoran: return "Mount Corcoran"
        case .yosemite: return "Yosemite"
        case .matterhorn: return "Matterhorn"
        case .photo: return "My photo"
        }
    }

    var crop: CGFloat {
        switch self {
        case .ridge: return 0.36
        case .corcoran, .yosemite: return 0.06
        case .matterhorn: return 0.18
        case .photo: return 0.5
        }
    }

    var aspect: CGFloat {
        switch self {
        case .ridge: return 1.50
        case .corcoran: return 1280.0 / 804
        case .yosemite: return 1280.0 / 851
        case .matterhorn: return 1280.0 / 1751
        case .photo: return 1
        }
    }
}

struct DeepTheme {
    var scene: FocusScene = .ridge
    var color: Int?
    var photo: UIImage?

    var ink: Color {
        guard let color else { return FocusStyle.sage }
        let rgb = FocusPigment(color)
        return FocusStyle.adaptive(light: rgb.tone(light: false).rgb, dark: rgb.tone(light: true).rgb,
                                   highLight: rgb.tone(light: false, increased: true).rgb,
                                   highDark: rgb.tone(light: true, increased: true).rgb)
    }

    var detail: Color { color == nil ? FocusStyle.metal : ink }
    var tint: Color { color == nil ? FocusStyle.slate : ink }
    var highlight: Color {
        guard let color else { return FocusStyle.sunlight }
        let rgb = FocusPigment(color)
        let normal = rgb.tone(light: true).rgb
        let extra = rgb.tone(light: true, increased: true).rgb
        return FocusStyle.adaptive(light: normal, dark: normal, highLight: extra, highDark: extra)
    }

    var backdrop: Image {
        if scene == .photo, let photo { return Image(uiImage: photo) }
        return Image(decorative: scene == .photo ? FocusScene.ridge.rawValue : scene.rawValue)
    }

    var aspect: CGFloat {
        if scene == .photo, let photo { return photo.size.width / max(1, photo.size.height) }
        return scene.aspect
    }
}

private struct DeepThemeKey: EnvironmentKey {
    static let defaultValue = DeepTheme()
}

extension EnvironmentValues {
    var deepTheme: DeepTheme {
        get { self[DeepThemeKey.self] }
        set { self[DeepThemeKey.self] = newValue }
    }
}

@MainActor
final class AppearanceStore: ObservableObject {
    @Published private(set) var current: DeepTheme
    private let key: String
    private let url: URL

    init() {
        var identifier = "deep.appearance"
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["DEEP_UI_TEST_JOURNAL"].flatMap(UUID.init(uuidString:)) {
            identifier += "." + id.uuidString
        }
        #endif
        key = identifier
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = directory.appendingPathComponent(identifier + ".jpg")
        let prefs = UserDefaults.standard
        var scene = FocusScene(rawValue: prefs.string(forKey: key) ?? "") ?? .ridge
        let photo = scene == .photo ? UIImage(contentsOfFile: url.path) : nil
        if scene == .photo && photo == nil { scene = .ridge }
        current = DeepTheme(scene: scene, color: prefs.object(forKey: key + ".accent") as? Int, photo: photo)
    }

    func save(_ value: DeepTheme, imported: Data?) throws {
        var theme = value
        if theme.scene == .photo {
            if let imported {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try imported.write(to: url, options: [.atomic, .completeFileProtection])
            }
        } else {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            theme.photo = nil
        }
        let prefs = UserDefaults.standard
        prefs.set(theme.scene.rawValue, forKey: key)
        prefs.set(theme.color, forKey: key + ".accent")
        current = theme
    }

    nonisolated static func artwork(_ data: Data) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: 0.87)
    }
}

private extension FocusPigment {
    var swatch: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }

    init(color: Color, in environment: EnvironmentValues) {
        let value = color.resolve(in: environment)
        func channel(_ value: Float) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        self.init((channel(value.red) << 16) | (channel(value.green) << 8) | channel(value.blue))
    }
}

struct AppearanceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.self) private var environment
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject var store: AppearanceStore
    @State private var draft: DeepTheme
    @State private var picker: PhotosPickerItem?
    @State private var imported: Data?
    @State private var loading = false
    @State private var message: String?

    private let accents: [(name: String, value: Int?)] = [
        ("Sunlight", nil), ("Moss", 0x77A689), ("Lake", 0x6994B5),
        ("Heather", 0xAB90B6), ("Rose", 0xD08377)
    ]

    init(store: AppearanceStore) {
        self.store = store
        _draft = State(initialValue: store.current)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    preview
                    Text("Landscape").font(.headline)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                             count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                        ForEach(FocusScene.allCases.filter { $0 != .photo }, id: \.self) { scene in
                            landscape(scene)
                        }
                    }
                    photoChoice
                    Divider()
                    Text("Accent color").font(.headline)
                    swatches
                    Button("Restore defaults") {
                        picker = nil
                        imported = nil
                        draft = DeepTheme()
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("appearance.reset")
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
            .navigationTitle("Appearance").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        do { try store.save(draft, imported: imported); dismiss() }
                        catch { message = "Deep couldn’t save this appearance. Try another photo or free up storage." }
                    }
                    .disabled(loading)
                    .accessibilityIdentifier("appearance.done")
                }
            }
        }
        .tint(draft.ink)
        .presentationDragIndicator(.visible)
        .task(id: picker) { await loadPhoto() }
        .alert("Appearance", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer().frame(height: 78)
            Text("Study").font(.subheadline.weight(.medium)).foregroundStyle(draft.highlight)
            Text("Read a chapter").font(.title3.weight(.semibold)).foregroundStyle(.white)
            HStack {
                Label("Begin focus", systemImage: "play.fill").font(.subheadline.weight(.semibold))
                    .foregroundStyle(FocusStyle.night).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(draft.highlight, in: Capsule())
                Spacer()
                Text("25 min").font(.subheadline).foregroundStyle(.white)
            }.padding(.top, 4)
        }
        .padding(16)
        .background { RidgeBackdrop(date: .now, sky: 100).environment(\.deepTheme, draft) }
        .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview, " + draft.scene.title)
        .accessibilityIdentifier("appearance.preview")
    }

    private func landscape(_ scene: FocusScene) -> some View {
        let selected = draft.scene == scene
        return Button {
            picker = nil
            draft.scene = scene
        } label: {
            Color.clear.frame(height: 82)
                .overlay {
                    Image(decorative: scene.rawValue).resizable().scaledToFill()
                }
                .clipped()
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.76)], startPoint: .center, endPoint: .bottom))
                .overlay(alignment: .bottomLeading) {
                    Text(scene.title).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                        .padding(9)
                }
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                            .foregroundStyle(FocusStyle.night, draft.highlight).padding(7)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(selected ? draft.ink : .clear, lineWidth: 2)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(scene.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("appearance.scene." + scene.rawValue)
    }

    private var photoChoice: some View {
        VStack(alignment: .leading, spacing: 5) {
            PhotosPicker(selection: $picker, matching: .images) {
                HStack {
                    Label(draft.scene == .photo ? "Change photo" : "Choose a photo", systemImage: "photo")
                    Spacer()
                    if loading { ProgressView() }
                    else if draft.scene == .photo { Image(systemName: "checkmark") }
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("appearance.photo")
            if draft.photo != nil && draft.scene != .photo {
                Button("Use my photo") { draft.scene = .photo }.frame(minHeight: 44)
            }
            Text(draft.photo != nil && draft.scene != .photo
                 ? "Saving a landscape removes your photo from Deep."
                 : "Deep keeps a copy on this iPhone. Choose a landscape to remove it.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var swatches: some View {
        HStack(spacing: 0) {
            ForEach(accents.indices, id: \.self) { index in
                let accent = accents[index]
                let selected = draft.color == accent.value
                Button {
                    draft.color = accent.value
                } label: {
                    Circle().fill(FocusPigment(accent.value ?? 0xfac57f).swatch)
                        .frame(width: 33, height: 33)
                        .overlay { Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1) }
                        .overlay {
                            if selected { Circle().strokeBorder(draft.ink, lineWidth: 2).padding(-4) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(accent.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("appearance.color." + accent.name)
            }
            ColorPicker("Custom accent", selection: Binding(
                get: { FocusPigment(draft.color ?? 0xfac57f).swatch },
                set: { draft.color = FocusPigment(color: $0, in: environment).rgb }
            ), supportsOpacity: false)
            .labelsHidden().frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityLabel("Custom accent")
        }
    }

    @MainActor
    private func loadPhoto() async {
        guard let picker else { loading = false; return }
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        do {
            guard let data = try await picker.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
            try Task.checkCancellation()
            let bytes = await Task.detached(priority: .userInitiated) { AppearanceStore.artwork(data) }.value
            try Task.checkCancellation()
            guard let bytes, let image = UIImage(data: bytes) else { throw CocoaError(.fileReadCorruptFile) }
            imported = bytes
            draft.photo = image
            draft.scene = .photo
        } catch {
            if !Task.isCancelled { message = "This photo couldn’t load. Try a different image." }
        }
    }
}
