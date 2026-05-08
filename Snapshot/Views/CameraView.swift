import SwiftUI
import AVFoundation

/// Full-bleed camera capture screen.
///
/// Mirrors the iOS Camera app's main affordances: live preview, capture button,
/// flip-camera, flash toggle, photo/video mode switch, tap-to-focus, pinch-zoom.
/// On capture, the resulting media is handed off to the upload coordinator and
/// also surfaced as the most-recent thumbnail in the bottom-left.
struct CameraView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var capture: CaptureService

    @State private var focusIndicator: FocusIndicator?
    @State private var pinchBaseZoom: CGFloat = 1.0
    @State private var recordingStart: Date?
    @State private var ticker = Date()

    /// Show the today-roll sheet from the bottom-left thumbnail tap.
    @Binding var showTodayRoll: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if capture.isAuthorized {
                preview
            } else {
                permissionPrompt
            }

            VStack {
                topBar
                Spacer()
                bottomControls
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .alert("Camera error",
               isPresented: Binding(
                get: { capture.lastError != nil },
                set: { if !$0 { capture.clearError() } }
               ),
               actions: { Button("OK") { capture.clearError() } },
               message: { Text(capture.lastError ?? "") })
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { ticker = $0 }
        .onChange(of: capture.capturedPhoto) { newValue in
            if let photo = newValue { handleCapturedPhoto(photo) }
        }
        .onChange(of: capture.capturedVideo) { newValue in
            if let video = newValue { handleCapturedVideo(video) }
        }
    }

    // MARK: - Preview & gestures

    @ViewBuilder
    private var preview: some View {
        GeometryReader { proxy in
            ZStack {
                CameraPreviewLayerHost(session: capture.session,
                                       onTap: { point in
                                           let normalized = CGPoint(x: point.x / proxy.size.width,
                                                                    y: point.y / proxy.size.height)
                                           capture.focus(at: normalized)
                                           let id = UUID()
                                           focusIndicator = FocusIndicator(id: id, location: point)
                                           DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                                               if focusIndicator?.id == id { focusIndicator = nil }
                                           }
                                       })
                    .ignoresSafeArea()

                if let indicator = focusIndicator {
                    FocusIndicatorView()
                        .position(indicator.location)
                        .id(indicator.id)
                }
            }
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        let proposed = pinchBaseZoom * value.magnitude
                        capture.setZoom(proposed)
                    }
                    .onEnded { _ in
                        pinchBaseZoom = capture.zoomFactor
                    }
            )
        }
    }

    @ViewBuilder
    private var permissionPrompt: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 60))
                .foregroundColor(.white.opacity(0.6))
            Text("Camera Access Needed")
                .font(.title3.bold())
                .foregroundColor(.white)
            Text("Open Settings → Snapshot to grant camera and microphone access.")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("Retry") { capture.bootstrap() }
                .buttonStyle(.borderedProminent)
                .tint(.accentColor)
        }
    }

    // MARK: - Top bar

    @ViewBuilder
    private var topBar: some View {
        HStack {
            Button {
                capture.cycleFlash()
            } label: {
                Image(systemName: capture.flash.symbolName)
                    .font(.title3)
                    .foregroundColor(capture.flash == .off ? .white.opacity(0.6) : .yellow)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }

            Spacer()

            if capture.isRecording {
                recordingPill
            } else {
                modePicker
            }

            Spacer()

            Button {
                capture.toggleCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                    .font(.title3)
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
    }

    @ViewBuilder
    private var modePicker: some View {
        HStack(spacing: 8) {
            ForEach(CameraMode.allCases) { mode in
                Button {
                    capture.mode = mode
                } label: {
                    Text(mode.label.uppercased())
                        .font(.caption.weight(.semibold))
                        .foregroundColor(capture.mode == mode ? .yellow : .white.opacity(0.7))
                        .padding(.vertical, 6)
                        .padding(.horizontal, 12)
                        .background(
                            Capsule().fill(capture.mode == mode
                                           ? Color.white.opacity(0.18)
                                           : Color.clear)
                        )
                }
            }
        }
        .padding(4)
        .background(Capsule().fill(.ultraThinMaterial))
    }

    @ViewBuilder
    private var recordingPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color.red)
                .frame(width: 10, height: 10)
                .opacity(Int(ticker.timeIntervalSince1970 * 2) % 2 == 0 ? 1 : 0.3)
            Text(elapsedRecordingString)
                .font(.callout.monospacedDigit())
                .foregroundColor(.white)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Capsule().fill(.ultraThinMaterial))
    }

    private var elapsedRecordingString: String {
        guard let start = recordingStart else { return "00:00" }
        let elapsed = Int(ticker.timeIntervalSince(start))
        return String(format: "%02d:%02d", elapsed / 60, elapsed % 60)
    }

    // MARK: - Bottom controls

    @ViewBuilder
    private var bottomControls: some View {
        HStack {
            todayThumbnail
            Spacer()
            captureButton
            Spacer()
            uploadStatusGlyph
        }
    }

    @ViewBuilder
    private var todayThumbnail: some View {
        Button {
            showTodayRoll = true
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.white.opacity(0.5), lineWidth: 1)
                    .frame(width: 52, height: 52)

                if let latest = environment.media.items(forDayKey: Date().dayKey()).first,
                   let image = MediaThumbnailLoader.thumbnail(for: latest, store: environment.media) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 50, height: 50)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Image(systemName: "photo.on.rectangle.angled")
                        .foregroundColor(.white.opacity(0.6))
                }
            }
        }
        .frame(width: 52, height: 52)
    }

    @ViewBuilder
    private var captureButton: some View {
        Button(action: tapShutter) {
            ZStack {
                Circle()
                    .strokeBorder(Color.white, lineWidth: 4)
                    .frame(width: 76, height: 76)
                Group {
                    if capture.mode == .video && capture.isRecording {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.red)
                            .frame(width: 30, height: 30)
                    } else if capture.mode == .video {
                        Circle().fill(Color.red).frame(width: 60, height: 60)
                    } else {
                        Circle().fill(Color.white).frame(width: 62, height: 62)
                    }
                }
            }
        }
        .disabled(!capture.isAuthorized)
    }

    @ViewBuilder
    private var uploadStatusGlyph: some View {
        let pending = environment.uploads.pendingCount
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: 44, height: 44)
            if !environment.auth.isSignedIn {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .foregroundColor(.orange)
            } else if pending > 0 {
                Image(systemName: "icloud.and.arrow.up")
                    .foregroundColor(.white)
                    .overlay(alignment: .topTrailing) {
                        Text("\(pending)")
                            .font(.caption2.bold())
                            .foregroundColor(.white)
                            .padding(.horizontal, 4)
                            .background(Capsule().fill(Color.red))
                            .offset(x: 8, y: -6)
                    }
            } else {
                Image(systemName: "checkmark.icloud")
                    .foregroundColor(.green)
            }
        }
    }

    // MARK: - Capture handling

    private func tapShutter() {
        switch capture.mode {
        case .photo:
            capture.capturePhoto()
        case .video:
            if capture.isRecording {
                capture.stopRecording()
                recordingStart = nil
            } else {
                capture.startRecording()
                recordingStart = Date()
            }
        }
    }

    private func handleCapturedPhoto(_ photo: CapturedPhoto) {
        defer { capture.capturedPhoto = nil }
        let dayKey = photo.capturedAt.dayKey()
        do {
            let dayDir = try environment.media.dayDirectory(forDayKey: dayKey)
            let id = UUID()
            let fileName = "\(id.uuidString).\(MediaKind.photo.fileExtension)"
            let url = dayDir.appendingPathComponent(fileName)
            try photo.jpegData.write(to: url, options: .atomic)
            let item = MediaItem(id: id,
                                 kind: .photo,
                                 capturedAt: photo.capturedAt,
                                 dayKey: dayKey,
                                 fileName: fileName)
            environment.media.insert(item)
            EventLogger.shared.log(.captureSucceeded, metadata: ["kind": "photo", "id": id.uuidString])
            environment.uploads.kick()
        } catch {
            EventLogger.shared.logError(.captureFailed, error: error)
        }
    }

    private func handleCapturedVideo(_ video: CapturedVideo) {
        defer { capture.capturedVideo = nil }
        let dayKey = video.capturedAt.dayKey()
        do {
            let dayDir = try environment.media.dayDirectory(forDayKey: dayKey)
            let id = UUID()
            let fileName = "\(id.uuidString).\(MediaKind.video.fileExtension)"
            let destination = dayDir.appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: video.fileURL, to: destination)
            let item = MediaItem(id: id,
                                 kind: .video,
                                 capturedAt: video.capturedAt,
                                 dayKey: dayKey,
                                 fileName: fileName,
                                 durationSeconds: video.durationSeconds)
            environment.media.insert(item)
            EventLogger.shared.log(.captureSucceeded, metadata: [
                "kind": "video",
                "id": id.uuidString,
                "duration": String(format: "%.2f", video.durationSeconds),
            ])
            environment.uploads.kick()
        } catch {
            EventLogger.shared.logError(.captureFailed, error: error)
        }
    }
}

