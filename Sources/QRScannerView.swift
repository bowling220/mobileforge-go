import SwiftUI
import AVFoundation

struct QRScannerSheet: View {
  let onCode: (String) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ZStack(alignment: .topTrailing) {
      QRCameraRepresentable { code in
        onCode(code)
        dismiss()
      }
      .ignoresSafeArea()

      VStack {
        Spacer()
        RoundedRectangle(cornerRadius: 24, style: .continuous)
          .stroke(Color(hex: "#b9f66b"), lineWidth: 3)
          .frame(width: 240, height: 240)
        Text("Point at the QR code in MobileForge Studio")
          .font(.system(size: 14, weight: .semibold))
          .padding(.horizontal, 16)
          .padding(.vertical, 10)
          .background(.ultraThinMaterial)
          .clipShape(Capsule())
          .padding(.top, 20)
        Spacer()
      }

      Button("Cancel") { dismiss() }
        .font(.system(size: 15, weight: .semibold))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .padding()
    }
  }
}

private struct QRCameraRepresentable: UIViewControllerRepresentable {
  let onCode: (String) -> Void

  func makeUIViewController(context: Context) -> ScannerVC {
    let vc = ScannerVC()
    vc.onCode = onCode
    return vc
  }

  func updateUIViewController(_ uiViewController: ScannerVC, context: Context) {}

  final class ScannerVC: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var handled = false

    override func viewDidLoad() {
      super.viewDidLoad()
      view.backgroundColor = .black
      guard let device = AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input) else { return }
      session.addInput(input)

      let output = AVCaptureMetadataOutput()
      guard session.canAddOutput(output) else { return }
      session.addOutput(output)
      output.setMetadataObjectsDelegate(self, queue: .main)
      output.metadataObjectTypes = [.qr]

      let preview = AVCaptureVideoPreviewLayer(session: session)
      preview.frame = view.layer.bounds
      preview.videoGravity = .resizeAspectFill
      view.layer.addSublayer(preview)

      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        self?.session.startRunning()
      }
    }

    override func viewWillDisappear(_ animated: Bool) {
      super.viewWillDisappear(animated)
      if session.isRunning { session.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
      guard !handled,
            let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
            let text = obj.stringValue else { return }
      handled = true
      session.stopRunning()
      UIImpactFeedbackGenerator(style: .medium).impactOccurred()
      onCode?(text)
    }
  }
}
