import SwiftData
import SwiftUI

private struct GenreCount: Identifiable {
    let name: String
    let count: Int

    var id: String { name }
}

struct InsightsView: View {
    @Query(sort: \Book.title) private var storedItems: [Book]

    private var collectionItems: [Book] {
        storedItems.filter { $0.mediaType == .dvd && !$0.isWishlisted }
    }

    private var watchedCount: Int {
        collectionItems.filter { $0.isWatched ?? false }.count
    }

    private func genreCounts() -> [GenreCount] {
        let items = collectionItems.filter { !$0.genre.isEmpty }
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
        let dvdGenres = genreCounts()
        NavigationStack {
            List {
                Section("Your collection") {
                    MetricRow(title: AppLocalization.string("DVDs in your collection"), value: collectionItems.count, symbol: "film")
                    MetricRow(title: AppLocalization.string("DVDs watched"), value: watchedCount, symbol: "play.circle")
                }

                Section("Wishlist") {
                    MetricRow(
                        title: AppLocalization.string("DVDs wanted"),
                        value: storedItems.filter { $0.isWishlisted && $0.mediaType == .dvd }.count,
                        symbol: "film"
                    )
                }

                Section("Viewing progress") {
                    if collectionItems.isEmpty {
                        Text("Add DVDs to start tracking what you've watched.")
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView(value: Double(watchedCount), total: Double(collectionItems.count))
                            .tint(Color(red: 0.25, green: 0.43, blue: 0.37))
                        Text(AppLocalization.format(
                            "%1$lld of %2$lld DVDs marked as watched",
                            Int64(watchedCount),
                            Int64(collectionItems.count)
                        ))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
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
