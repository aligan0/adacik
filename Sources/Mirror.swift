import AppKit
import AVFoundation
import SwiftUI

// MARK: - Camera session

/// Owns the capture session; all work happens on its own serial queue.
final class CameraSession: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "adacik.mirror")
    private var configured = false

    /// Built-in camera first, then an external webcam, never the iPhone or Desk View.
    private static func pickDevice() -> AVCaptureDevice? {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
        if #available(macOS 14.0, *) { types.append(.external) }
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
        return found.first { $0.deviceType == .builtInWideAngleCamera } ?? found.first
    }

    func start(_ done: @escaping @Sendable (Bool) -> Void) {
        queue.async { [self] in
            if !configured {
                guard let device = Self.pickDevice(),
                      let input = try? AVCaptureDeviceInput(device: device),
                      session.canAddInput(input) else { done(false); return }
                session.beginConfiguration()
                session.sessionPreset = .high
                session.addInput(input)
                session.commitConfiguration()
                configured = true
            }
            if !session.isRunning { session.startRunning() }
            done(session.isRunning)
        }
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }
}

// MARK: - Model

@MainActor
final class MirrorModel: ObservableObject {
    enum Phase: Equatable { case off, starting, running, denied, failed }
    @Published private(set) var phase: Phase = .off
    let camera = CameraSession()
    /// Attached to the session before it starts: adding a preview to an already running
    /// session with no outputs fails with error -11800 and shows no picture.
    private(set) lazy var previewLayer: AVCaptureVideoPreviewLayer = {
        let layer = AVCaptureVideoPreviewLayer(session: camera.session)
        layer.videoGravity = .resizeAspectFill
        return layer
    }()
    private var retried = false
    /// The system camera prompt is on screen; the island stays open meanwhile.
    private(set) var awaitingPermission = false
    private var errorObserver: NSObjectProtocol?

    var isActive: Bool { phase == .starting || phase == .running }
    /// Called whenever the camera turns on or off.
    var onActiveChange: ((Bool) -> Void)?

    func start() {
        guard !isActive else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run()
        case .notDetermined:
            phase = .starting
            awaitingPermission = true
            onActiveChange?(true)
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor [weak self] in
                    self?.awaitingPermission = false
                    guard let self, self.phase == .starting else { return }
                    if granted { self.run() } else { self.phase = .denied; self.onActiveChange?(false) }
                }
            }
        default:
            phase = .denied
        }
    }

    private func run() {
        phase = .starting
        onActiveChange?(true)
        _ = previewLayer
        if errorObserver == nil {
            errorObserver = NotificationCenter.default.addObserver(
                forName: AVCaptureSession.runtimeErrorNotification, object: camera.session, queue: .main
            ) { [weak self] note in
                let error = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
                NSLog("Adacık mirror runtime error: %@", error?.description ?? "?")
                MainActor.assumeIsolated { self?.recover() }
            }
        }
        camera.start { ok in
            Task { @MainActor [weak self] in
                guard let self, self.phase == .starting else {
                    if ok { self?.camera.stop() } // closed while starting
                    return
                }
                self.phase = ok ? .running : .failed
                if ok { self.applyMirroring() } else { self.onActiveChange?(false) }
            }
        }
    }

    private func applyMirroring() {
        guard let c = previewLayer.connection, c.isVideoMirroringSupported else { return }
        c.automaticallyAdjustsVideoMirroring = false
        c.isVideoMirrored = true
    }

    /// One automatic restart after a capture error, then show the error state.
    private func recover() {
        guard isActive else { return }
        if retried { phase = .failed; camera.stop(); onActiveChange?(false); return }
        retried = true
        camera.stop()
        phase = .off
        run()
    }

    func stop() {
        retried = false
        let wasActive = isActive
        if phase != .off { phase = .off }
        camera.stop()
        if wasActive { onActiveChange?(false) }
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    /// `-mirrorStatus YES`: logs permission and cameras without turning anything on.
    static func logDiagnostics() {
        let status = AVCaptureDevice.authorizationStatus(for: .video).rawValue
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
        if #available(macOS 14.0, *) { types += [.external, .continuityCamera, .deskViewCamera] }
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
        NSLog("MIRRORDIAG auth=%d devices=%@", status,
              devices.map { "\($0.localizedName) [\($0.deviceType.rawValue)]" }.joined(separator: ", "))
    }

    #if SNAPSHOT
    func loadPreview(_ phase: Phase) { self.phase = phase }
    #endif
}

// MARK: - Views

struct MirrorView: View {
    @ObservedObject var mirror: MirrorModel

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.06))
            switch mirror.phase {
            case .running:
                Group {
                    if RenderMode.snapshot {
                        LinearGradient(colors: [Color(white: 0.45), Color(red: 0.35, green: 0.28, blue: 0.25)],
                                       startPoint: .top, endPoint: .bottom)
                    } else {
                        CameraPreview(layer: mirror.previewLayer)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .transition(.opacity)
            case .starting, .off:
                ProgressView().controlSize(.small)
            case .denied:
                status("video.slash", "Kamera izni yok", button: "Ayarları Aç", action: mirror.openSettings)
            case .failed:
                status("exclamationmark.triangle", "Kamera açılamadı", button: "Tekrar dene", action: mirror.start)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 14)
        .animation(.easeOut(duration: 0.25), value: mirror.phase)
    }

    private func status(_ icon: String, _ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 22)).foregroundStyle(.white.opacity(0.6))
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.75))
            Button(button, action: action).controlSize(.small)
        }
    }
}

/// Live, mirrored camera picture: hosts the model's long-lived preview layer.
private struct CameraPreview: NSViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer

    func makeNSView(context: Context) -> NSView {
        let view = HostView()
        view.preview = layer
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? HostView)?.preview = layer
    }

    private final class HostView: NSView {
        var preview: CALayer? {
            didSet {
                guard let preview, preview.superlayer !== layer else { return }
                preview.removeFromSuperlayer()
                layer?.addSublayer(preview)
                needsLayout = true
            }
        }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            preview?.frame = bounds
            CATransaction.commit()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
