import AVFoundation
import Photos
import SwiftUI

/// The thumbnail of one library item, loaded on demand and released when it
/// scrolls out of view so very large libraries stay light on memory.
struct AssetThumbnail: View {
    let asset: PHAsset
    @State private var image: UIImage?

    var body: some View {
        Color(uiColor: .secondarySystemBackground)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            .task(id: asset.localIdentifier) {
                image = nil
                for await next in ImageLoader.thumbnails(for: asset) {
                    image = next
                }
            }
            .onDisappear {
                image = nil
            }
    }
}

/// A square grid cell: thumbnail, video length, and a tick when selected.
struct AssetCell: View {
    let asset: PHAsset
    var isSelected = false
    /// Whether to draw the tick circle. Off for grids that only show items.
    var showsTick = true

    var body: some View {
        AssetThumbnail(asset: asset)
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .bottomLeading) {
                if asset.mediaType == .video {
                    Label(Format.duration(asset.duration), systemImage: "video.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(4)
                }
            }
            .overlay {
                if isSelected {
                    Color.accentColor.opacity(0.28)
                }
            }
            .overlay(alignment: .topTrailing) {
                if showsTick {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, isSelected ? Color.accentColor : Color.black.opacity(0.25))
                        .shadow(radius: 1)
                        .padding(4)
                }
            }
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel(accessibilityText)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilityText: String {
        var parts = [asset.mediaType == .video ? "Video, \(Format.duration(asset.duration))" : "Photo"]
        if let date = asset.creationDate {
            parts.append(date.formatted(date: .abbreviated, time: .omitted))
        }
        return parts.joined(separator: ", ")
    }
}

/// A larger look at one item, shown when a cell is pressed and held.
struct AssetPreview: View {
    let asset: PHAsset
    var note: String?
    @State private var image: UIImage?

    private var height: CGFloat {
        let ratio = CGFloat(max(asset.pixelHeight, 1)) / CGFloat(max(asset.pixelWidth, 1))
        return min(520, max(200, 340 * ratio))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color(uiColor: .secondarySystemBackground)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    ProgressView()
                }
                if asset.mediaType == .video {
                    // Plays over the still, which stays visible until the
                    // first frame is ready.
                    LoopingVideoView(asset: asset)
                }
            }
            .frame(width: 340, height: height)
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(width: 316, alignment: .leading)
                    .padding(12)
            }
        }
        .task {
            image = await ImageLoader.preview(for: asset, pixelSize: CGSize(width: 1024, height: 1024))
        }
    }
}

/// Plays a library video in a loop, the way the Photos app does when a video
/// is pressed and held. Sound follows the ring/silent switch and does not
/// stop music that is already playing.
struct LoopingVideoView: View {
    let asset: PHAsset
    @StateObject private var playback = LoopingPlayback()

    var body: some View {
        PlayerLayerView(player: playback.player)
            .task(id: asset.localIdentifier) {
                await playback.start(asset)
            }
            .onDisappear {
                playback.stop()
            }
            .accessibilityLabel("Video playing")
    }
}

@MainActor
final class LoopingPlayback: ObservableObject {
    let player = AVPlayer()
    /// How many times the video has started over.
    private(set) var loops = 0
    private var loopObserver: NSObjectProtocol?

    func start(_ asset: PHAsset) async {
        guard let item = await ImageLoader.playerItem(for: asset), !Task.isCancelled else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        player.replaceCurrentItem(with: item)
        player.actionAtItemEnd = .none
        loopObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.loops += 1
                self.player.seek(to: .zero)
                self.player.play()
            }
        }
        player.play()
    }

    func stop() {
        player.pause()
        if let loopObserver {
            NotificationCenter.default.removeObserver(loopObserver)
        }
        loopObserver = nil
        player.replaceCurrentItem(with: nil)
    }
}

