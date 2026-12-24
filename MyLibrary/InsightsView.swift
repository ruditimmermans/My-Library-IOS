import SwiftData
import SwiftUI

private struct GenreCount: Identifiable {
    let name: String
    let count: Int

    var id: String { name }
}

struct InsightsView: View {
    @Query(sort: \Book.title) private var books: [Book]

    private var collectionItems: [Book] {
        books.filter { !$0.isWishlisted }
    }

    private var collectionBooks: [Book] {
        collectionItems.filter { $0.mediaType == .book }
    }

    private var collectionDVDs: [Book] {
        collectionItems.filter { $0.mediaType == .dvd }
    }

    private var readCount: Int {
        collectionBooks.filter(\.isRead).count
    }

    private var watchedCount: Int {
        collectionDVDs.filter { $0.isWatched ?? false }.count
    }

    private func genreCounts(for mediaType: MediaType) -> [GenreCount] {
        let items: [Book] = collectionItems.filter {
            $0.mediaType == mediaType && !$0.genre.isEmpty
        }
        let grouped: [String: [Book]] = Dictionary(
            grouping: items,
            by: \.genre
        )
        let counts: [GenreCount] = grouped.map { entry in
            GenreCount(name: entry.key, count: entry.value.count)
        }
        let sortedCounts = counts.sorted { left, right in
            left.count == right.count
                ? left.name < right.name
                : left.count > right.count
        }
        return Array(sortedCounts.prefix(5))
    }

    var body: some View {
        let bookGenres = genreCounts(for: .book)
        let dvdGenres = genreCounts(for: .dvd)
        NavigationStack {
            List {
                Section("Your collection") {
                    MetricRow(title: AppLocalization.string("Books in your collection"), value: collectionBooks.count, symbol: "books.vertical")
                    MetricRow(title: AppLocalization.string("DVDs in your collection"), value: collectionDVDs.count, symbol: "film")
                    MetricRow(title: AppLocalization.string("Books read"), value: readCount, symbol: "checkmark.circle")
                    MetricRow(title: AppLocalization.string("DVDs watched"), value: watchedCount, symbol: "play.circle")
                }

                Section("Wishlist") {
                    MetricRow(
                        title: AppLocalization.string("Books wanted"),
                        value: books.filter { $0.isWishlisted && $0.mediaType == .book }.count,
                        symbol: "book.closed"
                    )
                    MetricRow(
                        title: AppLocalization.string("DVDs wanted"),
                        value: books.filter { $0.isWishlisted && $0.mediaType == .dvd }.count,
                        symbol: "film"
                    )
                }

                Section("Reading progress") {
                    if collectionBooks.isEmpty {
                        Text("Add books to start tracking your reading.")
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView(value: Double(readCount), total: Double(collectionBooks.count))
                            .tint(Color(red: 0.25, green: 0.43, blue: 0.37))
                        Text(AppLocalization.format(
                            "%1$lld of %2$lld books marked as read",
                            Int64(readCount),
                            Int64(collectionBooks.count)
                        ))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Viewing progress") {
                    if collectionDVDs.isEmpty {
                        Text("Add DVDs to start tracking what you've watched.")
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView(value: Double(watchedCount), total: Double(collectionDVDs.count))
                            .tint(Color(red: 0.25, green: 0.43, blue: 0.37))
                        Text(AppLocalization.format(
                            "%1$lld of %2$lld DVDs marked as watched",
                            Int64(watchedCount),
                            Int64(collectionDVDs.count)
                        ))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if !bookGenres.isEmpty {
                    Section("Book genres") {
                        ForEach(bookGenres) { genre in
                            HStack {
                                Text(genre.name)
                                Spacer()
                                Text(genre.count.formatted())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if !dvdGenres.isEmpty {
                    Section("DVD genres") {
                        ForEach(dvdGenres) { genre in
                            HStack {
                                Text(genre.name)
                                Spacer()
                                Text(genre.count.formatted())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Credits") {
                    Image("TMDBLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 180)
                        .accessibilityLabel("TMDB")
                    Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                        .font(.footnote)
                    if let tmdbURL = URL(string: "https://www.themoviedb.org") {
                        Link("The Movie Database", destination: tmdbURL)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Insights")
        }
    }
}

private struct MetricRow: View {
    let title: String
    let value: Int
    let symbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Color(red: 0.25, green: 0.43, blue: 0.37))
                .frame(width: 26)
            Text(title)
            Spacer()
            Text(value.formatted())
                .font(.headline.monospacedDigit())
        }
        .padding(.vertical, 2)
    }
}
