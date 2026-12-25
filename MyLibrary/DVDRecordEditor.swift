import Foundation
import SwiftData

struct DVDFields {
    var title: String
    var director: String
    var barcode: String
    var dvdFormat: String
    var runtimeMinutes: String
    var genre: String
    var notes: String
    var coverURL: String
    var year: String
    var isWatched: Bool
    var isWishlisted: Bool
}

extension DVDFields {
    init(item: Book) {
        self.init(
            title: item.title, director: item.director ?? "", barcode: item.barcode ?? "",
            dvdFormat: item.dvdFormat ?? "DVD",
            runtimeMinutes: item.runtimeMinutes.map(String.init) ?? "",
            genre: item.genre, notes: item.notes, coverURL: item.coverURL,
            year: item.publishedYear.map(String.init) ?? "",
            isWatched: item.isWatched ?? false, isWishlisted: item.isWishlisted
        )
    }
}

enum DVDRecordEditorError: LocalizedError {
    case missingTitle
    case missingItem

    var errorDescription: String? {
        switch self {
        case .missingTitle: AppLocalization.string("Every DVD needs a title.")
        case .missingItem: AppLocalization.string("This DVD is no longer available.")
        }
    }
}

enum DVDRecordEditor {
    @MainActor
    static func save(_ fields: DVDFields, original: DVDFields?, editingID: UUID?,
                     container: ModelContainer) throws {
        let cleanedTitle = fields.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty else { throw DVDRecordEditorError.missingTitle }

        let context = ModelContext(container)
        context.autosaveEnabled = false
        if let editingID {
            let descriptor = FetchDescriptor<Book>(predicate: #Predicate { $0.id == editingID })
            guard let item = try context.fetch(descriptor).first, let original else {
                throw DVDRecordEditorError.missingItem
            }
            if fields.title != original.title { item.title = cleanedTitle }
            if fields.director != original.director { item.director = fields.director.trimmingCharacters(in: .whitespacesAndNewlines) }
            if fields.barcode != original.barcode { item.barcode = fields.barcode.trimmingCharacters(in: .whitespacesAndNewlines) }
            if fields.dvdFormat != original.dvdFormat { item.dvdFormat = fields.dvdFormat }
            if fields.runtimeMinutes != original.runtimeMinutes { item.runtimeMinutes = Int(fields.runtimeMinutes) }
            if fields.genre != original.genre { item.genre = fields.genre.trimmingCharacters(in: .whitespacesAndNewlines) }
            if fields.notes != original.notes { item.notes = fields.notes }
            if fields.coverURL != original.coverURL { item.coverURL = fields.coverURL.trimmingCharacters(in: .whitespacesAndNewlines) }
            if fields.year != original.year { item.publishedYear = Int(fields.year) }
            if fields.isWatched != original.isWatched { item.isWatched = fields.isWatched }
            if fields.isWishlisted != original.isWishlisted { item.isWishlisted = fields.isWishlisted }
        } else {
            context.insert(Book(
                title: cleanedTitle, mediaType: .dvd,
                director: fields.director.trimmingCharacters(in: .whitespacesAndNewlines),
                barcode: fields.barcode.trimmingCharacters(in: .whitespacesAndNewlines),
                dvdFormat: fields.dvdFormat, runtimeMinutes: Int(fields.runtimeMinutes),
                genre: fields.genre.trimmingCharacters(in: .whitespacesAndNewlines),
                notes: fields.notes, coverURL: fields.coverURL.trimmingCharacters(in: .whitespacesAndNewlines),
                publishedYear: Int(fields.year), isWatched: !fields.isWishlisted && fields.isWatched,
                isWishlisted: fields.isWishlisted
            ))
        }
        try context.save()
    }
}
