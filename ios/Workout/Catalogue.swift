import ImageIO
import SwiftUI
import WorkoutCore

/// A ready-made exercise: how to do it, and adding it to yours.
struct CatalogueEntryView: View {
    @Environment(AppModel.self) private var model
    let v: DataView
    let entry: CatalogueEntry
    @State private var creating: Exercise?

    var body: some View {
        let versions = v.versions(of: entry)
        CardList {
            Section {
                ExerciseDemo(entry: entry).frame(maxWidth: .infinity)
            } footer: {
                Link("© Gym visual — https://gymvisual.com/", destination: URL(string: "https://gymvisual.com/")!)
                    .font(.caption).frame(maxWidth: .infinity)
            }
            if versions.isEmpty {
                Section {
                    Button("Add to My Exercises", systemImage: "plus") { model.perform { try $0.addFromCatalogue(entry) } }
                }
            } else {
                Section {
                    CardTitle("In your exercises")
                    ForEach(versions) { exercise in
                        NavigationLink(value: Route.exercise(id: exercise.id, range: .recent)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(exercise.label).fontWeight(.medium).foregroundStyle(.textPrimary)
                                if let gym = v.homeGym(of: exercise) { Text(gym.name).font(.footnote).foregroundStyle(.textSecondary) }
                            }
                        }
                    }
                    Button("Add Another Machine or Gym", systemImage: "plus") { creating = Exercise(entry) }
                }
            }
            Section {
                CardTitle("Muscles and equipment")
                LabeledValue("Trains", entry.primary)
                if !entry.also.isEmpty { LabeledValue("Also", entry.also.formatted(.list(type: .and, width: .narrow))) }
                LabeledValue("Equipment", entry.equipment)
            }
            Section {
                CardTitle("How to")
                ForEach(Array(Catalogue.shared.steps(of: entry).enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(i + 1)").monospacedDigit().foregroundStyle(.textSecondary)
                        Text(step).foregroundStyle(.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .navigationTitle(entry.name)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: versions.count) { $1 > $0 }
        .sheet(item: $creating) { exercise in
            NavigationStack { ExerciseForm(exercise: exercise, showsCancel: true) }
        }
    }
}

/// Picture, name, one line of detail and optionally a value on the right: an exercise in any list.
struct ExerciseRow: View {
    let name: String
    let detail: String
    let catalogueId: String?
    let value: String?
    /// A line below the value.
    let valueDetail: String?
    /// Your own stand out from the catalogue where both are listed.
    let weight: Font.Weight

    init(name: String, detail: String, catalogueId: String?, value: String? = nil, valueDetail: String? = nil, weight: Font.Weight = .medium) {
        self.name = name
        self.detail = detail
        self.catalogueId = catalogueId
        self.value = value
        self.valueDetail = valueDetail
        self.weight = weight
    }

    init(_ entry: CatalogueEntry) {
        self.init(name: entry.name, detail: "\(entry.primary) · \(entry.equipment)", catalogueId: entry.id, weight: .regular)
    }

    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(catalogueId: catalogueId)
            ValueRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).fontWeight(weight).foregroundStyle(.textPrimary)
                    if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(.textSecondary) }
                }
                .multilineTextAlignment(.leading)
            } value: {
                if let value { ValueStack(value: value, detail: valueDetail) }
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Small square picture; a dumbbell when there is none.
struct Thumbnail: View {
    @Environment(AppModel.self) private var model
    let catalogueId: String?
    @State private var loaded: UIImage?

    /// Decoded pictures, so scrolling back doesn't flash the dumbbell.
    private static let memory = NSCache<NSString, UIImage>()

    var body: some View {
        ZStack {
            if let catalogueId, let image = loaded ?? Self.memory.object(forKey: catalogueId as NSString) {
                Color.white
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.accentSoft
                Image(systemName: "dumbbell").font(.system(size: 17)).foregroundStyle(.onAccentSoft) // the square doesn't grow
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(.rect(cornerRadius: 12))
        .accessibilityHidden(true)
        .task(id: catalogueId) {
            loaded = nil
            guard let catalogueId, Self.memory.object(forKey: catalogueId as NSString) == nil,
                  let image = await model.media.data(.still, of: catalogueId).flatMap(UIImage.init) else { return }
            Self.memory.setObject(image, forKey: catalogueId as NSString)
            if !Task.isCancelled { loaded = image }
        }
    }
}

/// The animation, or the still until it has loaded and when Reduce Motion is on.
private struct ExerciseDemo: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: CatalogueEntry
    @State private var still: UIImage?
    @State private var clip: UIImage?
    @State private var missing = false

    var body: some View {
        Group {
            if let image = reduceMotion ? still : clip ?? still {
                AnimatedImage(image: image)
                    .accessibilityElement()
                    .accessibilityLabel("\(entry.name), demonstrated")
                    .accessibilityAddTraits(.isImage)
            } else if missing {
                ContentUnavailableView("No Picture", systemImage: "photo", description: Text("Connect to the internet to download it.")).emptyState()
            } else {
                ProgressView()
            }
        }
        .frame(width: 180, height: 180) // the size the pictures are licensed at
        .padding(8)
        .background(still == nil && clip == nil ? Color.clear : .white, in: .rect(cornerRadius: 16))
        .task(id: reduceMotion) {
            missing = false
            still = await model.media.data(.still, of: entry.id).flatMap(UIImage.init)
            if !reduceMotion, let data = await model.media.data(.clip, of: entry.id) { clip = await decodeGIF(data) }
            missing = still == nil && clip == nil
        }
    }
}

/// SwiftUI's Image shows only the first frame of an animation.
private struct AnimatedImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        if view.image !== image { view.image = image } // setting it again would restart the animation
    }
}

/// Off the main thread: decoding every frame takes a moment.
@concurrent private nonisolated func decodeGIF(_ data: Data) async -> UIImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    var frames: [UIImage] = []
    var duration = 0.0
    for i in 0..<CGImageSourceGetCount(source) {
        guard let frame = CGImageSourceCreateImageAtIndex(source, i, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { continue }
        let gif = (CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        frames.append(UIImage(cgImage: frame))
        duration += gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
    }
    return UIImage.animatedImage(with: frames, duration: duration)
}

/// Choose which entry an exercise is a version of. Its own name and muscles stay as they are.
struct CatalogueLinkPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var catalogueId: String?
    @State private var query = ""

    var body: some View {
        let hits = Catalogue.shared.search(query)
        CardList {
            if query.isEmpty { choice(nil) { Text("Not Linked").fontWeight(.medium).foregroundStyle(.textPrimary) } }
            ForEach(hits) { entry in choice(entry.id) { ExerciseRow(entry) } }
        }
        .overlay { if hits.isEmpty { ContentUnavailableView.search(text: query).emptyState() } }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, muscle or equipment")
        .navigationTitle("Catalogue Entry")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choice(_ id: String?, @ViewBuilder label: () -> some View) -> some View {
        Button {
            catalogueId = id
            dismiss()
        } label: {
            HStack {
                label()
                Spacer()
                if id == catalogueId { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
        .accessibilityAddTraits(id == catalogueId ? .isSelected : [])
    }
}
