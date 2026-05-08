import SwiftUI
import AVKit

/// Full-screen viewer for a single captured photo or video.
struct MediaDetailView: View {

    let item: MediaItem
    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch item.kind {
            case .photo:
                if let image = loadFullImage() {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    Text("Image unavailable")
                        .foregroundColor(.secondary)
                }
            case .video:
                let url = environment.media.fileURL(for: item)
                if url.fileExists {
                    VideoPlayer(player: AVPlayer(url: url))
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    Text("Video unavailable")
                        .foregroundColor(.secondary)
                }
            }

            VStack {
                topBar
                Spacer()
                statusFooter
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.title3.bold())
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
                    .foregroundColor(.white)
            }
            Spacer()
            Text(item.capturedAt.formatted(date: .omitted, time: .shortened))
                .font(.callout)
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(.ultraThinMaterial))
            Spacer()
            Button {
                environment.uploads.kick()
            } label: {
                Image(systemName: "arrow.clockwise.icloud")
                    .font(.title3)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
                    .foregroundColor(.white)
            }
            .disabled(item.status.isUploaded)
        }
    }

    @ViewBuilder
    private var statusFooter: some View {
        HStack(spacing: 8) {
            statusGlyph
            Text(statusText)
                .font(.footnote)
                .foregroundColor(.white.opacity(0.85))
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(.ultraThinMaterial))
    }

    @ViewBuilder
    private var statusGlyph: some View {
        switch item.status {
        case .uploaded:  Image(systemName: "checkmark.icloud.fill").foregroundColor(.green)
        case .uploading: ProgressView().scaleEffect(0.7)
        case .failed:    Image(systemName: "exclamationmark.icloud.fill").foregroundColor(.red)
        case .pending:   Image(systemName: "clock.fill").foregroundColor(.yellow)
        }
    }

    private var statusText: String {
        switch item.status {
        case .uploaded(let id):    return "On Google Photos · id \(id.suffix(8))"
        case .uploading:           return "Uploading to Google Photos…"
        case .failed(let message): return "Upload failed — \(message)"
        case .pending:             return "Queued for Google Photos"
        }
    }

    private func loadFullImage() -> UIImage? {
        let url = environment.media.fileURL(for: item)
        guard url.fileExists, let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
}
