import Foundation
import AVFoundation
import UIKit
import Combine

/// Wraps an `AVCaptureSession` and exposes camera control as an ObservableObject
/// so SwiftUI views can drive photo/video capture and reflect live state.
///
/// Threading: configuration runs on a private serial `sessionQueue` to satisfy
/// AVFoundation's threading rules. The class itself is intentionally **not**
/// `@MainActor` — that would conflict with the GCD-based session queue. Instead
/// every `@Published` mutation hops to MainActor explicitly via
/// `Task { @MainActor in ... }` so SwiftUI gets consistent main-thread updates.
final class CaptureService: NSObject, ObservableObject {

    // MARK: - Published state

    @Published private(set) var isAuthorized = false
    @Published private(set) var isSessionRunning = false
    @Published private(set) var isRecording = false
    @Published var mode: CameraMode = .photo
    @Published var position: CameraPosition = .back
    @Published var flash: FlashMode = .auto
    @Published private(set) var zoomFactor: CGFloat = 1.0
    @Published private(set) var lastError: String?

    /// Output of a finished capture. Set on the main thread, then cleared by the consumer.
    @Published var capturedPhoto: CapturedPhoto?
    @Published var capturedVideo: CapturedVideo?

    // MARK: - Capture infrastructure

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.gavinuhran.Snapshot.capture")

    private var videoDeviceInput: AVCaptureDeviceInput?
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()

    private var photoCompletion: ((Result<CapturedPhoto, Error>) -> Void)?
    private var videoCompletion: ((Result<CapturedVideo, Error>) -> Void)?

    // Working scratch URL for the current recording.
    private var pendingMovieURL: URL?

    // MARK: - Lifecycle

    override init() {
        super.init()
    }

    /// Request camera + microphone permission, then configure the session.
    /// Safe to call repeatedly.
    func bootstrap() {
        Task {
            let cameraAuthorized = await requestPermission(.video)
            _ = await requestPermission(.audio)
            await MainActor.run { self.isAuthorized = cameraAuthorized }
            guard cameraAuthorized else { return }
            sessionQueue.async { [weak self] in
                self?.configureSession()
                self?.startSession()
            }
        }
    }

