import SwiftData
import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            CatalogView(isWishlist: false)
                .tabItem {
                    Label("Collection", systemImage: "books.vertical")
                }

            CatalogView(isWishlist: true)
                .tabItem {
                    Label("Wishlist", systemImage: "heart")
                }

            InsightsView()
                .tabItem {
                    Label("Insights", systemImage: "chart.bar.xaxis")
                }

            AboutView()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
        }
        .tint(Color(red: 0.25, green: 0.43, blue: 0.37))
    }
}

private struct AboutView: View {
    var body: some View {
        NavigationStack {
            List {
                Text(AppLocalization.string("Copyright 2027 by Rudi Timmermans"))
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private enum MediaFilter: String, CaseIterable, Identifiable, Hashable {
    case all = "All"
    case books = "Books"
    case dvds = "DVDs"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: AppLocalization.string("All")
        case .books: AppLocalization.string("Books")
        case .dvds: AppLocalization.string("DVDs")
        }
    }

    func includes(_ mediaType: MediaType) -> Bool {
        switch self {
        case .all: true
        case .books: mediaType == .book
        case .dvds: mediaType == .dvd
        }
    }
}

private enum MediaSort: String, CaseIterable, Identifiable, Hashable {
    case title = "Title"
    case creator = "Creator"
    case recentlyAdded = "Recently added"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .title: AppLocalization.string("Title")
        case .creator: AppLocalization.string("Creator")
        case .recentlyAdded: AppLocalization.string("Recently added")
        }
    }
}

