import AVFoundation
import SwiftUI

/// Shows OBS's virtual camera: the phone serves one reader at a time, and OBS is it.
struct Preview: NSViewRepresentable {
    func makeNSView(context: Context) -> PreviewView { PreviewView() }
    func updateNSView(_ view: PreviewView, context: Context) {}
    static func dismantleNSView(_ view: PreviewView, coordinator: ()) { view.stop() }
}

final class PreviewView: NSView {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "preview")

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspect
        layer = preview
        Task { if await AVCaptureDevice.requestAccess(for: .video) { start() } }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func start() {
        queue.async { [session] in
            let cameras = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.external], mediaType: .video, position: .unspecified
            ).devices
            guard let camera = cameras.first(where: { $0.localizedName == "OBS Virtual Camera" }),
                  let input = try? AVCaptureDeviceInput(device: camera),
                  session.canAddInput(input) else { return }
            session.addInput(input)
            session.startRunning()
        }
    }

    func stop() {
        queue.async { [session] in session.stopRunning() }
    }
}
