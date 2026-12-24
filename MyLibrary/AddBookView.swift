import SwiftData
import SwiftUI
import VisionKit

struct AddMediaView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    var startsWithScanner: Bool

    @State private var mediaType: MediaType = .book
    @State private var lookupQuery = ""
    @State private var dvdLookupQuery = ""
    @State private var googleBooksAPIKey = ""
    @State private var tmdbToken = ""
    @State private var dvdMatches: [DVDSearchResult] = []
    @State private var dvdBarcodeCoverReference: String?
    @State private var bookLookupStatus = ""
    @State private var dvdLookupStatus = ""
    @State private var title = ""
    @State private var author = ""
    @State private var director = ""
    @State private var isbn = ""
    @State private var barcode = ""
    @State private var dvdFormat = "DVD"
    @State private var runtimeMinutes = ""
    @State private var genre = ""
    @State private var notes = ""
    @State private var coverURL = ""
    @State private var year = ""
    @State private var isRead = false
    @State private var isWatched = false
    @State private var isWishlisted: Bool
    @State private var isLookingUp = false
    @State private var isLookingUpDVD = false
    @State private var showsScanner = false
    @State private var scannedCodeForTypeChoice: String?
    @State private var errorMessage = ""
    @State private var showsError = false

    init(startsWithScanner: Bool = false, initiallyWishlisted: Bool = false) {
        self.startsWithScanner = startsWithScanner
        _isWishlisted = State(initialValue: initiallyWishlisted)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Media type") {
                    Picker("Add", selection: $mediaType) {
                        ForEach(MediaType.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(mediaType == .book ? "Find a book" : "Find a DVD") {
                    if mediaType == .book {
                        TextField("Title, keyword, or ISBN", text: $lookupQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { Task { await lookupBook() } }

                        Button {
                            Task { await lookupBook() }
                        } label: {
                            Label(isLookingUp ? "Searching..." : "Look up book", systemImage: "magnifyingglass")
                        }
                        .disabled(isLookingUp)
                        SecureField("Google Books API key", text: $googleBooksAPIKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if let googleAPIKeyURL = URL(string: "https://console.cloud.google.com/apis/credentials") {
                            Link("Create a Google Books API key", destination: googleAPIKeyURL)
                        }
                        Text("Saved in this device's Keychain. Required for Google Books; Open Library and data.bn work without it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !googleBooksAPIKey.isEmpty {
                            Button("Forget saved Google Books API key", role: .destructive) {
                                forgetGoogleBooksAPIKey()
                            }
                        }
                        if !bookLookupStatus.isEmpty {
                            Text(bookLookupStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if mediaType == .dvd {
                        TextField("DVD title or keywords", text: $dvdLookupQuery)
                            .textInputAutocapitalization(.words)
                            .onSubmit { Task { await searchDVDByTitle() } }

                        Button {
                            Task { await searchDVDByTitle() }
                        } label: {
                            Label(isLookingUpDVD ? "Searching..." : "Search DVD metadata", systemImage: "magnifyingglass")
                        }
                        .disabled(isLookingUpDVD)

                        TextField("Barcode / UPC (optional)", text: $barcode)
                            .keyboardType(.numbersAndPunctuation)

                        Button {
                            Task { await searchDVDByBarcode() }
                        } label: {
                            Label(isLookingUpDVD ? "Looking up..." : "Look up barcode", systemImage: "barcode.viewfinder")
                        }
                        .disabled(isLookingUpDVD || barcode.isEmpty)

                        SecureField("TMDB API Read Access Token", text: $tmdbToken)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if let tokenURL = URL(string: "https://www.themoviedb.org/settings/api") {
                            Link("Get a TMDB API token", destination: tokenURL)
                        }
                        Text("Saved in this device's Keychain. Required for DVD metadata.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !tmdbToken.isEmpty {
                            Button("Forget saved TMDB token", role: .destructive) {
                                forgetTMDBToken()
                            }
                        }
                        if isLookingUpDVD {
                            ProgressView("Contacting metadata services...")
                        }
                        if !dvdLookupStatus.isEmpty {
                            Text(dvdLookupStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !dvdMatches.isEmpty {
                            ForEach(dvdMatches) { match in
                                DVDMatchRow(match: match) {
                                    Task { await selectDVDMatch(match) }
                                }
                                .disabled(isLookingUpDVD)
                            }
                        }
                    }

                    if mediaType == .book {
                        Button {
                            openScanner()
                        } label: {
                            Label("Scan ISBN barcode", systemImage: "barcode.viewfinder")
                        }
                    } else {
                        Button {
                            openScanner()
                        } label: {
                            Label("Scan DVD barcode", systemImage: "barcode.viewfinder")
                        }
                    }
                }

                Section(mediaType == .book ? "Book details" : "DVD details") {
                    TextField("Title (required)", text: $title)

                    if mediaType == .book {
                        TextField("Author", text: $author)
                        TextField("ISBN", text: $isbn)
                            .keyboardType(.numbersAndPunctuation)
                    } else {
                        TextField("Director", text: $director)
                        Picker("Disc format", selection: $dvdFormat) {
                            Text("DVD").tag("DVD")
                            Text("Blu-ray").tag("Blu-ray")
                            Text("4K UHD").tag("4K UHD")
                        }
                        TextField("Runtime (minutes)", text: $runtimeMinutes)
                            .keyboardType(.numberPad)
                    }

                    TextField("Genre", text: $genre)
                    TextField(mediaType == .book ? "Publication year" : "Release year", text: $year)
                        .keyboardType(.numberPad)
                    TextField("Cover image URL", text: $coverURL)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    if mediaType == .dvd && (!coverURL.isEmpty || dvdBarcodeCoverReference != nil) {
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
                        if mediaType == .book {
                            Toggle("I've read this book", isOn: $isRead)
                        } else {
                            Toggle("I've watched this DVD", isOn: $isWatched)
                        }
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
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .sheet(isPresented: $showsScanner) {
                NavigationStack {
                    BarcodeScannerView(
                        onCode: { code in
                            showsScanner = false
                            if startsWithScanner {
                                scannedCodeForTypeChoice = code
                            } else if mediaType == .book {
                                isbn = code
                                lookupQuery = code
                                Task { await lookupBook() }
                            } else {
                                barcode = code
                                Task { await searchDVDByBarcode(code) }
                            }
                        },
                        onError: { message in
                            showsScanner = false
                            showError(message)
                        }
                    )
                    .ignoresSafeArea()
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
            .confirmationDialog(
                "Choose the item type for this barcode",
                isPresented: Binding(
                    get: { scannedCodeForTypeChoice != nil },
                    set: { if !$0 { scannedCodeForTypeChoice = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Book (ISBN)") {
                    guard let code = scannedCodeForTypeChoice else { return }
                    scannedCodeForTypeChoice = nil
                    mediaType = .book
                    isbn = code
                    lookupQuery = code
                    Task { await lookupBook() }
                }
                Button("DVD (UPC/EAN)") {
                    guard let code = scannedCodeForTypeChoice else { return }
                    scannedCodeForTypeChoice = nil
                    mediaType = .dvd
                    barcode = code
                    Task { await searchDVDByBarcode(code) }
                }
                Button("Cancel", role: .cancel) {
                    scannedCodeForTypeChoice = nil
                }
            }
            .task {
                do {
                    googleBooksAPIKey = try GoogleBooksCredentialStore.load() ?? ""
                } catch {
                    showError(error.localizedDescription)
                }
                do {
                    tmdbToken = try TMDBCredentialStore.load() ?? ""
                } catch {
                    showError(error.localizedDescription)
                }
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

    @MainActor
    private func lookupBook() async {
        isLookingUp = true
        defer { isLookingUp = false }
        do {
            let apiKey = googleBooksAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !apiKey.isEmpty {
                try GoogleBooksCredentialStore.save(apiKey)
            }
            let result = try await BookLookupService(apiKey: apiKey).search(lookupQuery)
            title = result.title
            author = result.author
            isbn = result.isbn
            genre = result.genre
            notes = result.notes
            coverURL = result.coverURL
            year = result.publishedYear.map(String.init) ?? ""
            if result.exactISBNMatch && result.resultCount == 1,
               let normalizedISBN = BookLookupService.normalizedISBN(lookupQuery) {
                if try containsBook(withISBN: normalizedISBN) {
                    bookLookupStatus = AppLocalization.string(
                        "This ISBN is already in your library or wishlist. Review the details before saving another copy."
                    )
                } else {
                    saveMedia()
                    return
                }
            } else if result.resultCount > 1 {
                bookLookupStatus = AppLocalization.format(
                    "Book catalogs returned %lld results or conflicting matches. Review the selected details before saving.",
                    Int64(result.resultCount)
                )
            } else if BookLookupService.normalizedISBN(lookupQuery) != nil {
                bookLookupStatus = AppLocalization.string(
                    "The returned book did not have one exact ISBN match. Review the details before saving."
                )
            } else {
                bookLookupStatus = AppLocalization.string("Book details found. Review and edit before saving.")
            }
            if !result.providerWarnings.isEmpty {
                bookLookupStatus += "\n" + AppLocalization.format(
                    "Some book sources failed: %@ Results from other sources are shown.",
                    result.providerWarnings.joined(separator: " ")
                )
            }
        } catch is CancellationError {
            return
        } catch {
            showError(error.localizedDescription)
        }
    }

    @MainActor
    private func forgetGoogleBooksAPIKey() {
        do {
            try GoogleBooksCredentialStore.delete()
            googleBooksAPIKey = ""
            bookLookupStatus = AppLocalization.string("Saved Google Books API key removed from this device.")
        } catch {
            showError(error.localizedDescription)
        }
    }

    @MainActor
    private func containsBook(withISBN isbn: String) throws -> Bool {
        guard let canonicalISBN = BookLookupService.canonicalISBN(isbn) else { return false }
        return try modelContext.fetch(FetchDescriptor<Book>()).contains { item in
            item.mediaType == .book
                && BookLookupService.canonicalISBN(item.isbn) == canonicalISBN
        }
    }

    private func openScanner() {
        guard DataScannerViewController.isSupported else {
            showError(AppLocalization.string(
                "Barcode scanning isn't supported on this device. Enter the ISBN or DVD barcode manually."
            ))
            return
        }
        showsScanner = true
    }

    @MainActor
    private func searchDVDByTitle() async {
        isLookingUpDVD = true
        defer { isLookingUpDVD = false }
        do {
            let service = try makeDVDLookupService()
            dvdMatches = try await service.searchMovies(query: dvdLookupQuery)
            dvdLookupStatus = AppLocalization.string(
                "Choose a match to fill the DVD details, then review and edit before saving."
            )
        } catch {
            showError(error.localizedDescription)
        }
    }

    @MainActor
    private func searchDVDByBarcode(_ scannedBarcode: String? = nil) async {
        let capturedBarcode = scannedBarcode ?? barcode
        let normalizedBarcode: String
        do {
            normalizedBarcode = try DVDLookupService.normalizeBarcode(capturedBarcode)
            barcode = normalizedBarcode
        } catch {
            dvdMatches = []
            dvdLookupStatus = AppLocalization.format(
                "Barcode lookup failed: %@. The scanned code is kept; enter the DVD details manually and save.",
                error.localizedDescription
            )
            return
        }

        isLookingUpDVD = true
        dvdMatches = []
        dvdLookupStatus = AppLocalization.string("Looking up UPC/EAN in the product catalog...")
        defer { isLookingUpDVD = false }

        do {
            let product = try await DVDLookupService().searchByBarcode(normalizedBarcode)
            title = product.title
            dvdLookupQuery = product.title
            var coverWarning: String?
            if let imageURL = product.artworkURL {
                do {
                    dvdBarcodeCoverReference = try await CoverImageStore.download(from: imageURL)
                } catch {
                    coverWarning = error.localizedDescription
                }
            }

            if product.exactBarcodeMatch && product.resultCount == 1 {
                if try containsDVD(withBarcode: normalizedBarcode) {
                    dvdLookupStatus = AppLocalization.string(
                        "This UPC/EAN is already in your library or wishlist. Review the details before saving another copy."
                    )
                    appendCoverWarning(coverWarning)
                } else {
                    director = ""
                    year = ""
                    runtimeMinutes = ""
                    genre = ""
                    notes = ""
                    isWatched = false
                    saveMedia()
                }
                return
            }

            let token = tmdbToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else {
                dvdLookupStatus = AppLocalization.string(
                    "The barcode result was not one exact product match. Review the details or search TMDB before saving."
                )
                appendCoverWarning(coverWarning)
                return
            }

            do {
                try TMDBCredentialStore.save(token)
                let service = DVDLookupService(accessToken: token)
                dvdMatches = try await service.searchMovies(query: product.title)
                dvdLookupStatus = AppLocalization.string(
                    "The barcode result was not one exact product match. Review the details or choose a movie match below."
                )
                appendCoverWarning(coverWarning)
            } catch {
                dvdMatches = []
                dvdLookupStatus = AppLocalization.format(
                    "Barcode product “%@” was found, but movie metadata lookup failed: %@. The product title and barcode are ready to edit or save.",
                    product.title,
                    error.localizedDescription
                )
                appendCoverWarning(coverWarning)
            }
        } catch {
            dvdMatches = []
            dvdLookupStatus = AppLocalization.format(
                "Barcode lookup failed: %@. The scanned code is kept; enter the DVD details manually and save.",
                error.localizedDescription
            )
        }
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

    @MainActor
    private func selectDVDMatch(_ match: DVDSearchResult) async {
        isLookingUpDVD = true
        defer { isLookingUpDVD = false }
        do {
            let service = try makeDVDLookupService()
            let metadata = try await service.details(
                for: match,
                fallbackArtworkURL: dvdBarcodeCoverReference
            )
            title = metadata.title
            director = metadata.director
            year = metadata.year.map(String.init) ?? ""
            runtimeMinutes = metadata.runtimeMinutes.map(String.init) ?? ""
            genre = metadata.genre
            notes = metadata.synopsis
            var coverWarning: String?
            if let artworkReference = metadata.artworkURL {
                if CoverImageStore.isStoredReference(artworkReference) {
                    dvdBarcodeCoverReference = artworkReference
                } else {
                    do {
                        dvdBarcodeCoverReference = try await CoverImageStore.download(from: artworkReference)
                    } catch {
                        coverWarning = error.localizedDescription
                    }
                }
            }
            dvdLookupQuery = metadata.title
            dvdMatches = []
            dvdLookupStatus = AppLocalization.string("TMDB details filled in. Review and edit before saving.")
            appendCoverWarning(coverWarning)
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func makeDVDLookupService() throws -> DVDLookupService {
        let token = tmdbToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw DVDLookupError.missingToken }
        try TMDBCredentialStore.save(token)
        return DVDLookupService(accessToken: token)
    }

    private func forgetTMDBToken() {
        do {
            try TMDBCredentialStore.delete()
            tmdbToken = ""
            dvdLookupStatus = AppLocalization.string("Saved TMDB token removed from this device.")
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func appendCoverWarning(_ warning: String?) {
        guard let warning else { return }
        dvdLookupStatus += "\n" + AppLocalization.format(
            "The DVD cover could not be downloaded: %@. The current cover was kept.",
            warning
        )
    }

    private struct DVDMatchRow: View {
        let match: DVDSearchResult
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                HStack(spacing: 12) {
                    if let path = match.posterPath,
                       let posterURL = URL(string: "https://image.tmdb.org/t/p/w200\(path)") {
                        AsyncImage(url: posterURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            posterPlaceholder
                        }
                        .frame(width: 42, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    } else {
                        posterPlaceholder
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(match.title)
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.leading)
                        if let year = match.year {
                            Text(String(year))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let overview = match.overview, !overview.isEmpty {
                            Text(overview)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }

        private var posterPlaceholder: some View {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.secondary.opacity(0.12))
                .frame(width: 42, height: 60)
                .overlay {
                    Image(systemName: "film")
                        .foregroundStyle(.secondary)
                }
        }
    }

    private func saveMedia() {
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty else { return }
        modelContext.insert(Book(
            title: cleanedTitle,
            mediaType: mediaType,
            author: mediaType == .book ? author.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            director: mediaType == .dvd ? director.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            isbn: mediaType == .book ? isbn.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            barcode: mediaType == .dvd ? barcode.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            dvdFormat: mediaType == .dvd ? dvdFormat : nil,
            runtimeMinutes: mediaType == .dvd ? Int(runtimeMinutes) : nil,
            genre: genre.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes,
            coverURL: (mediaType == .dvd ? dvdBarcodeCoverReference : nil)
                ?? coverURL.trimmingCharacters(in: .whitespacesAndNewlines),
            publishedYear: Int(year),
            isRead: mediaType == .book && !isWishlisted && isRead,
            isWatched: mediaType == .dvd && !isWishlisted ? isWatched : nil,
            isWishlisted: isWishlisted
        ))
        dismiss()
    }

    private func showError(_ message: String) {
        errorMessage = message
        showsError = true
    }
}
