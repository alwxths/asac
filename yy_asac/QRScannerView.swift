import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

// ============================================================

// SwiftUI wrapper around the UIKit camera controller.
struct QRScannerView: UIViewControllerRepresentable {
    // VARIABLE onCodeScanned: Callback that passes the scanned QR text from the scanner back to the SwiftUI screen.
    let onCodeScanned: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerController {
        // VARIABLE controller: UIKit camera-scanner controller created for the SwiftUI representable.
        let controller = QRScannerController()
        controller.onCodeScanned = onCodeScanned
        return controller
    }

    func updateUIViewController(
        _ uiViewController: QRScannerController,
        context: Context
    ) {
        // No changing SwiftUI values need to be passed into the scanner.
    }
}

// Uses AVFoundation to access the iPhone camera and read QR codes.
final class QRScannerController: UIViewController,
                                 AVCaptureMetadataOutputObjectsDelegate {
    // VARIABLE onCodeScanned: Callback that passes the scanned QR text from the scanner back to the SwiftUI screen.
    var onCodeScanned: ((String) -> Void)?

    // VARIABLE session: AVCaptureSession coordinating the camera input and QR metadata output.
    private let session = AVCaptureSession()
    // VARIABLE sessionQueue: Background serial queue for camera setup and session start/stop work.
    private let sessionQueue = DispatchQueue(
        label: "com.foundit.camera-session"
    )

    // VARIABLE previewLayer: Layer that displays the live camera feed inside the scanner screen.
    private var previewLayer: AVCaptureVideoPreviewLayer?
    // VARIABLE hasScanned: Stops the scanner from processing the same QR code repeatedly.
    private var hasScanned = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        checkCameraPermission()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)

        sessionQueue.async { [weak self] in
            guard let self else { return }

            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    private func checkCameraPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureCamera()

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }

                if granted {
                    self.configureCamera()
                } else {
                    DispatchQueue.main.async {
                        self.showMessage(
                            "Camera access was denied. Enable camera access for Found It! in Settings."
                        )
                    }
                }
            }

        case .denied, .restricted:
            showMessage(
                "Camera access is unavailable. Enable camera access for Found It! in Settings."
            )

        @unknown default:
            showMessage("The camera permission status is unknown.")
        }
    }

    private func configureCamera() {
        sessionQueue.async { [weak self] in
            guard let self else { return }

            guard let camera = AVCaptureDevice.default(for: .video) else {
                DispatchQueue.main.async {
                    self.showMessage("No camera is available on this device.")
                }
                return
            }

            do {
                // VARIABLE input: AVCaptureDeviceInput wrapper that connects the camera to the capture session.
                let input = try AVCaptureDeviceInput(device: camera)

                self.session.beginConfiguration()
                self.session.sessionPreset = .high

                guard self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async {
                        self.showMessage("The camera input could not be configured.")
                    }
                    return
                }

                self.session.addInput(input)

                // VARIABLE output: Metadata output that receives QR-code detection results from the camera.
                let output = AVCaptureMetadataOutput()

                guard self.session.canAddOutput(output) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async {
                        self.showMessage("The QR scanner output could not be configured.")
                    }
                    return
                }

                self.session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: .main)

                if output.availableMetadataObjectTypes.contains(.qr) {
                    output.metadataObjectTypes = [.qr]
                } else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async {
                        self.showMessage("QR scanning is not supported by this camera.")
                    }
                    return
                }

                self.session.commitConfiguration()

                DispatchQueue.main.async {
                    // VARIABLE preview: Camera preview layer attached to the screen's view.
                    let preview = AVCaptureVideoPreviewLayer(
                        session: self.session
                    )
                    preview.videoGravity = .resizeAspectFill
                    preview.frame = self.view.bounds
                    self.view.layer.insertSublayer(preview, at: 0)
                    self.previewLayer = preview
                }

                self.session.startRunning()
            } catch {
                DispatchQueue.main.async {
                    self.showMessage(
                        "Could not start the camera: \(error.localizedDescription)"
                    )
                }
            }
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !hasScanned,
              // VARIABLE object: First detected QR metadata object, cast to the machine-readable-code type.
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              // VARIABLE value: Text/value displayed in a card, or scanned QR string depending on the function.
              let value = object.stringValue else {
            return
        }

        hasScanned = true

        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
        }

        onCodeScanned?(value)
    }

    private func showMessage(_ message: String) {
        // VARIABLE label: UIKit label used to display camera permission or scanner status text.
        let label = UILabel()
        label.text = message
        label.textColor = .white
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 17, weight: .medium)
        label.frame = view.bounds.insetBy(dx: 24, dy: 24)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(label)
    }
}

struct HandoverView: View {
    @EnvironmentObject private var store: FoundItStore
    @State private var showingScanner = false
    @State private var scanMessage = ""
    @State private var manualToken = ""
    @State private var showingScanAlert = false

    var body: some View {
        List {
            Section("Complete handover") {
                Text("The verified owner opens their home page and shows the one-time QR pass. Check their school ID and hand over the physical item before scanning.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button {
                    showingScanner = true
                } label: {
                    Label("Scan owner's handover pass", systemImage: "viewfinder")
                }

                TextField("Manual one-time code", text: $manualToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button("Confirm using code") {
                    let success = store.confirmHandover(token: manualToken.trimmingCharacters(in: .whitespacesAndNewlines))
                    showHandoverResult(success)
                    if success { manualToken = "" }
                }
                .disabled(manualToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Section("Offline handover") {
                Text("QR scanning and manual code entry use the records stored on this device. A second device needs the same claim record to validate a pass.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Handover")
        .sheet(isPresented: $showingScanner) {
            QRScannerView { scannedValue in
                handleScannedCode(scannedValue)
                showingScanner = false
            }
        }
        .alert("Handover", isPresented: $showingScanAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(scanMessage)
        }
    }

    private func showHandoverResult(_ success: Bool) {
        scanMessage = success
            ? "The handover is complete. The item has been moved to returned records."
            : "The code is invalid, expired, already used, or this device does not have the verified claim record."
        showingScanAlert = true
    }

    private func handleScannedCode(_ value: String) {
        guard let data = value.data(using: .utf8),
              let payload = try? JSONDecoder().decode(HandoverPayload.self, from: data),
              payload.type == "foundit-handover",
              payload.version == 1,
              UUID(uuidString: payload.itemID) != nil else {
            scanMessage = "This QR code is not a valid Found It! handover code."
            showingScanAlert = true
            return
        }

        showHandoverResult(store.confirmHandover(token: payload.token))
    }
}
