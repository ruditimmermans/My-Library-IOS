import SwiftData
import SwiftUI

@main
struct MyLibraryApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .modelContainer(for: Book.self)
        }
    }
}

@Model
final class Book {
    var id: UUID
    var mediaTypeRaw: String?
    var title: String
    var author: String
    var director: String?
    var isbn: String
    var barcode: String?
    var dvdFormat: String?
    var runtimeMinutes: Int?
    var genre: String
    var notes: String
    var coverURL: String
    var publishedYear: Int?
    var isRead: Bool
    var isWatched: Bool?
    var isWishlisted: Bool
    var dateAdded: Date
    var mediaType: MediaType {
        get { MediaType(rawValue: mediaTypeRaw ?? "") ?? .book }
        set { mediaTypeRaw = newValue.rawValue }
    }

    init(
        title: String,
        mediaType: MediaType = .book,
        author: String = "",
        director: String? = nil,
        isbn: String = "",
        barcode: String? = nil,
        dvdFormat: String? = nil,
        runtimeMinutes: Int? = nil,
        genre: String = "",
        notes: String = "",
        coverURL: String = "",
        publishedYear: Int? = nil,
        isRead: Bool = false,
        isWatched: Bool? = nil,
        isWishlisted: Bool = false,
        dateAdded: Date = .now
    ) {
        self.id = UUID()
        self.mediaTypeRaw = mediaType.rawValue
        self.title = title
        self.author = author
        self.director = director
        self.isbn = isbn
        self.barcode = barcode
        self.dvdFormat = dvdFormat
        self.runtimeMinutes = runtimeMinutes
        self.genre = genre
        self.notes = notes
        self.coverURL = coverURL
        self.publishedYear = publishedYear
        self.isRead = isRead
        self.isWatched = isWatched
        self.isWishlisted = isWishlisted
        self.dateAdded = dateAdded
    }
}

enum MediaType: String, CaseIterable, Identifiable, Hashable {
    case book
    case dvd

    var id: String { rawValue }

    var title: String {
        switch self {
        case .book: AppLocalization.string("Book")
        case .dvd: AppLocalization.string("DVD")
        }
    }
}
