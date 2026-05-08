import SwiftUI
import AVFoundation
import UIKit

/// Bridges `AVCaptureVideoPreviewLayer` into SwiftUI.
struct CameraPreviewView: UIViewRepresentable {

    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        uiView.videoPreviewLayer.session = session
    }
}

/// UIView whose backing layer is an `AVCaptureVideoPreviewLayer`.
final class PreviewContainerView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    /// Convert a touch in this view's coordinate space to camera-normalized [0,1].
    func cameraNormalizedPoint(for touch: CGPoint) -> CGPoint {
        videoPreviewLayer.captureDevicePointConverted(fromLayerPoint: touch)
    }
}
