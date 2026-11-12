import SwiftUI
import TouchpaneLogic
import VisionKit

/// The camera, looking for the Mac's pairing QR code. Calls back once with the first valid invite.
struct ScannerView: UIViewControllerRepresentable {
    let onInvite: (PairingInvite) -> Void

    static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .fast,
                                                isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onInvite: onInvite) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onInvite: (PairingInvite) -> Void
        private var done = false
        init(onInvite: @escaping (PairingInvite) -> Void) { self.onInvite = onInvite }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in items {
                guard case let .barcode(code) = item, let text = code.payloadStringValue,
                      let invite = PairingInvite.parse(text, now: Date().timeIntervalSince1970) else { continue }
                done = true
                scanner.stopScanning()
                onInvite(invite)
                return
            }
        }
    }
}
