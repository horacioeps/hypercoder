import AVFoundation
import SwiftUI

/// The first screen: connect with the Mac by scanning its code.
struct PairView: View {
    @Environment(MacLink.self) private var link
    @State private var scanning = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Connect with your Mac").font(.largeTitle.bold())
                    Text("Follow and answer the sessions that run in Hypercoder on your Mac.").foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 14) {
                    step(1, "On the Mac, open Hypercoder → Settings (⌘,) → iPhone and iPad.")
                    step(2, "Click “Add an iPhone or iPad…”.")
                    step(3, "Scan the code that appears.")
                }
                VStack(spacing: 12) {
                    Button { scan() } label: { Text("Scan the code").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    PasteButton(payloadType: String.self) { s in
                        let text = s.first ?? ""
                        Task { @MainActor in take(text) }
                    }
                }
                if let problem { Text(problem).foregroundStyle(.red) }
                Text("To use it away from home, write a server of yours in those same settings, or install Tailscale on both.").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: 480, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $scanning) {
            NavigationStack {
                Scanner { code in scanning = false; take(code) }
                    .ignoresSafeArea()
                    .navigationTitle("Scan the code").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { scanning = false } } }
            }
        }
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)").font(.headline).foregroundStyle(.tint)
            Text(text)
        }
    }

    private func scan() {
        problem = nil
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) { scanning = true } else { problem = "Hypercoder can’t use the camera. Allow it in Settings, or copy the code on the Mac and paste it here." }
        }
    }

    private func take(_ code: String) {
        guard let p = PhonePairing(code: code) else { problem = "That isn’t a code of Hypercoder."; return }
        problem = link.pair(p) ? nil : "The key could not be saved on this device."
    }
}

/// The camera, looking for a QR code of Hypercoder.
private struct Scanner: UIViewControllerRepresentable {
    let found: (String) -> Void

    func makeUIViewController(context: Context) -> Camera { let c = Camera(); c.found = found; return c }
    func updateUIViewController(_ c: Camera, context: Context) {}

    final class Camera: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var found: (String) -> Void = { _ in }
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "camera")
        private lazy var preview = AVCaptureVideoPreviewLayer(session: session)
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var done = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            guard let d = AVCaptureDevice.default(for: .video), let i = try? AVCaptureDeviceInput(device: d), session.canAddInput(i) else { return }
            session.addInput(i)
            let o = AVCaptureMetadataOutput()
            guard session.canAddOutput(o) else { return }
            session.addOutput(o)
            o.setMetadataObjectsDelegate(self, queue: .main)
            o.metadataObjectTypes = [.qr]
            preview.videoGravity = .resizeAspectFill
            view.layer.addSublayer(preview)
            rotation = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: preview)
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            preview.frame = view.bounds
            if let a = rotation?.videoRotationAngleForHorizonLevelPreview, let c = preview.connection, c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
        }

        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); queue.async { [session] in session.startRunning() } }
        override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); queue.async { [session] in session.stopRunning() } }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !done, let s = objects.lazy.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first(where: { $0.hasPrefix(PhonePairing.prefix) }) else { return }
            done = true
            found(s)
        }
    }
}