    func startSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.session.isRunning {
                self.session.startRunning()
                Task { @MainActor in self.isSessionRunning = self.session.isRunning }
            }
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
                Task { @MainActor in self.isSessionRunning = self.session.isRunning }
            }
        }
    }

    // MARK: - Public controls

    func toggleCamera() {
        let next: CameraPosition = (position == .back) ? .front : .back
        sessionQueue.async { [weak self] in
            self?.reconfigureCamera(to: next)
        }
    }

    func cycleFlash() {
        flash = flash.cycled()
    }

    func clearError() {
        lastError = nil
    }

    /// Tap-to-focus / expose at a normalized point in `[0,1]^2` (camera coordinate space).
    func focus(at point: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let device = self?.videoDeviceInput?.device else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = point
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExpose) {
                    device.exposurePointOfInterest = point
                    device.exposureMode = .autoExpose
                }
                device.unlockForConfiguration()
            } catch {
                self?.publishError(error)
            }
        }
    }

    /// Apply a zoom factor (1.0 = no zoom). Clamps to the device's supported range.
    func setZoom(_ factor: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDeviceInput?.device else { return }
            let clamped = max(1.0, min(factor, device.activeFormat.videoMaxZoomFactor))
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = clamped
                device.unlockForConfiguration()
                Task { @MainActor in self.zoomFactor = clamped }
            } catch {
                self.publishError(error)
            }
        }
    }

    // MARK: - Photo capture

    func capturePhoto() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let settings = AVCapturePhotoSettings()
            if self.photoOutput.supportedFlashModes.contains(self.avFlashMode) {
                settings.flashMode = self.avFlashMode
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    // MARK: - Video capture

    func startRecording() {
        guard !isRecording else { return }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            // Apply torch in front of recording so it's lit through the whole clip.
            if let device = self.videoDeviceInput?.device, device.hasTorch {
                let torchOn = (self.flash == .on)
                try? device.lockForConfiguration()
                device.torchMode = torchOn ? .on : .off
                device.unlockForConfiguration()
            }
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("mov")
            self.pendingMovieURL = tmp
            self.movieOutput.startRecording(to: tmp, recordingDelegate: self)
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        sessionQueue.async { [weak self] in
            self?.movieOutput.stopRecording()
        }
    }

    // MARK: - Configuration

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .high

        // Video input
        if let device = bestCamera(for: position),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
            videoDeviceInput = input
        }

        // Audio input (for video clips)
        if let mic = AVCaptureDevice.default(for: .audio),
           let micInput = try? AVCaptureDeviceInput(device: mic),
           session.canAddInput(micInput) {
            session.addInput(micInput)
        }

        // Photo output
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            photoOutput.isHighResolutionCaptureEnabled = true
        }

        // Movie output
        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
            if let conn = movieOutput.connection(with: .video), conn.isVideoStabilizationSupported {
                conn.preferredVideoStabilizationMode = .auto
            }
        }

        session.commitConfiguration()
    }

    private func reconfigureCamera(to newPosition: CameraPosition) {
        session.beginConfiguration()
        if let oldInput = videoDeviceInput {
            session.removeInput(oldInput)
        }
        if let device = bestCamera(for: newPosition),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
            videoDeviceInput = input
            Task { @MainActor in
                self.position = newPosition
                self.zoomFactor = 1.0
            }
        } else {
            // Roll back if we can't add the new device.
            if let oldInput = videoDeviceInput, session.canAddInput(oldInput) {
                session.addInput(oldInput)
            }
        }
        session.commitConfiguration()
    }

    private func bestCamera(for position: CameraPosition) -> AVCaptureDevice? {
        let avPosition: AVCaptureDevice.Position = (position == .back) ? .back : .front
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera],
            mediaType: .video,
            position: avPosition
        )
        return discovery.devices.first
    }

    private var avFlashMode: AVCaptureDevice.FlashMode {
        switch flash {
        case .auto: return .auto
        case .on:   return .on
        case .off:  return .off
        }
    }

    private func requestPermission(_ media: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: media) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: media)
        default:
            return false
        }
    }

    private nonisolated func publishError(_ error: Error) {
        Task { @MainActor in self.lastError = error.localizedDescription }
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension CaptureService: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput,
                                 didFinishProcessingPhoto photo: AVCapturePhoto,
                                 error: Error?) {
        if let error {
            publishError(error)
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            publishError(NSError(domain: "CaptureService", code: -1,
                                  userInfo: [NSLocalizedDescriptionKey: "No photo data"]))
            return
        }
        let captured = CapturedPhoto(jpegData: data, capturedAt: Date())
        Task { @MainActor in self.capturedPhoto = captured }
    }
}

// MARK: - AVCaptureFileOutputRecordingDelegate

extension CaptureService: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(_ output: AVCaptureFileOutput,
                                didStartRecordingTo fileURL: URL,
                                from connections: [AVCaptureConnection]) {
        Task { @MainActor in self.isRecording = true }
    }

    nonisolated func fileOutput(_ output: AVCaptureFileOutput,
                                didFinishRecordingTo outputFileURL: URL,
                                from connections: [AVCaptureConnection],
                                error: Error?) {
        // Always restore torch off after the clip ends.
        Task { @MainActor in
            self.isRecording = false
            if let device = self.videoDeviceInput?.device, device.hasTorch {
                try? device.lockForConfiguration()
                device.torchMode = .off
                device.unlockForConfiguration()
            }
        }
        if let error {
            publishError(error)
            return
        }
        let asset = AVURLAsset(url: outputFileURL)
        let durationSeconds = CMTimeGetSeconds(asset.duration)
        let captured = CapturedVideo(fileURL: outputFileURL,
                                     capturedAt: Date(),
                                     durationSeconds: durationSeconds)
        Task { @MainActor in self.capturedVideo = captured }
    }
}

// MARK: - Capture payloads

struct CapturedPhoto {
    let jpegData: Data
    let capturedAt: Date
}

struct CapturedVideo {
    let fileURL: URL
    let capturedAt: Date
    let durationSeconds: Double
}
