import SwiftData
import SwiftUI
import UIKit

struct ContentView: View {
    var body: some View {
        TabView {
            CatalogView(isWishlist: false)
                .tabItem {
                    Label("DVD collection", systemImage: "film")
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
    @State private var upcmdbKey = ""
    @State private var keyStored = false
    @State private var keyMessage = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(appDisplayName)
                            .font(.title2.weight(.semibold))
                        Text(AppLocalization.format("Version %@", appVersion))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Text(AppLocalization.string("Copyright 2027 by Rudi Timmermans"))
                        .foregroundStyle(.secondary)

                    Divider()

                    Text("UPCMDB barcode lookup")
                        .font(.headline)
                    Text("Optional: add your UPCMDB API key to use its physical movie catalog after UPCitemdb. The key stays in this device's Keychain.")
                        .font(.subheadline)
                    Link("Get a UPCMDB API key", destination: URL(string: "https://upcmdb.com/")!)
                    SecureField("UPCMDB API key", text: $upcmdbKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.password)
                    HStack {
                        Button("Save key") {
                            do {
                                try UPCMDBKeychain.save(upcmdbKey)
                                upcmdbKey = ""
                                keyStored = true
                                keyMessage = AppLocalization.string("UPCMDB key saved.")
                            } catch {
                                keyMessage = error.localizedDescription
                            }
                        }
                        .disabled(upcmdbKey.isEmpty)
                        Button("Remove key", role: .destructive) {
                            do {
                                try UPCMDBKeychain.remove()
                                upcmdbKey = ""
                                keyStored = false
                                keyMessage = AppLocalization.string("UPCMDB key removed.")
                            } catch {
                                keyMessage = error.localizedDescription
                            }
                        }
                        .disabled(!keyStored)
                    }
                    Text(AppLocalization.string(keyStored ? "A UPCMDB key is stored." : "No UPCMDB key is stored."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !keyMessage.isEmpty {
                        Text(keyMessage).font(.caption)
                    }
                    Divider()

                    Text("GNU General Public License")
                        .font(.headline)

                    Text(licenseNotice)
                        .font(.body)
                        .textSelection(.enabled)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                do {
                    keyStored = try UPCMDBKeychain.read() != nil
                } catch {
                    keyMessage = error.localizedDescription
                }
            }
        }
    }

    private var appDisplayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleExecutable") as? String
            ?? ""
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private var licenseNotice: AttributedString {
        let markdown = AppLocalization.string(
            "This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for more details. You should have received a copy of the GNU General Public License along with this program. If not, see [http://www.gnu.org/licenses](http://www.gnu.org/licenses)."
        )
        if let attributedNotice = try? AttributedString(markdown: markdown) {
            return attributedNotice
        }
        return AttributedString(markdown.replacingOccurrences(
            of: "[http://www.gnu.org/licenses](http://www.gnu.org/licenses)",
            with: "http://www.gnu.org/licenses"
        ))
    }
}

private enum MediaSort: String, CaseIterable, Identifiable, Hashable {
    case title = "Title"
    case director = "Director"
    case recentlyAdded = "Recently added"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .title: AppLocalization.string("Title")
        case .director: AppLocalization.string("Director")
        case .recentlyAdded: AppLocalization.string("Recently added")
        }
    }
}

