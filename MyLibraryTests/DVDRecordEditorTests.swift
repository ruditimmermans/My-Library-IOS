import Foundation
import SwiftData

@main
struct DVDRecordEditorTests {
    @MainActor
    static func main() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Book.self, configurations: configuration)
        let context = ModelContext(container)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let item = Book(title: "Original", author: "Legacy author", isbn: "Legacy ISBN",
                        genre: "Drama", notes: "Notes", coverURL: "local-cover:cover.jpg",
                        isRead: true, isWatched: nil, dateAdded: date)
        context.insert(item)
        try context.save()
        let id = item.id
        let original = DVDFields(item: item)

        var draft = original
        draft.title = "Cancelled"
        let unchanged = try fetch(container)
        precondition(unchanged.first?.title == "Original")

        draft.title = "Updated"
        draft.isWishlisted = true
        try DVDRecordEditor.save(draft, original: original, editingID: id, container: container)
        let saved = try fetch(container)
        precondition(saved.count == 1 && saved[0].id == id && saved[0].title == "Updated")
        precondition(saved[0].isWishlisted && saved[0].isWatched == nil)
        precondition(saved[0].director == nil && saved[0].barcode == nil && saved[0].dvdFormat == nil)
        precondition(saved[0].genre == "Drama" && saved[0].notes == "Notes")
        precondition(saved[0].coverURL == "local-cover:cover.jpg" && saved[0].dateAdded == date)
        precondition(saved[0].author == "Legacy author" && saved[0].isbn == "Legacy ISBN" && saved[0].isRead)

        var changed = DVDFields(item: saved[0])
        let baseline = changed
        changed.director = "Director"
        changed.barcode = "012345678905"
        changed.dvdFormat = "Blu-ray"
        changed.runtimeMinutes = "120"
        changed.year = "2001"
        changed.coverURL = "local-cover:selected.jpg"
        changed.isWatched = true
        changed.isWishlisted = false
        try DVDRecordEditor.save(changed, original: baseline, editingID: id, container: container)
        let updated = try fetch(container)[0]
        precondition(updated.director == "Director" && updated.barcode == "012345678905")
        precondition(updated.dvdFormat == "Blu-ray" && updated.runtimeMinutes == 120 && updated.publishedYear == 2001)
        precondition(updated.coverURL == "local-cover:selected.jpg" && updated.isWatched == true && !updated.isWishlisted)

        changed.title = "  "
        do {
            try DVDRecordEditor.save(changed, original: baseline, editingID: id, container: container)
            preconditionFailure("Empty title accepted")
        } catch DVDRecordEditorError.missingTitle {}
        let afterInvalidSave = try fetch(container)
        precondition(afterInvalidSave.first?.title == "Updated")
        do {
            try DVDRecordEditor.save(baseline, original: baseline, editingID: UUID(), container: container)
            preconditionFailure("Missing DVD accepted")
        } catch DVDRecordEditorError.missingItem {}
        var newDVD = baseline
        newDVD.coverURL = "local-cover:selected.jpg"
        try DVDRecordEditor.save(newDVD, original: nil, editingID: nil, container: container)
        let afterInsert = try fetch(container)
        precondition(afterInsert.count == 2)
        precondition(afterInsert.filter { $0.coverURL == "local-cover:selected.jpg" }.count == 2)
        print("DVD editing tests passed")
    }

    @MainActor
    static func fetch(_ container: ModelContainer) throws -> [Book] {
        try ModelContext(container).fetch(FetchDescriptor<Book>())
    }
}
