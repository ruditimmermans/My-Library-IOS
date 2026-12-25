import SwiftData
import SwiftUI
import UIKit
import PhotosUI
import AVFoundation

struct AddDVDView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    private let editingID: UUID?
    private let originalFields: DVDFields?
    @State private var coverSuggestions: CoverSuggestions?
    @State private var suggestionTitle = ""
    @State private var suggestionBarcode = ""
    @State private var suggestionFormat = ""
    @State private var suggestionYear = ""
    @State private var suggestionGeneration = UUID()
    @State private var coverPreview: CoverImageStore.DownloadedImage?
    @State private var selectedCover: CoverImageStore.DownloadedImage?
    @State private var photoItem: PhotosPickerItem?
    @State private var photoGeneration = UUID()
    @State private var isLoadingPhoto = false
    @State private var showsCamera = false
    @State private var cameraResult: Result<UIImage, CoverImageError>?
    @State private var coverPreviewIndex: Int?
    @State private var isLoadingCover = false
    @State private var coverStatus = ""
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
    @State private var activeScanner: ScannerKind?
    @State private var titleQuery = ""
    @State private var titleResults: [DVDTitleResult] = []
    @State private var titleSearchStatus = ""
    @State private var isSearchingTitles = false
    @State private var errorMessage = ""
    @State private var showsError = false

    init(entry: AddDVDEntry = .manual, initiallyWishlisted: Bool = false) {
        editingID = nil
        originalFields = nil
        _activeScanner = State(initialValue: entry.scanner)
        _isWishlisted = State(initialValue: initiallyWishlisted)
    }

    init(editing item: Book) {
        let fields = DVDFields(item: item)
        editingID = item.id
        originalFields = fields
        _title = State(initialValue: fields.title)
        _director = State(initialValue: fields.director)
        _barcode = State(initialValue: fields.barcode)
        _dvdFormat = State(initialValue: fields.dvdFormat)
        _runtimeMinutes = State(initialValue: fields.runtimeMinutes)
        _genre = State(initialValue: fields.genre)
        _notes = State(initialValue: fields.notes)
        _coverURL = State(initialValue: fields.coverURL)
        _year = State(initialValue: fields.year)
        _isWatched = State(initialValue: fields.isWatched)
        _isWishlisted = State(initialValue: fields.isWishlisted)
    }

    var body: some View {
        NavigationStack {
            if let scanner = activeScanner {
                ScannerScreen(
                    kind: scanner,
                    onCancel: { activeScanner = nil },
                    onResult: { result in
                        activeScanner = nil
                        switch scanner {
                        case .barcode:
                            barcode = result
                            Task { await searchDVDByBarcode(result) }
                        case .title:
                            updateTitleQuery(result)
                            Task { await searchTitles() }
                        }
                    }
                )
            } else {
                addForm
            }
        }
        .onChange(of: barcode) {
            invalidateSuggestionsIfNeeded()
        }
        .onChange(of: title) {
            invalidateSuggestionsIfNeeded()
        }
        .onChange(of: dvdFormat) {
            invalidateSuggestionsIfNeeded()
        }
        .onChange(of: year) {
            invalidateSuggestionsIfNeeded()
        }
        .onChange(of: photoItem) {
            guard let item = photoItem else { return }
            let generation = UUID()
            photoGeneration = generation
            isLoadingPhoto = true
            Task { await loadPhoto(item, generation: generation) }
        }
        .fullScreenCover(isPresented: $showsCamera, onDismiss: applyCameraResult) {
            CoverCameraScreen(
                onCancel: { showsCamera = false },
                onResult: { result in
                    cameraResult = result
                    showsCamera = false
                }
            )
        }
    }

    private var addForm: some View {
        Form {
                Section("Find a DVD") {
                    TextField("Barcode / UPC (optional)", text: $barcode)
                        .keyboardType(.numbersAndPunctuation)
                        .disabled(isLookingUpDVD)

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
                        activeScanner = .barcode
                    } label: {
                        Label("Scan DVD barcode", systemImage: "barcode.viewfinder")
                    }
                    .disabled(isSearchingTitles || isLookingUpDVD)
                }

                Section("Find by title") {
                    Button {
                        activeScanner = .title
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
                    Button("Search Prime Video") {
                        openPrimeVideoSearch()
                    }
                    .disabled(titleQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Text("This sends the title to Prime Video. Return to this app to save manually or use UPCMDB.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Use title for manual entry") {
                        clearCoverSuggestions()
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
                        if !["DVD", "Blu-ray", "4K UHD"].contains(dvdFormat) {
                            Text(dvdFormat).tag(dvdFormat)
                        }
                        Text("DVD").tag("DVD")
                        Text("Blu-ray").tag("Blu-ray")
                        Text("4K UHD").tag("4K UHD")
                    }
                    TextField("Runtime (minutes)", text: $runtimeMinutes)
                        .keyboardType(.numberPad)

                    TextField("Genre", text: $genre)
                    TextField("Release year", text: $year)
                        .keyboardType(.numberPad)
                    TextField("Cover image URL", text: Binding(
                        get: { coverURL },
                        set: {
                            coverURL = $0
                            selectedCover = nil
                            photoGeneration = UUID()
                        }
                    ))
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Choose cover from Photos", systemImage: "photo")
                    }
                    .disabled(isLoadingPhoto || isLoadingCover || isLookingUpDVD || isSearchingTitles)
                    Button {
                        cameraResult = nil
                        showsCamera = true
                    } label: {
                        Label("Take cover photo", systemImage: "camera")
                    }
                    .disabled(isLoadingPhoto || isLoadingCover || isLookingUpDVD || isSearchingTitles)
                    Text("Choose an image you have rights to use. Prime Video artwork is not imported automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if isLoadingPhoto {
                        ProgressView("Loading selected image...")
                    }
                    if selectedCover != nil || !coverURL.isEmpty {
                        Button("Remove cover", role: .destructive) {
                            photoGeneration = UUID()
                            selectedCover = nil
                            coverURL = ""
                        }
                    }
                    if let selectedCover, let image = UIImage(data: selectedCover.data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 84, height: 116)
                        Text("Selected cover: check it matches your DVD. It will replace the URL above when saved.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if !coverURL.isEmpty {
                        CoverArtworkView(
                            coverReference: coverURL,
                            width: 84,
                            height: 116
                        )
                    }
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let suggestions = coverSuggestions, !suggestions.urls.isEmpty {
                    Section("Suggested covers") {
                        Text("Preview each image and choose the cover matching your DVD edition. Provider artwork may be incorrect.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(suggestions.urls.indices, id: \.self) { index in
                            Button(AppLocalization.format("Preview cover %lld", Int64(index + 1))) {
                                Task { await previewCover(suggestions, index: index) }
                            }
                            .disabled(isLoadingCover || isLoadingPhoto)
                        }
                        if isLoadingCover {
                            ProgressView("Loading cover...")
                        }
                        if let preview = coverPreview, let image = UIImage(data: preview.data), let index = coverPreviewIndex {
                            Text(AppLocalization.format("Cover %lld preview", Int64(index + 1)))
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 126, height: 174)
                            Button("Use this cover") {
                                selectedCover = preview
                                coverStatus = AppLocalization.string("Cover selected. Save to keep it.")
                            }
                            .disabled(isLoadingPhoto)
                        }
                        if !coverStatus.isEmpty {
                            Text(coverStatus).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Progress and wishlist") {
                    Toggle("Add to wishlist", isOn: $isWishlisted)
                    if !isWishlisted {
                        Toggle("I've watched this DVD", isOn: $isWatched)
                    }
                }
            }
            .navigationTitle(Text(LocalizedStringKey(editingID == nil ? "Add to collection" : "Edit DVD")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveMedia() }
                        .disabled(isSearchingTitles || isLookingUpDVD || isLoadingCover || isLoadingPhoto || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Unable to complete that action", isPresented: $showsError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
    }

    private func updateTitleQuery(_ query: String) {
        titleQuery = query
        titleResults = []
        titleSearchStatus = ""
    }

    private func openPrimeVideoSearch() {
        guard let url = PrimeVideoTitleSearch.url(title: titleQuery) else {
            showError(AppLocalization.string("Enter a title before opening Prime Video search."))
            return
        }
        openURL(url) { accepted in
            if !accepted {
                showError(AppLocalization.string("Prime Video search could not be opened. Try again or enter the DVD details manually."))
            }
        }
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
        setCoverSuggestions(CoverSuggestions(titleResult: result))
        titleResults = []
        titleSearchStatus = result.artworkURLs.isEmpty
            ? AppLocalization.string("No suggested cover was provided. Keep the current cover or enter a cover image URL.")
            : AppLocalization.string("Match selected. Preview and choose a cover, then review the DVD details.")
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
            guard DVDLookupService.canonicalBarcode(barcode) == DVDLookupService.canonicalBarcode(normalizedBarcode) else { return }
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
            let suggestions = CoverSuggestions(product: product)
            setCoverSuggestions(suggestions)
            dvdLookupStatus = try containsDVD(withBarcode: normalizedBarcode)
                ? AppLocalization.string("This UPC/EAN is already in your library or wishlist. Review the details before saving another copy.")
                : AppLocalization.string("Product found. Review the DVD details before saving.")
            if suggestions.urls.isEmpty {
                dvdLookupStatus += "\n" + AppLocalization.string("No suggested cover was provided. Keep the current cover or enter a cover image URL.")
            } else {
                dvdLookupStatus += "\n" + AppLocalization.string("Preview and choose a cover matching your DVD edition before saving.")
            }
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
            guard item.id != editingID, item.mediaType == .dvd, let existingBarcode = item.barcode else {
                return false
            }
            return DVDLookupService.canonicalBarcode(existingBarcode) == canonicalBarcode
        }
    }

    private func setCoverSuggestions(_ suggestions: CoverSuggestions) {
        suggestionGeneration = UUID()
        suggestionTitle = title
        suggestionBarcode = barcode
        suggestionFormat = dvdFormat
        suggestionYear = year
        coverSuggestions = suggestions
        coverPreview = nil
        coverPreviewIndex = nil
        coverStatus = ""
    }

    private func invalidateSuggestionsIfNeeded() {
        guard coverSuggestions != nil,
              title != suggestionTitle || barcode != suggestionBarcode ||
              dvdFormat != suggestionFormat || year != suggestionYear else { return }
        clearCoverSuggestions()
    }

    private func clearCoverSuggestions() {
        suggestionGeneration = UUID()
        coverSuggestions = nil
        coverPreview = nil
        coverPreviewIndex = nil
        coverStatus = ""
    }

    @MainActor
    private func previewCover(_ suggestions: CoverSuggestions, index: Int) async {
        let generation = suggestionGeneration
        isLoadingCover = true
        coverPreview = nil
        coverPreviewIndex = nil
        coverStatus = ""
        defer { isLoadingCover = false }
        do {
            let image = try await suggestions.preview(at: index, fetch: CoverImageStore.fetch)
            guard generation == suggestionGeneration else { return }
            coverPreview = image
            coverPreviewIndex = index
        } catch is CancellationError {
            return
        } catch {
            guard generation == suggestionGeneration else { return }
            coverStatus = AppLocalization.format("Cover preview failed: %@ Try another cover or enter a cover image URL.", error.localizedDescription)
        }
    }

    @MainActor
    private func loadPhoto(_ item: PhotosPickerItem, generation: UUID) async {
        defer {
            isLoadingPhoto = false
            photoItem = nil
        }
        do {
            guard let image = try await item.loadTransferable(type: CoverImageStore.DownloadedImage.self) else {
                throw CoverImageError.invalidSelectedImage
            }
            guard photoGeneration == generation else { return }
            selectedCover = image
            coverStatus = AppLocalization.string("Cover selected. Save to keep it.")
        } catch is CancellationError {
            return
        } catch {
            guard photoGeneration == generation else { return }
            showError(AppLocalization.format("Could not load the selected image: %@", error.localizedDescription))
        }
    }

    private func applyCameraResult() {
        guard let result = cameraResult else { return }
        cameraResult = nil
        do {
            let image = try result.get()
            guard let data = image.jpegData(compressionQuality: 0.9) else {
                throw CoverImageError.invalidSelectedImage
            }
            let cover = try CoverImageStore.selectedImage(from: data)
            photoGeneration = UUID()
            selectedCover = cover
            coverStatus = AppLocalization.string("Cover selected. Save to keep it.")
        } catch {
            showError(AppLocalization.format("Could not use the cover photo: %@", error.localizedDescription))
        }
    }

    @MainActor
    private func saveMedia() {
        do {
            try CoverSaveTransaction.save(selectedCover, existing: coverURL,
                                          store: CoverImageStore.store, remove: CoverImageStore.remove) { reference in
                let fields = DVDFields(
                    title: title, director: director, barcode: barcode, dvdFormat: dvdFormat,
                    runtimeMinutes: runtimeMinutes, genre: genre, notes: notes,
                    coverURL: reference, year: year,
                    isWatched: isWatched, isWishlisted: isWishlisted
                )
                try DVDRecordEditor.save(fields, original: originalFields, editingID: editingID,
                                         container: modelContext.container)
            }

            private struct CoverCameraScreen: View {
                let onCancel: () -> Void
                let onResult: (Result<UIImage, CoverImageError>) -> Void
                @State private var readiness: ScannerReadiness?

                var body: some View {
                    Group {
                        if readiness == .ready {
                            CoverCameraPicker(onCancel: onCancel, onResult: onResult)
                                .ignoresSafeArea()
                        } else {
                            NavigationStack {
                                Group {
                                    if let readiness {
                                        Text(AppLocalization.string(readiness == .denied
                                             ? "Camera access is denied. Allow it in Settings to take a cover photo."
                                             : "The camera is unavailable. Choose a cover from Photos instead."))
                                            .multilineTextAlignment(.center)
                                            .padding()
                                    } else {
                                        ProgressView()
                                    }
                                }
                                .navigationTitle("Take cover photo")
                                .navigationBarTitleDisplayMode(.inline)
                                .toolbar {
                                    ToolbarItem(placement: .cancellationAction) {
                                        Button("Cancel", action: onCancel)
                                    }
                                }
                            }
                        }
                    }
                    .task {
                        let result = await ScannerReadiness.check(
                            supported: UIImagePickerController.isSourceTypeAvailable(.camera),
                            requestAccess: { await AVCaptureDevice.requestAccess(for: .video) },
                            available: { UIImagePickerController.isSourceTypeAvailable(.camera) }
                        )
                        guard !Task.isCancelled else { return }
                        readiness = result
                    }
                }
            }

            private struct CoverCameraPicker: UIViewControllerRepresentable {
                let onCancel: () -> Void
                let onResult: (Result<UIImage, CoverImageError>) -> Void

                func makeCoordinator() -> Coordinator {
                    Coordinator(onCancel: onCancel, onResult: onResult)
                }

                func makeUIViewController(context: Context) -> UIImagePickerController {
                    let picker = UIImagePickerController()
                    picker.sourceType = .camera
                    picker.delegate = context.coordinator
                    return picker
                }

                func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

                final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
                    let onCancel: () -> Void
                    let onResult: (Result<UIImage, CoverImageError>) -> Void

                    init(onCancel: @escaping () -> Void, onResult: @escaping (Result<UIImage, CoverImageError>) -> Void) {
                        self.onCancel = onCancel
                        self.onResult = onResult
                    }

                    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
                        onCancel()
                    }

                    func imagePickerController(_ picker: UIImagePickerController,
                                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
                        guard let image = info[.originalImage] as? UIImage else {
                            onResult(.failure(.invalidSelectedImage))
                            return
                        }
                        onResult(.success(image))
                    }
                }
            }
            dismiss()
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func showError(_ message: String) {
        errorMessage = message
        showsError = true
    }
}