struct CatalogView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Book.title) private var storedItems: [Book]

    let isWishlist: Bool

    @State private var searchText = ""
    @State private var sort = MediaSort.title
    @State private var addEntry: AddDVDEntry?
    @State private var editingItem: Book?
    @State private var isImporting = false
    @State private var isExporting = false
    @State private var exportDocument: LibraryCSVDocument?
    @State private var errorMessage = ""
    @State private var showsError = false

    private var visibleItems: [Book] {
        let filtered = storedItems.filter { item in
            guard item.mediaType == .dvd, item.isWishlisted == isWishlist else { return false }
            guard !searchText.isEmpty else { return true }
            return [
                item.title,
                item.director ?? "",
                item.barcode ?? "",
                item.genre,
                item.dvdFormat ?? ""
            ]
                .contains { $0.localizedCaseInsensitiveContains(searchText) }
        }
        switch sort {
        case .title:
            return filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .director:
            return filtered.sorted {
                ($0.director ?? "").localizedStandardCompare($1.director ?? "") == .orderedAscending
            }
        case .recentlyAdded:
            return filtered.sorted { $0.dateAdded > $1.dateAdded }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if visibleItems.isEmpty {
                    ContentUnavailableView(
                        emptyStateTitle,
                        systemImage: emptyStateSymbol,
                        description: Text(searchText.isEmpty
                            ? AppLocalization.string(isWishlist
                                ? "Save DVDs you hope to enjoy someday."
                                : "Add DVDs to build your collection.")
                            : AppLocalization.string("Try a different title, director, barcode, or genre."))
                    )
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(visibleItems) { item in
                        MediaRow(item: item, onEdit: { editingItem = item })
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                if !item.isWishlisted {
                                    Button {
                                        item.isWatched = !(item.isWatched ?? false)
                                    } label: {
                                        Label(item.isWatched ?? false ? "Mark unwatched" : "Mark watched",
                                              systemImage: item.isWatched ?? false ? "eye.slash" : "eye")
                                    }
                                    .tint(.green)
                                }
                            }
                            .contextMenu {
                                Button {
                                    editingItem = item
                                } label: {
                                    Label("Edit DVD", systemImage: "pencil")
                                }
                                if !item.isWishlisted {
                                    Button {
                                        item.isWatched = !(item.isWatched ?? false)
                                    } label: {
                                        Label(item.isWatched ?? false ? "Mark unwatched" : "Mark watched",
                                              systemImage: item.isWatched ?? false ? "eye.slash" : "eye")
                                    }
                                }
                            }
                    }
                    .onDelete(perform: deleteItems)
                }
            }
            .listStyle(.plain)
            .navigationTitle(isWishlist ? "Wishlist" : "DVD collection")
            .searchable(text: $searchText, prompt: "Search titles, directors, or barcodes")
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
                            exportDocument = LibraryCSVDocument(records: storedItems.filter { $0.mediaType == .dvd }.map(LibraryCSVRecord.init(item:)))
                            isExporting = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Sort and manage collection")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            addEntry = .manual
                        } label: {
                            Label("Add manually", systemImage: "square.and.pencil")
                        }
                        Button {
                            addEntry = .barcode
                        } label: {
                            Label("Scan barcode", systemImage: "barcode.viewfinder")
                        }
                        Button {
                            addEntry = .title
                        } label: {
                            Label("Scan DVD title", systemImage: "text.viewfinder")
                        }
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
            .sheet(item: $addEntry) { entry in
                AddDVDView(
                    entry: entry,
                    initiallyWishlisted: isWishlist
                )
            }
            .sheet(item: $editingItem) { item in
                AddDVDView(editing: item)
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
        if !searchText.isEmpty { return AppLocalization.string("No matching DVDs") }
        if isWishlist { return AppLocalization.string("Your wishlist is empty") }
        return AppLocalization.string("Your DVD collection is empty")
    }

    private var emptyStateSymbol: String {
        if isWishlist { return "heart" }
        return "film"
    }

    private func deleteItems(at offsets: IndexSet) {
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
                    mediaType: .dvd,
                    director: record.director,
                    barcode: record.barcode,
                    dvdFormat: record.dvdFormat,
                    runtimeMinutes: record.runtimeMinutes,
                    genre: record.genre,
                    notes: record.notes,
                    coverURL: record.coverURL,
                    publishedYear: record.publishedYear,
                    isWatched: record.isWatched,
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
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: onEdit) {
                HStack(spacing: 14) {
                    CoverArtworkView(
                        coverReference: item.coverURL,
                        width: 42,
                        height: 58,
                        placeholderSymbol: item.isWishlisted ? "heart" : "film"
                    )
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
                            if let minutes = item.runtimeMinutes {
                                Text(AppLocalization.format("%lld min", Int64(minutes)))
                            }
                            if let format = item.dvdFormat {
                                Text(format)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit DVD details")

            if item.isWishlisted {
                Button {
                    item.isWishlisted = false
                } label: {
                    Image(systemName: "film")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Move to collection")
            }
        }
        .padding(.vertical, 4)
    }

    private var creator: String {
        item.director ?? ""
    }
}

struct CoverArtworkView: View {
    let coverReference: String
    let width: CGFloat
    let height: CGFloat
    var placeholderSymbol = "film"

    var body: some View {
        Group {
            if let image = CoverImageStore.image(for: coverReference) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let remoteURL = CoverImageStore.remoteURL(from: coverReference) {
                AsyncImage(url: remoteURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(Color(red: 0.91, green: 0.91, blue: 0.86))
            .overlay {
                Image(systemName: placeholderSymbol)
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
