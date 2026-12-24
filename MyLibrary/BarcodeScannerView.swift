import SwiftUI
import VisionKit

struct BarcodeScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    var onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode, onError: onError)
    }

    struct TitleScannerView: UIViewControllerRepresentable {
        var onTitle: (String) -> Void
        var onError: (String) -> Void

        func makeCoordinator() -> Coordinator {
            Coordinator(onTitle: onTitle, onError: onError)
        }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(
                recognizedDataTypes: [.text()],
                qualityLevel: .accurate,
                recognizesMultipleItems: true,
                isHighFrameRateTrackingEnabled: false,
                isPinchToZoomEnabled: true,
                isGuidanceEnabled: true,
                isHighlightingEnabled: true
            )
            scanner.delegate = context.coordinator
            do {
                try scanner.startScanning()
            } catch {
                DispatchQueue.main.async {
                    onError(AppLocalization.string("The camera could not start. Check camera access in Settings or enter the title manually."))
                }
            }
            return scanner
        }

        func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

        static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
            controller.stopScanning()
        }

        final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            private let onTitle: (String) -> Void
            private let onError: (String) -> Void
            private var hasFinished = false

            init(onTitle: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
                self.onTitle = onTitle
                self.onError = onError
            }

            func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: RecognizedItem) {
                guard !hasFinished, case let .text(text) = item else { return }
                let title = text.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return }
                hasFinished = true
                dataScanner.stopScanning()
                onTitle(title)
            }

            func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
                guard !hasFinished else { return }
                hasFinished = true
                dataScanner.stopScanning()
                onError(AppLocalization.string("The camera became unavailable. Check camera access in Settings or enter the title manually."))
            }
        }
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
