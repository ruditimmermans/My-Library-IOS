import SwiftData
import SwiftUI
import VisionKit

struct AddMediaView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    var startsWithScanner = false

    @State private var mediaType: MediaType = .book
    @State private var lookupQuery = ""
    @State private var dvdLookupQuery = ""
    @State private var tmdbToken = ""
    @State private var dvdMatches: [DVDSearchResult] = []
    @State private var dvdBarcodeCoverReference: String?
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
    @State private var isWishlisted = false
    @State private var isLookingUp = false
    @State private var isLookingUpDVD = false
    @State private var showsScanner = false
    @State private var scannedCodeForTypeChoice: String?
    @State private var errorMessage = ""
    @State private var showsError = false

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
        }
    }

    @MainActor
    private func lookupBook() async {
        isLookingUp = true
        defer { isLookingUp = false }
        do {
            let result = try await BookLookupService().search(lookupQuery)
            title = result.title
            author = result.author
            isbn = result.isbn
            genre = result.genre
            notes = result.notes
            coverURL = result.coverURL
            year = result.publishedYear.map(String.init) ?? ""
        } catch {
            showError(error.localizedDescription)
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

            let token = tmdbToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else {
                dvdLookupStatus = AppLocalization.string(
                    "Product found. Add your TMDB token to search movie details, or enter details manually and save the DVD."
                )
                appendCoverWarning(coverWarning)
                return
            }

            do {
                try TMDBCredentialStore.save(token)
                let service = DVDLookupService(accessToken: token)
                dvdMatches = try await service.searchMovies(query: product.title)
                dvdLookupStatus = AppLocalization.format(
                    "Barcode matched “%@”. Choose the corresponding movie below.",
                    product.title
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
