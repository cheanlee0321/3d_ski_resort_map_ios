import SwiftUI
import CoreImage.CIFilterBuiltins
import AVFoundation

enum TeamQrHelper {
    private static let context = CIContext()
    private static let filter = CIFilter.qrCodeGenerator()

    static func joinURL(for code: String) -> String {
        "skiresort3d://join/\(code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())"
    }

    static func parseJoinCode(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed),
           url.scheme?.lowercased() == "skiresort3d",
           url.host?.lowercased() == "join" {
            let code = (url.pathComponents.dropFirst().first ?? "")
                .filter { $0.isLetter || $0.isNumber }
                .uppercased()
            return code.count == 6 ? code : nil
        }
        if let regex = try? NSRegularExpression(pattern: "/join/([A-Za-z0-9]{6})(?:$|[^A-Za-z0-9])", options: [.caseInsensitive]),
           let match = regex.firstMatch(in: trimmed, options: [], range: NSRange(location: 0, length: trimmed.utf16.count)),
           let range = Range(match.range(at: 1), in: trimmed) {
            return String(trimmed[range]).uppercased()
        }
        let cleaned = trimmed.filter { $0.isLetter || $0.isNumber }.uppercased()
        if cleaned.count == 6 {
            return cleaned
        }
        return nil
    }

    static func generateQrImage(for text: String, scale: CGFloat = 8.0) -> UIImage? {
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

struct QrScannerSheet: View {
    let onScanned: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                QrScannerPreview { code in
                    onScanned(code)
                    dismiss()
                }
                .ignoresSafeArea()

                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.white, lineWidth: 3)
                    .frame(width: 240, height: 240)
            }
            .navigationTitle("Scan QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

private struct QrScannerPreview: UIViewRepresentable {
    let onCode: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode)
    }

    func makeUIView(context: Context) -> ScannerContainer {
        let view = ScannerContainer(coordinator: context.coordinator)
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: ScannerContainer, context: Context) {}

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let onCode: (String) -> Void
        private var delivered = false
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !delivered,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let str = obj.stringValue else { return }
            delivered = true
            DispatchQueue.main.async {
                self.onCode(str)
            }
        }
    }
}

private final class ScannerContainer: UIView {
    private var session: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?

    init(coordinator: QrScannerPreview.Coordinator) {
        super.init(frame: .zero)
        #if !targetEnvironment(simulator)
        setup(coordinator: coordinator)
        #endif
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    private func setup(coordinator: QrScannerPreview.Coordinator) {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        let session = AVCaptureSession()
        if session.canAddInput(input) { session.addInput(input) }
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(coordinator, queue: .main)
            output.metadataObjectTypes = [.qr]
        }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        self.layer.addSublayer(layer)
        self.session = session
        self.previewLayer = layer
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }

    deinit {
        session?.stopRunning()
    }
}
