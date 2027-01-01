import SwiftUI
import AVFoundation
import CoreMotion

struct ArPeakFinderView: View {
    @EnvironmentObject private var viewModel: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var motion = ArMotionTracker()
    @State private var manualAzimuthOffset: Double = 0

    var body: some View {
        let s = viewModel.strings
        let lang = viewModel.settingsStore.settings.language.resolvedCode
        let units = viewModel.settingsStore.settings.unitSystem
        let fallbackResort = viewModel.activeResortSession?.resort ?? viewModel.catalog.resorts.first
        let loc = viewModel.locationManager.userLocation
        let obsLat = loc?.lat ?? fallbackResort?.lat ?? 42.862
        let obsLon = loc?.lon ?? fallbackResort?.lon ?? 140.699
        let obsEle = loc?.ele ?? fallbackResort?.topEle ?? 1000.0
        let baseHeading = motion.hasReading ? motion.yawDeg : (loc?.heading ?? 0)
        let heading = ArPeakMath.normalizeAzimuth(baseHeading + manualAzimuthOffset)

        let pose = ObserverPose(
            lat: obsLat,
            lon: obsLon,
            elevationM: obsEle,
            azimuthDeg: heading,
            pitchDeg: motion.pitchDeg
        )
        let projected = ArPeakMath.projectPeaks(
            peaks: ArPeakRepository.peaks(from: viewModel.catalog),
            pose: pose
        )

        ZStack {
            CameraPreviewLayerView()
                .ignoresSafeArea()

            GeometryReader { geo in
                // Horizon reference line
                let horizonY = geo.size.height * (0.5 + pose.pitchDeg / pose.vfovDeg)
                Path { path in
                    path.move(to: CGPoint(x: 0, y: horizonY))
                    path.addLine(to: CGPoint(x: geo.size.width, y: horizonY))
                }
                .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [6, 6]))

                ForEach(projected.prefix(18)) { item in
                    let x = item.screenX * geo.size.width
                    let y = item.screenY * geo.size.height
                    let ly = item.labelY * geo.size.height

                    Path { p in
                        p.move(to: CGPoint(x: x, y: y))
                        p.addLine(to: CGPoint(x: x, y: ly))
                    }
                    .stroke(Color.cyan.opacity(0.7), lineWidth: 1)

                    Circle()
                        .fill(Color.cyan)
                        .frame(width: 6, height: 6)
                        .position(x: x, y: y)

                    VStack(spacing: 1) {
                        Text(item.peak.localizedName(localeCode: lang))
                            .font(.caption2.weight(.bold))
                        Text("\(UnitFormatter.formatElevation(item.peak.elevationM, units: units)) · \(UnitFormatter.formatDistance(item.distanceM, units: units))")
                            .font(.system(size: 9).monospacedDigit())
                            .opacity(0.9)
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .position(x: x, y: ly)
                }
            }

            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Label(s.close, systemImage: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                    }
                    Spacer()
                    Text(String(format: "%.0f°", heading))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                }
                .padding()
                Spacer()
                HStack {
                    Text(s.arCalibrate)
                        .font(.caption2)
                        .foregroundColor(.white)
                    Slider(value: $manualAzimuthOffset, in: -45...45)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.55))
                .clipShape(Capsule())
                .padding()
            }
        }
        .onAppear { motion.start() }
        .onDisappear { motion.stop() }
    }
}

@MainActor
private final class ArMotionTracker: ObservableObject {
    @Published var pitchDeg: Double = 0
    @Published var yawDeg: Double = 0
    @Published var hasReading: Bool = false
    private let manager = CMMotionManager()

    func start() {
        guard manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 20.0
        manager.startDeviceMotionUpdates(using: .xMagneticNorthZVertical, to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            // In .xMagneticNorthZVertical: +X = Magnetic North, +Y = West, +Z = Up.
            // Rear camera looks along device -Z = (0, 0, -1), mapped by R * (0, 0, -1) = (-m13, -m23, -m33).
            let m = motion.attitude.rotationMatrix
            let north = -m.m13
            let east = m.m23
            let up = max(-1.0, min(1.0, -m.m33))
            let azimuthDeg = ArPeakMath.normalizeAzimuth(atan2(east, north) * 180.0 / .pi)
            let pitch = asin(up) * 180.0 / .pi
            self?.pitchDeg = max(-80, min(80, pitch))
            self?.yawDeg = azimuthDeg
            self?.hasReading = true
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }
}

private struct CameraPreviewLayerView: UIViewRepresentable {
    func makeUIView(context: Context) -> CameraContainerView {
        let view = CameraContainerView()
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: CameraContainerView, context: Context) {}

    static func dismantleUIView(_ uiView: CameraContainerView, coordinator: ()) {
        uiView.stopCamera()
    }
}

private final class CameraContainerView: UIView {
    private let sessionQueue = DispatchQueue(label: "skiresort3d.ar.camera")
    private var session: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var isStopped = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        #if !targetEnvironment(simulator)
        setupCamera()
        #endif
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    private func setupCamera() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            configureAndStartCamera()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard granted else { return }
                DispatchQueue.main.async {
                    self?.configureAndStartCamera()
                }
            }
        default:
            return
        }
    }

    private func configureAndStartCamera() {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else {
            return
        }
        let capture = AVCaptureSession()
        capture.sessionPreset = .high
        guard capture.canAddInput(input) else { return }
        capture.addInput(input)
        let layer = AVCaptureVideoPreviewLayer(session: capture)
        layer.videoGravity = .resizeAspectFill
        layer.frame = bounds
        self.layer.addSublayer(layer)
        self.session = capture
        self.previewLayer = layer
        sessionQueue.async { [weak self] in
            guard let self, !self.isStopped else { return }
            capture.startRunning()
        }
    }

    func stopCamera() {
        let capture = session
        sessionQueue.async {
            self.isStopped = true
            if capture?.isRunning == true {
                capture?.stopRunning()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }

    deinit {
        let capture = session
        sessionQueue.async {
            if capture?.isRunning == true {
                capture?.stopRunning()
            }
        }
    }
}
