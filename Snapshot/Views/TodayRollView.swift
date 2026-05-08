import SwiftUI

/// Grid of today's captures. Anything older than today is invisible — the
/// rollover engine purges uploaded items, and the upload coordinator keeps
/// retrying anything that hasn't shipped to Google Photos yet.
struct TodayRollView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var media: MediaStore
    @State private var selected: MediaItem?
    @Binding var showSettings: Bool

    init(showSettings: Binding<Bool>) {
        self._showSettings = showSettings
    }

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
    ]

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(Date().formatted(.dateTime.month(.wide).day().year()))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if !environment.auth.isSignedIn {
                            Image(systemName: "person.crop.circle.badge.exclamationmark")
                                .foregroundColor(.orange)
                        } else if environment.uploads.pendingCount > 0 {
                            HStack(spacing: 4) {
                                ProgressView().scaleEffect(0.7)
                                Text("\(environment.uploads.pendingCount)")
                                    .font(.caption)
                            }
                        } else {
                            Image(systemName: "checkmark.icloud.fill")
                                .foregroundColor(.green)
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        let items = media.items(forDayKey: Date().dayKey())
        if items.isEmpty {
            empty
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(items) { item in
                        Button { selected = item } label: {
                            ThumbnailCell(item: item)
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
            .sheet(item: $selected) { item in
                MediaDetailView(item: item)
                    .environmentObject(environment)
            }
        }
    }

    @ViewBuilder
    private var empty: some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            Text("Nothing today")
                .font(.title3.bold())
            Text("Your captures from today appear here. Tomorrow they'll be in Google Photos only.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }
}

private struct ThumbnailCell: View {
    let item: MediaItem
    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let image = MediaThumbnailLoader.thumbnail(for: item, store: environment.media) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fill)
                    .clipped()
            } else {
                Rectangle()
                    .fill(Color.gray.opacity(0.2))
                    .aspectRatio(1, contentMode: .fill)
                    .overlay(
                        Image(systemName: item.kind == .video ? "video" : "photo")
                            .foregroundColor(.secondary)
                    )
            }
            badges
                .padding(6)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var badges: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if item.kind == .video, let seconds = item.durationSeconds {
                Label(formatDuration(seconds), systemImage: "video.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.caption2.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.black.opacity(0.5)))
                    .foregroundColor(.white)
            }
            uploadBadge
        }
    }

    @ViewBuilder
    private var uploadBadge: some View {
        switch item.status {
        case .uploaded:
            Image(systemName: "checkmark.icloud.fill")
                .font(.caption2)
                .foregroundColor(.green)
                .padding(4)
                .background(Circle().fill(.black.opacity(0.5)))
        case .uploading:
            ProgressView()
                .scaleEffect(0.6)
                .padding(4)
                .background(Circle().fill(.black.opacity(0.5)))
        case .failed:
            Image(systemName: "exclamationmark.icloud.fill")
                .font(.caption2)
                .foregroundColor(.red)
                .padding(4)
                .background(Circle().fill(.black.opacity(0.5)))
        case .pending:
            Image(systemName: "clock.fill")
                .font(.caption2)
                .foregroundColor(.white.opacity(0.85))
                .padding(4)
                .background(Circle().fill(.black.opacity(0.5)))
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