/// Shows an `AVPlayer`'s picture with no controls. Stays transparent until
/// the first frame can be shown, so nothing flashes black.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        view.playerLayer.player = player
    }

    final class PlayerUIView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        private var readyObservation: NSKeyValueObservation?

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            playerLayer.videoGravity = .resizeAspect
            alpha = 0
            readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                let ready = layer.isReadyForDisplay
                DispatchQueue.main.async { self?.alpha = ready ? 1 : 0 }
            }
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }
    }
}

/// A grid of items given by identifier, where tapping an item ticks or
/// unticks it.
struct SelectableAssetGrid: View {
    let ids: [String]
    @Binding var selection: Set<String>
    /// An optional line of explanation for an item, shown in its preview.
    var note: ((String) -> String?)?
    /// When false the grid only shows the items; nothing can be ticked.
    var isSelectable = true
    var emptyTitle = "Nothing Here"
    var emptyDetail = ""

    @State private var assets: [PHAsset] = []
    @State private var hasLoaded = false

    static let columns = [GridItem(.adaptive(minimum: 84, maximum: 130), spacing: 2)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: 2) {
                ForEach(assets, id: \.localIdentifier) { asset in
                    let id = asset.localIdentifier
                    let isSelected = selection.contains(id)
                    if isSelectable {
                        Button {
                            toggle(id)
                        } label: {
                            AssetCell(asset: asset, isSelected: isSelected)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(isSelected ? "Untick" : "Tick", systemImage: isSelected ? "circle" : "checkmark.circle") {
                                toggle(id)
                            }
                        } preview: {
                            AssetPreview(asset: asset, note: note?(id))
                        }
                    } else {
                        AssetCell(asset: asset, showsTick: false)
                    }
                }
            }
        }
        .overlay {
            if !hasLoaded {
                ProgressView()
            } else if assets.isEmpty {
                ContentUnavailableView(emptyTitle, systemImage: "checkmark.circle", description: Text(emptyDetail))
            }
        }
        .task(id: ids) {
            let wanted = ids
            let found = await Task.detached(priority: .userInitiated) { () -> [PHAsset] in
                PhotoLibrary.assets(withIdentifiers: wanted)
            }.value
            if !Task.isCancelled {
                assets = found
                hasLoaded = true
            }
        }
    }
}

extension SelectableAssetGrid {
    private func toggle(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }
}

/// Shows how an analysis is getting on.
struct AnalysisProgressView: View {
    let progress: AnalysisEngine.Progress
    var onSkipIntelligence: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            if progress.total > 0 {
                ProgressView(value: progress.fraction)
            } else {
                ProgressView()
            }
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if progress.phase == .askingIntelligence, let onSkipIntelligence {
                Button("Skip This Step", action: onSkipIntelligence)
                    .font(.subheadline)
            }
        }
    }

    private var title: String {
        switch progress.phase {
        case .idle, .preparing: return "Getting ready…"
        case .analyzing: return "Looking at your photos and videos"
        case .askingIntelligence: return "Asking Apple Intelligence about unclear items"
        case .suggestingAlbums: return "Thinking of new albums with Apple Intelligence"
        case .finishing: return "Finishing up…"
        }
    }

    private var detail: String? {
        guard progress.total > 0 else { return nil }
        var text = "\(progress.done.formatted()) of \(progress.total.formatted())"
        if let remaining = progress.secondsRemaining, progress.done >= 5 {
            text += " · " + Format.remaining(remaining)
        }
        if progress.phase == .askingIntelligence {
            text += "\nThis step is slow. If you skip it, the remaining items are sorted without it."
        }
        return text
    }
}

enum Format {
    /// "0:07", "3:25", "1:02:09".
    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// "less than a minute left", "about 4 min left", "about 2 h left".
    static func remaining(_ seconds: Double) -> String {
        if seconds < 50 { return "less than a minute left" }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 90 { return "about \(max(1, minutes)) min left" }
        return "about \(Int((seconds / 3600).rounded())) h left"
    }

    /// "1 item", "2,340 items".
    static func count(_ number: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(number.formatted()) \(number == 1 ? singular : (plural ?? singular + "s"))"
    }
}
