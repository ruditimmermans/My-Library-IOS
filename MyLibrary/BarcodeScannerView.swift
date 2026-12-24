import SwiftUI
import VisionKit

struct BarcodeScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    var onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode, onError: onError)
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [
                .barcode(symbologies: [.ean13, .ean8, .upce, .code128])
            ],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        do {
            try scanner.startScanning()
        } catch {
            onError(AppLocalization.format("The camera couldn't start scanning. %@", error.localizedDescription))
        }
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onCode: (String) -> Void
        private let onError: (String) -> Void

        init(onCode: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
            self.onCode = onCode
            self.onError = onError
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            guard let barcode = addedItems.compactMap({ item -> RecognizedItem.Barcode? in
                guard case let .barcode(barcode) = item else { return nil }
                return barcode
            }).first else { return }
            dataScanner.stopScanning()
            if barcode.observation.symbology == .upce {
                onError(AppLocalization.string("UPC-E barcodes cannot be looked up safely yet. Enter the full UPC-A barcode or add the DVD manually."))
                return
            }
            guard let code = barcode.payloadStringValue else {
                onError(AppLocalization.string("The barcode could not be read. Try scanning again or enter it manually."))
                return
            }
            onCode(code)
        }
    }
}
