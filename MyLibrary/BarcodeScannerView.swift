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
            qualityLevel: .accurate,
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
        private var hasFinished = false

        init(onCode: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
            self.onCode = onCode
            self.onError = onError
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            process(addedItems, scanner: dataScanner)
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            didUpdate updatedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            process(updatedItems, scanner: dataScanner)
        }

        private func process(_ items: [RecognizedItem], scanner: DataScannerViewController) {
            guard !hasFinished,
                  let barcode = items.compactMap({ item -> RecognizedItem.Barcode? in
                guard case let .barcode(barcode) = item else { return nil }
                return barcode.payloadStringValue == nil ? nil : barcode
            }).first else { return }
            guard let code = barcode.payloadStringValue else { return }
            hasFinished = true
            scanner.stopScanning()
            if barcode.observation.symbology == .upce {
                guard let expanded = DVDLookupService.expandedUPCE(code) else {
                    onError(AppLocalization.string("The UPC-E barcode could not be converted safely. Enter the full UPC-A barcode or add the item manually."))
                    return
                }
                onCode(expanded)
                return
            }
            onCode(code)
        }
    }
}
