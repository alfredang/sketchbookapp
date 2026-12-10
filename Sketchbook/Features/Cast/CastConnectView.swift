import AVFoundation
import SwiftUI
import UIKit

/// "Cast to Screen": scan the QR code the Mac / PC shows, or type its code.
struct CastConnectView: View {
    @ObservedObject var cast = CastSession.shared
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var error: String?
    @State private var busy = false
    @State private var cameraAllowed = AVCaptureDevice.authorizationStatus(for: .video) != .denied
    @FocusState private var codeFocused: Bool

    private var hasCamera: Bool { AVCaptureDevice.default(for: .video) != nil }

    var body: some View {
        Form {
            if cast.isActive, let code = cast.code {
                connectedSection(code)
            } else {
                scanSection
                codeSection
                helpSection
            }
        }
        .navigationTitle("Cast to Screen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func connectedSection(_ code: String) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Casting to the screen")
                        .font(.headline)
                    Text("Session \(code). Everything you draw appears on the screen.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.green)
            }
            .accessibilityIdentifier("castConnected")
            Button(role: .destructive) {
                cast.disconnect()
            } label: {
                Label("Stop Casting", systemImage: "stop.circle")
            }
            .accessibilityIdentifier("castStop")
        }
    }

    @ViewBuilder
    private var scanSection: some View {
        if hasCamera && cameraAllowed && !busy {
            Section {
                QRScannerView { text in
                    guard !busy else { return }
                    if let code = CastSession.parseCode(text) {
                        join(code)
                    } else {
                        error = "That QR code is not a Sketchbook Cast code."
                    }
                } onDenied: {
                    cameraAllowed = false
                }
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .listRowInsets(EdgeInsets())
            } header: {
                Text("Scan the QR code on the screen")
            }
        } else if hasCamera && !cameraAllowed {
            Section {
                Text("Camera access is off. Allow it in Settings to scan, or type the code below.")
                    .font(.subheadline)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
    }

    private var codeSection: some View {
        Section {
            HStack {
                TextField("Code, e.g. 6T3FH5", text: $typed)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.system(.title3, design: .monospaced))
                    .focused($codeFocused)
                    .submitLabel(.go)
                    .onSubmit(joinTyped)
                    .accessibilityIdentifier("castCode")
                if busy {
                    ProgressView()
                } else {
                    Button("Connect", action: joinTyped)
                        .disabled(CastSession.parseCode(typed) == nil)
                        .accessibilityIdentifier("castConnect")
                }
            }
            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("castError")
            }
        } header: {
            Text(hasCamera ? "Or type the code" : "Type the code shown on the screen")
        }
    }

    private var helpSection: some View {
        Section {
            Text("On the Mac or PC, open **alfredang.github.io/sketchbook-cast** or the Sketchbook Cast app. It shows a QR code and a 6-character code.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func joinTyped() {
        guard let code = CastSession.parseCode(typed) else {
            error = "Codes are 6 letters and numbers."
            return
        }
        join(code)
    }

    private func join(_ code: String) {
        busy = true
        error = nil
        codeFocused = false
        Task {
            do {
                try await cast.connect(code)
                busy = false
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch let e as CastError {
                busy = false
                error = e.text
            } catch {
                busy = false
                self.error = "Could not connect."
            }
        }
    }
}

/// Small "Casting" chip shown over the canvas while connected.
struct CastChip: View {
    @ObservedObject var cast = CastSession.shared
    var onTap: () -> Void

    var body: some View {
        if cast.isActive {
            Button(action: onTap) {
                HStack(spacing: 6) {
                    Circle().fill(.green).frame(width: 8, height: 8)
                    Text("Casting")
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(8)
            .accessibilityIdentifier("castChip")
            .accessibilityLabel("Casting to screen")
        }
    }
}

/// Top-bar Cast button (iPad). Green while casting.
struct CastBarButton: View {
    @ObservedObject var cast = CastSession.shared
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "airplayvideo")
                .foregroundStyle(cast.isActive ? Color.green : Theme.ink)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .help("Cast to Screen")
        .accessibilityLabel(cast.isActive ? "Casting to screen" : "Cast to Screen")
        .accessibilityIdentifier("castButton")
    }
}

/// Camera preview that reports the first QR code it reads.
struct QRScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    var onDenied: () -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let vc = ScannerController()
        vc.onCode = onCode
        vc.onDenied = onDenied
        return vc
    }

    func updateUIViewController(_ vc: ScannerController, context: Context) {
        vc.onCode = onCode
    }

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onCode: ((String) -> Void)?
        var onDenied: (() -> Void)?
        private let session = AVCaptureSession()
        private var preview: AVCaptureVideoPreviewLayer?
        private var lastCode: String?
        private let queue = DispatchQueue(label: "cast.scanner")

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                configure()
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { ok in
                    DispatchQueue.main.async { ok ? self.configure() : self.onDenied?() }
                }
            default:
                onDenied?()
            }
        }

        private func configure() {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            layer.frame = view.bounds
            view.layer.addSublayer(layer)
            preview = layer
            updateOrientation()
            let session = self.session
            queue.async { session.startRunning() }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            preview?.frame = view.bounds
            updateOrientation()
        }

        private func updateOrientation() {
            guard let connection = preview?.connection else { return }
            let angle: CGFloat
            switch view.window?.windowScene?.interfaceOrientation ?? .portrait {
            case .landscapeLeft: angle = 180
            case .landscapeRight: angle = 0
            case .portraitUpsideDown: angle = 270
            default: angle = 90
            }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            let session = self.session
            queue.async { session.stopRunning() }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue,
                  text != lastCode else { return }
            lastCode = text
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onCode?(text)
        }
    }
}