struct CatalogView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Book.title) private var allBooks: [Book]

    let isWishlist: Bool

    @State private var searchText = ""
    @State private var mediaFilter = MediaFilter.all
    @State private var sort = MediaSort.title
    @State private var isAddingMedia = false
    @State private var isImporting = false
    @State private var isExporting = false
    @State private var exportDocument: LibraryCSVDocument?
    @State private var errorMessage = ""
    @State private var showsError = false

    private var visibleItems: [Book] {
        let filtered = allBooks.filter { book in
            guard book.isWishlisted == isWishlist else { return false }
            guard mediaFilter.includes(book.mediaType) else { return false }
            guard !searchText.isEmpty else { return true }
            return [
                book.title,
                book.author,
                book.director ?? "",
                book.isbn,
                book.barcode ?? "",
                book.genre,
                book.dvdFormat ?? ""
            ]
                .contains { $0.localizedCaseInsensitiveContains(searchText) }
        }
        switch sort {
        case .title:
            return filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .creator:
            return filtered.sorted {
                let firstCreator = $0.mediaType == .book ? $0.author : ($0.director ?? "")
                let secondCreator = $1.mediaType == .book ? $1.author : ($1.director ?? "")
                return firstCreator.localizedStandardCompare(secondCreator) == .orderedAscending
            }
        case .recentlyAdded:
            return filtered.sorted { $0.dateAdded > $1.dateAdded }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Show", selection: $mediaFilter) {
                    ForEach(MediaFilter.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)

                if visibleItems.isEmpty {
                    ContentUnavailableView(
                        emptyStateTitle,
                        systemImage: emptyStateSymbol,
                        description: Text(searchText.isEmpty
                            ? AppLocalization.string(isWishlist
                                ? "Save books and DVDs you hope to enjoy someday."
                                : "Add books or DVDs to build your collection.")
                            : AppLocalization.string("Try a different title, creator, barcode, or genre."))
                    )
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(visibleItems) { item in
                        MediaRow(item: item)
                    }
                    .onDelete(perform: deleteBooks)
                }
            }
            .listStyle(.plain)
            .navigationTitle(isWishlist ? "Wishlist" : "Collection")
            .searchable(text: $searchText, prompt: "Search titles, creators, or barcodes")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Sort by", selection: $sort) {
                            ForEach(MediaSort.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        Divider()
                        Button("Import CSV", systemImage: "square.and.arrow.down") {
                            isImporting = true
                        }
                        Button("Export CSV", systemImage: "square.and.arrow.up") {
                            exportDocument = LibraryCSVDocument(records: allBooks.map(LibraryCSVRecord.init(item:)))
                            isExporting = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Sort and manage collection")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isAddingMedia = true
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $isAddingMedia) {
                AddMediaView()
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.commaSeparatedText],
                allowsMultipleSelection: false,
                onCompletion: importCSV
            )
            .fileExporter(
                isPresented: $isExporting,
                document: exportDocument,
                contentType: .commaSeparatedText,
                defaultFilename: "my-library"
            ) { result in
                if case let .failure(error) = result {
                    showError(error.localizedDescription)
                }
            }
            .alert("Unable to complete that action", isPresented: $showsError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
        }
    }

    private var emptyStateTitle: String {
        if !searchText.isEmpty { return AppLocalization.string("No matching items") }
        if isWishlist { return AppLocalization.string("Your wishlist is empty") }
        switch mediaFilter {
        case .all: return AppLocalization.string("Your collection is empty")
        case .books: return AppLocalization.string("No books yet")
        case .dvds: return AppLocalization.string("No DVDs yet")
        }
    }

    private var emptyStateSymbol: String {
        if isWishlist { return "heart" }
        return mediaFilter == .dvds ? "film" : "books.vertical"
    }

    private func deleteBooks(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(visibleItems[index])
        }
    }

    private func importCSV(_ result: Result<[URL], Error>) {
        do {
            let url = try result.get().first.unwrap(or: CSVError.invalidEncoding)
            let accessGranted = url.startAccessingSecurityScopedResource()
            defer {
                if accessGranted {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            let records = try LibraryCSV.decode(Data(contentsOf: url))
            for record in records {
                modelContext.insert(Book(
                    title: record.title,
                    mediaType: record.mediaType,
                    author: record.author,
                    director: record.director,
                    isbn: record.isbn,
                    barcode: record.barcode,
                    dvdFormat: record.dvdFormat,
                    runtimeMinutes: record.runtimeMinutes,
                    genre: record.genre,
                    notes: record.notes,
                    coverURL: record.coverURL,
                    publishedYear: record.publishedYear,
                    isRead: record.mediaType == .book && record.isRead,
                    isWatched: record.mediaType == .dvd ? record.isWatched : nil,
                    isWishlisted: record.isWishlisted,
                    dateAdded: record.dateAdded
                ))
            }
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func showError(_ message: String) {
        errorMessage = message
        showsError = true
    }
}

private struct MediaRow: View {
    @Bindable var item: Book

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let coverURL = URL(string: item.coverURL), !item.coverURL.isEmpty {
                    AsyncImage(url: coverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        coverPlaceholder
                    }
                } else {
                    coverPlaceholder
                }
            }
            .frame(width: 42, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(2)
                if !creator.isEmpty {
                    Text(creator)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 8) {
                    if !item.genre.isEmpty {
                        Text(item.genre)
                    }
                    if let year = item.publishedYear {
                        Text(String(year))
                    }
                    if let minutes = item.runtimeMinutes, item.mediaType == .dvd {
                        Text(AppLocalization.format("%lld min", Int64(minutes)))
                    }
                    if let format = item.dvdFormat, item.mediaType == .dvd {
                        Text(format)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            Button {
                if item.isWishlisted {
                    item.isWishlisted = false
                } else if item.mediaType == .book {
                    item.isRead.toggle()
                } else {
                    item.isWatched = !(item.isWatched ?? false)
                }
            } label: {
                Image(systemName: item.isWishlisted
                    ? "books.vertical"
                    : isComplete
                        ? "checkmark.circle.fill"
                        : item.mediaType == .dvd ? "play.circle" : "circle")
                    .font(.title2)
                    .foregroundStyle(isComplete && !item.isWishlisted ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isWishlisted
                ? "Move to collection"
                : item.mediaType == .book
                    ? (item.isRead ? "Mark unread" : "Mark read")
                    : ((item.isWatched ?? false) ? "Mark unwatched" : "Mark watched"))
        }
        .padding(.vertical, 4)
    }

    private var creator: String {
        item.mediaType == .book ? item.author : (item.director ?? "")
    }

    private var isComplete: Bool {
        item.mediaType == .book ? item.isRead : (item.isWatched ?? false)
    }

    private var coverPlaceholder: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(Color(red: 0.91, green: 0.91, blue: 0.86))
            .overlay {
                Image(systemName: item.isWishlisted ? "heart" : item.mediaType == .dvd ? "film" : "book.closed")
                    .foregroundStyle(Color(red: 0.36, green: 0.47, blue: 0.39))
            }
    }
}

private extension Optional {
    func unwrap(or error: Error) throws -> Wrapped {
        guard let value = self else { throw error }
        return value
    }
}
