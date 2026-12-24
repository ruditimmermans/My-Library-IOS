import SwiftUI
import VisionKit
import AVFoundation

struct ScannerScreen: View {
    let kind: ScannerKind
    let onCancel: () -> Void
    let onResult: (String) -> Void

    @State private var readiness: ScannerReadiness?
    @State private var scannerError: String?
    @State private var attempt = 0

    var body: some View {
        Group {
            if let scannerError {
                failure(scannerError)
            } else if let readiness, readiness != .ready {
                failure(message(for: readiness))
            } else if readiness == .ready {
                Group {
                    switch kind {
                    case .barcode:
                        BarcodeScannerView(onCode: onResult, onError: { scannerError = $0 })
                    case .title:
                        BarcodeScannerView.TitleScannerView(onTitle: onResult, onError: { scannerError = $0 })
                    }
                }
                .ignoresSafeArea()
                .overlay(alignment: .bottom) {
                    VStack(spacing: 4) {
                        Text(kind == .title
                            ? AppLocalization.string("Tap the highlighted DVD title. You can edit it after scanning.")
                            : AppLocalization.string("Show the entire barcode in good light. Move closer or pinch to zoom."))
                        if kind == .title {
                            Text("Text is recognized on device. The selected title is sent to UPCMDB for search.")
                        }
                    }
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding()
                    .allowsHitTesting(false)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(kind == .title
            ? AppLocalization.string("Scan a title")
            : AppLocalization.string("Scan a barcode"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done", action: onCancel)
            }
        }
        .task(id: attempt) {
            let result = await ScannerReadiness.check(
                supported: DataScannerViewController.isSupported,
                requestAccess: { await AVCaptureDevice.requestAccess(for: .video) },
                available: { DataScannerViewController.isAvailable }
            )
            guard !Task.isCancelled else { return }
            readiness = result
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 16) {
            Text(message).multilineTextAlignment(.center)
            Button("Try again") {
                readiness = nil
                scannerError = nil
                attempt += 1
            }
        }
        .padding()
    }

    private func message(for readiness: ScannerReadiness) -> String {
        switch readiness {
        case .unsupported:
            return AppLocalization.string(kind == .title
                ? "Title scanning isn't supported on this device. Enter the title manually."
                : "Barcode scanning isn't supported on this device. Enter the DVD barcode manually.")
        case .denied:
            return AppLocalization.string("Camera access is denied. Allow it in Settings or enter the DVD details manually.")
        case .unavailable:
            return AppLocalization.string("The camera is unavailable. Try again or enter the DVD details manually.")
        case .ready:
            return ""
        }
    }
}

final class ScannerContainer: UIViewController {
    private let scanner: DataScannerViewController
    private let onError: (String) -> Void
    private var failed = false

    init(scanner: DataScannerViewController, onError: @escaping (String) -> Void) {
        self.scanner = scanner
        self.onError = onError
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(scanner)
        scanner.view.frame = view.bounds
        scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scanner.view)
        scanner.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !failed else { return }
        do {
            try scanner.startScanning()
        } catch {
            failed = true
            onError(AppLocalization.format("The camera couldn't start scanning. %@", error.localizedDescription))
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        scanner.stopScanning()
    }
}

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

        func makeUIViewController(context: Context) -> ScannerContainer {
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
            return ScannerContainer(scanner: scanner, onError: onError)
        }

        func updateUIViewController(_ controller: ScannerContainer, context: Context) {}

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

    func makeUIViewController(context: Context) -> ScannerContainer {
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
        return ScannerContainer(scanner: scanner, onError: onError)
    }

    func updateUIViewController(_ controller: ScannerContainer, context: Context) {}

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

        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            guard !hasFinished else { return }
            hasFinished = true
            dataScanner.stopScanning()
            onError(AppLocalization.string("The camera is unavailable. Try again or enter the DVD details manually."))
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