// MARK: - Tap-to-focus host

/// SwiftUI gesture compositing has corner cases with simultaneous tap+pinch on
/// `UIViewRepresentable`s, so the tap is wired directly into the UIView via a
/// gesture recognizer.
struct CameraPreviewLayerHost: UIViewRepresentable {
    let session: AVCaptureSession
    let onTap: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        let recognizer = UITapGestureRecognizer(target: context.coordinator,
                                                action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(recognizer)
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        uiView.videoPreviewLayer.session = session
        context.coordinator.onTap = onTap
    }

    final class Coordinator: NSObject {
        var onTap: (CGPoint) -> Void
        init(onTap: @escaping (CGPoint) -> Void) { self.onTap = onTap }
        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view else { return }
            onTap(recognizer.location(in: view))
        }
    }
}

// MARK: - Focus indicator

private struct FocusIndicator: Identifiable {
    let id: UUID
    let location: CGPoint
}

private struct FocusIndicatorView: View {
    @State private var scale: CGFloat = 1.5

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .strokeBorder(Color.yellow, lineWidth: 1.5)
            .frame(width: 64, height: 64)
            .scaleEffect(scale)
            .opacity(scale > 1.05 ? 0.0 : 1.0)
            .animation(.easeOut(duration: 0.4), value: scale)
            .onAppear { scale = 1.0 }
    }
}
