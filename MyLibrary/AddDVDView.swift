import SwiftData
import SwiftUI
import VisionKit
import AVFoundation

struct AddDVDView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    var startsWithScanner: Bool

    @State private var dvdBarcodeCoverReference: String?
    @State private var dvdLookupStatus = ""
    @State private var title = ""
    @State private var director = ""
    @State private var barcode = ""
    @State private var dvdFormat = "DVD"
    @State private var runtimeMinutes = ""
    @State private var genre = ""
    @State private var notes = ""
    @State private var coverURL = ""
    @State private var year = ""
    @State private var isWatched = false
    @State private var isWishlisted: Bool
    @State private var isLookingUpDVD = false
    @State private var showsScanner = false
    @State private var showsTitleScanner = false
    @State private var titleQuery = ""
    @State private var titleResults: [DVDTitleResult] = []
    @State private var titleSearchStatus = ""
    @State private var isSearchingTitles = false
    @State private var errorMessage = ""
    @State private var showsError = false

    init(startsWithScanner: Bool = false, initiallyWishlisted: Bool = false) {
        self.startsWithScanner = startsWithScanner
        _isWishlisted = State(initialValue: initiallyWishlisted)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Find a DVD") {
                    TextField("Barcode / UPC (optional)", text: $barcode)
                        .keyboardType(.numbersAndPunctuation)

                    Button {
                        Task { await searchDVDByBarcode() }
                    } label: {
                        Label(isLookingUpDVD ? "Looking up..." : "Look up barcode", systemImage: "barcode.viewfinder")
                    }
                    .disabled(isLookingUpDVD || isSearchingTitles || barcode.isEmpty)

                    if isLookingUpDVD {
                        ProgressView("Contacting metadata services...")
                    }
                    if !dvdLookupStatus.isEmpty {
                        Text(dvdLookupStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        openScanner()
                    } label: {
                        Label("Scan DVD barcode", systemImage: "barcode.viewfinder")
                    }
                    .disabled(isSearchingTitles || isLookingUpDVD)
                }

                Section("Find by title") {
                    Button {
                        Task { await openTitleScanner() }
                    } label: {
                        Label("Scan DVD title", systemImage: "text.viewfinder")
                    }
                    .disabled(isSearchingTitles || isLookingUpDVD)
                    Text("Text is recognized on device. The selected title is sent to UPCMDB for search.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Title to search", text: Binding(
                        get: { titleQuery },
                        set: { updateTitleQuery($0) }
                    ))
                    Button("Search UPCMDB") {
                        Task { await searchTitles() }
                    }
                    .disabled(isSearchingTitles || isLookingUpDVD || titleQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Search Amazon in browser") {
                        openAmazonSearch()
                    }
                    .disabled(titleQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Text("This sends the title to Amazon. Return to this app to save manually or use UPCMDB.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Use title for manual entry") {
                        title = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        titleResults = []
                        titleSearchStatus = AppLocalization.string("Review all DVD details, then save.")
                    }
                    .disabled(isSearchingTitles || isLookingUpDVD || titleQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if isSearchingTitles {
                        ProgressView("Searching UPCMDB...")
                    }
                    if !titleSearchStatus.isEmpty {
                        Text(titleSearchStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !titleResults.isEmpty {
                        Text("Choose a possible match, then review all details before saving. Existing barcode and cover are kept; verify they belong to this edition.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(titleResults.indices, id: \.self) { index in
                            let result = titleResults[index]
                            Button {
                                selectTitleResult(result)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(result.title)
                                    Text(titleResultDetails(result))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section("DVD details") {
                    TextField("Title (required)", text: $title)

                    TextField("Director", text: $director)
                    Picker("Disc format", selection: $dvdFormat) {
                        Text("DVD").tag("DVD")
                        Text("Blu-ray").tag("Blu-ray")
                        Text("4K UHD").tag("4K UHD")
                    }
                    TextField("Runtime (minutes)", text: $runtimeMinutes)
                        .keyboardType(.numberPad)

                    TextField("Genre", text: $genre)
                    TextField("Release year", text: $year)
                        .keyboardType(.numberPad)
                    TextField("Cover image URL", text: $coverURL)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    if !coverURL.isEmpty || dvdBarcodeCoverReference != nil {
                        CoverArtworkView(
                            coverReference: dvdBarcodeCoverReference ?? coverURL,
                            width: 84,
                            height: 116
                        )
                    }
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                Section("Progress and wishlist") {
                    Toggle("Add to wishlist", isOn: $isWishlisted)
                    if !isWishlisted {
                        Toggle("I've watched this DVD", isOn: $isWatched)
                    }
                }
            }
            .navigationTitle("Add to collection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveMedia() }
                        .disabled(isSearchingTitles || isLookingUpDVD || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .sheet(isPresented: $showsTitleScanner) {
                NavigationStack {
                    BarcodeScannerView.TitleScannerView(
                        onTitle: { recognized in
                            showsTitleScanner = false
                            updateTitleQuery(recognized)
                            Task { await searchTitles() }
                        },
                        onError: { message in
                            showsTitleScanner = false
                            showError(message)
                        }
                    )
                    .ignoresSafeArea()
                    .overlay(alignment: .bottom) {
                        Text("Tap the highlighted DVD title. You can edit it after scanning.")
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .padding(12)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                            .padding()
                            .allowsHitTesting(false)
                    }
                    .navigationTitle("Scan a title")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showsTitleScanner = false }
                        }
                    }
                }
            }
            .sheet(isPresented: $showsScanner) {
                NavigationStack {
                    BarcodeScannerView(
                        onCode: { code in
                            showsScanner = false
                            barcode = code
                            Task { await searchDVDByBarcode(code) }
                        },
                        onError: { message in
                            showsScanner = false
                            showError(message)
                        }
                    )
                    .ignoresSafeArea()
                    .overlay(alignment: .bottom) {
                        Text("Show the entire barcode in good light. Move closer or pinch to zoom.")
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .padding(12)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                            .padding()
                            .allowsHitTesting(false)
                    }
                    .navigationTitle("Scan a barcode")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showsScanner = false }
                        }
                    }
                }
            }
            .alert("Unable to find or scan this item", isPresented: $showsError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
            .task {
                if startsWithScanner {
                    openScanner()
                }
            }
            .onChange(of: coverURL) {
                dvdBarcodeCoverReference = nil
            }
            .onChange(of: barcode) {
                dvdBarcodeCoverReference = nil
            }
        }
    }

    private func updateTitleQuery(_ query: String) {
        titleQuery = query
        titleResults = []
        titleSearchStatus = ""
    }

    private func openAmazonSearch() {
        guard let url = AmazonTitleSearch.url(title: titleQuery, region: Locale.current.region?.identifier) else {
            showError(AppLocalization.string("Enter a title before opening Amazon search."))
            return
        }
        openURL(url) { accepted in
            if !accepted {
                showError(AppLocalization.string("Amazon search could not be opened. Try again or enter the DVD details manually."))
            }
        }
    }

    @MainActor
    private func openTitleScanner() async {
        guard DataScannerViewController.isSupported else {
            showError(AppLocalization.string("Title scanning isn't supported on this device. Enter the title manually."))
            return
        }
        let authorized = await AVCaptureDevice.requestAccess(for: .video)
        guard authorized else {
            showError(AppLocalization.string("Camera access is denied. Allow it in Settings or enter the title manually."))
            return
        }
        guard DataScannerViewController.isAvailable else {
            showError(AppLocalization.string("The camera is unavailable. Try again or enter the title manually."))
            return
        }
        showsTitleScanner = true
    }

    @MainActor
    private func searchTitles() async {
        let query = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isSearchingTitles else { return }
        titleResults = []
        isSearchingTitles = true
        titleSearchStatus = ""
        defer { isSearchingTitles = false }
        do {
            guard let key = try UPCMDBKeychain.read() else {
                titleSearchStatus = AppLocalization.string("Add a UPCMDB API key in About to search titles, or enter DVD details manually.")
                return
            }
            let results = try await UPCMDBService().search(title: query, key: key)
            guard titleQuery.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            titleResults = results
            if results.isEmpty {
                titleSearchStatus = AppLocalization.string("No matching titles found. Edit the search or enter DVD details manually.")
            }
        } catch is CancellationError {
            return
        } catch {
            guard titleQuery.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            let message = error is URLError
                ? AppLocalization.string("The network is unavailable or UPCMDB could not be reached.")
                : error.localizedDescription
            titleSearchStatus = AppLocalization.format("Title search failed: %@ You can retry or enter DVD details manually.", message)
        }
    }

    private func titleResultDetails(_ result: DVDTitleResult) -> String {
        let details = [result.year.map { String($0) }, result.format, result.edition]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return details.isEmpty ? AppLocalization.string("Edition details unavailable") : details.joined(separator: " · ")
    }

    private func selectTitleResult(_ result: DVDTitleResult) {
        title = result.title
        if let resultYear = result.year { year = String(resultYear) }
        if let format = result.format?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
           let mapped = ["dvd": "DVD", "blu-ray": "Blu-ray", "4k uhd": "4K UHD", "4k": "4K UHD", "uhd": "4K UHD"][format] {
            dvdFormat = mapped
        }
        if notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let edition = result.edition {
            notes = edition
        }
        titleResults = []
        titleSearchStatus = AppLocalization.string("Match selected. Verify the edition and all DVD details, then save.")
    }

    private func openScanner() {
        guard DataScannerViewController.isSupported else {
            showError(AppLocalization.string(
                "Barcode scanning isn't supported on this device. Enter the DVD barcode manually."
            ))
            return
        }
        showsScanner = true
    }

    @MainActor
    private func searchDVDByBarcode(_ scannedBarcode: String? = nil) async {
        let capturedBarcode = scannedBarcode ?? barcode
        let normalizedBarcode: String
        do {
            normalizedBarcode = try DVDLookupService.normalizeBarcode(capturedBarcode)
            barcode = normalizedBarcode
        } catch {
            dvdLookupStatus = AppLocalization.format(
                "Barcode lookup failed: %@. The scanned code is kept; enter the DVD details manually and save.",
                error.localizedDescription
            )
            return
        }

        isLookingUpDVD = true
        dvdLookupStatus = AppLocalization.string("Looking up UPC/EAN in the product catalog...")
        defer { isLookingUpDVD = false }

        do {
            let product = try await lookupProduct(normalizedBarcode)
            title = product.title
            if let foundYear = product.year { year = String(foundYear) }
            if let foundFormat = product.format { dvdFormat = foundFormat }
            if notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                var details: [String] = []
                if let edition = product.edition?.trimmingCharacters(in: .whitespacesAndNewlines), !edition.isEmpty {
                    details.append(edition)
                }
                if let imdbID = product.imdbID?.trimmingCharacters(in: .whitespacesAndNewlines), !imdbID.isEmpty {
                    details.append("IMDb: \(imdbID)")
                }
                notes = details.joined(separator: "\n")
            }
            var coverWarning: String?
            switch try await CoverDownload.firstAvailable(from: product.artworkURLs, download: CoverImageStore.download) {
            case let .downloaded(reference):
                dvdBarcodeCoverReference = reference
            case .missing:
                coverWarning = AppLocalization.string("The product catalog did not provide a usable DVD cover.")
            case let .failed(message):
                coverWarning = message
            }

            if product.exactBarcodeMatch && product.resultCount == 1 {
                if try containsDVD(withBarcode: normalizedBarcode) {
                    dvdLookupStatus = AppLocalization.string(
                        "This UPC/EAN is already in your library or wishlist. Review the details before saving another copy."
                    )
                    appendCoverWarning(coverWarning)
                } else if coverWarning == nil {
                    saveMedia()
                } else {
                    dvdLookupStatus = AppLocalization.string(
                        "Product found. Review the DVD details before saving."
                    )
                    appendCoverWarning(coverWarning)
                }
                return
            }

            dvdLookupStatus = AppLocalization.string(
                "The barcode result was not one exact product match. Review the details before saving."
            )
            appendCoverWarning(coverWarning)
        } catch is CancellationError {
            return
        } catch {
            dvdLookupStatus = AppLocalization.format(
                "Barcode lookup failed: %@. The scanned code is kept; enter the DVD details manually and save.",
                error.localizedDescription
            )
        }
    }

    private func lookupProduct(_ barcode: String) async throws -> DVDBarcodeProduct {
        var firstError: Error?
        do {
            let product = try await DVDLookupService().searchByBarcode(barcode)
            if product.exactBarcodeMatch && product.resultCount == 1 { return product }
            firstError = DVDLookupError.barcodeNotFound
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            firstError = error
        }

        guard let key = try UPCMDBKeychain.read(),
              UPCMDBService.validBarcode(barcode) != nil else {
            throw firstError ?? DVDLookupError.barcodeNotFound
        }
        return try await UPCMDBService().lookup(barcode: barcode, key: key)
    }

    @MainActor
    private func containsDVD(withBarcode barcode: String) throws -> Bool {
        guard let canonicalBarcode = DVDLookupService.canonicalBarcode(barcode) else { return false }
        return try modelContext.fetch(FetchDescriptor<Book>()).contains { item in
            guard item.mediaType == .dvd, let existingBarcode = item.barcode else {
                return false
            }
            return DVDLookupService.canonicalBarcode(existingBarcode) == canonicalBarcode
        }
    }

    private func appendCoverWarning(_ warning: String?) {
        guard let warning else { return }
        dvdLookupStatus += "\n" + AppLocalization.format(
            "DVD cover unavailable: %@ The current cover was kept.",
            warning
        )
    }

    private func saveMedia() {
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty else { return }
        modelContext.insert(Book(
            title: cleanedTitle,
            mediaType: .dvd,
            director: director.trimmingCharacters(in: .whitespacesAndNewlines),
            barcode: barcode.trimmingCharacters(in: .whitespacesAndNewlines),
            dvdFormat: dvdFormat,
            runtimeMinutes: Int(runtimeMinutes),
            genre: genre.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes,
            coverURL: dvdBarcodeCoverReference ?? coverURL.trimmingCharacters(in: .whitespacesAndNewlines),
            publishedYear: Int(year),
            isWatched: !isWishlisted && isWatched,
            isWishlisted: isWishlisted
        ))
        dismiss()
    }

    private func showError(_ message: String) {
        errorMessage = message
        showsError = true
    }
}
