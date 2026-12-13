import SwiftUI
import PhotosUI
import ImageIO

struct FocusScene: Hashable, Decodable {
    let rawValue: String
    let title: String
    let aspect: CGFloat
    let crop: CGFloat
    var artist: String? = nil
    var category: String? = nil
    var work: String? = nil
    var stereograph: Bool? = nil

    private var original: URL? {
        guard work != nil else { return nil }
        return Bundle.main.url(forResource: rawValue, withExtension: "jpg", subdirectory: "Landscapes")
    }

    private static let images: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    // The grid decodes only visible thumbnails, never the full catalogue.
    func image(thumbnail: Bool = false) -> UIImage? {
        guard let url = original else { return UIImage(named: rawValue) }
        let key = (rawValue + (thumbnail ? ".small" : "")) as NSString
        if let cached = Self.images.object(forKey: key) { return cached }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnail && stereograph != true ? 480 : 1600
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // Historical survey plates contain two adjacent camera views.
        // Frame the left view, excluding the rounded edges of the mount.
        let frame: CGImage
        if stereograph == true {
            let w = CGFloat(cg.width), h = CGFloat(cg.height)
            let rect = CGRect(x: 0.035 * w, y: 0.13 * h, width: 0.425 * w, height: 0.8 * h)
            guard let left = cg.cropping(to: rect) else { return nil }
            frame = left
        } else {
            frame = cg
        }
        let result = UIImage(cgImage: frame)
        Self.images.setObject(result, forKey: key, cost: cg.bytesPerRow * cg.height)
        return result
    }

    static let ridge = FocusScene(rawValue: "BlueHour", title: "Lake Fucino", aspect: 1200.0 / 630, crop: 0.30, artist: "Joseph Bidauld", category: "Mountains")
    static let photo = FocusScene(rawValue: "Photo", title: "My photo", aspect: 1, crop: 0.5)

    // Keep stable asset keys for previously saved choices. Crop is the fraction
    // of excess height to remove above the subject in a shallow landscape.
    static let gallery: [FocusScene] = [
        .ridge,
        FocusScene(rawValue: "Corcoran", title: "Mount Corcoran", aspect: 1280.0 / 804, crop: 0.06, artist: "Albert Bierstadt", category: "Mountains"),
        FocusScene(rawValue: "Yosemite", title: "Yosemite", aspect: 1280.0 / 851, crop: 0.06, artist: "Albert Bierstadt", category: "Countryside"),
        FocusScene(rawValue: "Matterhorn", title: "Matterhorn", aspect: 1280.0 / 1751, crop: 0.18, artist: "Albert Bierstadt", category: "Mountains"),
    ] + museum

    private static let museum: [FocusScene] = {
        guard let url = Bundle.main.url(forResource: "Catalog", withExtension: "json", subdirectory: "Landscapes"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([FocusScene].self, from: data) else { return [] }
        return entries
    }()

    static func restored(_ key: String?) -> FocusScene {
        if key == photo.rawValue { return photo }
        return gallery.first { $0.rawValue == key } ?? ridge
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
        if let artwork = scene.image() { return Image(uiImage: artwork) }
        return Image(decorative: FocusScene.ridge.rawValue)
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
        var scene = FocusScene.restored(prefs.string(forKey: key))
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
    @State private var browsing = false
    @State private var search = ""
    @State private var collection = "All"

    private var filtered: [FocusScene] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let ordered = Array(FocusScene.gallery.dropFirst(4)) + Array(FocusScene.gallery.prefix(4))
        return ordered.filter { scene in
            (collection == "All" || scene.category == collection) &&
                (query.isEmpty || [scene.title, scene.artist ?? "", scene.work ?? ""]
                    .contains { $0.localizedStandardContains(query) })
        }
    }

    private var galleryView: some View {
        let results = filtered
        let groups = Set(FocusScene.gallery.compactMap(\.category))
        let featured = ["Historic Montana", "Montana"].filter { groups.contains($0) }
        let categories = ["All"] + featured + groups.subtracting(featured).sorted()
        return ScrollView {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(categories, id: \.self) { name in
                        Button(name) { collection = name }
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .foregroundStyle(collection == name ? FocusStyle.night : Color.primary)
                            .background(collection == name ? draft.highlight : Color.secondary.opacity(0.12), in: Capsule())
                            .frame(minHeight: 44)
                            .accessibilityAddTraits(collection == name ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            if results.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                landscapeGrid(results, expanded: true).padding(.horizontal, 20).padding(.vertical, 10)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Landscapes")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title or artist")
    }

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
                    VStack(spacing: 8) {
                        HStack {
                            Text("Landscape").font(.headline)
                            Spacer()
                            Button {
                                search = ""
                                collection = "All"
                                browsing = true
                            } label: {
                                HStack(spacing: 4) {
                                    Text("See all \(FocusScene.gallery.count)")
                                    Image(systemName: "chevron.right").font(.caption.bold())
                                }.font(.subheadline).frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("appearance.gallery")
                        }
                        landscapeGrid(quickChoices, expanded: false)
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
            .navigationDestination(isPresented: $browsing) { galleryView }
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

    private var quickChoices: [FocusScene] {
        let original = FocusScene.gallery.prefix(4)
        if draft.scene == .photo || original.contains(draft.scene) { return Array(original) }
        return [draft.scene] + Array(original.prefix(3))
    }

    private func landscapeGrid(_ scenes: [FocusScene], expanded: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
                                 count: typeSize.isAccessibilitySize ? 1 : 2), spacing: expanded ? 18 : 12) {
            ForEach(scenes, id: \.self) { scene in
                VStack(alignment: .leading, spacing: 5) {
                    landscape(scene, expanded: expanded)
                    if expanded {
                        Text(scene.artist ?? "Deep").font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func landscape(_ scene: FocusScene, expanded: Bool) -> some View {
        let selected = draft.scene == scene
        return Button {
            picker = nil
            draft.scene = scene
            if expanded { browsing = false }
        } label: {
            Color.clear.frame(height: typeSize.isAccessibilitySize ? 175 : (expanded ? 112 : 82))
                .overlay {
                    SceneThumbnail(scene: scene).scaleEffect(scene.work != nil ? 1.05 : 1).allowsHitTesting(false)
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
                // A tall painting scaled to fill must not steal a tap from another row.
                .contentShape(Rectangle())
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

private struct SceneThumbnail: View {
    let scene: FocusScene
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            FocusStyle.night
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .task(id: scene.rawValue) {
            let selected = scene
            let next = await Task.detached(priority: .userInitiated) { selected.image(thumbnail: true) }.value
            if !Task.isCancelled { image = next }
        }
    }
}
